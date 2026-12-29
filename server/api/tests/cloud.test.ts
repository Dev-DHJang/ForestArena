import assert from "node:assert/strict";
import test from "node:test";
import { cloudConfig } from "../src/cloud/config.js";
import { roomCode } from "../src/cloud/rooms.js";

const base = {
  FOREST_ARENA_SERVICE_TOKEN: "x".repeat(32),
  FOREST_ARENA_ADVERTISED_WS_URL: "wss://game.example.org",
  GOOGLE_CLOUD_PROJECT: "forest-test",
};
const local = {
  ...base, GOOGLE_CLOUD_PROJECT: "demo-forest-arena",
  FOREST_ARENA_CLOUD_EMULATOR: "1", FIREBASE_AUTH_EMULATOR_HOST: "127.0.0.1:9099",
  FIRESTORE_EMULATOR_HOST: "127.0.0.1:8181", FOREST_ARENA_ADVERTISED_WS_URL: "ws://127.0.0.1:7777",
};

test("cloud refuses emulator tokens, LAN endpoints and missing secrets", () => {
  assert.equal(cloudConfig(base).emulator, false);
  for (const override of [
    { FIREBASE_AUTH_EMULATOR_HOST: "localhost:9099" }, { FIRESTORE_EMULATOR_HOST: "localhost:8080" },
    { FOREST_ARENA_SERVICE_TOKEN: "" }, { FOREST_ARENA_ADVERTISED_WS_URL: "ws://192.168.0.1" },
    { FOREST_ARENA_ADVERTISED_WS_URL: "wss://other.example.org@game.example.org" },
  ]) assert.throws(() => cloudConfig({ ...base, ...override }));
});

test("emulation is limited to local demo projects and both emulators", () => {
  assert.equal(cloudConfig(local).host, "127.0.0.1");
  for (const override of [
    { K_SERVICE: "cloud-run" }, { GOOGLE_CLOUD_PROJECT: "forest-test" },
    { FIREBASE_AUTH_EMULATOR_HOST: "" }, { FIRESTORE_EMULATOR_HOST: "192.168.1.1:8080" },
    { FOREST_ARENA_ADVERTISED_WS_URL: base.FOREST_ARENA_ADVERTISED_WS_URL },
  ]) assert.throws(() => cloudConfig({ ...local, ...override }));
});

test("room codes never accept LAN invites, paths or ambiguous letters", () => {
  assert.equal(roomCode("2A3HZ789"), "2A3HZ789");
  for (const invalid of ["ABC", "FA6|", "abcd1234", "12345678", "OOOOOOOO", "ABCD/XEF", null]) {
    assert.throws(() => roomCode(invalid), /invalid_room_code/);
  }
});
