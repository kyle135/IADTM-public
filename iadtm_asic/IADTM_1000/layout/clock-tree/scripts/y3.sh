cd /root/asic/pl; O=/root/asic/nix-openroad/bin/openroad; y=y3; export SDC=vc/cts.sdc; mkdir -p $y
while ! grep -q "^FLOW" /tmp/x3.log; do sleep 3; done
ln -sf ../x3/placed.odb $y/placed.odb
OUT=$y $O -exit -no_splash post4.tcl > $y/post.log 2>&1; echo POST $?
sed "s/c3/$y/g" dumpc3.tcl > $y/dump.tcl; sed "s/c3/$y/g" picc3.js > $y/pic.js; cp $SDC $y/fp.sdc; OUT=$y $O -exit -no_splash $y/dump.tcl > $y/dump.log 2>&1; node $y/pic.js; echo PIC
