# detailed routing in two stages; run again after a restart it takes up from the last stage saved
# (on a routed database the router passes over iterations 0 to 2 and goes on with 3)
cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad
while pgrep -f "no_splash flow9.tcl" >/dev/null; do sleep 3; done
if [ ! -f d7/drt_0.odb ]; then FIRST=1 GUIDE=xu/route.guide IN=xu/placed.odb OUT=d7 ITER=0 $O -exit -no_splash drt.tcl > d7/log 2>&1; fi
cp d7/log d7/log_0; [ -f d7/drt_0.odb ] || { echo STAGE0 FAILED; exit 1; }
echo "STAGE 0 saved $(date -u +%T)"
[ -f d7/drt_64.odb ] || IN=d7/drt_0.odb OUT=d7 ITER=64 $O -exit -no_splash drt.tcl > d7/log 2>&1
[ -f d7/drt_64.odb ] && echo "ALLROUTED $(date -u +%T)" || echo STAGE64 FAILED
