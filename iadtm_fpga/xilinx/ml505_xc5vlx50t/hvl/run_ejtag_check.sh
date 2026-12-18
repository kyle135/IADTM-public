#!/bin/bash
# Author: Kyle D. Gilsdorf
# run_ejtag_check.sh SIM [OPENOCD]: the ML505 EJTAG tunnel bench SIM (ml505_ejtag_tunnel_tb)
# with host/ejtag_bridge.py between it and OpenOCD, which runs the mips32_1 core's OpenOCD
# checks (FEAT-086). Logs go to the current directory. Exit 0 only when every check passes.
set -u
SIM=$1
OPENOCD=${2:-/NAS/tools/openocd/0.12.0/bin/openocd}
HERE=$(cd "$(dirname "$0")" && pwd)
OCD=$HERE/../../../../iadtm_ip/units/cpu/mips32_1/hvl/ocd
if [ ! -x "$OPENOCD" ]; then echo "[ejtag_check] OpenOCD not found at $OPENOCD" >&2; exit 2; fi
free_port() { python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }
SCAN_PORT=$(free_port)
OCD_PORT=$(free_port)
"$SIM" +port=$SCAN_PORT > ejtag_sim.log 2>&1 &
SIM_PID=$!
for i in $(seq 50); do grep -q listening ejtag_sim.log 2>/dev/null && break; sleep 0.1; done
python3 "$HERE/../host/ejtag_bridge.py" --port $OCD_PORT --sim 127.0.0.1:$SCAN_PORT > ejtag_bridge.log 2>&1 &
BR_PID=$!
for i in $(seq 100); do grep -q remote_bitbang ejtag_bridge.log 2>/dev/null && break; sleep 0.1; done
OCD_PORT=$OCD_PORT OCD_ENDIAN=little timeout 1800 "$OPENOCD" -c "gdb_port disabled; telnet_port disabled; tcl_port disabled" -f "$OCD/mips32_1.cfg" -f "$OCD/ocd_check.tcl" > ejtag_ocd.log 2>&1
RC=$?
grep -E '^\[(PASS|FAIL)\]|^\[ocd_check\]|^Error' ejtag_ocd.log
for i in $(seq 100); do kill -0 $BR_PID 2>/dev/null || break; sleep 0.1; done
kill -0 $BR_PID 2>/dev/null && kill $BR_PID
for i in $(seq 50); do kill -0 $SIM_PID 2>/dev/null || break; sleep 0.1; done
kill -0 $SIM_PID 2>/dev/null && kill $SIM_PID
tail -1 ejtag_bridge.log
tail -1 ejtag_sim.log
if [ $RC -eq 0 ] && grep -q '^\[ocd_check\] [0-9]* passed, 0 failed' ejtag_ocd.log; then exit 0; fi
echo "[ejtag_check] FAILED (openocd rc=$RC)" >&2
exit 1
