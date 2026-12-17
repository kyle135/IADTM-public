#!/bin/bash
# Author: Kyle D. Gilsdorf
# run_ocd_check.sh SIM [OPENOCD [ENDIAN]]: run the Verilator bench SIM (mips32_1_ocd_tb) with
# a free TCP port and drive it with OpenOCD through ocd_check.tcl (FEAT-086 11d). ENDIAN is
# little (default) or big, as the bench was built. Exit 0 only when every check passes.
set -u
SIM=$1
OPENOCD=${2:-/NAS/tools/openocd/0.12.0/bin/openocd}
export OCD_ENDIAN=${3:-little}
LOG=ocd_check_$OCD_ENDIAN
HERE=$(cd "$(dirname "$0")" && pwd)
if [ ! -x "$OPENOCD" ]; then echo "[ocd_check] OpenOCD not found at $OPENOCD" >&2; exit 2; fi
PORT=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
"$SIM" +port=$PORT > ${LOG}_sim.log 2>&1 &
SIM_PID=$!
for i in $(seq 50); do grep -q listening ${LOG}_sim.log 2>/dev/null && break; sleep 0.1; done
OCD_PORT=$PORT timeout 900 "$OPENOCD" -f "$HERE/mips32_1.cfg" -f "$HERE/ocd_check.tcl" > $LOG.log 2>&1
RC=$?
grep -E '^\[(PASS|FAIL)\]|^\[ocd_check\]|^Error' $LOG.log | sed "s/^/$OCD_ENDIAN /"
for i in $(seq 50); do kill -0 $SIM_PID 2>/dev/null || break; sleep 0.1; done
kill -0 $SIM_PID 2>/dev/null && kill $SIM_PID
tail -1 ${LOG}_sim.log
if [ $RC -eq 0 ] && grep -q '^\[ocd_check\] [0-9]* passed, 0 failed' $LOG.log; then exit 0; fi
echo "[ocd_check] FAILED (openocd rc=$RC)" >&2
exit 1
