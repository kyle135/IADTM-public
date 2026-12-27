# Author: Kyle D. Gilsdorf
# The PS1 (hdl/ps1_qk7_top.sv), besides the constraints every console image has.
#
# The PS1's clock (33.854 MHz, u_mmcm's CLKOUT1), the I2S's (22.569 MHz, CLKOUT2) and the
# scan-out's (25.156 MHz and DVI's five times it, u_mmcm_vid) meet only through synchronisers:
# the scan-out's display registers (PS1 to scan-out); with VRAM in DDR3 (FEAT-091),
# ps1_vram_ddr's dual-clock line buffer, its span requests and completions as fields held
# around a toggle that crosses through two flip-flops (they change at most once a line, and a
# completion takes a whole burst), its reset, and the late-line flag and toggle; the sample
# toggle and its held sample (PS1 to I2S); the pads to the volume and the scanlines; VSYNC for
# the LEDs.
set_clock_groups -asynchronous \
    -group [get_clocks -of_objects [get_pins u_clk/u_mmcm/CLKOUT1]] \
    -group [get_clocks -of_objects [get_pins u_clk/u_mmcm/CLKOUT2]] \
    -group [get_clocks -of_objects [get_pins { u_clk/u_mmcm_vid/CLKOUT1 u_clk/u_mmcm_vid/CLKOUT2 }]]

set_false_path -to [get_cells -hierarchical -filter { NAME =~ *r_port_err_s_reg[0]* || NAME =~ *r_fclk_sync_reg[0]* }]
