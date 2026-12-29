import { createServer, type IncomingMessage } from "node:http";
import { randomUUID, timingSafeEqual } from "node:crypto";
import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { GuestError } from "../demo_guests.js";
import { ProfileError } from "../profiles.js";
import { uuid } from "../identities.js";
import { CloudPlayers, type Body } from "./players.js";
import { CloudRooms, roomCode } from "./rooms.js";
import { CloudMatches } from "./matches.js";
import { cloudConfig } from "./config.js";

const config = cloudConfig(process.env);
const app = initializeApp({ projectId: config.projectId });
const db = getFirestore(app);
const auth = getAuth(app);
const players = new CloudPlayers(db);
const rooms = new CloudRooms(db, players, config.ws);
const matches = new CloudMatches(db);

async function body(req: IncomingMessage): Promise<Body> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of req) {
    size += chunk.length;
    if (size > 16384) throw new ProfileError("body_too_large", 413);
    chunks.push(chunk);
  }
  try {
    const value = JSON.parse(Buffer.concat(chunks).toString("utf8") || "{}");
    if (value && typeof value === "object" && !Array.isArray(value)) return value;
  } catch { /* reject malformed messages */ }
  throw new ProfileError("invalid_json");
}

function service(req: IncomingMessage) {
  const header = req.headers["x-forest-arena-service-token"];
  const expected = Buffer.from(config.serviceToken);
  if (typeof header !== "string" || Buffer.byteLength(header) !== expected.length ||
      !timingSafeEqual(Buffer.from(header), expected)) throw new ProfileError("unauthorized", 401);
}

async function tester(req: IncomingMessage) {
  const token = /^Bearer (\S+)$/.exec(req.headers.authorization ?? "")?.[1];
  if (!token) throw new ProfileError("unauthorized", 401);
  const user = await auth.verifyIdToken(token, true).catch(error => {
    if (!["auth/argument-error", "auth/id-token-revoked", "auth/id-token-expired",
        "auth/user-disabled", "auth/user-not-found", "auth/invalid-id-token"].includes(error?.code)) throw error;
    throw new ProfileError("unauthorized", 401);
  });
  if (user.firebase.sign_in_provider !== "anonymous" || !/^[A-Za-z0-9_-]{1,128}$/.test(user.uid)) {
    throw new ProfileError("unauthorized", 401);
  }
  const allowed = await db.collection("testers").doc(user.uid).get();
  if (allowed.get("enabled") !== true) throw new ProfileError("tester_required", 403);
  return user.uid;
}

// Count rejected guesses as well. The window is shared by all Cloud Run instances.
async function limitEntry(id: string) {
  const ref = db.collection("entryLimits").doc(id);
  await db.runTransaction(async tx => {
    const current = await tx.get(ref);
    const now = Date.now();
    if (!current.exists || current.get("until") <= now) tx.set(ref, { count: 1, until: now + 60000 });
    else if (current.get("count") >= 12) throw new ProfileError("too_many_attempts", 429);
    else tx.update(ref, { count: current.get("count") + 1 });
  });
}

async function internal(path: string, input: Body) {
  switch (path) {
    case "consume": return rooms.consume(input);
    case "close": return rooms.close(roomCode(input.room_code));
    case "heartbeat": return rooms.heartbeat(roomCode(input.room_code), input.state);
  }
  const match = /^matches\/([^/]+)\/(register|result)$/.exec(path);
  if (!match || !uuid(match[1])) throw new ProfileError("not_found", 404);
  return match[2] === "register" ? matches.register(match[1], input) : matches.finish(match[1], input);
}

async function route(req: IncomingMessage) {
  const path = req.url ?? "";
  if (req.method === "GET" && path === "/health/live") return { status: "ok" };
  if (req.method === "POST" && path.startsWith("/internal/cloud/v1/")) {
    service(req);
    return internal(path.slice("/internal/cloud/v1/".length), await body(req));
  }
  if (!path.startsWith("/cloud/v1/")) throw new ProfileError("not_found", 404);
  const uid = await tester(req);
  const key = req.method + " " + path.slice("/cloud/v1/".length);
  if (key === "POST session") return players.session(uid, await body(req));
  const id = await players.id(uid);
  if (key === "GET profile") return players.profile(id);
  const read = /^GET matches\/([^/]+)$/.exec(key);
  if (read && uuid(read[1])) return matches.read(read[1], id);
  const input = await body(req);
  switch (key) {
    case "POST profile/actions": return players.action(id, input);
    case "POST rooms/create": await limitEntry(id); return rooms.create(id);
    case "POST rooms/join": await limitEntry(id); return rooms.join(id, roomCode(input.room_code), false);
    case "POST rooms/resume": return rooms.join(id, roomCode(input.room_code), true);
    case "POST rooms/cancel": return rooms.close(roomCode(input.room_code), id);
    default: throw new ProfileError("not_found", 404);
  }
}

const server = createServer({ requestTimeout: 15000, headersTimeout: 10000 }, async (req, res) => {
  const requestId = randomUUID();
  res.setHeader("content-type", "application/json");
  res.setHeader("cache-control", "no-store");
  res.setHeader("x-request-id", requestId);
  try {
    res.end(JSON.stringify(await route(req)));
  } catch (error) {
    const known = error instanceof ProfileError || error instanceof GuestError;
    res.statusCode = known ? error.status : 503;
    if (!known) console.error(JSON.stringify({ event: "cloud_api_failure", requestId,
      code: (error as {code?: string})?.code ?? "unknown" }));
    res.end(JSON.stringify({ error: known ? error.message : "service_unavailable" }));
  }
});
server.listen(config.port, config.host, () => console.log("FOREST_ARENA_CLOUD_API_READY"));
process.on("SIGTERM", () => server.close(() => void db.terminate()));
