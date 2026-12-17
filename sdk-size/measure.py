#!/usr/bin/env python3
"""Measure built SDK size artifacts across Android, iOS, Flutter, and React Native.

Writes structured raw results (results.json) and a markdown report (REPORT.md) into
reports/<date>/.
"""
from __future__ import annotations

import argparse
import datetime as dt
import gzip
import io
import json
import os
import platform
import subprocess
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def mb(n: int) -> str:
    return f"{n / 1_000_000:.2f} MB"


def delta_mb(val: int, base: int) -> str:
    d = val - base
    sign = "+" if d >= 0 else "-"
    return f"{sign}{abs(d) / 1_000_000:.2f} MB"


def kb(n: int) -> str:
    return f"{n / 1_000:.1f} KB"


def inspect_apk(path: Path, compute_gzip: bool = True) -> dict:
    raw = path.read_bytes()
    gz_size = len(gzip.compress(raw, compresslevel=9)) if compute_gzip else None
    cats = {
        "native": {"compressed": 0, "uncompressed": 0},
        "dex": {"compressed": 0, "uncompressed": 0},
        "assets": {"compressed": 0, "uncompressed": 0},
        "res": {"compressed": 0, "uncompressed": 0},
        "other": {"compressed": 0, "uncompressed": 0},
    }
    native_libs = []
    dex_files = []
    with zipfile.ZipFile(path) as zf:
        for info in zf.infolist():
            name = info.filename
            if name.startswith("lib/"):
                k = "native"
                native_libs.append(
                    {
                        "name": name,
                        "compressed_bytes": info.compress_size,
                        "uncompressed_bytes": info.file_size,
                    }
                )
            elif name.endswith(".dex"):
                k = "dex"
                dex_files.append(
                    {
                        "name": name,
                        "compressed_bytes": info.compress_size,
                        "uncompressed_bytes": info.file_size,
                    }
                )
            elif name.startswith("assets/"):
                k = "assets"
            elif name.startswith("res/") or name == "resources.arsc":
                k = "res"
            else:
                k = "other"
            cats[k]["compressed"] += info.compress_size
            cats[k]["uncompressed"] += info.file_size

    return {
        "path": str(path.relative_to(ROOT)),
        "apk_bytes": len(raw),
        "gzip_download_bytes": gz_size,
        "categories": cats,
        "native_libs": sorted(native_libs, key=lambda x: -x["uncompressed_bytes"]),
        "dex_files": sorted(dex_files, key=lambda x: x["name"]),
    }


def dir_size(path: Path) -> int:
    total = 0
    for root, _, files in os.walk(path):
        for f in files:
            p = Path(root) / f
            if not p.is_symlink():
                total += p.stat().st_size
    return total


def inspect_ios_archive(archive_path: Path, scheme: str) -> dict:
    app_path = archive_path / "Products" / "Applications" / f"{scheme}.app"
    install_bytes = dir_size(app_path)

    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for root, _, files in os.walk(app_path):
            for f in sorted(files):
                full = Path(root) / f
                if full.is_symlink():
                    continue
                rel = full.relative_to(app_path)
                zf.write(full, f"Payload/{app_path.name}/{rel}")
    ipa_bytes = len(buf.getvalue())

    exe_path = app_path / scheme
    exe_bytes = exe_path.stat().st_size

    frameworks = []
    fw_dir = app_path / "Frameworks"
    if fw_dir.is_dir():
        for entry in sorted(fw_dir.iterdir()):
            sz = dir_size(entry) if entry.is_dir() else entry.stat().st_size
            frameworks.append({"name": entry.name, "bytes": sz})

    bundles = []
    for entry in sorted(app_path.iterdir()):
        if entry.name.endswith(".bundle"):
            bundles.append({"name": entry.name, "bytes": dir_size(entry)})

    return {
        "archive": str(archive_path.relative_to(ROOT)),
        "install_bytes": install_bytes,
        "ipa_download_bytes": ipa_bytes,
        "executable_bytes": exe_bytes,
        "frameworks": sorted(frameworks, key=lambda x: -x["bytes"]),
        "bundles": sorted(bundles, key=lambda x: -x["bytes"]),
    }


def collect_android() -> dict | None:
    apk_root = ROOT / "android" / "app" / "build" / "outputs" / "apk"
    if not apk_root.is_dir():
        return None
    mapping = [
        ("baseline", "baseline", "Empty Activity + coroutines"),
        ("livekit", "livekit", "io.livekit:livekit-android:2.31.0"),
        ("stream-video", "streamVideo", "io.getstream:stream-video-android-core:1.35.0"),
        (
            "stream-agents",
            "streamAgents",
            "GetStream/stream-agents-android PR #57 @ 66af586 (stream-agents-android-core + stream-agents-android-voice)",
        ),
    ]
    out = {}
    for key, flavor, artifact in mapping:
        arm64 = apk_root / flavor / "release" / f"app-{flavor}-arm64-v8a-release-unsigned.apk"
        univ = apk_root / flavor / "release" / f"app-{flavor}-universal-release-unsigned.apk"
        if not arm64.is_file():
            continue
        out[key] = {
            "artifact": artifact,
            "arm64_v8a": inspect_apk(arm64),
            "universal": inspect_apk(univ, compute_gzip=False) if univ.is_file() else None,
        }
    return out if out else None


