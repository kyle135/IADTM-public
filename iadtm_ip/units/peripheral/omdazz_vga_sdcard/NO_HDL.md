# No HDL in This Unit

This unit documents an add-on board, the OMDAZZ VGA & SD Card module, and has no
reusable RTL. Its only SystemVerilog is the board-specific pin-coupling scan image in
[`syn/rzrd_pin_scan/`](syn/rzrd_pin_scan/), which is built with Quartus for the RZRD
EP4CE6 board and uses the Intel `altsource_probe` primitive. A VGA or SD controller for
the module belongs in the shared [`display/vga`](../../display/vga/) and
[`apb/apb_sdcard`](../../apb/apb_sdcard/) units.
