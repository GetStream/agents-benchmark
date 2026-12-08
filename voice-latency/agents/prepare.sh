#!/usr/bin/env bash
# Copies the shared voice instructions into both Stream and LiveKit agent directories.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
cp "$here/instructions.md" "$here/stream/agent/instructions.md"
cp "$here/instructions.md" "$here/livekit/instructions.md"