def collect_ios() -> dict | None:
    build_dir = ROOT / "ios" / "build"
    if not build_dir.is_dir():
        return None
    mapping = [
        ("baseline", "BenchBaseline", "Empty SwiftUI App"),
        ("livekit", "BenchLiveKit", "livekit/client-sdk-swift 2.21.0 (LiveKit)"),
        ("stream-video", "BenchStreamVideo", "GetStream/stream-video-swift 1.58.0 (StreamVideo)"),
        ("stream-agents", "BenchStreamAgents", "GetStream/stream-agents-swift PR #14 @ 7db5536 (StreamAgentsCore + StreamAgentsVoice)"),
    ]
    out = {}
    for key, scheme, artifact in mapping:
        arch = build_dir / f"{key}.xcarchive"
        if not arch.is_dir():
            continue
        out[key] = {
            "artifact": artifact,
            **inspect_ios_archive(arch, scheme),
        }
    return out if out else None


def collect_flutter() -> dict | None:
    out_dir = ROOT / "flutter" / "build" / "out"
    if not out_dir.is_dir():
        return None
    mapping = [
        ("baseline", "Minimal Flutter MaterialApp"),
        ("livekit", "livekit_client: 2.15.0"),
        ("stream-video", "stream_video_flutter: 1.8.0"),
        ("stream-agents", "stream_agents: 0.8.0"),
    ]
    out = {}
    for key, artifact in mapping:
        apk = out_dir / f"{key}-arm64-v8a-release.apk"
        if not apk.is_file():
            continue
        out[key] = {
            "artifact": artifact,
            "arm64_v8a": inspect_apk(apk),
        }
    return out if out else None


def collect_react_native() -> dict | None:
    rn_root = ROOT / "react-native"
    js_path = rn_root / "js" / "dist" / "js-sizes.json"
    apk_root = rn_root / "android-native" / "app" / "build" / "outputs" / "apk"
    ios_path = rn_root / "ios-native-sizes.json"

    if not js_path.is_file():
        return None

    js_sizes = json.loads(js_path.read_text())
    ios_sizes = json.loads(ios_path.read_text()) if ios_path.is_file() else {}

    mapping = [
        ("baseline", "baseline", "Empty JS entry", None),
        (
            "livekit",
            "livekit",
            "@livekit/react-native@3.2.0 + livekit-client@2.26.3 + @livekit/react-native-webrtc@150.2.0",
            "livekit-webrtc-150.7871.04",
        ),
        (
            "stream-video",
            "streamVideo",
            "@stream-io/video-react-native-sdk@1.48.1 + @stream-io/react-native-webrtc@156.0.0",
            "stream-webrtc-156.0.7",
        ),
        (
            "stream-agents",
            "streamAgents",
            "@stream-io/stream-agents@0.7.2 + @stream-io/video-react-native-sdk@1.48.1 + @stream-io/react-native-webrtc@156.0.0",
            "stream-webrtc-156.0.7",
        ),
    ]

    out = {}
    for key, flavor, artifact, ios_key in mapping:
        arm64 = apk_root / flavor / "release" / f"app-{flavor}-arm64-v8a-release-unsigned.apk"
        univ = apk_root / flavor / "release" / f"app-{flavor}-universal-release-unsigned.apk"
        entry = {
            "artifact": artifact,
            "js_bundle": js_sizes.get(key),
            "android_arm64_v8a": inspect_apk(arm64) if arm64.is_file() else None,
            "android_universal": inspect_apk(univ, compute_gzip=False) if univ.is_file() else None,
            "ios_webrtc_arm64": ios_sizes.get(ios_key) if ios_key else None,
        }
        out[key] = entry
    return out


def get_toolchain_info() -> dict:
    def run(cmd: list[str], env: dict | None = None) -> str:
        try:
            merged = os.environ.copy()
            if env:
                merged.update(env)
            return subprocess.check_output(cmd, stderr=subprocess.STDOUT, env=merged).decode().strip()
        except Exception as e:
            return f"unavailable ({e})"

    xcode = run(
        ["xcodebuild", "-version"],
        env={"DEVELOPER_DIR": os.environ.get("DEVELOPER_DIR", "/Applications/Xcode.app/Contents/Developer")},
    ).replace("\n", " / ")
    node = run(["node", "-v"])
    java = run(
        ["/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/java", "-version"]
    ).splitlines()[0]
    return {
        "host": f"{platform.system()} {platform.release()} ({platform.machine()})",
        "xcode": xcode,
        "android_agp": "AGP 9.4.1 / Gradle 9.7.1 / Kotlin 2.4.20 / compileSdk 37 / minSdk 24",
        "java": java,
        "flutter_docker_image": "ghcr.io/cirruslabs/flutter:3.44.0 (Flutter 3.44.0 / Dart 3.12.0, linux/amd64)",
        "node": node,
    }


