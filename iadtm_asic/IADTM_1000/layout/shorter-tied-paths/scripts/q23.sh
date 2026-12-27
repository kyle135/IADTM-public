cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad
while ! grep -q "STEP timingrepaired" r22/log2; do sleep 3; done; sleep 25
cp r22/fp.sdc r23/; IN=r22/prt.odb OUT=r23 $O -exit -no_splash leg.tcl > r23/leg.log 2>&1; echo LEG $?
(sed 's/r16/r23/g' dump16.tcl > dump23.tcl; sed 's/r16/r23/g' pic16.js > pic23.js; OUT=r23 $O -exit -no_splash dump23.tcl > r23/dump.log 2>&1; node pic23.js; echo PIC) &
OUT=r23 $O -exit -no_splash post2.tcl > r23/post.log 2>&1; echo POST23; wait; echo Q23DONE
