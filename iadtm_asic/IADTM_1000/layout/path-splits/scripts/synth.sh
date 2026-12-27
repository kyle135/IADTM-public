#!/bin/bash
# synth.sh <checkout> : flat LibreLane synthesis of asic_top, as in the baseline
export PATH=/root/asic/nix-verilator/bin:$PATH
cd "$1/iadtm_asic/IADTM_1000" || exit 1
time make -o check-tools synthesize_design VERILATOR=verilator \
  LIBRELANE_PYTHON=/root/asic/bin/librelane-python LIBRELANE_PDK_ROOT=/root/asic/pdk/share/pdk \
  LIBRELANE_YOSYS_WRAPPER=/root/asic/bin/pyosys-wrapper LIBRELANE_PREPROCESS_YOSYS=/root/asic/bin/yosys-slang \
  LIBRELANE_OPENROAD=/root/asic/nix-openroad/bin/openroad SRAM_MACRO_LIBRARY=/root/asic/sramlib LIBRELANE_JOBS=1 \
  LIBRELANE_CONFIG_OVERRIDES="'SYNTH_STRATEGY=\"AREA\u00203\"' 'RUN_LINTER=false' 'ERROR_ON_SYNTH_CHECKS=false' $EXTRA"
echo SYNTHDONE $?