def render_comparison(date_str: str, data: dict) -> list[str]:
    """Stream Agents against the latest earlier report, and against LiveKit and Stream Video."""
    earlier = sorted(
        p.parent for p in (ROOT / "reports").glob("*/results.json") if p.parent.name < date_str
    )
    if not earlier:
        return []
    previous = json.loads((earlier[-1] / "results.json").read_text())
    prev_name = earlier[-1].name

    def drop(old: int, new: int) -> str:
        return f"**+{mb(old)}** → **+{mb(new)}** (−{mb(old - new)} / −{(old - new) / old * 100:.1f}%)"

    def plain(old: int, new: int) -> str:
        return f"**{mb(old)}** → **{mb(new)}** (−{mb(old - new)} / −{(old - new) / old * 100:.1f}%)"

    def versus(name: str, other: tuple[int, int], ours: tuple[int, int]) -> str:
        return (
            f"- vs. {name}: **{other[0] / ours[0]:.2f}× smaller** install delta (−{mb(other[0] - ours[0])}) and "
            f"**{other[1] / ours[1]:.2f}× smaller** download delta (−{mb(other[1] - ours[1])})"
        )

    lines = ["## Comparison", ""]
    android, old_android = data.get("android"), previous.get("android")
    if android and old_android and "stream-agents" in android and "stream-agents" in old_android:

        def deltas(results: dict, variant: str) -> tuple[int, int]:
            base, apk = results["baseline"]["arm64_v8a"], results[variant]["arm64_v8a"]
            return (
                apk["apk_bytes"] - base["apk_bytes"],
                apk["gzip_download_bytes"] - base["gzip_download_bytes"],
            )

        def webrtc(results: dict) -> int:
            libs = results["stream-agents"]["arm64_v8a"]["native_libs"]
            return sum(x["uncompressed_bytes"] for x in libs if "peerconnection" in x["name"])

        new, old = deltas(android, "stream-agents"), deltas(old_android, "stream-agents")
        new_apk, old_apk = android["stream-agents"]["arm64_v8a"], old_android["stream-agents"]["arm64_v8a"]
        lines.append("**Android (Kotlin)**")
        lines.append("")
        lines.append(
            f"- vs. previous `stream-agents` (`{old_android['stream-agents']['artifact']}` in "
            f"`sdk-size/reports/{prev_name}/`, Stream Video WebRTC):"
        )
        lines.append(f"  - Install delta dropped from {drop(old[0], new[0])}")
        lines.append(f"  - Download delta dropped from {drop(old[1], new[1])}")
        lines.append(
            f"  - DEX dropped from {plain(old_apk['categories']['dex']['uncompressed'], new_apk['categories']['dex']['uncompressed'])} "
            f"and WebRTC (`libjingle_peerconnection_so.so`) dropped from {plain(webrtc(old_android), webrtc(android))}"
        )
        lines.append(versus(f"`livekit` ({android['livekit']['artifact'].rsplit(':', 1)[-1]})", deltas(android, "livekit"), new))
        lines.append(
            versus(f"`stream-video` ({android['stream-video']['artifact'].rsplit(':', 1)[-1]})", deltas(android, "stream-video"), new)
        )
        lines.append("")
    ios, old_ios = data.get("ios"), previous.get("ios")
    if ios and old_ios and "stream-agents" in ios and "stream-agents" in old_ios:

        def ios_deltas(results: dict, variant: str) -> tuple[int, int]:
            base, app = results["baseline"], results[variant]
            return (
                app["install_bytes"] - base["install_bytes"],
                app["ipa_download_bytes"] - base["ipa_download_bytes"],
            )

        def frameworks(results: dict) -> int:
            return sum(f["bytes"] for f in results["stream-agents"]["frameworks"])

        new, old = ios_deltas(ios, "stream-agents"), ios_deltas(old_ios, "stream-agents")
        lines.append("**iOS (Swift)**")
        lines.append("")
        lines.append(
            f"- vs. previous `StreamAgents` (`{old_ios['stream-agents']['artifact']}` in `sdk-size/reports/{prev_name}/`):"
        )
        lines.append(f"  - Install delta dropped from {drop(old[0], new[0])}")
        lines.append(f"  - Download delta dropped from {drop(old[1], new[1])}")
        lines.append(
            f"  - Main binary dropped from {plain(old_ios['stream-agents']['executable_bytes'], ios['stream-agents']['executable_bytes'])} "
            f"and embedded WebRTC dropped from {plain(frameworks(old_ios), frameworks(ios))}"
        )
        lines.append(versus("`livekit`", ios_deltas(ios, "livekit"), new))
        lines.append(versus("`stream-video`", ios_deltas(ios, "stream-video"), new))
        lines.append("")
    return lines if len(lines) > 2 else []


