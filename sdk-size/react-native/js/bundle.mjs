import { build } from "esbuild";
import { gzipSync } from "node:zlib";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join, dirname, relative } from "node:path";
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
  // Optional peers of @stream-io/stream-agents-react-native (the agent views' UI, media pickers,
  // charts and code highlighting), like the host modules above. Only the voice variant imports
  // that package, so the other bundles do not change.
  "@a2ui/web_core",
  "@react-native-clipboard/clipboard",
  "@shopify/react-native-skia",
  "expo-audio",
  "expo-clipboard",
  "expo-image-picker",
  "expo-video",
  "react-native-image-picker",
  "react-native-keyboard-controller",
  "react-native-safe-area-context",
  "react-native-video",
  "react-syntax-highlighter",
  "react-syntax-highlighter/*",
  "victory-native",
];

// stream-agents-voice has its own install in ../js-voice/ (no Stream Video SDK or full WebRTC package
// for its entry to resolve).
const VARIANTS = {
  baseline: here,
  livekit: here,
  "stream-video": here,
  "stream-agents": here,
  "stream-agents-voice": join(here, "..", "js-voice"),
};
const results = {};

for (const [v, dir] of Object.entries(VARIANTS)) {
  const outfile = join(outDir, `${v}.bundle.js`);
  await build({
    entryPoints: [join(dir, `entry-${v}.ts`)],
    bundle: true,
    minify: true,
    treeShaking: true,
    platform: "browser",
    mainFields: ["react-native", "browser", "module", "main"],
    conditions: ["react-native", "browser", "import", "default"],
    format: "esm",
    outfile,
    // The voice app has the audio-only WebRTC package, not the full one. The SDK's fallback to
    // the full package reads `@stream-io/react-native-webrtc/package.json` from an arrow function,
    // which esbuild does not count as inside its `try`, so name the missing package here.
    external:
      v === "stream-agents-voice"
        ? [...EXTERNAL, "@stream-io/react-native-webrtc", "@stream-io/react-native-webrtc/*"]
        : EXTERNAL,
    define: {
      __DEV__: "false",
      "process.env.NODE_ENV": '"production"',
    },
    // @stream-io/stream-agents-react-native ships TSX source compiled with `"jsx": "react-jsx"`
    // (automatic runtime), as Metro would. The other variants keep esbuild's default so their
    // bundles stay comparable with earlier reports.
    ...(v === "stream-agents-voice" ? { jsx: "automatic" } : {}),
    loader: { ".png": "dataurl", ".jpg": "dataurl", ".svg": "text" },
  });
  const buf = readFileSync(outfile);
  const gz = gzipSync(buf, { level: 9 });
  results[v] = { raw_bytes: buf.length, gzip_bytes: gz.length, outfile: relative(here, outfile) };
  console.log(
    `${v.padEnd(20)} raw=${(buf.length / 1024).toFixed(1).padStart(7)} KB  gzip=${(gz.length / 1024).toFixed(1).padStart(6)} KB`
  );
}

writeFileSync(join(outDir, "js-sizes.json"), JSON.stringify(results, null, 2));
