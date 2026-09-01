//---------------------------------------------------------------------------------------
// File Name: cmod_a7_top.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Top-Level Module for the Digilent Cmod A7-35T Board
//---------------------------------------------------------------------------------------
`default_nettype none
module cmod_a7_top
(   //----------------------------------//-----------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire       sysclk,           // 12 MHz Clock Input
    //----------------------------------//-----------------------------------------------
    // User I/O Signals                 // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire       btn0,             // Reset button (Active High)
    input  wire [1:0] ckey_n,           // External CKEY switches (Active Low, wired to GND)
    output wire [1:0] led,              // LEDs
    //----------------------------------//-----------------------------------------------
    // VGA Signals (Pmod JA)            // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire [7:0] ja                // [0]=hsync [1]=vsync [3:2]=r [5:4]=g [7:6]=b
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    wire [1:0] core_leds_n;             // Core LED Output (Active Low)
    wire [4:0] core_vga_r;              // Core VGA Red Output
    wire [5:0] core_vga_g;              // Core VGA Green Output
    wire [4:0] core_vga_b;              // Core VGA Blue Output

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign led = ~core_leds_n;
    assign ja[3:2] = core_vga_r[4:3];
    assign ja[5:4] = core_vga_g[5:4];
    assign ja[7:6] = core_vga_b[4:3];

    //-----------------------------------------------------------------------------------
    // Module Instantiations
    //-----------------------------------------------------------------------------------
    tg16 core
    (   //-----------------------------//------------------------------------------------
        // Global Signals              // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .i_clk      ( sysclk        ), // [ 1] 12 MHz clock input
        .i_rst_n    (~btn0          ), // [ 1] Reset input (Active Low)
        //-----------------------------//------------------------------------------------
        // Core Outputs                // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .o_leds     ( core_leds_n   ), // [ 2] LED output
        .o_dig      (               ), // [ 4] 7-segment display digits (no 7-seg on Cmod A7)
        .o_seg      (               ), // [ 8] 7-segment display segments (no 7-seg on Cmod A7)
        .o_beep     (               ), // [ 1] Beep output
        //-----------------------------//------------------------------------------------
        // CKEY Interface               // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .i_ckey     ( ckey_n        ), // [ 2] CKEY input (already Active Low)
        //-----------------------------//------------------------------------------------
        // VGA Interface               // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .o_vga_hsync( ja[0]         ), // [ 1] Horizontal sync
        .o_vga_vsync( ja[1]         ), // [ 1] Vertical sync
        .o_vga_r    ( core_vga_r    ), // [ 5] Red color
        .o_vga_g    ( core_vga_g    ), // [ 6] Green color
        .o_vga_b    ( core_vga_b    ), // [ 4] Blue color
        //-----------------------------//------------------------------------------------
        // SD Card Interface           // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .o_sd_mosi  (               ), // [ 1] Master Out Slave In
        .o_sd_cs_n  (               ), // [ 1] Chip Select (Active Low)
        .i_sd_miso  (1'b1           ), // [ 1] Master In Slave Out
        .o_sd_clk   (               ), // [ 1] Serial Clock
        //-----------------------------//------------------------------------------------
        // External Cartridge Interface // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .o_cart_adr (               ), // [21] External Cartridge Address
        .o_cart_cs_n(               ), // [ 1] External Cartridge Chip Select
        .o_cart_rd_n(               ), // [ 1] External Cartridge Read
        .o_cart_wr_n(               ), // [ 1] External Cartridge Write
        .o_cart_wdat(               ), // [ 8] External Cartridge Write Data
        .i_cart_rdat(8'hEA          ), // [ 8] External Cartridge Read Data
        .i_cart_ready(1'b1          ));// [ 1] External Cartridge Ready

endmodule : cmod_a7_top

`default_nettype wire
