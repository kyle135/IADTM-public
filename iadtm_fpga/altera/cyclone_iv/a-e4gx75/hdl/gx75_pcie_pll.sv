//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        gx75_pcie_pll.sv
//  Module:      gx75_pcie_pll
//  Description:
//      PLL for the PCIe hard IP's side clocks and the CPU, from the 25 MHz
//      oscillator:
//      c0 = 50 MHz   (GXB calibration block and reconfiguration clock)
//      c1 = 125 MHz  (fixedclk_serdes)
//      c2 = 25 MHz   (mips32_1x1; 12.5 MHz until BUG-060 made CVT.W.S/CVT.S.W
//                    multi-cycle: their one-cycle path was about 58.6 ns)
//      Same outputs as Altera's c4gx_gen1x4 example (gpll.v), which used a
//      50 MHz input.
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module gx75_pcie_pll
(   input  wire i_clk_25m,                      // 25 MHz reference
    input  wire i_areset,                       // Asynchronous reset (active high)
    output wire o_clk_50m,                      // 50 MHz
    output wire o_clk_125m,                     // 125 MHz
    output wire o_clk_cpu,                      // 25 MHz (CPU)
    output wire o_locked                        // PLL locked
);

    wire [4:0] w_clk;

    altpll
    #(  .bandwidth_type          ( "AUTO"           ),
        .clk0_divide_by          ( 1                ),
        .clk0_duty_cycle         ( 50               ),
        .clk0_multiply_by        ( 2                ),
        .clk0_phase_shift        ( "0"              ),
        .clk1_divide_by          ( 1                ),
        .clk1_duty_cycle         ( 50               ),
        .clk1_multiply_by        ( 5                ),
        .clk1_phase_shift        ( "0"              ),
        .clk2_divide_by          ( 1                ),
        .clk2_duty_cycle         ( 50               ),
        .clk2_multiply_by        ( 1                ),
        .clk2_phase_shift        ( "0"              ),
        .compensate_clock        ( "CLK0"           ),
        .inclk0_input_frequency  ( 40000            ),
        .intended_device_family  ( "Cyclone IV GX"  ),
        .lpm_type                ( "altpll"         ),
        .operation_mode          ( "NORMAL"         ),
        .pll_type                ( "AUTO"           ),
        .port_areset             ( "PORT_USED"      ),
        .port_inclk0             ( "PORT_USED"      ),
        .port_locked             ( "PORT_USED"      ),
        .port_clk0               ( "PORT_USED"      ),
        .port_clk1               ( "PORT_USED"      ),
        .port_clk2               ( "PORT_USED"      ),
        .port_clk3               ( "PORT_UNUSED"    ),
        .port_clk4               ( "PORT_UNUSED"    ),
        .width_clock             ( 5                ))
    u_pll
    (   .inclk  ( {1'b0, i_clk_25m} ),
        .areset ( i_areset          ),
        .clk    ( w_clk             ),
        .locked ( o_locked          ));

    assign o_clk_50m  = w_clk[0];
    assign o_clk_125m = w_clk[1];
    assign o_clk_cpu  = w_clk[2];

endmodule : gx75_pcie_pll
`default_nettype wire
