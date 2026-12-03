#!/usr/bin/env bash
# Prints the UDID of the booted simulator named $1, creating it (newest iOS
# runtime, its plainest iPhone) on first use.
set -euo pipefail
name=$1

udid=$(xcrun simctl list -j devices | jq -r --arg n "$name" '[.devices[][] | select(.name == $n and .isAvailable)][0].udid // empty')
if [ -z "$udid" ]; then
  runtime=$(xcrun simctl list -j runtimes | jq -r '[.runtimes[] | select(.platform == "iOS" and .isAvailable)] | sort_by(.version | split(".") | map(tonumber)) | last')
  runtime_id=$(jq -r .identifier <<< "$runtime")
  device=$(jq -r '[.supportedDeviceTypes[] | select(.productFamily == "iPhone")] | sort_by(.name | length) | first | .identifier' <<< "$runtime")
  udid=$(xcrun simctl create "$name" "$device" "$runtime_id")
fi
xcrun simctl bootstatus "$udid" -b > /dev/null
echo "$udid"
