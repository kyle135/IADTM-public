//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_cart.sv
//  Module:      md_cart
//  Description:
//      A Mega Drive cartridge (Gate 9): ROM in a memory outside, up to 64 KiB of battery
//      RAM inside, and the $A130F1 register that switches between them. It plugs into
//      md's cartridge and /TIME ports.
//
//      Header: after reset it reads the ROM's words at $1B0-$1BA, then raises o_ready;
//      the board holds md in reset until then.
//        $1B0  "RA"                 the cartridge has battery memory
//        $1B2  1x1y y000            yy: 00 both bytes, 10 even bytes, 11 odd bytes
//        $1B3  $20                  it is RAM ($40, a serial EEPROM, is not built)
//        $1B4  first address, long  $1B8  last address, long
//      Anything else leaves the cartridge without RAM, as does a first address past the
//      last or outside $000000-$3FFFFF.
//
//      RAM: while mapped, a read or write from the first to the last address goes to the
//      RAM, and the rest of the cartridge space to the ROM. A byte the RAM does not have
//      reads $FF, and writes to it are lost. The RAM word is A15-A1, so a save file is
//      the 64 KiB at the first address's 64 KiB boundary.
//        $A130F1  D0  1 maps the RAM        D1  1 protects it from writes
//      At reset the RAM is writable, and mapped only if it starts past the end of the ROM:
//      a cartridge without the register has it there.
//
//      ROM: i_rom_mask is its size in words less 1, a power of two less 1 (the loader pads
//      other sizes); a smaller ROM repeats through the space. Writes are ignored.
//
//      Timing: the RAM answers one clock after the address and is always ready. A ROM read
//      is o_rom_rd high with the address until i_rom_ready, as md's cartridge port has it.
//
//      Battery port: a second port into the RAM, for the board to load a save before it
//      releases md and to store it later. o_bat_dirty is set by a write from md and
//      cleared by i_bat_clean (the write wins).
//
//  Date:        2026-12-09
//---------------------------------------------------------------------------------------
`default_nettype none
module md_cart
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    output logic          o_ready,              // The header has been read
    //------------------------------------------//---------------------------------------
    // md's cartridge and /TIME ports           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_rd,                 // o_cart_rd: read (level)
    input  wire           i_wr,                 // o_cart_wr: write pulse
    input  wire  [21:1]   i_adr,                // o_cart_adr: word address
    input  wire  [ 1:0]   i_be,                 // o_dev_be: {even, odd}
    input  wire  [15:0]   i_dat,                // o_dev_dat: write data
    output logic [15:0]   o_dat,                // i_cart_dat
    output logic          o_dat_ready,          // i_cart_ready
    input  wire           i_time_wr,            // o_dev_wr with o_dev_sel[3]
    input  wire  [ 7:1]   i_time_adr,           // o_dev_adr
    //------------------------------------------//---------------------------------------
    // ROM memory                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [21:1]   i_rom_mask,           // ROM words - 1
    output logic          o_rom_rd,             // Read (level)
    output logic [21:1]   o_rom_adr,            // Word address
    input  wire  [15:0]   i_rom_dat,            // Its word
    input  wire           i_rom_ready,          // The word is ready
    //------------------------------------------//---------------------------------------
    // Battery RAM                              // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_bat_present,        // The cartridge has battery RAM
    input  wire  [15:1]   i_bat_adr,            // Word address
    input  wire           i_bat_wr,             // Write
    input  wire  [15:0]   i_bat_dat,            // Write data, {even, odd}
    output logic [15:0]   o_bat_dat,            // Read data, one clock after the address
    output logic          o_bat_dirty,          // md has written the RAM
    input  wire           i_bat_clean           // Clear o_bat_dirty
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer     RAM_WORDS = 32768;   // 64 KiB of 16-bit words
    localparam logic [7:1] REG_RAM   = 7'h78;   // $A130F0-$A130F1
    localparam logic [2:0] HDR_LAST  = 3'd5;    // Header words $1B0-$1BA
    localparam logic [2:0] HDR_WAIT  = 3'd7;    // Clocks an address is held, less 1

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic         r_ready;                      // Header read
    logic [ 2:0]  r_hdr;                        // Header word
    logic [ 2:0]  r_wait;                       // Clocks on it
    logic         r_gap;                        // A clock between two header reads
    logic         r_ra;                         // "RA" seen
    logic         r_type;                       // Battery RAM by the type bytes
    logic [ 1:0]  r_lane;                       // Bytes the RAM has, {even, odd}
    logic [31:0]  r_first;                      // First address
    logic [31:0]  r_last;                       // Last address
    logic         r_map;                        // $A130F1 D0
    logic         r_prot;                       // $A130F1 D1
    logic         r_dirty;

    // Combinational signals
    logic         c_present;                    // The header describes battery RAM
    logic         c_ram;                        // i_adr is in mapped RAM
    logic         c_ram_wr;
    logic [15:0]  c_ram_dat;
    logic         c_hdr_take;                   // This clock takes the header word

    //-----------------------------------------------------------------------------------
    // Continuous assignments
    //-----------------------------------------------------------------------------------
    assign c_present  = r_ra && r_type && (r_first <= r_last) && (r_first[31:22] == 10'd0);
    assign c_ram      = c_present && r_map && ({10'd0, i_adr, 1'b1} >= r_first) &&
                        ({10'd0, i_adr, 1'b0} <= r_last);
    assign c_ram_wr   = i_wr && c_ram && !r_prot && (|(i_be & r_lane));
    assign c_hdr_take = !r_ready && !r_gap && (r_wait == HDR_WAIT) && i_rom_ready;

    assign o_ready       = r_ready;
    assign o_rom_rd      = r_ready ? (i_rd && !c_ram) : !r_gap;
    assign o_rom_adr     = (r_ready ? i_adr : {12'd0, 9'h0D8 + {6'd0, r_hdr}}) & i_rom_mask;
    assign o_dat         = c_ram ? {r_lane[1] ? c_ram_dat[15:8] : 8'hFF,
                                    r_lane[0] ? c_ram_dat[7:0]  : 8'hFF} : i_rom_dat;
    assign o_dat_ready   = c_ram || i_rom_ready;
    assign o_bat_present = c_present;
    assign o_bat_dirty   = r_dirty;

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    true_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 16                ), // 16-bit words
        .N                  ( RAM_WORDS         ), // 64 KiB
        .A                  ( 15                ), // A15-A1
        .REGISTERED         ( 1'b1              ), // Block-RAM read
        .IMPLEMENTATION     ( "RTL"             )) // Inferred
    u_ram                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Port A: md                              // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_aclk             ( i_clk             ), // [I][1]  Master clock
        .i_arst_n           ( 1'b1              ), // [I][1]  Unused (RESET_RDAT = 0)
        .i_aadr             ( i_adr[15:1]       ), // [I][15] Word address
        .i_aena             ( 1'b1              ), // [I][1]  Always enabled
        .i_awena            ( c_ram_wr          ), // [I][1]  Write
        .i_awstrb           ( i_be & r_lane     ), // [I][2]  {even, odd}
        .i_awdat            ( i_dat             ), // [I][16] Write data
        .o_ardat            ( c_ram_dat         ), // [O][16] Read data
        //-----------------------------------------//------------------------------------
        // Port B: the board                       //
        //-----------------------------------------//------------------------------------
        .i_bclk             ( i_clk             ), // [I][1]  Master clock
        .i_brst_n           ( 1'b1              ), // [I][1]  Unused
        .i_badr             ( i_bat_adr         ), // [I][15] Word address
        .i_bena             ( 1'b1              ), // [I][1]  Always enabled
        .i_bwena            ( i_bat_wr          ), // [I][1]  Write
        .i_bwstrb           ( 2'b11             ), // [I][2]  Both bytes
        .i_bwdat            ( i_bat_dat         ), // [I][16] Write data
        .o_brdat            ( o_bat_dat         )); // [O][16] Read data

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : HEADER
        if (!i_rst_n) begin
            r_ready <= 1'b0;
            r_hdr   <= 3'd0;
            r_wait  <= 3'd0;
            r_gap   <= 1'b1;
            r_ra    <= 1'b0;
            r_type  <= 1'b0;
            r_lane  <= 2'b00;
            r_first <= 32'd0;
            r_last  <= 32'd0;
        end
        else if (!r_ready) begin
            r_gap <= c_hdr_take;
            if (r_gap || c_hdr_take)
                r_wait <= 3'd0;
            else if (r_wait != HDR_WAIT)
                r_wait <= r_wait + 3'd1;
            if (c_hdr_take) begin
                r_hdr <= r_hdr + 3'd1;
                case (r_hdr)
                    3'd0: r_ra <= (i_rom_dat == 16'h5241);
                    3'd1: begin
                        r_type <= i_rom_dat[15] && i_rom_dat[13] && (i_rom_dat[10:8] == 3'd0)
                                  && (i_rom_dat[7:0] == 8'h20) && (i_rom_dat[12:11] != 2'b01);
                        r_lane <= (i_rom_dat[12:11] == 2'b00) ? 2'b11
                                : (i_rom_dat[12:11] == 2'b10) ? 2'b10 : 2'b01;
                    end
                    3'd2:    r_first[31:16] <= i_rom_dat;
                    3'd3:    r_first[15:0]  <= i_rom_dat;
                    3'd4:    r_last[31:16]  <= i_rom_dat;
                    default: r_last[15:0]   <= i_rom_dat;
                endcase
                if (r_hdr == HDR_LAST) r_ready <= 1'b1;
            end
        end
    end : HEADER

    always_ff @(posedge i_clk) begin : REGISTER
        if (!i_rst_n) begin
            r_map   <= 1'b0;
            r_prot  <= 1'b0;
            r_dirty <= 1'b0;
        end
        else begin
            if (!r_ready)
                r_map <= (r_first[21:1] > i_rom_mask);
            else if (i_time_wr && (i_time_adr == REG_RAM) && i_be[0]) begin
                r_map  <= i_dat[0];
                r_prot <= i_dat[1];
            end
            if (c_ram_wr)
                r_dirty <= 1'b1;
            else if (i_bat_clean)
                r_dirty <= 1'b0;
        end
    end : REGISTER

endmodule : md_cart
`default_nettype wire
