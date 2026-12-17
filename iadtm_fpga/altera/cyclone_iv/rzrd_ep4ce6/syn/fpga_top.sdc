# Author: Kyle D. Gilsdorf
# --- Primary clocks ---------------------------------------------------------
# Board oscillator entering the FPGA. -period is in ns; 20.000 ns = 50 MHz.
# Target the top-level input port with get_ports.
create_clock -name clk_50 -period 20.000 [get_ports i_clk]

# CPU clock: fpga_top divides clk_50 by two in r_cpu_clk_div (25 MHz). The 6502,
# SDRAM controller, APB bridge, and peripherals run on it; the boot ROM and the
# low-RAM read port stay on clk_50, so their reads must settle in half a CPU cycle.
create_generated_clock -name cpu_clk -source [get_ports {i_clk}] -divide_by 2 [get_keepers {r_cpu_clk_div}]

# --- Derived clocks ---------------------------------------------------------
# Auto-generate constrained clocks for every PLL output in the design. Call
# this AFTER all create_clock statements, so the PLL reference clocks exist.
derive_pll_clocks

# Model clock uncertainty (jitter, PLL, etc.). Include once, after the clocks.
derive_clock_uncertainty

# These board-facing ports are asynchronous or used only for observation, so
# they should not keep the internal CPU design flagged as unconstrained.
# set_false_path -from [get_ports {rst_n ckey[*] i2c_scl i2c_sda scl sda}]
# set_false_path -to [get_ports {leds[*] dig[*] seg[*] i2c_scl i2c_sda scl sda}]
