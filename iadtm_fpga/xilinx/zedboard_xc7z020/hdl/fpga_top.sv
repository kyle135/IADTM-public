//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        fpga_top.sv
//  Module:      fpga_top
//  Description:
//      PL-only board shell for the Avnet/Digilent ZedBoard (Zynq-7000 XC7Z020). The
//      processing system is not instantiated: the design runs from the 100 MHz GCLK
//      oscillator, through an MMCM, at 25 MHz. LD7 blinks at 1 Hz; LD6-LD0 mirror
//      SW6-SW0, with BTNU/BTND/BTNL/BTNR inverting LD3/LD2/LD1/LD0 while held; BTNC
//      is reset. The VGA port shows 640 x 480 at 60 Hz (25.000 MHz pixel clock, 0.7 %
//      under the 25.175 MHz nominal); SW7-SW6 pick the test pattern and SW5-SW0 set
//      the solid colour (see zedboard_vga_pattern).
//
//  Date:        2026-12-03
//---------------------------------------------------------------------------------------
`default_nettype none
module fpga_top
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer     DEBOUNCE_TICKS  = 250_000,    // 10 ms at 25 MHz
    parameter integer     HEARTBEAT_TICKS = 12_500_000  // LD7 toggle period: 0.5 s at 25 MHz
)  (//------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK oscillator (Y9)
    input  wire           i_btn_c,              // BTNC: reset, active high
    //------------------------------------------//---------------------------------------
    // User inputs                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [3:0]    i_btn,                // {BTNU, BTND, BTNL, BTNR}, active high
    input  wire  [7:0]    i_sw,                 // SW7-SW0 slide switches
    //------------------------------------------//---------------------------------------
    // User LEDs                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [7:0]    o_led,                // LD7-LD0, active high
    //------------------------------------------//---------------------------------------
    // VGA (4:4:4 resistor ladder)              // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [3:0]    o_vga_r,              // Red   (VGA-R4 = MSB)
    output logic [3:0]    o_vga_g,              // Green (VGA-G4 = MSB)
    output logic [3:0]    o_vga_b,              // Blue  (VGA-B4 = MSB)
    output logic          o_vga_hs,             // Horizontal sync, active low
    output logic          o_vga_vs              // Vertical sync, active low
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Clock and reset                          //---------------------------------------
    wire                  w_clk_pix;            // 25 MHz pixel/system clock
    wire                  w_rst_n;              // Synchronous active-low reset
    // Debounced inputs                         //---------------------------------------
    wire  [7:0]           w_sw;                 // Debounced switches
    wire  [3:0]           w_btn;                // Debounced buttons
    // Heartbeat                                //---------------------------------------
    logic [31:0]          r_hb_count;           // Heartbeat divider
    logic                 r_hb;                 // Heartbeat level (LD7)
    // VGA timing                               //---------------------------------------
    wire  [10:0]          w_h_count;            // Pixel within the line
    wire  [10:0]          w_v_count;            // Line within the frame
    wire                  w_h_sync;             // Horizontal sync (active low)
    wire                  w_v_sync;             // Vertical sync (active low)
    wire                  w_active;             // Active video
    wire  [3:0]           w_pat_r;              // Pattern red (registered)
    wire  [3:0]           w_pat_g;              // Pattern green (registered)
    wire  [3:0]           w_pat_b;              // Pattern blue (registered)

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_vga_r = w_pat_r;
    assign o_vga_g = w_pat_g;
    assign o_vga_b = w_pat_b;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge w_clk_pix) begin : HEARTBEAT
        if (!w_rst_n) begin
            r_hb_count <= 32'd0;
            r_hb       <= 1'b0;
        end
        else if (r_hb_count >= 32'(HEARTBEAT_TICKS - 1)) begin
            r_hb_count <= 32'd0;
            r_hb       <= ~r_hb;
        end
        else begin
            r_hb_count <= r_hb_count + 32'd1;
        end
    end : HEARTBEAT

    always_ff @(posedge w_clk_pix) begin : LED_REG
        if (!w_rst_n) o_led <= 8'h00;
        else          o_led <= {r_hb, w_sw[6:0] ^ {3'b000, w_btn}};
    end : LED_REG

    // The pattern generator registers its colour one clock after the raster position;
    // registering the syncs here keeps them aligned with it.
    always_ff @(posedge w_clk_pix) begin : SYNC_REG
        if (!w_rst_n) begin
            o_vga_hs <= 1'b1;
            o_vga_vs <= 1'b1;
        end
        else begin
            o_vga_hs <= w_h_sync;
            o_vga_vs <= w_v_sync;
        end
    end : SYNC_REG

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    zedboard_clk_rst u_clk_rst
    (   //-----------------------------------------//------------------------------------
        // Board inputs                            // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk_100          ( i_clk_100         ), // [I][1] 100 MHz GCLK
        .i_rst_btn          ( i_btn_c           ), // [I][1] BTNC reset request
        //-----------------------------------------//------------------------------------
        // Generated clock and reset               // Direction, width, description
        //-----------------------------------------//------------------------------------
        .o_clk_pix          ( w_clk_pix         ), // [O][1] 25 MHz
        .o_locked           (                   ), // [O][1] Folded into o_rst_n
        .o_rst_n            ( w_rst_n           )); // [O][1] Synchronous reset

    genvar gi;
    generate
        for (gi = 0; gi < 8; gi = gi + 1) begin : GEN_SW_DEBOUNCE
            debounce
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .DEBOUNCE_TICKS ( DEBOUNCE_TICKS ), // Stable clocks before a change
                .RST_VALUE      ( 1'b0          )) // Reads 0 in reset
            u_debounce                             //------------------------------------
            (   //---------------------------------//------------------------------------
                // Ports                           // Direction, width, description
                //---------------------------------//------------------------------------
                .i_clk          ( w_clk_pix     ), // [I][1] Pixel clock
                .i_rst_n        ( w_rst_n       ), // [I][1] Reset
                .i_raw          ( i_sw[gi]      ), // [I][1] Switch pin
                .o_clean        ( w_sw[gi]      )); // [O][1] Debounced switch
        end : GEN_SW_DEBOUNCE

        for (gi = 0; gi < 4; gi = gi + 1) begin : GEN_BTN_DEBOUNCE
            debounce
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .DEBOUNCE_TICKS ( DEBOUNCE_TICKS ), // Stable clocks before a change
                .RST_VALUE      ( 1'b0          )) // Reads 0 in reset
            u_debounce                             //------------------------------------
            (   //---------------------------------//------------------------------------
                // Ports                           // Direction, width, description
                //---------------------------------//------------------------------------
                .i_clk          ( w_clk_pix     ), // [I][1] Pixel clock
                .i_rst_n        ( w_rst_n       ), // [I][1] Reset
                .i_raw          ( i_btn[gi]     ), // [I][1] Button pin
                .o_clean        ( w_btn[gi]     )); // [O][1] Debounced button
        end : GEN_BTN_DEBOUNCE
    endgenerate

    vga_syn_counters
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .H_ACTIVE           ( 640               ), // 640 x 480 at 60 Hz (VESA DMT)
        .H_FP               ( 16                ), // Horizontal front porch
        .H_SYNC             ( 96                ), // Horizontal sync width
        .H_BP               ( 48                ), // Horizontal back porch
        .V_ACTIVE           ( 480               ), // Active lines
        .V_FP               ( 10                ), // Vertical front porch
        .V_SYNC             ( 2                 ), // Vertical sync width
        .V_BP               ( 33                ), // Vertical back porch
        .H_POL              ( 1'b0              ), // HSync active low
        .V_POL              ( 1'b0              )) // VSync active low
    u_vga_timing                                   //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( w_clk_pix         ), // [I][1]  Pixel clock
        .i_rst_n            ( w_rst_n           ), // [I][1]  Reset
        //-----------------------------------------//------------------------------------
        // Raster                                  // Direction, width, description
        //-----------------------------------------//------------------------------------
        .o_h_count          ( w_h_count         ), // [O][11] Pixel within the line
        .o_v_count          ( w_v_count         ), // [O][11] Line within the frame
        .o_h_sync           ( w_h_sync          ), // [O][1]  Horizontal sync
        .o_v_sync           ( w_v_sync          ), // [O][1]  Vertical sync
        .o_h_blank          (                   ), // [O][1]  Unused
        .o_v_blank          (                   ), // [O][1]  Unused
        .o_active_video     ( w_active          )); // [O][1]  Active video

    zedboard_vga_pattern
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .H_ACTIVE           ( 640               ), // Active pixels per line
        .V_ACTIVE           ( 480               )) // Active lines per frame
    u_vga_pattern                                  //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( w_clk_pix         ), // [I][1]  Pixel clock
        .i_rst_n            ( w_rst_n           ), // [I][1]  Reset
        //-----------------------------------------//------------------------------------
        // Controls and raster                     // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_pattern          ( w_sw[7:6]         ), // [I][2]  Pattern select
        .i_colour           ( w_sw[5:0]         ), // [I][6]  Solid colour
        .i_h_count          ( w_h_count         ), // [I][11] Pixel within the line
        .i_v_count          ( w_v_count         ), // [I][11] Line within the frame
        .i_active           ( w_active          ), // [I][1]  Active video
        //-----------------------------------------//------------------------------------
        // Colour                                  // Direction, width, description
        //-----------------------------------------//------------------------------------
        .o_r                ( w_pat_r           ), // [O][4]  Red
        .o_g                ( w_pat_g           ), // [O][4]  Green
        .o_b                ( w_pat_b           )); // [O][4]  Blue

endmodule : fpga_top
`default_nettype wire
