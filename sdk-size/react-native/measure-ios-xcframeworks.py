#!/usr/bin/env python3
"""Inspect exact ios-arm64 device slice sizes of RN WebRTC XCFrameworks via HTTP Range requests."""
import json
import os
import struct
import urllib.request

FRAMEWORKS = {
    "stream-webrtc-156.0.7": {
        "sdk_package": "@stream-io/react-native-webrtc@156.0.0",
        "version": "156.0.7",
        "url": "https://github.com/GetStream/stream-video-swift-webrtc/releases/download/156.0.7/WebRTC.xcframework.zip",
    },
    # Pinned by the audio-only build of @stream-io/react-native-webrtc (`"streamWebRTC": { "audioOnly": true }`):
    # @stream-io/react-native-webrtc-audio-only.
    "stream-webrtc-audio-only-156.0.10": {
        "sdk_package": "@stream-io/react-native-webrtc-audio-only@156.0.2",
        "version": "156.0.10",
        "url": "https://github.com/GetStream/stream-video-swift-webrtc/releases/download/156.0.10/StreamWebRTCAudioOnly.xcframework.zip",
    },
    "livekit-webrtc-150.7871.04": {
        "sdk_package": "@livekit/react-native-webrtc@150.2.0",
        "version": "150.7871.04",
        "url": "https://github.com/livekit/webrtc-xcframework/releases/download/150.7871.04/LiveKitWebRTC.xcframework.zip",
    },
}


def zip_entries_remote(url: str) -> list[tuple[str, int, int]]:
    with urllib.request.urlopen(urllib.request.Request(url, headers={"Range": "bytes=0-0"})) as r:
        cr = r.headers.get("Content-Range", "")
        total = int(cr.split("/")[-1])
        final_url = r.geturl()
    tail_len = min(total, 65557)
    tail = urllib.request.urlopen(
        urllib.request.Request(final_url, headers={"Range": f"bytes={total - tail_len}-{total - 1}"})
    ).read()
    eocd = tail.rfind(b"PK\x05\x06")
    cd_size, cd_offset = struct.unpack_from("<II", tail, eocd + 12)
    if cd_offset == 0xFFFFFFFF:
        loc = tail.rfind(b"PK\x06\x07")
        eocd64_off = struct.unpack_from("<Q", tail, loc + 8)[0]
        e64 = urllib.request.urlopen(
            urllib.request.Request(final_url, headers={"Range": f"bytes={eocd64_off}-{eocd64_off + 55}"})
        ).read()
        cd_size, cd_offset = struct.unpack_from("<QQ", e64, 40)
    cd = urllib.request.urlopen(
        urllib.request.Request(final_url, headers={"Range": f"bytes={cd_offset}-{cd_offset + cd_size - 1}"})
    ).read()
    pos = 0
    out = []
    while pos < len(cd):
        assert cd[pos : pos + 4] == b"PK\x01\x02"
        comp_sz, uncomp_sz, name_len, extra_len, comm_len = struct.unpack_from("<IIHHH", cd, pos + 20)
        name = cd[pos + 46 : pos + 46 + name_len].decode("utf-8", errors="replace")
        out.append((name, comp_sz, uncomp_sz))
        pos += 46 + name_len + extra_len + comm_len
    return out


def main() -> None:
    results = {}
    for key, meta in FRAMEWORKS.items():
        entries = zip_entries_remote(meta["url"])
        app_files = []
        comp_app = uncomp_app = 0
        for name, c, u in entries:
            if (
                "ios-arm64/" in name
                and "dSYMs" not in name
                and "/Headers/" not in name
                and "/Modules/" not in name
                and not name.endswith("/")
            ):
                comp_app += c
                uncomp_app += u
                app_files.append({"path": name, "compressed_bytes": c, "uncompressed_bytes": u})
        results[key] = {
            **meta,
            "ios_arm64_app_compressed_bytes": comp_app,
            "ios_arm64_app_uncompressed_bytes": uncomp_app,
            "files": app_files,
        }
        print(
            f"{key:28s}: install={uncomp_app/1e6:.2f} MB  download(zip)={comp_app/1e6:.2f} MB"
        )

    out_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ios-native-sizes.json")
    with open(out_path, "w") as f:
        json.dump(results, f, indent=2)


if __name__ == "__main__":
    main()
