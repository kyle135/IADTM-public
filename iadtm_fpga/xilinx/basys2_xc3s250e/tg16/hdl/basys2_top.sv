//---------------------------------------------------------------------------------------
// File Name: basys2_top.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Top-Level Module for the Basys2 Board
//---------------------------------------------------------------------------------------
`default_nettype none
module basys2_top 
(   //----------------------------------//-----------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire       clk_50mhz,        // 50 MHz Clock Input
    //----------------------------------//-----------------------------------------------
    // User I/O Signals                 // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire [3:0] btn,              // Push buttons
    input  wire [7:0] sw,               // Slide switches
    output wire [7:0] led,              // LEDs
    //----------------------------------//-----------------------------------------------
    // VGA Signals                      // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire [2:0] vga_r,            // Red color
    output wire [2:0] vga_g,            // Green color
    output wire [1:0] vga_b,            // Blue color
    output wire       vga_hsync,        // Horizontal sync
    output wire       vga_vsync         // Vertical sync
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
    assign led[1:0] = ~core_leds_n;
    assign led[7:2] = {1'b0, sw[4:0]};
    assign vga_r = core_vga_r[4:2];
    assign vga_g = core_vga_g[5:3];
    assign vga_b = core_vga_b[4:3];
    
    //-----------------------------------------------------------------------------------
    // Module Instantiations
    //-----------------------------------------------------------------------------------    
    tg16 core
    (   //-----------------------------//------------------------------------------------
        // Global Signals              // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .i_clk      ( clk_50mhz     ), // [ 1] Clock input
        .i_rst_n     (~btn[3]        ), // [ 1] Reset input (Active Low)
        //-----------------------------//------------------------------------------------
        // Core Outputs                // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .o_leds     ( core_leds_n   ), // [ 2] LED output
        .o_dig      (               ), // [ 4] 7-segment display digits
        .o_seg      (               ), // [ 8] 7-segment display segments
        .o_beep     (               ), // [ 1] Beep output
        //-----------------------------//------------------------------------------------
        // CKEY Interface               // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .i_ckey     (~btn[1:0]      ), // [ 2] CKEY input
        //-----------------------------//------------------------------------------------
        // VGA Interface               // Size & Descriptions
        //-----------------------------//------------------------------------------------
        .o_vga_hsync( vga_hsync     ), // [ 1] Horizontal sync
        .o_vga_vsync( vga_vsync     ), // [ 1] Vertical sync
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

endmodule : basys2_top

`default_nettype wire