import { randomBytes, randomInt } from "node:crypto";
import type { Firestore, Transaction } from "firebase-admin/firestore";
import { fingerprint } from "../identities.js";
import { ProfileError, type Profile } from "../profiles.js";
import { type Body, CloudPlayers } from "./players.js";

const ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const TICKET_MS = 30_000;
const WAIT_MS = 300_000;
const LEASE_MS = 90_000;
type Intent = "create_room" | "join_room" | "resume";
type Slot = "host" | "guest";
type Ticket = { id: string; intent: Intent; expires: number; digest: string };
type Choice = { character_id: string; accessory_id: string };
type Room = {
  host: string; guest?: string;
  state: "reserved" | "waiting" | "playing" | "closed";
  tickets: Partial<Record<Slot, Ticket>>;
  choices: Partial<Record<Slot, Choice>>;
};

export function roomCode(value: unknown) {
  if (typeof value !== "string" || value.length !== 8 ||
      [...value].some(c => !ALPHABET.includes(c))) throw new ProfileError("invalid_room_code");
  return value;
}

function validateSelection(input: unknown, profile: Profile): Choice {
  const choice = input as Body;
  if (!choice || choice.schema_version !== 1 || choice.job_id !== "" ||
      typeof choice.character_id !== "string" || !profile.characters.includes(choice.character_id) ||
      typeof choice.accessory_id !== "string" ||
      (choice.accessory_id && !profile.accessories.includes(choice.accessory_id))) {
    throw new ProfileError("invalid_loadout");
  }
  return { character_id: choice.character_id, accessory_id: choice.accessory_id };
}

// The lease prevents two Cloud Run instances assigning the same single-match VM.
// Historical rooms stay addressable for delayed registration from the server outbox.
export class CloudRooms {
  constructor(private db: Firestore, private players: CloudPlayers, private websocketUrl: string) {}
  private get lease() { return this.db.doc("servers/duel"); }
  private room(code: string) { return this.db.collection("rooms").doc(code); }

  private async active(tx: Transaction, code: string): Promise<Room> {
    const lease = await tx.get(this.lease);
    if (lease.get("code") !== code || lease.get("expires") <= Date.now()) {
      throw new ProfileError("room_not_found", 404);
    }
    const room = (await tx.get(this.room(code))).data() as Room | undefined;
    if (!room || room.state === "closed") throw new ProfileError("room_not_found", 404);
    return room;
  }

  async create(id: string) {
    return this.db.runTransaction(async tx => {
      const lease = await tx.get(this.lease);
      if (lease.exists && lease.get("expires") > Date.now()) {
        const code = lease.get("code");
        const current = await this.active(tx, code);
        if (current.host !== id || current.state !== "reserved") throw new ProfileError("server_busy", 409);
        tx.set(this.lease, { code, expires: Date.now() + TICKET_MS });
        return this.issue(tx, code, current, id, "create_room", "host");
      }
      const code = Array.from({ length: 8 }, () => ALPHABET[randomInt(ALPHABET.length)]).join("");
      if ((await tx.get(this.room(code))).exists) throw new ProfileError("retry_create", 503);
      const room: Room = { host: id, state: "reserved", tickets: {}, choices: {} };
      tx.set(this.lease, { code, expires: Date.now() + TICKET_MS });
      return this.issue(tx, code, room, id, "create_room", "host");
    });
  }

  private issue(tx: Transaction, code: string, room: Room, id: string, intent: Intent, slot: Slot) {
    const ticket = randomBytes(32).toString("base64url");
    room.tickets[slot] = { id, intent, expires: Date.now() + TICKET_MS, digest: fingerprint(ticket) };
    tx.set(this.room(code), room);
    return { room_code: code, websocket_url: this.websocketUrl, match_ticket: ticket };
  }

  async join(id: string, code: string, resume: boolean) {
    return this.db.runTransaction(async tx => {
      const room = await this.active(tx, code);
      if (resume) {
        if (id !== room.host && id !== room.guest) throw new ProfileError("resume_rejected", 403);
        if (room.state !== "playing") throw new ProfileError("resume_rejected", 409);
        return this.issue(tx, code, room, id, "resume", id === room.host ? "host" : "guest");
      }
      if (room.host === id) throw new ProfileError("duplicate_guest", 409);
      const ticket = room.tickets.guest;
      if (room.state !== "waiting" || (ticket && ticket.expires > Date.now() && ticket.id !== id)) {
        throw new ProfileError("room_full", 409);
      }
      return this.issue(tx, code, room, id, "join_room", "guest");
    });
  }

  async consume(input: Body) {
    const code = roomCode(input.room_code);
    return this.db.runTransaction(async tx => {
      const room = await this.active(tx, code);
      const slot = (["host", "guest"] as const).find(key =>
        room.tickets[key]?.digest === fingerprint(input.access_token ?? null));
      const ticket = slot && room.tickets[slot];
      if (!slot || !ticket || ticket.intent !== input.intent || ticket.expires <= Date.now()) {
        throw new ProfileError("invalid_match_ticket", 403);
      }
      const { profile } = await this.players.profile(ticket.id, tx);
      if (ticket.intent !== "resume") {
        room.choices[slot] = validateSelection(input.selection, profile);
        room[slot] = ticket.id;
        room.state = slot === "host" ? "waiting" : "playing";
        tx.set(this.lease, { code, expires: Date.now() + (slot === "host" ? WAIT_MS : LEASE_MS) });
      }
      delete room.tickets[slot];
      tx.set(this.room(code), room);
      return { player_id: ticket.id, nickname: profile.nickname, canonical_players: {} };
    });
  }

  async heartbeat(code: string, state: unknown) {
    return this.db.runTransaction(async tx => {
      const room = await this.active(tx, code);
      if (room.state !== state) throw new ProfileError("state_mismatch", 409);
      if (room.state === "playing") tx.update(this.lease, { expires: Date.now() + LEASE_MS });
      return { status: "ok" };
    });
  }

  async close(code: string, actor?: string) {
    return this.db.runTransaction(async tx => {
      const lease = await tx.get(this.lease);
      if (lease.get("code") !== code) return { status: "closed" };
      const room = (await tx.get(this.room(code))).data() as Room;
      if (actor && actor !== room.host) {
        if (room.state !== "waiting" || actor !== room.tickets.guest?.id) throw new ProfileError("forbidden", 403);
        tx.update(this.room(code), { tickets: {} });
        return { status: "cancelled" };
      }
      if (actor && room.state === "playing") throw new ProfileError("already_playing", 409);
      tx.update(this.room(code), { state: "closed", tickets: {} });
      tx.delete(this.lease);
      return { status: "closed" };
    });
  }
}
