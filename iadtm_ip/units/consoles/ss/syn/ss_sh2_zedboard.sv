//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_sh2_zedboard.sv
//  Module:      ss_sh2_zedboard
//  Description:
//      ZedBoard smoke test for hit_sh2 (FEAT-082, Gate 2): one SH-2 on the D7 clocking,
//      a 57.23 MHz fabric clock with i_ce every other clock (an SH-2 clock of 28.6 MHz),
//      running eight of the directed test programs from block RAM
//      (syn/ss_sh2_board_sys.sv). The LEDs show the results.
//
//      All switches off: turn mode. The programs run in turn, round after round, and LDn
//      lights while program n has passed every time it has run. All eight lit means all
//      pass; an LED that goes dark marks the program that failed.
//      SW3 on: single mode. Only the program SW2-SW0 selects runs, again and again. LD7
//      stays lit while every run has passed; LD6 lights once a run fails, and LD5-LD0
//      then hold that first failed run's status (the failing check's number; H'3F: it
//      never wrote STATUS).
//      BTNC, or any change of SW3-SW0, starts again from the first program.
//
//      Programs, LD0-LD7: branch, exceptions, muldiv, onchip_access, divu, wdt, bsc,
//      cache.
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_sh2_zedboard #(parameter string ROM_HEX = "ss_sh2_board_rom.hex") (
    input  wire          i_clk_100,             // 100 MHz GCLK
    input  wire          i_btn_c,               // BTNC: start again
    input  wire  [3:0]   i_sw,                  // SW3: single mode; SW2-SW0: program
    output logic [7:0]   o_led                  // LD7-LD0
);

    //-----------------------------------------------------------------------------------
    // Clock: 57.23 MHz from the 100 MHz GCLK (VCO 1137.5 MHz / 19.875)
    //-----------------------------------------------------------------------------------
    wire                 w_clk;
    wire                 w_locked;
`ifdef XILINX_VIVADO
    wire                 w_fb, w_clk_unbuf;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 10.0   ),
        .CLKFBOUT_MULT_F  ( 11.375 ),           // VCO 1137.5 MHz
        .DIVCLK_DIVIDE    ( 1      ),
        .CLKOUT0_DIVIDE_F ( 19.875 )            // 57.233 MHz
    ) u_mmcm (
        .CLKIN1   ( i_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_clk_unbuf ), .LOCKED   ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (),
        .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg ( .I ( w_clk_unbuf ), .O ( w_clk ) );
`else
    // Outside Vivado the input clock passes through, so the file lints and elaborates.
    assign w_clk    = i_clk_100;
    assign w_locked = 1'b1;
`endif

    //-----------------------------------------------------------------------------------
    // Inputs, reset and i_ce
    //-----------------------------------------------------------------------------------
    // Power-up values: the FPGA loads them with the bitstream.
    /* verilator lint_off PROCASSINIT */
    logic [1:0]          r_btn_s = '0;
    logic [1:0][3:0]     r_sw_s  = '0;
    logic [3:0]          r_sw_q  = '0;
    logic [7:0]          r_hold  = '1;          // reset held for 255 clocks
    logic                r_rst_n = 1'b0;
    logic                r_ce    = 1'b0;
    /* verilator lint_on PROCASSINIT */

    always_ff @(posedge w_clk) begin
        r_btn_s <= {r_btn_s[0], i_btn_c};
        r_sw_s  <= {r_sw_s[0], i_sw};
        r_sw_q  <= r_sw_s[1];
        if (!w_locked || r_btn_s[1] || r_sw_q != r_sw_s[1]) begin
            r_hold  <= '1;
            r_rst_n <= 1'b0;
        end else if (r_hold != 8'd0) begin
            r_hold  <= r_hold - 8'd1;
        end else begin
            r_rst_n <= 1'b1;
        end
        r_ce <= !r_ce;                          // D7: the SH-2 clock, every other clock
    end

    //-----------------------------------------------------------------------------------
    // The system
    //-----------------------------------------------------------------------------------
    logic [7:0]          w_led;
    logic [7:0]          w_passed;
    logic [31:0]         w_sweeps;

    ss_sh2_board_sys #(.ROM_HEX(ROM_HEX)) u_sys (
        .i_clk    ( w_clk        ),
        .i_ce     ( r_ce         ),
        .i_rst_n  ( r_rst_n      ),
        .i_single ( r_sw_q[3]    ),
        .i_sel    ( r_sw_q[2:0]  ),
        .o_led    ( w_led        ),
        .o_passed ( w_passed     ),
        .o_sweeps ( w_sweeps     ));

    always_ff @(posedge w_clk) o_led <= w_led;

    wire unused = &{1'b0, w_passed, w_sweeps};
endmodule
`default_nettype wire
