import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { readFile } from "node:fs/promises";
import { setTimeout as delay } from "node:timers/promises";
import { initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";

const env = process.env;
const root = env.FOREST_ARENA_TEST_ROOT;
const projectId = env.GOOGLE_CLOUD_PROJECT;
assert.equal(projectId, "demo-forest-arena");
for (const host of [env.FIREBASE_AUTH_EMULATOR_HOST, env.FIRESTORE_EMULATOR_HOST]) {
  assert.match(host, /^127\.0\.0\.1:\d+$/);
}
const db = getFirestore(initializeApp({ projectId }));
const api = env.FOREST_ARENA_API_BASE_URL;
const internal = { "x-forest-arena-service-token": env.FOREST_ARENA_SERVICE_TOKEN };
const running = new Set();

function start(bin, args, extra = {}) {
  const proc = spawn(bin, args, { cwd: root, env: { ...env, ...extra }, stdio: ["ignore", "pipe", "inherit"] });
  const task = { output: "", proc };
  proc.stdout.on("data", data => { task.output += data; });
  running.add(proc);
  proc.once("exit", () => running.delete(proc));
  return task;
}
async function ready(task, marker) {
  for (let i = 0; i < 300; i++) {
    if (task.output.includes(marker)) return;
    if (task.proc.exitCode !== null) break;
    await delay(100);
  }
  throw Error("Missing " + marker + " " + task.output.slice(-800));
}

async function call(path, auth, body, status = 200) {
  const headers = typeof auth === "string" ? { authorization: "Bearer " + auth } : auth;
  const response = await fetch(api + (auth === internal ? "/internal" : "") + "/cloud/v1/" + path, {
    method: body === undefined ? "GET" : "POST",
    headers: { "content-type": "application/json", ...headers },
    body: JSON.stringify(body), signal: AbortSignal.timeout(20000),
  });
  const result = await response.json();
  if (Array.isArray(status)) assert(status.includes(response.status), path + " " + response.status);
  else assert.equal(response.status, status, path + " " + (result.error || response.status));
  return result;
}

async function guest(nickname) {
  const signup = await fetch("http://" + env.FIREBASE_AUTH_EMULATOR_HOST +
    "/identitytoolkit.googleapis.com/v1/accounts:signUp?key=emulator", {
    method: "POST", headers: { "content-type": "application/json" }, body: '{"returnSecureToken":true}',
  });
  const { idToken: token, localId: uid } = await signup.json();
  assert(token && uid);
  await call("session", token, {}, 403);
  await db.doc("testers/" + uid).set({ enabled: true });
  await call("session", token, {}, 409);
  const data = await call("session", token, { nickname });
  assert.equal(data.profile.nickname, nickname);
  return { ...data, token, uid };
}

async function verify() {
  const service = start(process.execPath, ["server/api/dist/src/cloud/server.js"]);
  await ready(service, "FOREST_ARENA_CLOUD_API_READY");
  await call("session", "broken", {}, 401);
  const a = await guest("__jj__");
  const b = await guest("나비2");
  const c = await guest("관객");
  const url = "http://" + env.FIRESTORE_EMULATOR_HOST + "/v1/projects/" + projectId +
    "/databases/(default)/documents/profiles/" + a.player_id;
  for (const method of ["GET", "PATCH"]) {
    const attempt = await fetch(url, { method, headers: { authorization: "Bearer " + a.token,
      "content-type": "application/json" }, body: method === "PATCH" ? '{"fields":{}}' : undefined });
    assert.equal(attempt.status, 403);
  }
  const change = { action: "identity", payload: { nickname: "Forest" }, request_id: randomUUID(), expected_revision: 1 };
  const save = (user, data, status) => call("profile/actions", user.token, data, status);
  const updated = await save(a, change);
  assert.equal(updated.revision, 2);
  assert.deepEqual(await save(a,change), updated);
  await save(a, { ...change, payload: {} }, 409);
  await save(a, { ...change, request_id: randomUUID() }, 409);
  await save(b, { ...change, payload: { nickname: "forest" } }, 409);
  assert.equal((await call("session", a.token, {})).player_id, a.player_id);
  assert.equal((await call("profile", b.token)).profile.nickname, "나비2");
  assert.equal((await db.doc("nicknames/name-__jj__").get()).exists, false);
  const names = await Promise.all([b,c].map(user => save(user, {
    ...change, request_id: randomUUID(), payload: { nickname: "동시등록" },
  }, [200,409])));
  assert.equal(names.filter(value => value.error === "nickname_taken").length, 1);
  const selection = { schema_version: 1, job_id: "", character_id: "ja-hyun", accessory_id: "" };
  const create = await call("rooms/create", a.token, {});
  const code = { room_code: create.room_code };
  const consume = (t, intent, status) => call("consume", internal, {
    ...code, intent, access_token: t.match_ticket, selection,
  }, status);
  await db.doc("servers/duel").update({ expires: Date.now() + 5000 });
  const retry = await call("rooms/create", a.token, {});
  assert.equal(retry.room_code, code.room_code);
  assert((await db.doc("servers/duel").get()).get("expires") > Date.now() + 20000);
  await consume(create, "create_room", 403);
  await consume(retry, "create_room");
  await consume(retry, "create_room", 403);
  await call("heartbeat", internal, { ...code, state: "waiting" });
  await call("rooms/join", a.token, code, 409);
  await call("rooms/create", c.token, {}, 409);
  await call("rooms/cancel", c.token, code, 403);
  const expired = await call("rooms/join", b.token, code);
  await db.doc("rooms/" + code.room_code).update({ "tickets.guest.expires": Date.now() - 1 });
  await consume(expired, "join_room", 403);
  const join = await call("rooms/join", b.token, code);
  await call("rooms/join", c.token, code, 409);
  await consume(join, "join_room");
  await call("heartbeat", internal, { ...code, state: "waiting" }, 409);
  await call("heartbeat", internal, { ...code, state: "playing" });
  await call("rooms/resume", c.token, code, 403);
  await consume(await call("rooms/resume", b.token, code), "resume");
  const id = randomUUID();
  const path = "matches/" + id;
  const participants = [a,b].map(({player_id}, index) => ({
    player_id, slot: index + 1, character_id: "ja-hyun", accessory_id: "",
  }));
  await call("close", internal, code);
  await call("close", internal, code);
  const registration = { ...code, participants };
  await call(path + "/register", internal, registration);
  assert.equal((await call(path + "/register", internal, registration)).status, "duplicate");
  await call(path + "/register", internal, { ...code, participants: [] }, 409);
  const result = { reason: "combat", winner_player_id: a.player_id, snapshot_hash: "a".repeat(64), final_tick: 5 };
  await call(path + "/result", a.token, result, 404);
  assert.equal((await fetch(api + "/internal/cloud/v1/" + path + "/result", { method: "POST",
    headers: { authorization: "Bearer " + a.token } })).status, 401);
  await call(path + "/result", internal, { ...result, winner_player_id: c.player_id }, 400);
  const writes = await Promise.all([1,2].map(() => call(path + "/result", internal, result)));
  assert.deepEqual(writes.map(w => w.status).sort(), ["duplicate", "stored"]);
  await call(path + "/result", internal, { ...result, final_tick: 6 }, 409);
  assert.deepEqual((await call(path,a.token)).result, result);
  await call(path,c.token,undefined,404);
  await db.doc("entryLimits/" + c.player_id).set({ count: 12, until: Date.now() + 60000 });
  await call("rooms/join", c.token, code, 429);
  console.log("FIREBASE_API_PASS");
  if (env.FOREST_ARENA_VERIFY_API_ONLY !== "1") {
    const game = start("godot", ["--headless", "--path", ".", "res://server/game/cloud_game_server.tscn"]);
    await ready(game, "FOREST_ARENA_CLOUD_READY");
    const client = start("godot", ["--headless", "--path", ".", "--script", "res://tests/cloud_duel_runtime.gd"], {
      FOREST_ARENA_CLOUD_HOST_TOKEN: a.token, FOREST_ARENA_CLOUD_GUEST_TOKEN: b.token,
      FOREST_ARENA_SERVICE_TOKEN: "",
    });
    const completion = once(client.proc, "exit", { signal: AbortSignal.timeout(130000) });
    let pendingId;
    if (env.FOREST_ARENA_VERIFY_RECOVERY === "1") {
      await ready(client, "FOREST_ARENA_CLOUD_GUEST_DROPPED");
      // Interrupt only this test's API, after the first heartbeat and before the 60s forfeit.
      await delay(52000);
      service.proc.kill("SIGTERM");
      await ready(game, '"state":"pending"');
      const queue = JSON.parse(await readFile(env.FOREST_ARENA_CLOUD_OUTBOX_PATH, "utf8"));
      const pending = queue.jobs.filter(job => job.route.endsWith("/result") && !job.failed);
      assert.equal(pending.length, 1);
      pendingId = pending[0].match_id;
      await ready(start(process.execPath, ["server/api/dist/src/cloud/server.js"]), "FOREST_ARENA_CLOUD_API_READY");
    }
    const [exit] = await completion;
    assert.equal(exit, 0, client.output.slice(-800));
    const match = /FOREST_ARENA_CLOUD_RUNTIME_PASS match_id=([a-f0-9-]+) first_id=([a-f0-9-]+)/.exec(client.output);
    assert(match, client.output.slice(-800));
    assert.notEqual(match[1], match[2]);
    if (env.FOREST_ARENA_VERIFY_RECOVERY === "1") assert.equal(pendingId, match[1]);
    for (const matchId of match.slice(1)) {
      const stored = await call("matches/" + matchId, a.token);
      assert.equal(stored.result.winner_player_id, a.player_id);
      assert.equal(stored.result.reason, "disconnect");
      assert.deepEqual(stored.result, (await call("matches/" + matchId, b.token)).result);
    }
    if (pendingId) console.log("FIREBASE_RECOVERY_PASS");
    console.log("FIREBASE_DUEL_PASS");
  }
}
try { await verify(); }
finally {
  for (const proc of running) proc.kill();
  await db.terminate();
}
