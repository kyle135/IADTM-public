#!/usr/bin/env bash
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

echo "[apb-lint] Linting apb_sdcard"
verilator --lint-only -Wall -Wno-DECLFILENAME \
    --top-module apb_sdcard \
    -Iiadtm_ip/units/apb/apb_sdcard/inc \
    iadtm_ip/units/apb/apb_sdcard/hdl/sd_sdio_core.sv \
    iadtm_ip/units/apb/apb_sdcard/hdl/apb_sdcard.sv

echo "[apb-lint] PASSED"
