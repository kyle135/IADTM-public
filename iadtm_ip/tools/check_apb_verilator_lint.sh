#!/usr/bin/env bash
# Author: Kyle D. Gilsdorf
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$repo_root"

if ! command -v verilator >/dev/null 2>&1; then
    echo "[FAIL] verilator not found in PATH"
    exit 1
fi

echo "[apb-lint] Verilator: $(command -v verilator)"

echo "[apb-lint] Linting apb_i2c"
verilator --lint-only -Wall -Wno-DECLFILENAME \
    --top-module apb_i2c \
    -Iiadtm_ip/units/apb/apb_i2c/inc \
    -Iiadtm_ip/units/peripheral/i2c/inc \
    iadtm_ip/units/apb/hdl/apb_hdl_pkg.sv \
    iadtm_ip/units/peripheral/i2c/hdl/i2c_master.sv \
    iadtm_ip/units/apb/apb_i2c/hdl/apb_i2c.sv

echo "[apb-lint] Linting peripheral i2c_master"
verilator --lint-only -Wall -Wno-DECLFILENAME \
    --top-module i2c_master \
    -Iiadtm_ip/units/peripheral/i2c/inc \
    iadtm_ip/units/peripheral/i2c/hdl/i2c_master.sv

echo "[apb-lint] Linting peripheral i2c_slave"
verilator --lint-only -Wall -Wno-DECLFILENAME \
    --top-module i2c_slave \
    -Iiadtm_ip/units/peripheral/i2c/inc \
    iadtm_ip/units/peripheral/i2c/hdl/i2c_slave.sv

echo "[apb-lint] Linting apb_sdram"
verilator --lint-only -Wall -Wno-DECLFILENAME \
    --top-module apb_sdram \
    -Iiadtm_ip/units/apb/apb_sdram/inc \
    -Iiadtm_ip/units/peripheral/sdram/inc \
    iadtm_ip/units/apb/hdl/apb_hdl_pkg.sv \
    iadtm_ip/units/peripheral/sdram/hdl/sdram_hy57v641620_controller.sv \
    iadtm_ip/units/apb/apb_sdram/hdl/apb_sdram.sv

for engine in sdram_256m16_controller sdram_512m16_controller; do
    # BURST_LEN:READ_BURSTS; 2:4 is the GX150's SDRAM #1 (chained line reads, FEAT-043)
    for cfg in 1:1 8:1 2:4; do
        burst_len=${cfg%%:*}; read_bursts=${cfg#*:}
        echo "[apb-lint] Linting peripheral ${engine} (BURST_LEN=${burst_len} READ_BURSTS=${read_bursts})"
        verilator --lint-only -Wall -Wno-DECLFILENAME \
            --top-module "${engine}" -GBURST_LEN="${burst_len}" -GREAD_BURSTS="${read_bursts}" \
            -Iiadtm_ip/units/peripheral/sdram/inc \
            "iadtm_ip/units/peripheral/sdram/hdl/${engine}.sv"
    done
done

# The 256m16/512m16 engines reset synchronously from the wrapper's reset, which the APB
# register file (and the SD_ASYNC reset synchronizer) flop asynchronously: SYNCASYNCNET.
for config in "-GSD_256M16=1'b1 -GBURST_LEN=4" "-GSD_512M16=1'b1 -GBURST_LEN=8 -GSD_ASYNC=1'b1" \
              "-GSD_512M16=1'b1 -GBURST_LEN=8 -GSD_ASYNC=1'b1 -GMEM_PORT=1'b1" \
              "-GSD_256M16=1'b1 -GBURST_LEN=1 -GMEM_PORT=1'b1"; do
    echo "[apb-lint] Linting apb_sdram (${config})"
    # shellcheck disable=SC2086
    verilator --lint-only -Wall -Wno-DECLFILENAME -Wno-SYNCASYNCNET \
        --top-module apb_sdram ${config} \
        -Iiadtm_ip/units/apb/apb_sdram/inc \
        -Iiadtm_ip/units/peripheral/sdram/inc \
        iadtm_ip/units/apb/hdl/apb_hdl_pkg.sv \
        iadtm_ip/units/peripheral/sdram/hdl/sdram_256m16_controller.sv \
        iadtm_ip/units/peripheral/sdram/hdl/sdram_512m16_controller.sv \
        iadtm_ip/units/apb/apb_sdram/hdl/apb_sdram.sv
done

echo "[apb-lint] Linting apb_sdcard"
verilator --lint-only -Wall -Wno-DECLFILENAME \
    --top-module apb_sdcard \
    -Iiadtm_ip/units/apb/apb_sdcard/inc \
    iadtm_ip/units/apb/apb_sdcard/hdl/sd_sdio_core.sv \
    iadtm_ip/units/apb/apb_sdcard/hdl/apb_sdcard.sv

echo "[apb-lint] PASSED"
