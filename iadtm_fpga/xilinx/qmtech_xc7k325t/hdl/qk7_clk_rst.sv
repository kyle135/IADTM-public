//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_clk_rst.sv
//  Module:      qk7_clk_rst
//  Description:
//      Clocks and reset for the QMTECH XC7K325T development board. The 50 MHz oscillator
//      (F22) feeds an MMCME2_BASE (VCO 1000 MHz) that makes a 25 MHz system clock, the
//      200 MHz clock the DDR3 controller takes as its input and reference clock, and a
//      clock for the memory port's console side, 1000 MHz / APP_DIVIDE (57.14 MHz by
//      default, near the Saturn's 57.23; an image that has no use for it loses it). The
//      reset releases four 25 MHz clocks after the MMCM locks. Under XILINX_VIVADO the
//      MMCM is the real primitive; any other tool gets a behavioural model (25 MHz by
//      division, the 50 MHz input in place of the other two), so the benches need no unisim
//      library.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module qk7_clk_rst
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter real        APP_DIVIDE = 17.5     // o_clk_app, in steps of 0.125 (2 to 128)
)  (//------------------------------------------//---------------------------------------
    // Board input                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_50,             // 50 MHz oscillator (F22)
    //------------------------------------------//---------------------------------------
    // Generated clocks and reset               // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_clk_25,             // 25 MHz system clock (BUFG)
    output wire           o_clk_200,            // 200 MHz for the DDR3 controller (BUFG)
    output wire           o_clk_app,            // 1000 MHz / APP_DIVIDE (BUFG)
    output wire           o_clk_125,            // 125 MHz: DVI's bit clock for o_clk_25 (BUFG)
    output wire           o_locked,             // MMCM locked
    output wire           o_rst_n               // Active-low reset, released on o_clk_25
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int RST_STAGES = 4;              // Reset-release synchroniser depth

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire                  w_clk_25;             // System clock
    wire                  w_locked;             // MMCM lock
    (* ASYNC_REG = "TRUE" *)
    logic [RST_STAGES-1:0] r_rst_sync;          // Reset-release shift register

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_clk_25 = w_clk_25;
    assign o_locked = w_locked;
    assign o_rst_n  = r_rst_sync[RST_STAGES-1];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // async reset: reset synchroniser (CODING_STANDARDS.md section 11). It asserts as
    // soon as the MMCM loses lock and releases on the 25 MHz clock; everything
    // downstream uses the synchronous o_rst_n.
    always_ff @(posedge w_clk_25, negedge w_locked) begin : RST_SYNC
        if (!w_locked) r_rst_sync <= '0;
        else           r_rst_sync <= {r_rst_sync[RST_STAGES-2:0], 1'b1};
    end : RST_SYNC

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
`ifdef XILINX_VIVADO
    wire                  w_clk_fb;             // MMCM feedback (internal, no deskew)
    wire                  w_clk_25_unbuf;       // CLKOUT1 before the global buffer
    wire                  w_clk_200_unbuf;      // CLKOUT2 before the global buffer
    wire                  w_clk_125_unbuf;      // CLKOUT3 before the global buffer
    wire                  w_clk_app_unbuf;      // CLKOUT0, the one that divides by fractions

    // 50 MHz x 20 = 1000 MHz VCO (600-1200 MHz for speed grade -1, DS182).
    MMCME2_BASE
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .BANDWIDTH          ( "OPTIMIZED"       ), // Loop bandwidth
        .CLKIN1_PERIOD      ( 20.000            ), // 50 MHz input (ns)
        .DIVCLK_DIVIDE      ( 1                 ), // Input divider
        .CLKFBOUT_MULT_F    ( 20.000            ), // VCO = 1000 MHz
        .CLKOUT0_DIVIDE_F   ( APP_DIVIDE        ), // o_clk_app
        .CLKOUT1_DIVIDE     ( 40                ), // 25 MHz
        .CLKOUT2_DIVIDE     ( 5                 ), // 200 MHz
        .CLKOUT3_DIVIDE     ( 8                 ), // 125 MHz
        .STARTUP_WAIT       ( "FALSE"           )) // Do not hold configuration DONE
    u_mmcm                                         //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks, control and status              // Direction, width, description
        //-----------------------------------------//------------------------------------
        .CLKIN1             ( i_clk_50          ), // [I][1] 50 MHz reference
        .CLKFBIN            ( w_clk_fb          ), // [I][1] Feedback in
        .CLKFBOUT           ( w_clk_fb          ), // [O][1] Feedback out
        .CLKFBOUTB          (                   ), // [O][1] Unused
        .CLKOUT0            ( w_clk_app_unbuf   ), // [O][1] The console side's
        .CLKOUT0B           (                   ), // [O][1] Unused
        .CLKOUT1            ( w_clk_25_unbuf    ), // [O][1] 25 MHz
        .CLKOUT1B           (                   ), // [O][1] Unused
        .CLKOUT2            ( w_clk_200_unbuf   ), // [O][1] 200 MHz
        .CLKOUT2B           (                   ), // [O][1] Unused
        .CLKOUT3            ( w_clk_125_unbuf   ), // [O][1] 125 MHz
        .CLKOUT3B           (                   ), // [O][1] Unused
        .CLKOUT4            (                   ), // [O][1] Unused
        .CLKOUT5            (                   ), // [O][1] Unused
        .CLKOUT6            (                   ), // [O][1] Unused
        .LOCKED             ( w_locked          ), // [O][1] Lock indicator
        .PWRDWN             ( 1'b0              ), // [I][1] Never powered down
        .RST                ( 1'b0              )); // [I][1] Free-running from configuration

    BUFG u_bufg_25  (.I(w_clk_25_unbuf),  .O(w_clk_25));
    BUFG u_bufg_200 (.I(w_clk_200_unbuf), .O(o_clk_200));
    BUFG u_bufg_125 (.I(w_clk_125_unbuf), .O(o_clk_125));
    BUFG u_bufg_app (.I(w_clk_app_unbuf), .O(o_clk_app));
`else
    // Behavioural model for simulation only (never synthesised: Vivado always defines
    // XILINX_VIVADO through the tcl scripts). Divide by 2, lock after 16 clocks.
    logic                 r_sim_div  = 1'b0;    // 50 MHz -> 25 MHz divider
    logic [3:0]           r_sim_lock = 4'd0;    // Lock delay counter

    always @(posedge i_clk_50) r_sim_div <= ~r_sim_div;

    assign w_clk_25  = r_sim_div;
    assign o_clk_200 = i_clk_50;
    assign o_clk_app = i_clk_50;
    assign o_clk_125 = i_clk_50;                // Not five times 25 MHz here: no DVI in a top's bench

    always @(posedge w_clk_25) if (r_sim_lock != 4'hF) r_sim_lock <= r_sim_lock + 4'd1;

    assign w_locked = (r_sim_lock == 4'hF);
`endif

endmodule : qk7_clk_rst
`default_nettype wire
