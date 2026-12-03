#!/usr/bin/env bash
# Deletes the server VM and its boot disk, as recorded in infra/state/nebius.env.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck disable=SC1091
source "$here/state/nebius.env"
nebius="${NEBIUS:-nebius}"

$nebius compute instance delete --id "$NEBIUS_INSTANCE_ID"
$nebius compute disk delete --id "$NEBIUS_DISK_ID"
echo "deleted $NEBIUS_INSTANCE_ID and $NEBIUS_DISK_ID"
