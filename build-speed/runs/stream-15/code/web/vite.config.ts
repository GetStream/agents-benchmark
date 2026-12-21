import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

export default defineConfig({
  plugins: [react()],
  server: {
    port: Number(process.env.WEB_PORT || 21155),
    proxy: {
      "/api": process.env.BACKEND_URL || "http://localhost:21153",
    },
  },
});
