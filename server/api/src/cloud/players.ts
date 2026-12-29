import { randomUUID } from "node:crypto";
import type { Firestore, Transaction } from "firebase-admin/firestore";
import { normalizeNickname } from "../demo_guests.js";
import { fingerprint, uuid } from "../identities.js";
import {
  applyAction, defaultMinimap, PLAYABLE_ACCESSORIES, PLAYABLE_CHARACTERS,
  ProfileError, validateProfile, type SavedProfile,
} from "../profiles.js";

export type Body = Record<string, unknown>;

function initialProfile(nickname: string): SavedProfile {
  // No local save import. The closed test grants its complete free roster.
  const profile = {
    schema_version: 3 as const, first_granted: true, nickname,
    characters: [...PLAYABLE_CHARACTERS], accessories: [...PLAYABLE_ACCESSORIES],
    selected_character: "ja-hyun", selected_accessory: "", opponent_character: "nabi",
    minimap: defaultMinimap(),
    accessibility: { text_scale: 1, reduce_visual_effects: false, haptics_enabled: true },
  };
  validateProfile(profile);
  return { profile, revision: 1 };
}

export class CloudPlayers {
  constructor(private db: Firestore) {}

  async profile(id: string, tx?: Transaction): Promise<SavedProfile> {
    const ref = this.db.collection("profiles").doc(id);
    const saved = (tx ? await tx.get(ref) : await ref.get()).data();
    if (!saved) throw new ProfileError("profile_missing", 404);
    validateProfile(saved.profile);
    return { profile: saved.profile, revision: saved.revision };
  }

  async id(uid: string) {
    const identity = await this.db.collection("identities").doc(uid).get();
    const id: unknown = identity.get("player_id");
    if (!uuid(id)) throw new ProfileError("session_required", 403);
    return id;
  }

  private async reserve(tx: Transaction, id: string, name: string, old?: string) {
    const key = name.toLowerCase();
    if (key !== old?.toLowerCase()) {
      const ref = this.db.collection("nicknames").doc("name-" + key);
      if ((await tx.get(ref)).exists) throw new ProfileError("nickname_taken", 409);
      tx.create(ref, { player_id: id });
      if (old) tx.delete(this.db.collection("nicknames").doc("name-" + old.toLowerCase()));
    }
    tx.set(this.db.collection("players").doc(id), { nickname: name }, { merge: true });
  }

  async session(uid: string, input: Body) {
    const ref = this.db.collection("identities").doc(uid);
    return this.db.runTransaction(async tx => {
      const identity = await tx.get(ref);
      if (identity.exists) {
        const id = identity.get("player_id");
        return { player_id: id, ...await this.profile(id, tx) };
      }
      if (!input.nickname) throw new ProfileError("nickname_required", 409);
      const name = normalizeNickname(input.nickname);
      const id = randomUUID();
      const saved = initialProfile(name);
      await this.reserve(tx, id, name);
      tx.create(ref, { player_id: id });
      tx.create(this.db.collection("profiles").doc(id), saved);
      return { player_id: id, ...saved };
    });
  }

  async action(id: string, input: Body): Promise<SavedProfile> {
    if (!uuid(input.request_id) || !Number.isSafeInteger(input.expected_revision)
      || Number(input.expected_revision) < 1) throw new ProfileError("invalid_request");
    const ref = this.db.collection("profiles").doc(id);
    const receipt = ref.collection("requests").doc(input.request_id);
    const hash = fingerprint(input);
    return this.db.runTransaction(async tx => {
      const prior = await tx.get(receipt);
      if (prior.exists) {
        if (prior.get("hash") !== hash) throw new ProfileError("request_id_conflict", 409);
        return prior.get("response");
      }
      const current = await this.profile(id, tx);
      if (input.expected_revision !== current.revision) throw new ProfileError("revision_conflict", 409);
      const profile = applyAction(current.profile, input.action, input.payload);
      if (input.action === "identity") {
        profile.nickname = normalizeNickname(profile.nickname);
        await this.reserve(tx, id, profile.nickname, current.profile.nickname);
      }
      const response = { profile, revision: current.revision + 1 };
      tx.set(ref, response);
      tx.create(receipt, { hash, response });
      return response;
    });
  }
}
