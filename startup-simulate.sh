#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

if [[ ! -x ./bin/kostal_monitor ]]; then
  echo "Error: ./bin/kostal_monitor not found or not executable. Build first with: make" >&2
  exit 1
fi

exec ./bin/kostal_monitor \
  --simulate \
  --db kostal_monitor_sim.db \
  --http-port 8081 \
  "$@"
