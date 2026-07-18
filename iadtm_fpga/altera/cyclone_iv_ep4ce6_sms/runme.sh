../../inc/openocd-usb-path 5-2.4 \
  -f interface/altera-usb-blaster.cfg \
  -c "jtag newtap ep4ce6 tap -irlen 10 -expected-id 0x020f10dd -ignore-version" \
  -c "init" \
  -c "scan_chain" \
  -c "shutdown"
