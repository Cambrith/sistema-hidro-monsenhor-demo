import { fileURLToPath } from "node:url";
import { defineConfig } from "vitest/config";

// Config própria dos testes unitários: não carrega os plugins do TanStack
// Start/Nitro, só o alias @/ e um DOM (jsdom).
export default defineConfig({
  resolve: {
    alias: { "@": fileURLToPath(new URL("./src", import.meta.url)) },
  },
  test: {
    environment: "jsdom",
    include: ["src/**/*.test.{ts,tsx}", "supabase/functions/**/*.test.ts"],
  },
});
