import { defineConfig } from "@playwright/test";

const recordDir = process.env.RECORD_DIR;

export default defineConfig({
  testDir: ".",
  testMatch: "chat.spec.ts",
  workers: 1,
  retries: 0,
  timeout: 10 * 60 * 1000,
  reporter: [["list"]],
  outputDir: process.env.PW_OUTPUT_DIR ?? "test-results",
  use: {
    headless: true,
    viewport: { width: 540, height: 960 },
    video: recordDir ? { mode: "on", size: { width: 540, height: 960 } } : "off",
  },
});
