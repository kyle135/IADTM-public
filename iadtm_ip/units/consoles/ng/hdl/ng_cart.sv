//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ng_cart.sv
//  Module:      ng_cart
//  Description:
//      Cartridge side of the 68000 bus (Gate 7): the P ROM bank latch of a standard
//      cartridge or of Metal Slug 3's, and a request and acknowledge P ROM port, so a slow
//      memory (Gate 10's SDRAM) can hold the 68000 in wait states.
//
//      Bank latch. A write anywhere in $2FFFF0-$2FFFFF (i_pbank_wr with A19-A4 all
//      ones) loads D2-D0 of the bus; a 68000 byte write carries its byte on both
//      halves, so either address of the pair works. Reset gives bank 0. Writes elsewhere
//      in $200000-$2FFFFF do nothing, as on a cartridge with no protection chip.
//
//        68000 address        P ROM byte address
//        $000000-$0FFFFF      $000000-$0FFFFF (the fixed first MiB)
//        $200000-$2FFFFF      window base + A19-A0; base = (bank + 1) x $100000
//
//      SMA cartridges (i_type 1 and 2, FEAT-092): Metal Slug 3 with SNK's NEO-SMA chip,
//      1 the one marked green (MAME's mslug3), 2 the white one (mslug3a). Beside the
//      latch above they have
//        - a bank register at $2FFFE4: six of the word's bits, in the chip's own order,
//          number a window base in SMA_BASE, in steps of 64 KiB;
//        - a fixed word, $9A37, at $2FE446, which the game checks.
//      The facts are MAME 0.242's (prot_sma.cpp); numbers past the 49 known bases give
//      the first, as there. The chip also decrypts the P ROM; here the image must hold it
//      decrypted. Its random numbers are not built: MAME has Metal Slug 3 not read them.
//
//      Port. o_prom_req pulses for one clock in the first state of each P ROM read
//      cycle (i_rd rises), with the word address on o_prom_adr, which holds until the
//      cycle ends. The cartridge answers with a one-clock i_prom_ack, at least one
//      clock after the request, with the word on i_prom_dat; ng_cart keeps it on o_dat
//      and raises o_ready, which ng_cpu_map needs as well as the wait states before it
//      gives /DTACK. An acknowledge one clock after the request (a registered ROM read
//      of o_prom_adr) gives the timing of Gates 1-6, with o_ready by S4. One request is
//      outstanding at most: the next read cycle cannot start before /DTACK.
//
//  Date:        2026-12-06 (SMA cartridges 2026-12-19)
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_cart
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock (one 68000 bus state)
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // 68000 side (ng_cpu_map, the bus)         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_rd,                 // A P ROM read cycle (PROM or PWIN)
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [23:1]   i_adr,                // A23-A1 (A21: the window; A19-A1)
    input  wire           i_pbank_wr,           // Write pulse to $200000-$2FFFFF
    input  wire  [15:0]   i_wdat,               // Write data (D2-D0: the bank)
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire  [ 1:0]   i_type,               // 0 standard, 1 SMA green, 2 SMA white
    output logic          o_ready,              // The cycle's word is on o_dat
    output logic [15:0]   o_dat,                // Read data
    output logic [ 2:0]   o_bank,               // The window's MiB - 1 (the bank latch)
    //------------------------------------------//---------------------------------------
    // P ROM port                               // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_prom_req,           // Pulse: read the word at o_prom_adr
    output logic [23:1]   o_prom_adr,           // P ROM word address
    input  wire           i_prom_ack,           // Pulse: i_prom_dat is the word
    input  wire  [15:0]   i_prom_dat            // P ROM data
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [1:0]  T_GREEN   = 2'd1;
    localparam logic [1:0]  T_WHITE   = 2'd2;
    localparam logic [19:1] SMA_BANK  = 19'h7FFF2;  // $2FFFE4
    localparam logic [19:1] SMA_CHECK = 19'h7F223;  // $2FE446
    localparam logic [15:0] SMA_WORD  = 16'h9A37;
    localparam logic [7:0]  BASE_0    = 8'h10;      // Window bases in units of 64 KiB

    // Window base - BASE_0 by unscrambled bank number
    localparam logic [7:0]  SMA_BASE_G [0:48] = '{
        8'h00, 8'h02, 8'h04, 8'h06, 8'h07, 8'h09, 8'h0B, 8'h0D, 8'h0E, 8'h0F,
        8'h12, 8'h13, 8'h14, 8'h15, 8'h18, 8'h19, 8'h1A, 8'h1B, 8'h1E, 8'h1F,
        8'h20, 8'h21, 8'h24, 8'h25, 8'h26, 8'h27, 8'h2A, 8'h2B, 8'h2C, 8'h2D,
        8'h30, 8'h31, 8'h32, 8'h33, 8'h36, 8'h37, 8'h38, 8'h39, 8'h3C, 8'h3D,
        8'h40, 8'h41, 8'h44, 8'h45, 8'h46, 8'h47, 8'h4A, 8'h4B, 8'h4C};
    localparam logic [7:0]  SMA_BASE_W [0:48] = '{
        8'h00, 8'h03, 8'h04, 8'h07, 8'h08, 8'h0A, 8'h0C, 8'h0E, 8'h0F, 8'h10,
        8'h13, 8'h14, 8'h15, 8'h16, 8'h19, 8'h1A, 8'h1B, 8'h1C, 8'h1F, 8'h20,
        8'h21, 8'h22, 8'h25, 8'h26, 8'h27, 8'h28, 8'h2B, 8'h2C, 8'h2D, 8'h2E,
        8'h31, 8'h32, 8'h33, 8'h34, 8'h37, 8'h38, 8'h39, 8'h3A, 8'h3D, 8'h3E,
        8'h40, 8'h41, 8'h44, 8'h45, 8'h46, 8'h47, 8'h4A, 8'h4B, 8'h4C};

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic         r_rd_q;                       // i_rd last clock
    logic         r_ready;                      // The word has arrived
    logic [15:0]  r_dat;                        // The word
    logic [ 7:0]  r_base;                       // Window base, 64 KiB units

    // Combinational signals
    logic         c_sma;                        // An SMA cartridge
    logic         c_check;                      // This read is of the fixed word
    logic [ 5:0]  c_num;                        // Unscrambled bank number
    logic [ 7:0]  c_sma_base;                   // Its window base - BASE_0
    logic [ 7:0]  c_page;                       // P ROM A23-A16

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_sma      = (i_type == T_GREEN) || (i_type == T_WHITE);
    assign c_check    = c_sma && i_adr[21] && (i_adr[19:1] == SMA_CHECK);
    assign c_page     = {4'd0, i_adr[19:16]} + (i_adr[21] ? r_base : 8'd0);

    always_comb begin : SMA_UNSCRAMBLE
        if (i_type == T_WHITE)
            c_num = {i_wdat[11], i_wdat[12], i_wdat[6], i_wdat[1], i_wdat[3], i_wdat[15]};
        else
            c_num = {i_wdat[9], i_wdat[3], i_wdat[6], i_wdat[15], i_wdat[12], i_wdat[14]};
        c_sma_base = 8'd0;
        if (c_num <= 6'd48)
            c_sma_base = (i_type == T_WHITE) ? SMA_BASE_W[c_num] : SMA_BASE_G[c_num];
    end : SMA_UNSCRAMBLE

    assign o_prom_req = i_rd && !r_rd_q;
    assign o_prom_adr = {c_page, i_adr[15:1]};
    assign o_ready    = r_ready;
    assign o_dat      = r_dat;
    assign o_bank     = 3'(r_base[7:4] - 4'd1);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : PORT
        if (!i_rst_n) begin
            r_rd_q  <= 1'b0;
            r_ready <= 1'b0;
            r_dat   <= 16'd0;
        end
        else begin
            r_rd_q <= i_rd;
            if (i_prom_ack) begin
                r_ready <= 1'b1;
                r_dat   <= c_check ? SMA_WORD : i_prom_dat;
            end
            else if (o_prom_req) begin
                r_ready <= 1'b0;
            end
        end
    end : PORT

    always_ff @(posedge i_clk) begin : BANK_LATCH
        if (!i_rst_n)
            r_base <= BASE_0;
        else if (i_pbank_wr && (i_adr[19:4] == 16'hFFFF))
            r_base <= BASE_0 + {1'b0, i_wdat[2:0], 4'd0};
        else if (i_pbank_wr && c_sma && (i_adr[19:1] == SMA_BANK))
            r_base <= BASE_0 + c_sma_base;
    end : BANK_LATCH

endmodule : ng_cart
`default_nettype wire
