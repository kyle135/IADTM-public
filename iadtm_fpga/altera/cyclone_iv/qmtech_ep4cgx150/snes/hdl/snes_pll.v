// Author: Kyle D. Gilsdorf
// 50 MHz to the SNES master clock: 50 x 189 / (10 x 44) = 21.47727 MHz, VCO 945 MHz.
// c1 is twice that (945 / 22 = 42.95455 MHz), in phase, for snes_cart_sdram.
`timescale 1 ps / 1 ps
module snes_pll (
    input  wire inclk0,
    output wire c0,
    output wire c1,
    output wire locked
);
    wire [4:0] w_clk;
    assign c0 = w_clk[0];
    assign c1 = w_clk[1];
    altpll altpll_component (
        .inclk ({1'b0, inclk0}), .clk (w_clk), .locked (locked), .activeclock (), .areset (1'b0),
        .clkbad (), .clkena ({6{1'b1}}), .clkloss (), .clkswitch (1'b0), .configupdate (1'b0),
        .enable0 (), .enable1 (), .extclk (), .extclkena ({4{1'b1}}), .fbin (1'b1), .fbmimicbidir (),
        .fbout (), .fref (), .icdrclk (), .pfdena (1'b1), .phasecounterselect ({4{1'b1}}),
        .phasedone (), .phasestep (1'b1), .phaseupdown (1'b1), .pllena (1'b1), .scanaclr (1'b0),
        .scanclk (1'b0), .scanclkena (1'b1), .scandata (1'b0), .scandataout (), .scandone (),
        .scanread (1'b0), .scanwrite (1'b0), .sclkout0 (), .sclkout1 (), .vcooverrange (),
        .vcounderrange ()
    );
    defparam
        altpll_component.bandwidth_type = "AUTO",
        altpll_component.clk0_divide_by = 440,
        altpll_component.clk0_duty_cycle = 50,
        altpll_component.clk0_multiply_by = 189,
        altpll_component.clk0_phase_shift = "0",
        altpll_component.clk1_divide_by = 220,
        altpll_component.clk1_duty_cycle = 50,
        altpll_component.clk1_multiply_by = 189,
        altpll_component.clk1_phase_shift = "0",
        altpll_component.compensate_clock = "CLK0",
        altpll_component.inclk0_input_frequency = 20000,
        altpll_component.intended_device_family = "Cyclone IV GX",
        altpll_component.lpm_type = "altpll",
        altpll_component.operation_mode = "NORMAL",
        altpll_component.pll_type = "AUTO",
        altpll_component.port_clk0 = "PORT_USED",
        altpll_component.port_clk1 = "PORT_USED",
        altpll_component.port_inclk0 = "PORT_USED",
        altpll_component.port_locked = "PORT_USED",
        altpll_component.width_clock = 5;
endmodule
