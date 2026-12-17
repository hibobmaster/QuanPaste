import { defineConfig } from "@playwright/test";
export default defineConfig({
  testDir: "tests",
  workers: 2,
  timeout: 20000,
  use: {
    baseURL: "http://127.0.0.1:4193",
    locale: "zh-CN",
    reducedMotion: "reduce",
  },
  projects: [
    { name: "Chrome", use: { browserName: "chromium", channel: "chrome" } },
    { name: "WebKit", use: { browserName: "webkit" } },
  ],
  webServer: {
    command: "npm run preview -- --host 127.0.0.1 --port 4193 --strictPort",
    port: 4193,
  },
});
