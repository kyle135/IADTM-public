# detailed routing in two stages; run again after a restart it takes up from the last stage saved
# (on a routed database the router passes over iterations 0 to 2 and goes on with 3)
cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad
while pgrep -f "no_splash drt.tcl" >/dev/null; do sleep 3; done
if [ ! -f d6/drt_0.odb ]; then FIRST=1 GUIDE=xs/route.guide IN=xs/placed.odb OUT=d6 ITER=0 $O -exit -no_splash drt.tcl > d6/log 2>&1; fi
cp d6/log d6/log_0; [ -f d6/drt_0.odb ] || { echo STAGE0 FAILED; exit 1; }
echo "STAGE 0 saved $(date -u +%T)"
[ -f d6/drt_64.odb ] || IN=d6/drt_0.odb OUT=d6 ITER=64 $O -exit -no_splash drt.tcl > d6/log 2>&1
[ -f d6/drt_64.odb ] && echo "ALLROUTED $(date -u +%T)" || echo STAGE64 FAILED
