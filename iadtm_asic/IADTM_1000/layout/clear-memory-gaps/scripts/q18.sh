cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad
IN=r16/prt.odb OUT=r18 $O -exit -no_splash leg.tcl > r18/leg.log 2>&1; echo LEG
(sed 's/r16/r18/g' dump16.tcl > dump18.tcl; sed 's/r16/r18/g' pic16.js > pic18.js; OUT=r18 $O -exit -no_splash dump18.tcl > r18/dump.log 2>&1; node pic18.js; echo PIC) &
OUT=r18 $O -exit -no_splash post2.tcl > r18/post.log 2>&1; echo POST18; wait
