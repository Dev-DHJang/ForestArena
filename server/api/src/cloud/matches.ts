import type { Firestore } from "firebase-admin/firestore";
import { fingerprint, uuid } from "../identities.js";
import { ProfileError } from "../profiles.js";
import type { Body } from "./players.js";
import { roomCode } from "./rooms.js";

export class CloudMatches {
  constructor(private db: Firestore) {}

  async register(id: string, input: Body) {
    const code = roomCode(input.room_code);
    const ref = this.db.collection("matches").doc(id);
    const hash = fingerprint(input);
    return this.db.runTransaction(async tx => {
      const prior = await tx.get(ref);
      if (prior.exists) {
        if (prior.get("registration_hash") !== hash) throw new ProfileError("match_id_conflict", 409);
        return { status: "duplicate" };
      }
      const room = (await tx.get(this.db.collection("rooms").doc(code))).data();
      const parts = input.participants;
      if (!room?.guest || !Array.isArray(parts) || parts.length !== 2) throw new ProfileError("invalid_match");
      for (const [i, slot] of ["host", "guest"].entries()) {
        const p = parts[i];
        if (p?.slot !== i + 1 || p.player_id !== room[slot] ||
            p.character_id !== room.choices[slot].character_id ||
            p.accessory_id !== room.choices[slot].accessory_id) throw new ProfileError("invalid_participant");
      }
      tx.create(ref, {
        room_code: code, participants: parts, registration_hash: hash,
        players: [room.host, room.guest], created_at: new Date(),
      });
      return { status: "stored" };
    });
  }

  async finish(id: string, input: Body) {
    const { reason, winner_player_id: winner, snapshot_hash: snapshot, final_tick: tick } = input;
    if ((reason !== "combat" && reason !== "draw" && reason !== "disconnect") ||
        (reason === "draw" ? winner !== null : !uuid(winner)) ||
        !Number.isSafeInteger(tick) || Number(tick) < 0 ||
        typeof snapshot !== "string" || !/^[a-f0-9]{64}$/.test(snapshot)) throw new ProfileError("invalid_result");
    const ref = this.db.collection("matches").doc(id);
    const hash = fingerprint(input);
    return this.db.runTransaction(async tx => {
      const match = await tx.get(ref);
      if (!match.exists) throw new ProfileError("match_not_found", 404);
      if (match.get("result_hash")) {
        if (match.get("result_hash") !== hash) throw new ProfileError("result_conflict", 409);
        return { status: "duplicate" };
      }
      if (winner !== null && !match.get("players").includes(winner)) {
        throw new ProfileError("winner_not_participant");
      }
      tx.update(ref, { result: input, result_hash: hash, ended_at: new Date() });
      return { status: "stored" };
    });
  }

  async read(id: string, actor: string) {
    const match = await this.db.collection("matches").doc(id).get();
    if (!match.exists || !match.get("players").includes(actor)) throw new ProfileError("match_not_found", 404);
    return { match_id: id, participants: match.get("participants"), result: match.get("result") ?? null };
  }
}
