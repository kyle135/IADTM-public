# qx.sh cts-dir n : flow4 in x$n, then a fresh route and the picture in y$n
cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad; v=$1; x=x$2; y=y$2; mkdir -p $x $y; export SDC=$v/cts.sdc
( while ! grep -q "STEP timingrepaired" $x/log2 2>/dev/null; do sleep 3; done; sleep 25
IN=$x/prt.odb OUT=$y $O -exit -no_splash leg.tcl > $y/leg.log 2>&1; echo LEG $?
OUT=$y $O -exit -no_splash post4.tcl > $y/post.log 2>&1; echo POST
sed "s/c3/$y/g" dumpc3.tcl > $y/dump.tcl; sed "s/c3/$y/g" picc3.js > $y/pic.js; cp $SDC $y/fp.sdc; OUT=$y $O -exit -no_splash $y/dump.tcl > $y/dump.log 2>&1; node $y/pic.js; echo PIC ) &
IN=$v/cts.odb PLACE=1 OUT=$x $O -exit -no_splash flow4.tcl > $x/log2 2>&1; echo FLOW $?; wait; echo DONEX
