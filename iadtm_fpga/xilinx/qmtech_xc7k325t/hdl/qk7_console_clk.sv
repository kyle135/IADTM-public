//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_console_clk.sv
//  Module:      qk7_console_clk
//  Description:
//      A console's clock from the 50 MHz oscillator: 50 x MULT / DIV / OUT_DIV MHz, with
//      MULT and OUT_DIV in steps of 0.125 and the VCO (50 x MULT / DIV) in 600-1200 MHz.
//      The pin reaches one MMCM directly and qk7_clk_rst has it, so this one is fed
//      through a global buffer. Outside Vivado: a clock of SIM_HALF_NS a half.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
module qk7_console_clk
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter real        MULT        = 20.0,
    parameter int         DIV         = 1,
    parameter real        OUT_DIV     = 20.0,
    parameter real        SIM_HALF_NS = 10.0
)
(   input  wire           i_clk_50,             // 50 MHz oscillator (F22)
    output wire           o_clk,                // [CLK] The console's (BUFG)
    output wire           o_locked
);

`ifdef XILINX_VIVADO
    wire                  w_clk_50, w_fb, w_clk_unbuf;
    BUFG u_bufg_50 ( .I ( i_clk_50 ), .O ( w_clk_50 ) );
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 20.0    ),
        .DIVCLK_DIVIDE    ( DIV     ),
        .CLKFBOUT_MULT_F  ( MULT    ),
        .CLKOUT0_DIVIDE_F ( OUT_DIV )
    ) u_mmcm (
        .CLKIN1   ( w_clk_50    ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_clk_unbuf ), .LOCKED   ( o_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (),
        .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg ( .I ( w_clk_unbuf ), .O ( o_clk ) );
`else
    logic                 r_c = 1'b0;           // Behavioural clock for simulation
    always #(SIM_HALF_NS) r_c = ~r_c;
    assign o_clk    = r_c;
    assign o_locked = 1'b1;
    wire                  w_unused_ok = i_clk_50;
`endif

endmodule : qk7_console_clk
`default_nettype wire
