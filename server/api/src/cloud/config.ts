export function cloudConfig(env: NodeJS.ProcessEnv) {
  const emulator = env.FOREST_ARENA_CLOUD_EMULATOR === "1";
  const projectId = env.GOOGLE_CLOUD_PROJECT ?? "";
  const serviceToken = env.FOREST_ARENA_SERVICE_TOKEN ?? "";
  const ws = env.FOREST_ARENA_ADVERTISED_WS_URL ?? "";
  const port = Number(env.PORT || 8080);
  if (!/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(projectId) || serviceToken.length < 32 ||
      !Number.isInteger(port) || port < 1 || port > 65535) throw Error("invalid_cloud_config");
  if (emulator) {
    const local = /^127\.0\.0\.1:[1-9]\d{0,4}$/;
    if (env.K_SERVICE || !projectId.startsWith("demo-") ||
        !local.test(env.FIREBASE_AUTH_EMULATOR_HOST ?? "") ||
        !local.test(env.FIRESTORE_EMULATOR_HOST ?? "") ||
        !/^ws:\/\/127\.0\.0\.1:[1-9]\d{0,4}$/.test(ws)) throw Error("unsafe_emulator_config");
  } else {
    if (env.FIREBASE_AUTH_EMULATOR_HOST || env.FIRESTORE_EMULATOR_HOST ||
        env.FOREST_ARENA_CLOUD_EMULATOR || projectId.startsWith("demo-") ||
        !/^wss:\/\/[a-z0-9.-]+\.[a-z]{2,}$/.test(ws)) throw Error("unsafe_cloud_config");
  }
  return { emulator, projectId, serviceToken, ws, port, host: emulator ? "127.0.0.1" : "0.0.0.0" };
}