def render_report(date_str: str, data: dict) -> str:
    lines: list[str] = []
    lines.append(f"# SDK size for Voice AI, {date_str}")
    lines.append("")
    lines.append(
        "Voice-AI-capable SDK size impact on **Android (Kotlin)**, **iOS (Swift)**, **Flutter (Dart)**, "
        "and **React Native**, comparing **Stream** and **LiveKit**. Every measurement is the delta over "
        "an identical minimal baseline app built with production release optimization (R8 minification and "
        "resource shrinking on Android, `xcodebuild archive` `arm64` Release with dead-code stripping on iOS, "
        "Dart AOT release tree-shaking on Flutter, and minified tree-shaken esbuild bundles on React Native). "
        "Every variant wires real voice-call entry points (create client, connect/join, enable microphone, "
        "leave/disconnect) so linkers and shrinkers retain the real SDK code an app ships."
    )
    lines.append("")
    lines.append(
        "Because Stream ships both a full **Stream Agents** SDK (agent session socket, tool calling, "
        "Stream Chat channel + AI UI transport, and Stream Video WebRTC) and a standalone **Stream Video** "
        "RTC SDK (closest structural match to LiveKit's RTC SDK), both Stream packages are reported on "
        "every platform."
    )
    lines.append("")

    # Summary table
    lines.append("## Summary (arm64 delta over baseline)")
    lines.append("")
    lines.append(
        "| Platform | Variant | Package / version | Install delta (arm64) | Download delta (arm64) |"
    )
    lines.append("| --- | --- | --- | ---: | ---: |")

    android = data.get("android")
    if android and "baseline" in android:
        b = android["baseline"]["arm64_v8a"]
        for k, label in [("livekit", "LiveKit"), ("stream-video", "Stream Video (RTC)"), ("stream-agents", "Stream Agents")]:
            if k in android:
                m = android[k]["arm64_v8a"]
                lines.append(
                    f"| Android (Kotlin) | {label} | `{android[k]['artifact']}` | "
                    f"{delta_mb(m['apk_bytes'], b['apk_bytes'])} | "
                    f"{delta_mb(m['gzip_download_bytes'], b['gzip_download_bytes'])} |"
                )

    ios = data.get("ios")
    if ios and "baseline" in ios:
        b = ios["baseline"]
        for k, label in [("livekit", "LiveKit"), ("stream-video", "Stream Video (RTC)"), ("stream-agents", "Stream Agents")]:
            if k in ios:
                m = ios[k]
                lines.append(
                    f"| iOS (Swift) | {label} | `{m['artifact']}` | "
                    f"{delta_mb(m['install_bytes'], b['install_bytes'])} | "
                    f"{delta_mb(m['ipa_download_bytes'], b['ipa_download_bytes'])} |"
                )

    flutter = data.get("flutter")
    if flutter and "baseline" in flutter:
        b = flutter["baseline"]["arm64_v8a"]
        for k, label in [("livekit", "LiveKit"), ("stream-video", "Stream Video (RTC)"), ("stream-agents", "Stream Agents")]:
            if k in flutter:
                m = flutter[k]["arm64_v8a"]
                lines.append(
                    f"| Flutter (Android arm64) | {label} | `{flutter[k]['artifact']}` | "
                    f"{delta_mb(m['apk_bytes'], b['apk_bytes'])} | "
                    f"{delta_mb(m['gzip_download_bytes'], b['gzip_download_bytes'])} |"
                )

    rn = data.get("react_native")
    if rn and "baseline" in rn and rn["baseline"].get("android_arm64_v8a"):
        b = rn["baseline"]["android_arm64_v8a"]
        for k, label in [("livekit", "LiveKit"), ("stream-video", "Stream Video (RTC)"), ("stream-agents", "Stream Agents")]:
            if k in rn and rn[k].get("android_arm64_v8a"):
                m = rn[k]["android_arm64_v8a"]
                lines.append(
                    f"| React Native (Android arm64 + JS) | {label} | `{rn[k]['artifact']}` | "
                    f"{delta_mb(m['apk_bytes'], b['apk_bytes'])} | "
                    f"{delta_mb(m['gzip_download_bytes'], b['gzip_download_bytes'])} |"
                )

    lines.append("")
    lines.append(
        "**Reading install vs. download size:** Android APKs with `minSdk >= 23` store native `.so` "
        "libraries uncompressed so Android can `mmap` them directly (hence APK file size reflects on-device "
        "install size), while Google Play delivers compressed splits over the wire (approximated here by "
        "`gzip -9` of the `arm64-v8a` APK). iOS reports uncompressed `.app` install size and `zip -6` `.ipa` "
        "download size for the thinned `arm64` device slice."
    )
    lines.append("")

    # Android section
    if android and "baseline" in android:
        lines.append("## Android (Kotlin)")
        lines.append("")
        lines.append(
            "Four flavors of the same minimal Kotlin `Activity` built with AGP 9.4.1, R8 (`isMinifyEnabled = true`), "
            "resource shrinking (`isShrinkResources = true`), and ABI splits (`arm64-v8a` plus universal)."
        )
        lines.append("")
        lines.append(
            "| Variant | arm64 APK (install) | arm64 delta | arm64 gzip-9 (download~) | Native `.so` | DEX (comp / uncomp) | Res/Assets | Universal APK |"
        )
        lines.append("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
        b = android["baseline"]["arm64_v8a"]
        for k in ["baseline", "livekit", "stream-video", "stream-agents"]:
            if k not in android:
                continue
            m = android[k]["arm64_v8a"]
            u = android[k]["universal"]
            cats = m["categories"]
            res_c = cats["res"]["compressed"] + cats["assets"]["compressed"]
            lines.append(
                f"| {k} | {mb(m['apk_bytes'])} | {delta_mb(m['apk_bytes'], b['apk_bytes'])} | "
                f"{mb(m['gzip_download_bytes'])} | {mb(cats['native']['uncompressed'])} | "
                f"{mb(cats['dex']['compressed'])} / {mb(cats['dex']['uncompressed'])} | "
                f"{mb(res_c)} | {mb(u['apk_bytes']) if u else 'n/a'} |"
            )
        lines.append("")
        lines.append("Native `arm64-v8a` `.so` breakdown:")
        lines.append("")
        for k in ["livekit", "stream-video", "stream-agents"]:
            if k in android:
                libs = ", ".join(
                    f"`{Path(x['name']).name}` ({mb(x['uncompressed_bytes'])})"
                    for x in android[k]["arm64_v8a"]["native_libs"]
                )
                lines.append(f"- **{k}**: {libs}")
        lines.append("")

    # iOS section
    if ios and "baseline" in ios:
        lines.append("## iOS (Swift)")
        lines.append("")
        lines.append(
            "Four targets of the same minimal SwiftUI `App` archived with `xcodebuild archive -sdk iphoneos "
            "-configuration Release ARCHS=arm64` (single-slice `arm64`, dead-code stripped, symbols stripped to dSYM)."
        )
        lines.append("")
        lines.append(
            "| Variant | `.app` (install) | Install delta | `.ipa` (download) | Download delta | Main binary | Embedded frameworks |"
        )
        lines.append("| --- | ---: | ---: | ---: | ---: | ---: | --- |")
        b = ios["baseline"]
        for k in ["baseline", "livekit", "stream-video", "stream-agents"]:
            if k not in ios:
                continue
            m = ios[k]
            fws = (
                ", ".join(f"`{fw['name']}` ({mb(fw['bytes'])})" for fw in m["frameworks"])
                if m["frameworks"]
                else "none"
            )
            lines.append(
                f"| {k} | {mb(m['install_bytes'])} | {delta_mb(m['install_bytes'], b['install_bytes'])} | "
                f"{mb(m['ipa_download_bytes'])} | {delta_mb(m['ipa_download_bytes'], b['ipa_download_bytes'])} | "
                f"{mb(m['executable_bytes'])} | {fws} |"
            )
        lines.append("")

    # Flutter section
    if flutter and "baseline" in flutter:
        lines.append("## Flutter (Dart, Android arm64-v8a)")
        lines.append("")
        lines.append(
            "Four apps generated from the same `flutter create` template inside `ghcr.io/cirruslabs/flutter:3.44.0` "
            "and built with `flutter build apk --release --split-per-abi --target-platform android-arm64` "
            "(Dart AOT release compilation, tree-shaking, and Android R8)."
        )
        lines.append("")
        lines.append(
            "| Variant | arm64 APK (install) | Install delta | arm64 gzip-9 (download~) | Download delta | `libapp.so` (Dart AOT) | Other native `.so` | DEX (comp) |"
        )
        lines.append("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
        b = flutter["baseline"]["arm64_v8a"]
        for k in ["baseline", "livekit", "stream-video", "stream-agents"]:
            if k not in flutter:
                continue
            m = flutter[k]["arm64_v8a"]
            libapp = sum(
                x["uncompressed_bytes"]
                for x in m["native_libs"]
                if x["name"].endswith("/libapp.so")
            )
            other_so = sum(
                x["uncompressed_bytes"]
                for x in m["native_libs"]
                if not x["name"].endswith("/libapp.so") and not x["name"].endswith("/libflutter.so")
            )
            lines.append(
                f"| {k} | {mb(m['apk_bytes'])} | {delta_mb(m['apk_bytes'], b['apk_bytes'])} | "
                f"{mb(m['gzip_download_bytes'])} | {delta_mb(m['gzip_download_bytes'], b['gzip_download_bytes'])} | "
                f"{mb(libapp)} | {mb(other_so)} | {mb(m['categories']['dex']['compressed'])} |"
            )
        lines.append("")
        lines.append("SDK-added `arm64-v8a` `.so` libraries (excluding `libflutter.so` and `libapp.so`):")
        lines.append("")
        for k in ["livekit", "stream-video", "stream-agents"]:
            if k in flutter:
                extras = [
                    x
                    for x in flutter[k]["arm64_v8a"]["native_libs"]
                    if not x["name"].endswith(("/libflutter.so", "/libapp.so"))
                ]
                libs = ", ".join(
                    f"`{Path(x['name']).name}` ({mb(x['uncompressed_bytes'])})" for x in extras
                )
                lines.append(f"- **{k}**: {libs or 'none'}")
        lines.append("")

    # React Native section
    if rn and "baseline" in rn:
        lines.append("## React Native")
        lines.append("")
        lines.append(
            "Measured across all three layers a React Native mobile app ships: "
            "(1) minified, tree-shaken JavaScript bundle (`esbuild`, externalizing shared React Native host modules "
            "identically across variants), (2) Android `arm64-v8a` release APK containing the exact native Maven "
            "dependencies declared by each package's `android/build.gradle` plus the minified JS bundle in "
            "`assets/index.android.bundle`, and (3) the `ios-arm64` device slice of the WebRTC XCFramework pinned "
            "by each package's `.podspec`."
        )
        lines.append("")
        lines.append(
            "| Variant | JS bundle (min) | JS bundle (gzip-9) | Android arm64 APK delta | Android gzip-9 delta | iOS `arm64` WebRTC slice (install / zip) |"
        )
        lines.append("| --- | ---: | ---: | ---: | ---: | ---: |")
        b_apk = rn["baseline"]["android_arm64_v8a"]
        for k in ["baseline", "livekit", "stream-video", "stream-agents"]:
            if k not in rn:
                continue
            entry = rn[k]
            js = entry["js_bundle"]
            apk = entry["android_arm64_v8a"]
            ios_w = entry.get("ios_webrtc_arm64")
            ios_col = (
                f"{mb(ios_w['ios_arm64_app_uncompressed_bytes'])} / {mb(ios_w['ios_arm64_app_compressed_bytes'])}"
                if ios_w
                else "0.00 MB / 0.00 MB"
            )
            lines.append(
                f"| {k} | {kb(js['raw_bytes'])} | {kb(js['gzip_bytes'])} | "
                f"{delta_mb(apk['apk_bytes'], b_apk['apk_bytes']) if apk else 'n/a'} | "
                f"{delta_mb(apk['gzip_download_bytes'], b_apk['gzip_download_bytes']) if apk else 'n/a'} | "
                f"{ios_col} |"
            )
        lines.append("")
        lines.append("Native `arm64-v8a` `.so` libraries pulled by the React Native Android modules:")
        lines.append("")
        for k in ["livekit", "stream-video", "stream-agents"]:
            if k in rn and rn[k].get("android_arm64_v8a"):
                libs = ", ".join(
                    f"`{Path(x['name']).name}` ({mb(x['uncompressed_bytes'])})"
                    for x in rn[k]["android_arm64_v8a"]["native_libs"]
                )
                lines.append(f"- **{k}**: {libs}")
        lines.append("")
        lines.append(
            "Caveat on React Native: the Android APK and iOS XCFramework measurements capture the native WebRTC, "
            "libyuv, noise-suppression, and audio-routing binaries plus the JS bundle, and omit the thin React Native "
            "native-module bridge wrapper source files (Java/Kotlin/ObjC glue, typically ~100–250 KB) because a full "
            "React Native host app (`react-native` + Hermes) is identical across all variants."
        )
        lines.append("")

    lines.extend(render_comparison(date_str, data))

    # Key observations (computed directly from measured data)
    lines.append("## Key findings")
    lines.append("")
    findings: list[str] = []
    if ios and all(k in ios for k in ("baseline", "livekit", "stream-video", "stream-agents")):
        b_ios = ios["baseline"]
        ios_lk = ios["livekit"]
        ios_sv = ios["stream-video"]
        ios_sa = ios["stream-agents"]
        ios_sa_fw = sum(f["bytes"] for f in ios_sa["frameworks"])
        ios_sv_fw = sum(f["bytes"] for f in ios_sv["frameworks"])
        ios_lk_fw = sum(f["bytes"] for f in ios_lk["frameworks"])
        sa_inst_delta = ios_sa["install_bytes"] - b_ios["install_bytes"]
        sa_dl_delta = ios_sa["ipa_download_bytes"] - b_ios["ipa_download_bytes"]
        lk_inst_delta = ios_lk["install_bytes"] - b_ios["install_bytes"]
        lk_dl_delta = ios_lk["ipa_download_bytes"] - b_ios["ipa_download_bytes"]
        sv_inst_delta = ios_sv["install_bytes"] - b_ios["install_bytes"]
        sv_dl_delta = ios_sv["ipa_download_bytes"] - b_ios["ipa_download_bytes"]
        findings.append(
            f"**Audio-only WebRTC cuts iOS `StreamAgents` footprint below full-RTC SDKs:** "
            f"`StreamAgents` (`StreamAgentsCore` + `StreamAgentsVoice` with the `Voice` trait) embeds "
            f"{mb(ios_sa_fw)} of native frameworks (`StreamWebRTCAudioOnly.framework`) and {mb(ios_sa['executable_bytes'])} "
            f"of main binary, for a total `arm64` delta of **+{mb(sa_inst_delta)}** install / **+{mb(sa_dl_delta)}** `.ipa` "
            f"download — **{lk_inst_delta / sa_inst_delta:.2f}× smaller** than LiveKit "
            f"(+{mb(lk_inst_delta)} / +{mb(lk_dl_delta)}, {mb(ios_lk_fw)} embedded frameworks) and "
            f"**{sv_inst_delta / sa_inst_delta:.2f}× smaller** than Stream Video "
            f"(+{mb(sv_inst_delta)} / +{mb(sv_dl_delta)}, {mb(ios_sv_fw)} embedded WebRTC)."
        )
    if android and all(k in android for k in ("baseline", "livekit", "stream-video", "stream-agents")):
        b_and = android["baseline"]["arm64_v8a"]
        and_lk = android["livekit"]["arm64_v8a"]
        and_sv = android["stream-video"]["arm64_v8a"]
        and_sa = android["stream-agents"]["arm64_v8a"]
        and_sa_inst = and_sa["apk_bytes"] - b_and["apk_bytes"]
        and_sa_dl = and_sa["gzip_download_bytes"] - b_and["gzip_download_bytes"]
        and_lk_inst = and_lk["apk_bytes"] - b_and["apk_bytes"]
        and_lk_dl = and_lk["gzip_download_bytes"] - b_and["gzip_download_bytes"]
        and_sv_inst = and_sv["apk_bytes"] - b_and["apk_bytes"]
        and_sv_dl = and_sv["gzip_download_bytes"] - b_and["gzip_download_bytes"]
        sa_libs = ", ".join(
            f"`{Path(x['name']).name}`" for x in and_sa["native_libs"]
        )
        findings.append(
            f"**Audio-only WebRTC cuts Android `stream-agents-android` footprint below full-RTC SDKs:** "
            f"`stream-agents-android-core` + `stream-agents-android-voice` (audio-only WebRTC, "
            f"`stream-video-webrtc-android-audioonly` 156.0.9) ships {mb(and_sa['categories']['native']['uncompressed'])} "
            f"of native libraries ({sa_libs}) and {mb(and_sa['categories']['dex']['uncompressed'])} of DEX, for a total "
            f"`arm64-v8a` delta of **+{mb(and_sa_inst)}** APK install / **+{mb(and_sa_dl)}** gzip-9 download — "
            f"**{and_lk_inst / and_sa_inst:.2f}× smaller** than LiveKit (+{mb(and_lk_inst)} / +{mb(and_lk_dl)}, "
            f"{mb(and_lk['categories']['native']['uncompressed'])} native) and **{and_sv_inst / and_sa_inst:.2f}× smaller** "
            f"than Stream Video (+{mb(and_sv_inst)} / +{mb(and_sv_dl)}, "
            f"{mb(and_sv['categories']['native']['uncompressed'])} native)."
        )
    if android and ios and flutter:
        and_lk_nat = android["livekit"]["arm64_v8a"]["categories"]["native"]["uncompressed"]
        and_sa_nat = android["stream-agents"]["arm64_v8a"]["categories"]["native"]["uncompressed"]
        ios_lk_fw = sum(f["bytes"] for f in ios["livekit"]["frameworks"])
        ios_sa_fw = sum(f["bytes"] for f in ios["stream-agents"]["frameworks"])
        flt_lk_other = sum(
            x["uncompressed_bytes"]
            for x in flutter["livekit"]["arm64_v8a"]["native_libs"]
            if not x["name"].endswith(("/libflutter.so", "/libapp.so"))
        )
        flt_sa_other = sum(
            x["uncompressed_bytes"]
            for x in flutter["stream-agents"]["arm64_v8a"]["native_libs"]
            if not x["name"].endswith(("/libflutter.so", "/libapp.so"))
        )
        findings.append(
            f"**LiveKit adds a Rust FFI native binary on Android, iOS, and Flutter:** LiveKit ships "
            f"`liblivekit_ffi.so` / `RustLiveKitFFI.framework` beside WebRTC, so Stream's native libraries are "
            f"smaller on Android ({mb(and_sa_nat)} vs {mb(and_lk_nat)}), iOS ({mb(ios_sa_fw)} vs {mb(ios_lk_fw)}), "
            f"and Flutter ({mb(flt_sa_other)} vs {mb(flt_lk_other)}). On React Native, LiveKit uses `livekit-client` "
            f"in JS without Rust FFI."
        )
        and_sa_over_sv_inst = android["stream-agents"]["arm64_v8a"]["apk_bytes"] - android["stream-video"]["arm64_v8a"]["apk_bytes"]
        and_sa_over_sv_dl = android["stream-agents"]["arm64_v8a"]["gzip_download_bytes"] - android["stream-video"]["arm64_v8a"]["gzip_download_bytes"]
        flt_sa_over_sv_inst = flutter["stream-agents"]["arm64_v8a"]["apk_bytes"] - flutter["stream-video"]["arm64_v8a"]["apk_bytes"]
        flt_sa_over_sv_dl = flutter["stream-agents"]["arm64_v8a"]["gzip_download_bytes"] - flutter["stream-video"]["arm64_v8a"]["gzip_download_bytes"]
        rn_sa_over_sv_raw = rn["stream-agents"]["js_bundle"]["raw_bytes"] - rn["stream-video"]["js_bundle"]["raw_bytes"]
        rn_sa_over_sv_gz = rn["stream-agents"]["js_bundle"]["gzip_bytes"] - rn["stream-video"]["js_bundle"]["gzip_bytes"]
        findings.append(
            f"**How much the `StreamAgents` layer adds on top of `StreamVideo` on other platforms:** "
            f"On **Android**, R8 trims unused classes so `stream-agents-android-core` adds "
            f"`+{mb(and_sa_over_sv_inst)}` APK (`+{mb(and_sa_over_sv_dl)}` gzip-9). On **Flutter**, Dart AOT "
            f"tree-shaking drops unused chat/UI code so `stream_agents` adds only `+{mb(flt_sa_over_sv_inst)}` install "
            f"(`+{mb(flt_sa_over_sv_dl)}` gzip-9). On **React Native**, `@stream-io/stream-agents` is pure TypeScript with "
            f"optional peer deps and adds just `+{kb(rn_sa_over_sv_gz)}` gzipped (`+{kb(rn_sa_over_sv_raw)}` minified)."
        )
    findings.append(
        "**Units:** All megabyte and kilobyte figures use decimal SI units (`1 MB = 1,000,000 B`, `1 KB = 1,000 B`), "
        "matching App Store and Google Play reporting. Exact byte counts for every file are in `results.json`."
    )
    for idx, text in enumerate(findings, 1):
        lines.append(f"{idx}. {text}")
    lines.append("")

    # Environment & reproducibility
    tc = data["toolchain"]
    lines.append("## Environment & reproducibility")
    lines.append("")
    lines.append(f"- **Host:** `{tc['host']}`")
    lines.append(f"- **iOS:** `{tc['xcode']}`")
    lines.append(f"- **Android:** `{tc['android_agp']}` (`{tc['java']}`)")
    lines.append(f"- **Flutter:** `{tc['flutter_docker_image']}`")
    lines.append(f"- **React Native JS:** `Node {tc['node']}` + `esbuild 0.25.5`")
    lines.append("- **Reproduce:** `./run.sh` (or `./run.sh android`, `./run.sh ios`, `./run.sh flutter`, `./run.sh react-native`)")
    lines.append("")
    return "\n".join(lines)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--date", default=dt.date.today().isoformat())
    args = parser.parse_args()

    data = {
        "date": args.date,
        "toolchain": get_toolchain_info(),
        "android": collect_android(),
        "ios": collect_ios(),
        "flutter": collect_flutter(),
        "react_native": collect_react_native(),
    }

    report_dir = ROOT / "reports" / args.date
    report_dir.mkdir(parents=True, exist_ok=True)

    # Keep platforms measured earlier for this date (possibly on another machine) that were not
    # rebuilt here, so a single-platform run adds to the report instead of replacing it.
    previous_path = report_dir / "results.json"
    if previous_path.is_file():
        previous = json.loads(previous_path.read_text())
        for key in ("android", "ios", "flutter", "react_native"):
            if data[key] is None and previous.get(key) is not None:
                data[key] = previous[key]
        if data["ios"] is not None and data["ios"] is previous.get("ios"):
            prev_tc = previous["toolchain"]
            if data["react_native"] is previous.get("react_native"):
                data["toolchain"]["node"] = prev_tc.get("node", data["toolchain"]["node"])
            data["toolchain"]["xcode"] = prev_tc.get("xcode", data["toolchain"]["xcode"])
            prev_host = prev_tc.get("host")
            if prev_host and data["toolchain"]["host"] in prev_host:
                data["toolchain"]["host"] = prev_host
            elif prev_host:
                data["toolchain"]["host"] = f"{prev_host} for iOS, {data['toolchain']['host']} for Android"
    (report_dir / "results.json").write_text(json.dumps(data, indent=2) + "\n")
    (report_dir / "REPORT.md").write_text(render_report(args.date, data))
    print(f"Wrote {report_dir / 'results.json'} and {report_dir / 'REPORT.md'}")


if __name__ == "__main__":
    main()
