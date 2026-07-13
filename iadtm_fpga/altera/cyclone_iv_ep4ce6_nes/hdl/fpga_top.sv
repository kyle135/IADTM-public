//---------------------------------------------------------------------------------------
//  File:        nes_fpga_top.sv
//  Module:      nes_fpga_top
//  Target:      rzrd Altera Cyclone IV E starter board V3.0 (EP4CE6E22C8)
//  Description:
//      Dedicated NES-focused top-level wrapper for staged EP4CE6 bring-up.
//      This wrapper wires mos_6502 directly to nes_cpu_map (items 1/2/3):
//        - CPU memory map skeleton
//        - basic PPU register interface
//        - joypad serial register interface
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module fpga_top
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // 50 MHz board clock
    input  wire         i_rstn,         // Active-low reset
    //----------------------------------//-----------------------------------------------
    // Board-specific I/O               // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire [ 3:0] o_leds,          // 4 active-low LEDs
    input  wire [ 3:0] i_ckey,          // 4 active-low pushbuttons (centered in a diamond shape)
    output wire [ 3:0] o_dig,           // 4 active-low 7-segment digit enables
    output wire [ 7:0] o_seg,           // 8 active-low 7-segment segments
    output wire        o_beep,          // Active-high beep output
    input  wire        i_ir,            // IR receiver input 
    //----------------------------------//-----------------------------------------------
    // I2C                              // Descriptions
    //----------------------------------//-----------------------------------------------
    inout  wire        t_i2c_scl,       // I2C clock line (open-drain)
    inout  wire        t_i2c_sda,       // I2C data line (open-drain)
    inout  wire        t_scl,           // Additional I2C clock line (open-drain)
    inout  wire        t_sda,           // Additional I2C data line (open-drain)
    //----------------------------------//-----------------------------------------------
    // UART                             // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire        o_uart_txd,      // UART transmit line (idle high)
    input  wire        i_uart_rxd,      // UART receive line
    //----------------------------------//-----------------------------------------------
    // PS/2                             // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire        i_ps_clock,      // PS/2 clock line (open-drain, typically 10-16 kHz)
    input  wire        i_ps_data,       // PS/2 data line (open-drain)
    //----------------------------------//-----------------------------------------------
    // VGA                              // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire        o_vga_hsync,     // VGA horizontal sync (active high)
    output wire        o_vga_vsync,     // VGA vertical sync (active high)
    output wire [7:0]  o_vga_r,         // VGA red signal (8-bit)
    output wire [7:0]  o_vga_g,         // VGA green signal (8-bit)
    output wire [7:0]  o_vga_b,         // VGA blue signal (8-bit)
    //----------------------------------//-----------------------------------------------
    // LCD interface                    // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire        o_lcd_rw,        // LCD read/write (tied to write mode)
    output wire        o_lcd_rs,        // LCD register select (tied to instruction mode)
    output wire        o_lcd_en,        // LCD enable (tied low for now, as we're not using the LCD)
    output wire [ 7:0] o_lcd_d,         // LCD data bus (tied to 0, as we're not using the LCD)
    //----------------------------------//-----------------------------------------------
    // SD card interface                // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire        o_sd_clk,        // SD card clock
    output wire        o_sd_cke,        // SD card clock enable
    output wire        o_sd_cs_n,       // SD card chip select
    output wire        o_sd_ras_n,      // SD card row address strobe
    output wire        o_sd_cas_n,      // SD card column address strobe
    output wire        o_sd_we_n,       // SD card write enable
    output wire        o_sd_ldqm,       // SD card lower byte data mask
    output wire        o_sd_udqm,       // SD card upper byte data mask
    output wire [ 1:0] o_sd_bs,         // SD card bank select
    output wire [11:0] o_sd_a,          // SD card address bus
    inout  wire [15:0] t_sd_dq          // SD card data bus
);

    //-----------------------------------------------------------------------------------
    // Internal signals
    //-----------------------------------------------------------------------------------
    reg         r_cpu_clk_div = 1'b0;   // Simple clock divider to generate CPU clock from board clock (25 MHz)
    reg  [ 1:0] r_rst_n_sync  = 2'b00;  // Reset synchronizer shift register (active low)
    reg  [24:0] r_heartbeat   = 25'd0;  // Free-running counter to indicate system heartbeat (for LED blinking)
    // Global signals for CPU           //-----------------------------------------------
    wire        w_cpu_clk;              // CPU clock signal (derived from board clock)
    wire        w_cpu_rstn;             // CPU reset signal (synchronized to CPU clock, active low)
    // CPU register interface           //-----------------------------------------------
    wire [ 7:0] w_cpu_dat_i;            // CPU data bus input (to CPU)
    wire [ 7:0] w_cpu_dat_o;            // CPU data bus output (from CPU)
    wire [15:0] w_cpu_adr;              // CPU address bus output (from CPU)
    wire        w_cpu_rd_wr_n;          // CPU read/write signal (active low for write)
    wire        w_cpu_sync;             // CPU sync signal (indicates opcode fetch cycles)
    wire        w_cpu_phi2_stopped;     // Indicates when the CPU is stoppe
    wire        w_cpu_nmi_n;            //  CPU NMI signal (active low)
    // Joypad register interface        //----------------------------- ------------------
    wire [7:0]  w_joypad1_buttons;      // Joypad 1 button states (active high for pressed)
    wire [7:0]  w_joypad2_buttons;      // Joypad 2 button states (active high for pressed)
    wire        w_btn_a;                // 
    wire        w_btn_b;
    wire        w_btn_select;
    wire        w_btn_start;
    wire        w_btn_up;
    wire        w_btn_down;
    wire        w_btn_left;
    wire        w_btn_right;
    // VGA output signals               //-----------------------------------------------
    wire        w_vga_hsync;            // VGA horizontal sync signal (active high)
    wire        w_vga_vsync;            // VGA vertical sync signal (active high)
    wire [7:0]  w_vga_r;                // VGA red signal (8-bit)
    wire [7:0]  w_vga_g;                // VGA green signal (8-bit)
    wire [7:0]  w_vga_b;                // VGA blue signal (8-bit)
    // PPU register interface           //-----------------------------------------------
    wire        w_ppu_vblank;           // PPU vertical blank signal (active high)
    wire [7:0]  w_ppu_ctrl;             // PPU control register (latched on writes to $2000)
    wire [7:0]  w_ppu_mask;             // PPU mask register (latched on writes to $2001)
    wire [7:0]  w_ppu_scroll_x;         // PPU scroll X register (latched on writes to $2005, first write)
    wire [7:0]  w_ppu_scroll_y;         // PPU scroll Y register (latched on writes to $2005, second write)
    wire [7:0]  w_ppu_addr_hi;          // PPU address high byte (latched on writes to $2006, first write)
    wire [7:0]  w_ppu_addr_lo;          // PPU address low byte (latched on writes to $2006, second write)
    wire [7:0]  w_ppu_data_out;         // PPU data bus output (from CPU writes to $2007)
    wire        w_ppu_data_wr;          // PPU data write strobe (active high on CPU writes to $2007)
    wire        w_ppu_oam_wr;           // OAM data write strobe (active high on CPU writes to $2004)
    wire [7:0]  w_ppu_oam_addr;         // OAM address register (latched on writes to $2003)
    wire [7:0]  w_ppu_oam_data;         // OAM data register (latched on writes to $2004)
    wire [7:0]  w_ppu_data_in;          // PPU data read bus (to CPU reads from $2007)
    wire [7:0]  w_ppu_data_underlay;    // PPU underlay read bus (palette-read buffer source)
    wire        w_apu_beep;
    wire [7:0]  w_apu_level;
    wire        w_sprite0_hit;
    wire        w_sprite_overflow;

    // Keep internal naming stable while matching board/QSF top-level names.
    wire         clk      = i_clk;
    wire         rst_n    = i_rstn;
    wire [3:0]   ckey     = i_ckey;
    wire         ir       = i_ir;
    wire         uart_rxd = i_uart_rxd;
    wire         ps_clock = i_ps_clock;
    wire         ps_data  = i_ps_data;
    wire [3:0]   leds;
    wire [3:0]   dig;
    wire [7:0]   seg;
    wire         uart_txd;
    wire         vga_hsync;
    wire         vga_vsync;
    wire [7:0]   vga_r;
    wire [7:0]   vga_g;
    wire [7:0]   vga_b;
    wire         lcd_rw;
    wire         lcd_rs;
    wire         lcd_en;
    wire [7:0]   lcd_d;
    wire         sd_clk;
    wire         sd_cke;
    wire         sd_cs_n;
    wire         sd_ras_n;
    wire         sd_cas_n;
    wire         sd_we_n;
    wire         sd_ldqm;
    wire         sd_udqm;
    wire [1:0]   sd_bs;
    wire [11:0]  sd_a;

    assign o_leds      = leds;
    assign o_dig       = dig;
    assign o_seg       = seg;
    assign o_beep      = w_apu_beep;
    assign o_uart_txd  = uart_txd;
    assign o_vga_hsync = vga_hsync;
    assign o_vga_vsync = vga_vsync;
    assign o_vga_r     = vga_r;
    assign o_vga_g     = vga_g;
    assign o_vga_b     = vga_b;
    assign o_lcd_rw    = lcd_rw;
    assign o_lcd_rs    = lcd_rs;
    assign o_lcd_en    = lcd_en;
    assign o_lcd_d     = lcd_d;
    assign o_sd_clk    = sd_clk;
    assign o_sd_cke    = sd_cke;
    assign o_sd_cs_n   = sd_cs_n;
    assign o_sd_ras_n  = sd_ras_n;
    assign o_sd_cas_n  = sd_cas_n;
    assign o_sd_we_n   = sd_we_n;
    assign o_sd_ldqm   = sd_ldqm;
    assign o_sd_udqm   = sd_udqm;
    assign o_sd_bs     = sd_bs;
    assign o_sd_a      = sd_a;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_cpu_clk  = r_cpu_clk_div;
    assign w_cpu_rstn = r_rst_n_sync[1];
    // Map board-visible inputs into the full 8-button NES controller shape.
    // Buttons are active-high in the joypad block.
    assign w_btn_a      = ~ckey[0];
    assign w_btn_b      = ~ckey[1];
    assign w_btn_select = ~ckey[2];
    assign w_btn_start  = ~ckey[3];
    assign w_btn_up     = ~ps_clock;
    assign w_btn_down   = ~ps_data;
    assign w_btn_left   = ~ir;
    assign w_btn_right  = ~uart_rxd;

    assign w_joypad1_buttons = {
        w_btn_right,
        w_btn_left,
        w_btn_down,
        w_btn_up,
        w_btn_start,
        w_btn_select,
        w_btn_b,
        w_btn_a
    };
    assign w_joypad2_buttons = 8'h00;

    // LEDs are active-low on this board.
    assign leds[0] = ~r_heartbeat[24];
    assign leds[1] = ~w_cpu_sync;
    assign leds[2] = ~w_cpu_phi2_stopped;
    assign leds[3] = ~w_cpu_rd_wr_n;

    // Tie off non-NES interfaces for now.
    assign dig      = 4'hF;
    // seg[3:0] show A/B/Select/Start button state (active-low segments).
    assign seg      = {4'hF, ~w_joypad1_buttons[3:0]};
    assign uart_txd = 1'b1;

    assign vga_hsync = w_vga_hsync;
    assign vga_vsync = w_vga_vsync;
    assign vga_r     = w_vga_r;
    assign vga_g     = w_vga_g;
    assign vga_b     = w_vga_b;

    assign lcd_rw = 1'b1;
    assign lcd_rs = 1'b0;
    assign lcd_en = 1'b0;
    assign lcd_d  = 8'h00;

    assign t_i2c_scl = 1'bz;
    assign t_i2c_sda = 1'bz;
    assign t_scl     = 1'bz;
    assign t_sda     = 1'bz;

    assign sd_clk   = 1'b0;
    assign sd_cke   = 1'b0;
    assign sd_cs_n  = 1'b1;
    assign sd_ras_n = 1'b1;
    assign sd_cas_n = 1'b1;
    assign sd_we_n  = 1'b1;
    assign sd_ldqm  = 1'b1;
    assign sd_udqm  = 1'b1;
    assign sd_bs    = 2'b00;
    assign sd_a     = 12'h000;
    assign t_sd_dq  = 16'hzzzz;


    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_cpu_clk_div <= 1'b0;
        end else begin
            r_cpu_clk_div <= ~r_cpu_clk_div;
        end
    end

    always_ff @(posedge w_cpu_clk or negedge rst_n) begin
        if (!rst_n) begin
            r_rst_n_sync <= 2'b00;
        end else begin
            r_rst_n_sync <= {r_rst_n_sync[0], 1'b1};
        end
    end

    always_ff @(posedge w_cpu_clk or negedge w_cpu_rstn) begin
        if (!w_cpu_rstn) begin
            r_heartbeat <= 25'd0;
        end else begin
            r_heartbeat <= r_heartbeat + 25'd1;
        end
    end

    //-----------------------------------------------------------------------------------
    // Module instantiations
    //-----------------------------------------------------------------------------------
    mos_6502
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .A                  ( 16                ), // Address bus width (bits)
        .D                  ( 8                 )) // Data bus width (bits)
    u_cpu                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( w_cpu_clk         ), // [ 1] CPU clock signal
        .i_rstn             ( w_cpu_rstn        ), // [ 1] CPU reset signal (active low)
        .i_phi1             ( 1'b0              ), // [ 1] CPU phase 1 clock
        .i_m2_ext           ( 1'b1              ), // [ 1] CPU M2 external signal
        .i_irq_n            ( 1'b1              ), // [ 1] CPU IRQ signal 
        .i_nmi_n            ( w_cpu_nmi_n       ), // [ 1] CPU NMI signal 
        .i_ready_n          ( 1'b1              ), // [ 1] CPU ready_n deasserted: run core (low would stall)
        .i_so_n             ( 1'b1              ), // [ 1] CPU Set Overflow signal
        .i_dat              ( w_cpu_dat_i       ), // [ 8] CPU data bus input
        .o_dat              ( w_cpu_dat_o       ), // [ 8] CPU data bus output
        .o_adr              ( w_cpu_adr         ), // [16] CPU address bus output
        .o_rd_wr_n          ( w_cpu_rd_wr_n     ), // [ 1] CPU read/write signal
        .o_sync             ( w_cpu_sync        ), // [ 1] CPU sync signal
        .o_phi2_stopped     ( w_cpu_phi2_stopped));// [ 1] Indicates when the CPU is stopped

    nes_cpu_map u_nes_cpu_map
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk              ( w_cpu_clk         ), // [ 1] CPU clock (derived from board clock)
        .i_rstn             ( w_cpu_rstn        ), // [ 1] CPU reset (active low)
        //-----------------------------------------//------------------------------------
        // CPU register interface                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_cpu_addr         ( w_cpu_adr         ), // [16] CPU address bus
        .i_cpu_rd_wr_n      ( w_cpu_rd_wr_n     ), // [ 1] CPU read/write signal (active low for write)
        .i_cpu_wdata        ( w_cpu_dat_o       ), // [ 8] CPU write data
        .o_cpu_rdata        ( w_cpu_dat_i       ), // [ 8] CPU read data
        .o_cpu_nmi_n        ( w_cpu_nmi_n       ), // [ 1] CPU NMI signal        
        //-----------------------------------------//------------------------------------
        // Joypad register interface               // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_joypad1_buttons  ( w_joypad1_buttons ), // [ 8] Joypad 1 button states
        .i_joypad2_buttons  ( w_joypad2_buttons ), // [ 8] Joypad 2 button states
        //-----------------------------------------//------------------------------------
        // PPU register interface                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_ppu_vblank       ( w_ppu_vblank      ), // [ 1] PPU vertical blank signal
        .i_ppu_data_in      ( w_ppu_data_in     ), // [ 8] PPUDATA read input from video memory model
        .i_ppu_data_underlay( w_ppu_data_underlay), // [ 8] Palette-underlay byte for PPUDATA read buffering
        .o_ppu_ctrl         ( w_ppu_ctrl        ), // [ 8] PPU control register
        .o_ppu_mask         ( w_ppu_mask        ), // [ 8] PPU mask register
        .o_ppu_scroll_x     ( w_ppu_scroll_x    ), // [ 8] PPU scroll X register
        .o_ppu_scroll_y     ( w_ppu_scroll_y    ), // [ 8] PPU scroll Y register
        .o_ppu_addr_hi      ( w_ppu_addr_hi     ), // [ 8] PPU address high byte
        .o_ppu_addr_lo      ( w_ppu_addr_lo     ), // [ 8] PPU address low byte
        .o_ppu_data_out     ( w_ppu_data_out    ), // [ 8] PPU data bus output      
        .o_ppu_data_wr      ( w_ppu_data_wr     ), // [ 1] PPU data write strobe
        .o_ppu_oam_wr       ( w_ppu_oam_wr      ), // [ 1] OAM data write strobe
        .o_ppu_oam_addr     ( w_ppu_oam_addr    ), // [ 8] OAM address register
        .o_ppu_oam_data     ( w_ppu_oam_data    ), // [ 8] OAM data register
        .o_apu_beep         ( w_apu_beep       ), // [ 1] Audio beep output
        .o_apu_level        ( w_apu_level      ));// [ 8] Audio level debug output

    nes_vga_bg_test u_nes_vga_bg_test
    (   //-----------------------------------------//------------------------------------
        // Global signals                          // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_pix_clk          ( w_cpu_clk         ), // Using CPU clock for pixel timing in this test module, since it doesn't need to run at full VGA rates.
        .i_rstn             ( w_cpu_rstn        ), // Global reset signal (active low)
        //-----------------------------------------//------------------------------------
        // PPU register interface                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_ppu_ctrl         ( w_ppu_ctrl        ), // [ 8] PPU control register (latched on writes to $2000)
        .i_ppu_mask         ( w_ppu_mask        ), // [ 8] PPU mask register (latched on writes to $2001)
        .i_ppu_scroll_x     ( w_ppu_scroll_x    ), // [ 8] PPU scroll X register (latched on writes to $2005, first write)
        .i_ppu_scroll_y     ( w_ppu_scroll_y    ), // [ 8] PPU scroll Y register (latched on writes to $2005, second write)
        .i_ppu_addr_hi      ( w_ppu_addr_hi     ), // [ 8] PPU address high byte (latched on writes to $2006, first write)
        .i_ppu_addr_lo      ( w_ppu_addr_lo     ), // [ 8] PPU address low byte (latched on writes to $2006, second write)
        .i_ppu_data_out     ( w_ppu_data_out    ), // [ 8] PPU data bus output (from CPU writes to $2007)
        .i_ppu_data_wr      ( w_ppu_data_wr     ), // [ 1] PPU data write strobe (active high on CPU writes to $2007)
        .i_oam_addr         ( w_ppu_oam_addr    ), // [ 8] OAM address register
        .i_oam_data         ( w_ppu_oam_data    ), // [ 8] OAM data register
        .i_oam_wr           ( w_ppu_oam_wr      ), // [ 1] OAM data write strobe
        .o_ppu_data_in      ( w_ppu_data_in     ), // [ 8] PPU data read bus for $2007 accesses
        .o_ppu_data_underlay( w_ppu_data_underlay), // [ 8] Underlay read bus for palette-read buffering
        //-----------------------------------------//------------------------------------
        // VGA output signals                      // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_hsync            ( w_vga_hsync       ), // [ 1] VGA horizontal sync (active high)
        .o_vsync            ( w_vga_vsync       ), // [ 1] VGA vertical sync (active high)
        .o_r                ( w_vga_r           ), // [ 1] VGA red signal (active high)
        .o_g                ( w_vga_g           ), // [ 1] VGA green signal (active high)
        .o_b                ( w_vga_b           ), // [ 1] VGA blue signal (active high)
        .o_ppu_vblank       ( w_ppu_vblank      ), // [ 1] PPU vertical blank signal (active high)
        .o_sprite0_hit      ( w_sprite0_hit     ), // [ 1] Sprite 0 hit indicator
        .o_sprite_overflow  ( w_sprite_overflow  ));// [ 1] Sprite overflow indicator

endmodule : fpga_top
