#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
librelane_python=/NAS/tools/librelane/venv/bin/python
render_python=/NAS/users/kgilsdorf/.venv/bin/python
yosys_slang_bin=/NAS/tools/openroad/tools/install/yosys/bin/yosys
librelane_pdk_root=/NAS/asic_libs/librelane/pdk
librelane_yosys_wrapper=/NAS/asic_libs/librelane/bin/pyosys-wrapper
openroad_lib64=/NAS/tools/openroad/dependencies/lib64
openroad_lib=/NAS/tools/openroad/dependencies/lib
openroad_runtime_lib=/NAS/tools/openroad/tools/install/OpenROAD/lib
run_tag=${1:-mips32_1_native}
prep_dir="$script_dir/.librelane_prep/$run_tag"
sv_source_list="$prep_dir/mips32_1_sources.f"
incdir_list="$prep_dir/mips32_1_incdirs.f"
yosys_script="$prep_dir/mips32_1_slang_convert.ys"
normalized_verilog="$prep_dir/mips32_1_slang_normalized.v"
normalized_config="$prep_dir/config.normalized.json"
make_display="$prep_dir/make.display_files.txt"

if [[ ! -x "$yosys_slang_bin" ]]; then
  echo "missing yosys binary with slang support: $yosys_slang_bin" >&2
  exit 1
fi

mkdir -p "$prep_dir"

# Use the unit Makefile expansion so source closure matches existing synth/test flows.
make -s -C "$script_dir" display_files > "$make_display"

hdl_files=$(sed -n 's/^\[VERILOG_HDL_FILES\][[:space:]]*//p' "$make_display")
include_dirs=$(sed -n 's/^\[VERILOG_INCLUDE\][[:space:]]*//p' "$make_display")

if [[ -z "${hdl_files// }" ]]; then
  echo "failed to resolve VERILOG_HDL_FILES from unit Makefile" >&2
  exit 1
fi

printf '%s\n' $hdl_files | sed '/^$/d' | sort -u > "$sv_source_list"
printf '%s\n' $include_dirs | sed '/^$/d' | sort -u > "$incdir_list"

if [[ ! -s "$sv_source_list" ]]; then
  echo "resolved HDL file list is empty" >&2
  exit 1
fi

{
  echo "plugin -i slang"
  printf 'read_slang --std 1800-2017 --single-unit --top mips32_1 -D SYNTHESIS'
  while IFS= read -r incdir; do
    printf ' -I %q' "$incdir"
  done < "$incdir_list"
  while IFS= read -r svfile; do
    printf ' %q' "$svfile"
  done < "$sv_source_list"
  printf '\n'
  echo "hierarchy -check -top mips32_1"
  echo "bwmuxmap"
  echo "bmuxmap"
  echo "write_verilog -noattr $normalized_verilog"
} > "$yosys_script"

"$yosys_slang_bin" -Q -q -s "$yosys_script"

if [[ ! -s "$normalized_verilog" ]]; then
  echo "failed to generate normalized Verilog: $normalized_verilog" >&2
  exit 1
fi

python3 - "$script_dir/config.json" "$normalized_config" ".librelane_prep/$run_tag/mips32_1_slang_normalized.v" <<'PY'
import json
import sys

src, dst, verilog_rel = sys.argv[1:4]
with open(src, "r", encoding="utf-8") as f:
    cfg = json.load(f)

cfg["VERILOG_FILES"] = [f"dir::{verilog_rel}"]
cfg["VERILOG_INCLUDE_DIRS"] = []
# Avoid ABC's fx path, which crashes on this normalized netlist.
cfg["SYNTH_STRATEGY"] = "DELAY 4"

with open(dst, "w", encoding="utf-8") as f:
    json.dump(cfg, f, indent=2)
    f.write("\n")
PY

export _LLN_OVERRIDE_YOSYS="$librelane_yosys_wrapper"
export LD_LIBRARY_PATH="$openroad_lib64:$openroad_lib:$openroad_runtime_lib:${LD_LIBRARY_PATH:-}"
"$librelane_python" -m librelane \
  --design-dir "$script_dir" \
  "$normalized_config" \
  --flow optimizing \
  --pdk-root "$librelane_pdk_root" \
  --run-tag "$run_tag" \
  --overwrite \
  --full

"$render_python" "$script_dir/tools/render_layout_from_def.py" \
  --design-dir "$script_dir" \
  --run-tag "$run_tag"
