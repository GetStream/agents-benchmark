#!/usr/bin/env python3
"""Benchmark iOS SwiftPM resolution and Xcode build times across SDK variants.

Runs interleaved waves across all selected variants to eliminate time-varying host
load or thermal bias, and stores temporary build directories under `/tmp` (excluded
from Spotlight indexing).

Measures four phases per variant (repeated N waves, reporting median and min-max):
  1. Cold SPM resolution & download (`xcodebuild -resolvePackageDependencies` with empty
     source packages dir, empty package cache, and `-disablePackageRepositoryCache`).
  2. Clean Release device archive (`xcodebuild archive -sdk iphoneos -configuration Release
     ARCHS=arm64`) with pre-resolved packages and empty DerivedData.
  3. Clean Debug simulator build (`xcodebuild build -sdk iphonesimulator -configuration Debug
     ARCHS=arm64`) with pre-resolved packages and empty DerivedData.
  4. Incremental Debug simulator rebuild after a 1-line edit to `VoiceClient.swift`
     (recompiles app target and re-links).

Writes `build-time.json` and `BUILD_TIME.md` into `../reports/<date>/`.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import platform
import re
import shutil
import statistics
import subprocess
import time
from pathlib import Path

IOS_DIR = Path(__file__).resolve().parent
SDK_SIZE_DIR = IOS_DIR.parent

ALL_VARIANTS = [
    ("baseline", "BenchBaseline", "Empty SwiftUI App"),
    (
        "stream-agents-piccolo",
        "BenchStreamAgentsPiccolo",
        "GetStream/stream-agents-swift 0.9.5 (StreamAgentsPiccolo / PiccoloRTC 2.1.4)",
    ),
    (
        "stream-agents",
        "BenchStreamAgents",
        "GetStream/stream-agents-swift 0.9.5 (StreamAgentsVoice / WebRTC)",
    ),
    (
        "stream-video",
        "BenchStreamVideo",
        "GetStream/stream-video-swift 1.59.0 (StreamVideo)",
    ),
    (
        "livekit",
        "BenchLiveKit",
        "livekit/client-sdk-swift 2.21.0 (LiveKit)",
    ),
]


def env_with_xcode() -> dict[str, str]:
    env = os.environ.copy()
    env.setdefault("DEVELOPER_DIR", "/Applications/Xcode.app/Contents/Developer")
    return env


def dir_size(path: Path) -> int:
    if not path.exists():
        return 0
    total = 0
    for root, _, files in os.walk(path):
        for f in files:
            p = Path(root) / f
            if not p.is_symlink():
                try:
                    total += p.stat().st_size
                except OSError:
                    pass
    return total


def parse_timing_summary(output: str) -> dict[str, dict]:
    """Parse `xcodebuild -showBuildTimingSummary` lines."""
    summary: dict[str, dict] = {}
    line_re = re.compile(r"^\s*([A-Za-z0-9_ .:/-]+?)\s+\((\d+)\s+tasks?\)\s*\|\s*([0-9.]+)\s+seconds\s*$")
    for line in output.splitlines():
        m = line_re.match(line)
        if m:
            summary[m.group(1).strip()] = {
                "tasks": int(m.group(2)),
                "seconds": float(m.group(3)),
            }
    return summary


def run_timed(cmd: list[str], cwd: Path | None = None) -> tuple[float, str]:
    t0 = time.perf_counter()
    proc = subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        env=env_with_xcode(),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )
    elapsed = time.perf_counter() - t0
    if proc.returncode != 0:
        tail = "\n".join(proc.stdout.splitlines()[-60:])
        raise RuntimeError(
            f"Command failed (rc={proc.returncode}): {' '.join(cmd)}\n--- output tail ---\n{tail}"
        )
    return elapsed, proc.stdout


def summarize_runs(runs: list[dict]) -> dict:
    secs = [r["wall_seconds"] for r in runs]
    return {
        "runs": runs,
        "median_seconds": round(statistics.median(secs), 3),
        "min_seconds": round(min(secs), 3),
        "max_seconds": round(max(secs), 3),
    }


def fmt_sec(v: float) -> str:
    return f"{v:.2f}s"


def fmt_range(s: dict) -> str:
    return f"**{s['median_seconds']:.2f}s** ({s['min_seconds']:.2f}–{s['max_seconds']:.2f}s)"


def fmt_mb(n: int) -> str:
    return f"{n / 1_000_000:.2f} MB"


def get_toolchain() -> dict[str, str]:
    def run(cmd: list[str]) -> str:
        try:
            return subprocess.check_output(cmd, env=env_with_xcode(), stderr=subprocess.STDOUT).decode().strip()
        except Exception as e:
            return f"unavailable ({e})"

    cpu = run(["sysctl", "-n", "machdep.cpu.brand_string"])
    cores = run(["sysctl", "-n", "hw.ncpu"])
    mem_bytes = run(["sysctl", "-n", "hw.memsize"])
    mem_gb = f"{int(mem_bytes) // (1024**3)} GB" if mem_bytes.isdigit() else mem_bytes
    xcode = run(["xcodebuild", "-version"]).replace("\n", " / ")
    swift = run(["swift", "--version"]).splitlines()[0]
    return {
        "host": f"{platform.system()} {platform.release()} ({platform.machine()})",
        "hardware": f"{cpu} ({cores} cores, {mem_gb} RAM)",
        "xcode": xcode,
        "swift": swift,
    }


def median_task_seconds(runs: list[dict], *task_names: str) -> float:
    vals = []
    for r in runs:
        ts = r.get("timing_summary", {})
        vals.append(sum(ts.get(name, {}).get("seconds", 0.0) for name in task_names))
    return statistics.median(vals) if vals else 0.0


def render_markdown(data: dict) -> str:
    variants = data["variants"]
    tc = data["toolchain"]
    lines: list[str] = []
    lines.append(f"# iOS Build Time Benchmark, {data['date']}")
    lines.append("")
    lines.append(
        "Measures SwiftPM cold resolution/fetch time, clean Release device archive time (`iphoneos`, `arm64`), "
        "clean Debug simulator build time (`iphonesimulator`, `arm64`), and incremental Debug simulator rebuild "
        "time (1-line edit to `VoiceClient.swift`) across the same minimal SwiftUI targets used in the SDK size "
        "benchmark."
    )
    lines.append("")
    lines.append(
        f"All phases ran in **interleaved waves** ({data['config']['build_runs']}× for clean/incremental builds, "
        f"{data['config']['resolve_runs']}× for cold SPM resolve) with temporary build artifacts under `/tmp` "
        "(outside Spotlight indexing). Tables report **median** (min–max)."
    )
    lines.append("")

    lines.append("## Summary")
    lines.append("")
    lines.append(
        "| Variant | Package / version | Cold SPM resolve | SourcePackages size | Clean Release archive | Cold CI total (resolve + archive) | Clean Debug sim | Incremental Debug sim |"
    )
    lines.append("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |")
    for key, _, _ in ALL_VARIANTS:
        if key not in variants:
            continue
        v = variants[key]
        lines.append(
            f"| `{key}` | `{v['artifact']}` | "
            f"{fmt_range(v['resolve_cold'])} | "
            f"{fmt_mb(v['source_packages']['total_bytes'])} | "
            f"{fmt_range(v['clean_release_archive'])} | "
            f"**{fmt_sec(v['cold_ci_total_median_seconds'])}** | "
            f"{fmt_range(v['clean_debug_sim'])} | "
            f"{fmt_range(v['incremental_debug_sim'])} |"
        )
    lines.append("")

    lines.append("## Clean Debug build breakdown & SourcePackages disk footprint (median cumulative task time)")
    lines.append("")
    lines.append(
        "| Variant | `SwiftCompile` | `SwiftEmitModule` | `Ld` (clean) | `Ld` (incr) | `GenerateDSYMFile` (incr) | SourcePackages (checkouts / artifacts / repos) |"
    )
    lines.append("| --- | ---: | ---: | ---: | ---: | ---: | ---: |")
    for key, _, _ in ALL_VARIANTS:
        if key not in variants:
            continue
        v = variants[key]
        dbg_runs = v["clean_debug_sim"]["runs"]
        inc_runs = v["incremental_debug_sim"]["runs"]
        sp = v["source_packages"]
        lines.append(
            f"| `{key}` | "
            f"{fmt_sec(median_task_seconds(dbg_runs, 'SwiftCompile', 'CompileSwiftSources'))} | "
            f"{fmt_sec(median_task_seconds(dbg_runs, 'SwiftEmitModule'))} | "
            f"{fmt_sec(median_task_seconds(dbg_runs, 'Ld'))} | "
            f"{fmt_sec(median_task_seconds(inc_runs, 'Ld'))} | "
            f"{fmt_sec(median_task_seconds(inc_runs, 'GenerateDSYMFile'))} | "
            f"{fmt_mb(sp['checkouts_bytes'])} / {fmt_mb(sp['artifacts_bytes'])} / {fmt_mb(sp['repositories_bytes'])} |"
        )
    lines.append("")
    lines.append(
        "_Note: `-showBuildTimingSummary` (emitted by `xcodebuild build`) reports cumulative CPU task seconds across "
        "parallel build tasks, so `SwiftCompile` can exceed wall-clock build time._"
    )
    lines.append("")

    if "stream-agents-piccolo" in variants and "stream-agents" in variants:
        p = variants["stream-agents-piccolo"]
        w = variants["stream-agents"]
        lines.append("## Piccolo vs. WebRTC (`stream-agents-swift` 0.9.5)")
        lines.append("")
        p_res, w_res = p["resolve_cold"]["median_seconds"], w["resolve_cold"]["median_seconds"]
        p_rel, w_rel = p["clean_release_archive"]["median_seconds"], w["clean_release_archive"]["median_seconds"]
        p_dbg, w_dbg = p["clean_debug_sim"]["median_seconds"], w["clean_debug_sim"]["median_seconds"]
        p_inc, w_inc = p["incremental_debug_sim"]["median_seconds"], w["incremental_debug_sim"]["median_seconds"]
        p_ci, w_ci = p["cold_ci_total_median_seconds"], w["cold_ci_total_median_seconds"]
        p_sp, w_sp = p["source_packages"]["total_bytes"], w["source_packages"]["total_bytes"]

        lines.append(
            f"- **Cold SPM resolve & download:** Piccolo takes **{p_res:.2f}s** ({fmt_mb(p_sp)} fetched) vs. "
            f"WebRTC (audio-only) **{w_res:.2f}s** ({fmt_mb(w_sp)} fetched) — "
            f"**{w_res / p_res:.2f}× faster** ({w_res - p_res:.2f}s saved, {fmt_mb(w_sp - p_sp)} less on disk)."
        )
        lines.append(
            f"- **Clean Release archive (`arm64`):** Piccolo takes **{p_rel:.2f}s** vs. WebRTC **{w_rel:.2f}s** "
            f"({p_rel - w_rel:+.2f}s)."
        )
        lines.append(
            f"- **Cold CI total (resolve + clean Release archive):** Piccolo takes **{p_ci:.2f}s** vs. WebRTC **{w_ci:.2f}s** "
            f"({p_ci - w_ci:+.2f}s, **{w_ci / p_ci:.2f}×**)."
        )
        lines.append(
            f"- **Clean Debug simulator build:** Piccolo takes **{p_dbg:.2f}s** vs. WebRTC **{w_dbg:.2f}s** "
            f"({p_dbg - w_dbg:+.2f}s)."
        )
        lines.append(
            f"- **Incremental Debug rebuild (1-line edit):** Piccolo takes **{p_inc:.2f}s** vs. WebRTC **{w_inc:.2f}s** "
            f"({p_inc - w_inc:+.2f}s)."
        )
        lines.append("")

    lines.append("## Environment & reproducibility")
    lines.append("")
    lines.append(f"- **Host:** `{tc['host']}`")
    lines.append(f"- **Hardware:** `{tc['hardware']}`")
    lines.append(f"- **Xcode:** `{tc['xcode']}`")
    lines.append(f"- **Swift:** `{tc['swift']}`")
    lines.append(
        f"- **Reproduce:** `python3 sdk-size/ios/bench-build-time.py --date {data['date']} "
        f"--runs {data['config']['build_runs']} --resolve-runs {data['config']['resolve_runs']}`"
    )
    lines.append("")
    return "\n".join(lines)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--date", default=dt.date.today().isoformat())
    parser.add_argument("--runs", type=int, default=3, help="Interleaved waves for clean/incremental builds")
    parser.add_argument("--resolve-runs", type=int, default=3, help="Interleaved waves for cold SPM resolve")
    parser.add_argument(
        "--variants",
        nargs="+",
        default=[v[0] for v in ALL_VARIANTS],
        help="Variant keys to benchmark",
    )
    parser.add_argument(
        "--rerender",
        action="store_true",
        help="Re-render BUILD_TIME.md from existing build-time.json without running builds",
    )
    args = parser.parse_args()

    report_dir = SDK_SIZE_DIR / "reports" / args.date
    if args.rerender:
        data = json.loads((report_dir / "build-time.json").read_text())
        (report_dir / "BUILD_TIME.md").write_text(render_markdown(data))
        print(f"Re-rendered {report_dir / 'BUILD_TIME.md'}")
        return

    selected = [v for v in ALL_VARIANTS if v[0] in set(args.variants)]
    work_root = Path("/tmp/sdk-size-ios-bench-timing")
    shutil.rmtree(work_root, ignore_errors=True)
    work_root.mkdir(parents=True, exist_ok=True)
    (work_root / ".metadata_never_index").touch()

    state: dict[str, dict] = {}
    for key, scheme, artifact in selected:
        vdir = IOS_DIR / key
        print(f"Generating Xcode project: {key} ({scheme})", flush=True)
        run_timed(["xcodegen", "generate", "--quiet"], cwd=vdir)
        vwork = work_root / key
        vwork.mkdir(parents=True, exist_ok=True)
        state[key] = {
            "scheme": scheme,
            "artifact": artifact,
            "vdir": vdir,
            "proj": vdir / f"{scheme}.xcodeproj",
            "vwork": vwork,
            "warm_cloned": vwork / "source-packages",
            "source_packages": {},
            "resolve_cold": [],
            "clean_release_archive": [],
            "clean_debug_sim": [],
            "incremental_debug_sim": [],
        }

    try:
        # Phase 1: Interleaved cold SPM resolve waves
        for wave in range(1, args.resolve_runs + 1):
            print(f"\n=== Phase 1: Cold SPM resolve — Wave {wave}/{args.resolve_runs} ===", flush=True)
            for key, _, _ in selected:
                st = state[key]
                warm_cloned: Path = st["warm_cloned"]
                cache = st["vwork"] / f"cold-cache-{wave}"
                shutil.rmtree(warm_cloned, ignore_errors=True)
                shutil.rmtree(cache, ignore_errors=True)
                load1 = round(os.getloadavg()[0], 2)
                elapsed, _ = run_timed(
                    [
                        "xcodebuild",
                        "-resolvePackageDependencies",
                        "-project",
                        str(st["proj"]),
                        "-scheme",
                        st["scheme"],
                        "-clonedSourcePackagesDirPath",
                        str(warm_cloned),
                        "-packageCachePath",
                        str(cache),
                        "-disablePackageRepositoryCache",
                    ]
                )
                total_b = dir_size(warm_cloned)
                checkouts_b = dir_size(warm_cloned / "checkouts")
                artifacts_b = dir_size(warm_cloned / "artifacts")
                repos_b = dir_size(warm_cloned / "repositories")
                print(
                    f"  [{key}] resolve wave {wave}: {elapsed:.2f}s "
                    f"(SourcePackages: {total_b / 1_000_000:.2f} MB, load1={load1})",
                    flush=True,
                )
                st["resolve_cold"].append(
                    {
                        "wave": wave,
                        "wall_seconds": round(elapsed, 3),
                        "loadavg_1m": load1,
                        "source_packages_bytes": total_b,
                        "checkouts_bytes": checkouts_b,
                        "artifacts_bytes": artifacts_b,
                        "repositories_bytes": repos_b,
                    }
                )
                st["source_packages"] = {
                    "total_bytes": total_b,
                    "checkouts_bytes": checkouts_b,
                    "artifacts_bytes": artifacts_b,
                    "repositories_bytes": repos_b,
                }
                shutil.rmtree(cache, ignore_errors=True)

        # Phase 2: Interleaved clean Release device archive waves
        for wave in range(1, args.runs + 1):
            print(f"\n=== Phase 2: Clean Release archive — Wave {wave}/{args.runs} ===", flush=True)
            for key, _, _ in selected:
                st = state[key]
                derived = st["vwork"] / "derived-release"
                archive = st["vwork"] / "archive-release.xcarchive"
                shutil.rmtree(derived, ignore_errors=True)
                shutil.rmtree(archive, ignore_errors=True)
                load1 = round(os.getloadavg()[0], 2)
                elapsed, out = run_timed(
                    [
                        "xcodebuild",
                        "archive",
                        "-project",
                        str(st["proj"]),
                        "-scheme",
                        st["scheme"],
                        "-configuration",
                        "Release",
                        "-sdk",
                        "iphoneos",
                        "-destination",
                        "generic/platform=iOS",
                        "-archivePath",
                        str(archive),
                        "-derivedDataPath",
                        str(derived),
                        "-clonedSourcePackagesDirPath",
                        str(st["warm_cloned"]),
                        "-disableAutomaticPackageResolution",
                        "-skipPackageUpdates",
                        "-showBuildTimingSummary",
                        "ARCHS=arm64",
                        "ONLY_ACTIVE_ARCH=YES",
                        "CODE_SIGNING_ALLOWED=NO",
                        "CODE_SIGNING_REQUIRED=NO",
                        "CODE_SIGN_IDENTITY=",
                    ]
                )
                ts = parse_timing_summary(out)
                print(
                    f"  [{key}] release wave {wave}: {elapsed:.2f}s "
                    f"(tasks={len(ts)}, load1={load1})",
                    flush=True,
                )
                st["clean_release_archive"].append(
                    {
                        "wave": wave,
                        "wall_seconds": round(elapsed, 3),
                        "loadavg_1m": load1,
                        "timing_summary": ts,
                    }
                )
                shutil.rmtree(derived, ignore_errors=True)
                shutil.rmtree(archive, ignore_errors=True)

        # Phase 3 & 4: Interleaved clean Debug simulator + incremental Debug rebuild waves
        for wave in range(1, args.runs + 1):
            print(f"\n=== Phase 3+4: Clean & Incremental Debug sim — Wave {wave}/{args.runs} ===", flush=True)
            for key, _, _ in selected:
                st = state[key]
                derived = st["vwork"] / "derived-debug"
                shutil.rmtree(derived, ignore_errors=True)
                load1 = round(os.getloadavg()[0], 2)
                elapsed_clean, out_clean = run_timed(
                    [
                        "xcodebuild",
                        "build",
                        "-project",
                        str(st["proj"]),
                        "-scheme",
                        st["scheme"],
                        "-configuration",
                        "Debug",
                        "-sdk",
                        "iphonesimulator",
                        "-destination",
                        "generic/platform=iOS Simulator",
                        "-derivedDataPath",
                        str(derived),
                        "-clonedSourcePackagesDirPath",
                        str(st["warm_cloned"]),
                        "-disableAutomaticPackageResolution",
                        "-skipPackageUpdates",
                        "-showBuildTimingSummary",
                        "ARCHS=arm64",
                        "ONLY_ACTIVE_ARCH=YES",
                        "CODE_SIGNING_ALLOWED=NO",
                        "CODE_SIGNING_REQUIRED=NO",
                        "CODE_SIGN_IDENTITY=",
                    ]
                )
                ts_clean = parse_timing_summary(out_clean)
                st["clean_debug_sim"].append(
                    {
                        "wave": wave,
                        "wall_seconds": round(elapsed_clean, 3),
                        "loadavg_1m": load1,
                        "timing_summary": ts_clean,
                    }
                )

                # Immediately run 1-line incremental edit on this exact warm DerivedData
                voice_client = st["vdir"] / "VoiceClient.swift"
                original_src = voice_client.read_text()
                try:
                    marker = f'"{key}-incr-w{wave}"'
                    patched = re.sub(
                        r'(static func describe\(\) -> String \{\s*)"[^"]*"(\s*\})',
                        rf'\g<1>{marker}\g<2>',
                        original_src,
                        count=1,
                    )
                    if patched == original_src:
                        raise RuntimeError(f"Failed to patch describe() in {voice_client}")
                    voice_client.write_text(patched)
                    load1_inc = round(os.getloadavg()[0], 2)
                    elapsed_inc, out_inc = run_timed(
                        [
                            "xcodebuild",
                            "build",
                            "-project",
                            str(st["proj"]),
                            "-scheme",
                            st["scheme"],
                            "-configuration",
                            "Debug",
                            "-sdk",
                            "iphonesimulator",
                            "-destination",
                            "generic/platform=iOS Simulator",
                            "-derivedDataPath",
                            str(derived),
                            "-clonedSourcePackagesDirPath",
                            str(st["warm_cloned"]),
                            "-disableAutomaticPackageResolution",
                            "-skipPackageUpdates",
                            "-showBuildTimingSummary",
                            "ARCHS=arm64",
                            "ONLY_ACTIVE_ARCH=YES",
                            "CODE_SIGNING_ALLOWED=NO",
                            "CODE_SIGNING_REQUIRED=NO",
                            "CODE_SIGN_IDENTITY=",
                        ]
                    )
                    ts_inc = parse_timing_summary(out_inc)
                    st["incremental_debug_sim"].append(
                        {
                            "wave": wave,
                            "wall_seconds": round(elapsed_inc, 3),
                            "loadavg_1m": load1_inc,
                            "timing_summary": ts_inc,
                        }
                    )
                finally:
                    voice_client.write_text(original_src)

                print(
                    f"  [{key}] debug wave {wave}: clean={elapsed_clean:.2f}s, "
                    f"incremental={elapsed_inc:.2f}s (load1={load1})",
                    flush=True,
                )
                shutil.rmtree(derived, ignore_errors=True)
    finally:
        shutil.rmtree(work_root, ignore_errors=True)

    results: dict[str, dict] = {}
    for key, _, _ in selected:
        st = state[key]
        res_s = summarize_runs(st["resolve_cold"])
        rel_s = summarize_runs(st["clean_release_archive"])
        dbg_s = summarize_runs(st["clean_debug_sim"])
        inc_s = summarize_runs(st["incremental_debug_sim"])
        results[key] = {
            "artifact": st["artifact"],
            "scheme": st["scheme"],
            "source_packages": st["source_packages"],
            "resolve_cold": res_s,
            "clean_release_archive": rel_s,
            "clean_debug_sim": dbg_s,
            "incremental_debug_sim": inc_s,
            "cold_ci_total_median_seconds": round(
                res_s["median_seconds"] + rel_s["median_seconds"], 3
            ),
        }

    data = {
        "date": args.date,
        "toolchain": get_toolchain(),
        "config": {
            "build_runs": args.runs,
            "resolve_runs": args.resolve_runs,
            "interleaved": True,
        },
        "variants": results,
    }

    report_dir = SDK_SIZE_DIR / "reports" / args.date
    report_dir.mkdir(parents=True, exist_ok=True)
    (report_dir / "build-time.json").write_text(json.dumps(data, indent=2) + "\n")
    (report_dir / "BUILD_TIME.md").write_text(render_markdown(data))
    print(f"\nWrote {report_dir / 'build-time.json'} and {report_dir / 'BUILD_TIME.md'}", flush=True)


if __name__ == "__main__":
    main()
