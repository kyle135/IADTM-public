//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sys_pll.v
//  Module:      sys_pll
//  Description:
//      The QMTECH EP4CGX150 board's system PLL: one Cyclone IV altpll from the 50 MHz
//      oscillator, VCO 50 x 2 = 100 MHz in NORMAL mode, compensating c0.
//
//        c0  100 MHz  (x2)
//        c1   50 MHz  (x1)
//        c2   25 MHz  (/2)   the CPU and APB clock
//
//      areset is active high (fpga_top drives it from KEY0). The instance keeps the
//      name altpll_component, which syn/fpga_top.sdc's generated clocks follow.
//      Simulation benches use hvl/sys_pll_model.sv in its place.
//  Date:        2026-12-17
//---------------------------------------------------------------------------------------
`timescale 1 ps / 1 ps
module sys_pll (
    input  wire areset,
    input  wire inclk0,
    output wire c0,
    output wire c1,
    output wire c2,
    output wire locked
);
    wire [4:0] w_clk;
    assign c0 = w_clk[0];
    assign c1 = w_clk[1];
    assign c2 = w_clk[2];

    altpll altpll_component (
        .inclk ({1'b0, inclk0}), .clk (w_clk), .locked (locked), .activeclock (),
        .areset (areset), .clkbad (), .clkena ({6{1'b1}}), .clkloss (), .clkswitch (1'b0),
        .configupdate (1'b0), .enable0 (), .enable1 (), .extclk (), .extclkena ({4{1'b1}}),
        .fbin (1'b1), .fbmimicbidir (), .fbout (), .fref (), .icdrclk (), .pfdena (1'b1),
        .phasecounterselect ({4{1'b1}}), .phasedone (), .phasestep (1'b1),
        .phaseupdown (1'b1), .pllena (1'b1), .scanaclr (1'b0), .scanclk (1'b0),
        .scanclkena (1'b1), .scandata (1'b0), .scandataout (), .scandone (),
        .scanread (1'b0), .scanwrite (1'b0), .sclkout0 (), .sclkout1 (),
        .vcooverrange (), .vcounderrange ()
    );
    defparam
        altpll_component.bandwidth_type         = "AUTO",
        altpll_component.clk0_multiply_by       = 2,
        altpll_component.clk0_divide_by         = 1,
        altpll_component.clk0_duty_cycle        = 50,
        altpll_component.clk0_phase_shift       = "0",
        altpll_component.clk1_multiply_by       = 1,
        altpll_component.clk1_divide_by         = 1,
        altpll_component.clk1_duty_cycle        = 50,
        altpll_component.clk1_phase_shift       = "0",
        altpll_component.clk2_multiply_by       = 1,
        altpll_component.clk2_divide_by         = 2,
        altpll_component.clk2_duty_cycle        = 50,
        altpll_component.clk2_phase_shift       = "0",
        altpll_component.compensate_clock       = "CLK0",
        altpll_component.inclk0_input_frequency = 20000,
        altpll_component.intended_device_family = "Cyclone IV GX",
        altpll_component.lpm_type               = "altpll",
        altpll_component.operation_mode         = "NORMAL",
        altpll_component.pll_type               = "AUTO",
        altpll_component.port_areset            = "PORT_USED",
        altpll_component.port_inclk0            = "PORT_USED",
        altpll_component.port_clk0              = "PORT_USED",
        altpll_component.port_clk1              = "PORT_USED",
        altpll_component.port_clk2              = "PORT_USED",
        altpll_component.port_locked            = "PORT_USED",
        altpll_component.self_reset_on_loss_lock = "OFF",
        altpll_component.width_clock            = 5;
endmodule
