import react from "@vitejs/plugin-react";
import { defineConfig } from "vitest/config";

export default defineConfig(({ command }) => ({
  plugins: [react()],
  // Caddy's templates directive swaps this for a per-request nonce (see Caddyfile).
  html:
    command === "build"
      ? { cspNonce: "{{placeholder `http.request.uuid`}}" }
      : undefined,
  server: {
    proxy: {
      "/api": {
        target: process.env.API_UPSTREAM ?? "http://127.0.0.1:9447",
        rewrite: (path) => path.replace(/^\/api/, ""),
      },
    },
    watch: {
      usePolling: true,
    },
  },
  test: {
    // Work around vitest-dev/vitest#10867 on Node 25+ (fixed in Vitest 5).
    execArgv: ["--no-experimental-webstorage"],
    environment: "happy-dom",
    setupFiles: ["./src/test/setup.ts"],
    include: [
      "src/**/*.{test,spec}.{ts,tsx}",
      "src/**/*_test.{ts,tsx}",
    ],
  },
}));
