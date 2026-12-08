//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        zedboard_clk_rst.sv
//  Module:      zedboard_clk_rst
//  Description:
//      Clock and reset for the ZedBoard PL shell. The 100 MHz GCLK oscillator (Y9)
//      feeds an MMCME2_BASE that makes the 25 MHz pixel/system clock (VCO 1000 MHz,
//      CLKOUT0 / 40). The reset releases four pixel clocks after the MMCM locks and
//      BTNC is released. Under XILINX_VIVADO the MMCM is the real primitive; any
//      other tool (Verilator, Icarus) gets a behavioural divide-by-4 and lock delay,
//      so the bench needs no unisim library.
//
//  Date:        2026-12-03
//---------------------------------------------------------------------------------------
`default_nettype none
module zedboard_clk_rst
(   //------------------------------------------//---------------------------------------
    // Board inputs                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK oscillator (Y9)
    input  wire           i_rst_btn,            // Reset request, active high (BTNC)
    //------------------------------------------//---------------------------------------
    // Generated clock and reset                // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_clk_pix,            // 25 MHz pixel/system clock (BUFG)
    output wire           o_locked,             // MMCM locked
    output wire           o_rst_n               // Active-low reset, released on o_clk_pix
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int RST_STAGES = 4;              // Reset-release synchroniser depth

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire                  w_clk_pix;            // Pixel clock
    wire                  w_locked;             // MMCM lock
    wire                  w_rst_async_n;        // Asynchronous reset request
    (* ASYNC_REG = "TRUE" *)
    logic [RST_STAGES-1:0] r_rst_sync;          // Reset-release shift register

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_rst_async_n = w_locked & ~i_rst_btn;
    assign o_clk_pix     = w_clk_pix;
    assign o_locked      = w_locked;
    assign o_rst_n       = r_rst_sync[RST_STAGES-1];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // async reset: reset synchroniser (CODING_STANDARDS.md section 11). It asserts as
    // soon as BTNC is pressed or the MMCM loses lock, and releases on the pixel clock;
    // everything downstream uses the synchronous o_rst_n.
    always_ff @(posedge w_clk_pix, negedge w_rst_async_n) begin : RST_SYNC
        if (!w_rst_async_n) r_rst_sync <= '0;
        else                r_rst_sync <= {r_rst_sync[RST_STAGES-2:0], 1'b1};
    end : RST_SYNC

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
`ifdef XILINX_VIVADO
    wire                  w_clk_fb;             // MMCM feedback (internal, no deskew)
    wire                  w_clk_pix_unbuf;      // CLKOUT0 before the global buffer

    // 100 MHz x 10 / 1 = 1000 MHz VCO (600-1200 MHz for speed grade -1, DS187);
    // CLKOUT0 = 1000 / 40 = 25 MHz. The pixel clock drives no source-synchronous
    // I/O, so the feedback loop needs no BUFG.
    MMCME2_BASE
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .BANDWIDTH          ( "OPTIMIZED"       ), // Loop bandwidth
        .CLKIN1_PERIOD      ( 10.000            ), // 100 MHz input (ns)
        .DIVCLK_DIVIDE      ( 1                 ), // Input divider
        .CLKFBOUT_MULT_F    ( 10.000            ), // VCO = 1000 MHz
        .CLKFBOUT_PHASE     ( 0.000             ), // Feedback phase
        .CLKOUT0_DIVIDE_F   ( 40.000            ), // 25 MHz pixel clock
        .CLKOUT0_DUTY_CYCLE ( 0.500             ), // 50 % duty cycle
        .CLKOUT0_PHASE      ( 0.000             ), // No phase shift
        .STARTUP_WAIT       ( "FALSE"           )) // Do not hold configuration DONE
    u_mmcm                                         //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks                                  // Direction, width, description
        //-----------------------------------------//------------------------------------
        .CLKIN1             ( i_clk_100         ), // [I][1] 100 MHz reference
        .CLKFBIN            ( w_clk_fb          ), // [I][1] Feedback in
        .CLKFBOUT           ( w_clk_fb          ), // [O][1] Feedback out
        .CLKFBOUTB          (                   ), // [O][1] Unused
        .CLKOUT0            ( w_clk_pix_unbuf   ), // [O][1] 25 MHz
        .CLKOUT0B           (                   ), // [O][1] Unused
        .CLKOUT1            (                   ), // [O][1] Unused
        .CLKOUT1B           (                   ), // [O][1] Unused
        .CLKOUT2            (                   ), // [O][1] Unused
        .CLKOUT2B           (                   ), // [O][1] Unused
        .CLKOUT3            (                   ), // [O][1] Unused
        .CLKOUT3B           (                   ), // [O][1] Unused
        .CLKOUT4            (                   ), // [O][1] Unused
        .CLKOUT5            (                   ), // [O][1] Unused
        .CLKOUT6            (                   ), // [O][1] Unused
        //-----------------------------------------//------------------------------------
        // Control and status                      // Direction, width, description
        //-----------------------------------------//------------------------------------
        .LOCKED             ( w_locked          ), // [O][1] Lock indicator
        .PWRDWN             ( 1'b0              ), // [I][1] Never powered down
        .RST                ( 1'b0              )); // [I][1] Free-running from configuration

    BUFG u_bufg_pix
    (   //-----------------------------------------//------------------------------------
        // Global buffer                           // Direction, width, description
        //-----------------------------------------//------------------------------------
        .I                  ( w_clk_pix_unbuf   ), // [I][1] MMCM CLKOUT0
        .O                  ( w_clk_pix         )); // [O][1] Pixel clock on the global network
`else
    // Behavioural model for simulation only (never synthesised: Vivado always defines
    // XILINX_VIVADO through the tcl scripts). Divide by 4, lock after 16 pixel clocks.
    logic [1:0]           r_sim_div  = 2'd0;    // 100 MHz -> 25 MHz divider
    logic [3:0]           r_sim_lock = 4'd0;    // Lock delay counter

    always @(posedge i_clk_100) r_sim_div <= r_sim_div + 2'd1;

    assign w_clk_pix = r_sim_div[1];

    always @(posedge w_clk_pix) if (r_sim_lock != 4'hF) r_sim_lock <= r_sim_lock + 4'd1;

    assign w_locked = (r_sim_lock == 4'hF);
`endif

endmodule : zedboard_clk_rst
`default_nettype wire
