../../../../xilinx/inc/openocd-usb-path 3-2.3 \
  -f interface/altera-usb-blaster.cfg \
  -c "jtag newtap ep4ce6 tap -irlen 10 -ircapture 0x155 -irmask 0x3ff -expected-id 0x020f10dd -ignore-version" \
  -c "init" \
  -c "scan_chain" \
  -c "shutdown"
