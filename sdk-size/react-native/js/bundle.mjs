import { build } from "esbuild";
import { gzipSync } from "node:zlib";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const outDir = join(here, "dist");
mkdirSync(outDir, { recursive: true });

// Shared React Native host / optional peer dependencies externalized identically across all variants.
const EXTERNAL = [
  "react",
  "react-native",
  "react-native/*",
  "react-native-svg",
  "react-native-reanimated",
  "react-native-gesture-handler",
  "@react-native-community/netinfo",
  "expo",
  "expo-notifications",
  "@react-native-firebase/app",
  "@react-native-firebase/messaging",
  "@stream-io/react-native-callingx",
  "@stream-io/video-filters-react-native",
  "@stream-io/noise-cancellation-react-native",
  "@stream-io/audio-session-manager",
  "react-native-incall-manager",
  "@livekit/react-native-expo-plugin",
];

const VARIANTS = ["baseline", "livekit", "stream-video", "stream-agents"];
const results = {};

for (const v of VARIANTS) {
  const outfile = join(outDir, `${v}.bundle.js`);
  await build({
    entryPoints: [join(here, `entry-${v}.ts`)],
    bundle: true,
    minify: true,
    treeShaking: true,
    platform: "browser",
    mainFields: ["react-native", "browser", "module", "main"],
    conditions: ["react-native", "browser", "import", "default"],
    format: "esm",
    outfile,
    external: EXTERNAL,
    define: {
      __DEV__: "false",
      "process.env.NODE_ENV": '"production"',
    },
    loader: { ".png": "dataurl", ".jpg": "dataurl", ".svg": "text" },
  });
  const buf = readFileSync(outfile);
  const gz = gzipSync(buf, { level: 9 });
  results[v] = { raw_bytes: buf.length, gzip_bytes: gz.length, outfile };
  console.log(
    `${v.padEnd(14)} raw=${(buf.length / 1024).toFixed(1).padStart(7)} KB  gzip=${(gz.length / 1024).toFixed(1).padStart(6)} KB`
  );
}

writeFileSync(join(outDir, "js-sizes.json"), JSON.stringify(results, null, 2));
