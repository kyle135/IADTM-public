#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
librelane_python=/NAS/tools/librelane/venv/bin/python
render_python=/NAS/users/kgilsdorf/.venv/bin/python
librelane_pdk_root=/NAS/asic_libs/librelane/pdk
librelane_yosys_wrapper=/NAS/asic_libs/librelane/bin/pyosys-wrapper
openroad_lib64=/NAS/tools/openroad/dependencies/lib64
openroad_lib=/NAS/tools/openroad/dependencies/lib
openroad_runtime_lib=/NAS/tools/openroad/tools/install/OpenROAD/lib
run_tag=${1:-z80_native}

export _LLN_OVERRIDE_YOSYS="$librelane_yosys_wrapper"
export LD_LIBRARY_PATH="$openroad_lib64:$openroad_lib:$openroad_runtime_lib:${LD_LIBRARY_PATH:-}"
if ! "$librelane_python" -m librelane \
  --design-dir "$script_dir" \
  "$script_dir/config.json" \
  --flow optimizing \
  --pdk-root "$librelane_pdk_root" \
  --run-tag "$run_tag" \
  --overwrite \
  --full; then
  echo "[run_librelane] Native LibreLane failed; falling back to local ORFS/OpenROAD flow for DEF generation." >&2
  (cd "$script_dir" && make orfs_synth && make orfs_pnr)
fi

"$render_python" "$script_dir/tools/render_layout_from_def.py" \
  --design-dir "$script_dir" \
  --run-tag "$run_tag"
