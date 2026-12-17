#!/usr/bin/env bash
# Author: Kyle D. Gilsdorf
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
UNIT_DIR=$(cd -- "$SCRIPT_DIR/.." && pwd)

cd "$UNIT_DIR"

echo "[OI-V5] Running full VCS regression"
make clean
make vcs_all

echo "[OI-V5] Running standalone opcode sweep"
make vcs_opcode_sweep

echo "[OI-V5] Extracting summary telemetry"
if ls *.log >/dev/null 2>&1; then
    grep -Hn "WB alignment:|WRITEBACK:|WRITEBACK ALIGNMENT:|Total=|UVM_ERROR|UVM_FATAL" *.log || true
else
    echo "No local .log files found after runs."
fi

echo "[OI-V5] Signoff commands completed. Verify summary lines above show clean WRITEBACK and no UVM_ERROR/UVM_FATAL."
