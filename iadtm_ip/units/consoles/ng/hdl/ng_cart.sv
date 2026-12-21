//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ng_cart.sv
//  Module:      ng_cart
//  Description:
//      Cartridge side of the 68000 bus (Gate 7): the P ROM bank latch of a standard
//      cartridge or of an SNK SMA one, Metal Slug X's protection chip, and a request and
//      acknowledge P ROM port, so a slow memory (Gate 10's SDRAM) can hold the 68000 in
//      wait states.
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
//      SMA cartridges (i_type 1 to 3, FEAT-092 and FEAT-097): SNK's NEO-SMA chip, in
//      Metal Slug 3, 1 the one marked green (MAME's mslug3), 2 the white one (mslug3a),
//      and 3 in Garou: Mark of the Wolves (the kf chip, MAME's garou). Beside the latch
//      above they have
//        - a bank register at $2FFFE4 ($2FFFC0 in Garou): six of the word's bits, in the
//          chip's own order, number a window base in SMA_BASE, in steps of 32 KiB;
//        - a fixed word, $9A37, at $2FE446, which the game checks;
//        - in Garou, a 16-bit random number at $2FFFCC and $2FFFF0, a new one each read:
//          a shift register that starts at $2345. (MAME has Metal Slug 3 not read it.)
//      The facts are MAME 0.242's (prot_sma.cpp, neogeo.cpp); numbers past the known bases
//      give the first, as there. The chip also decrypts the P ROM; here the image must
//      hold it decrypted.
//
//      Metal Slug X (i_type 4, FEAT-097) has a chip at $2FFFE0-$2FFFEF that answers
//      questions. The registers, each used through D0:
//        $2FFFE0 w  data bit
//        $2FFFE2 w  1: take the data bit       $2FFFE4 w  1: go to the next answer bit
//        $2FFFE6 w  1: the question is over; the next $2FFFE4 goes to answer bit 0
//        $2FFFE8 r  the answer bit             $2FFFEA w  reset
//      A question is 2,048 bits and its answer up to 2,048. What the chip computes is not
//      known, but the game holds the eight questions it asks, each followed by its answer,
//      as a table at $0DEDD2 of its own P ROM, to check the chip by. So this module reads
//      the answer there: the question's last five bits differ in all eight, and tell which
//      it was. This comes from the game's code. MAME 0.242 (prot_mslugx.cpp) reads the same
//      table, but takes the place in it from the game's own counter in the work RAM, which
//      a cartridge cannot see.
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
//  Date:        2026-12-06 (SMA cartridges 2026-12-19; Garou, Metal Slug X 2026-12-21)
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
    input  wire  [ 2:0]   i_type,               // 0 standard, 1-3 SMA, 4 Metal Slug X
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
    localparam logic [2:0]  T_GREEN   = 3'd1;       // Metal Slug 3
    localparam logic [2:0]  T_WHITE   = 3'd2;       // Metal Slug 3, the other chip
    localparam logic [2:0]  T_GAROU   = 3'd3;
    localparam logic [2:0]  T_MSLUGX  = 3'd4;
    localparam logic [19:1] SMA_BANK  = 19'h7FFF2;  // $2FFFE4
    localparam logic [19:1] SMA_BANKG = 19'h7FFE0;  // $2FFFC0 (Garou)
    localparam logic [19:1] SMA_RND_A = 19'h7FFE6;  // $2FFFCC (Garou)
    localparam logic [19:1] SMA_RND_B = 19'h7FFF8;  // $2FFFF0 (Garou)
    localparam logic [15:0] SMA_SEED  = 16'h2345;
    localparam logic [19:1] SMA_CHECK = 19'h7F223;  // $2FE446
    localparam logic [15:0] SMA_WORD  = 16'h9A37;
    localparam logic [8:0]  BASE_0    = 9'h020;     // Window bases in units of 32 KiB
    localparam logic [19:4] MSX_REGS  = 16'hFFFE;   // $2FFFE0-$2FFFEF
    localparam logic [19:0] MSX_TABLE = 20'hDEDD2;  // Questions and answers, 512 bytes a pair

    // Window base - BASE_0 by unscrambled bank number, in 64 KiB for Metal Slug 3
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
    localparam logic [7:0]  SMA_BASE_K [0:54] = '{      // Garou, in 32 KiB
        8'h00, 8'h20, 8'h40, 8'h60, 8'h50, 8'h70, 8'h5A, 8'h7A, 8'h5E, 8'h7E,
        8'h80, 8'hA0, 8'h84, 8'hA4, 8'h88, 8'hA8, 8'h93, 8'hB3, 8'h94, 8'hB4,
        8'h95, 8'hB5, 8'h96, 8'hB6, 8'h97, 8'hB7, 8'h98, 8'hB8, 8'h99, 8'hB9,
        8'h9A, 8'hBA, 8'h8B, 8'hAB, 8'h8C, 8'hAC, 8'h8D, 8'hAD, 8'h8E, 8'hAE,
        8'h8F, 8'hAF, 8'h90, 8'hB0, 8'h91, 8'hB1, 8'h92, 8'hB2, 8'hBA, 8'hBB,
        8'hBC, 8'hBD, 8'hBE, 8'hBF, 8'hC0};

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic         r_rd_q;                       // i_rd last clock
    logic         r_ready;                      // The word has arrived
    logic [15:0]  r_dat;                        // The word
    logic [ 8:0]  r_base;                       // Window base, 32 KiB units
    logic [15:0]  r_rnd;                        // Garou's random number
    logic         r_x_bit;                      // Metal Slug X: the data bit
    logic [ 4:0]  r_x_tail;                     // The last five bits taken
    logic [ 2:0]  r_x_which;                    // Which question it was
    logic [10:0]  r_x_pos;                      // Answer bit
    logic [19:1]  r_x_adr;                      // Its word in the P ROM

    // Combinational signals
    logic         c_sma;                        // An SMA cartridge
    logic         c_check;                      // This read is of the fixed word
    logic [ 5:0]  c_num;                        // Unscrambled bank number
    logic [ 7:0]  c_sma_base;                   // Its window base - BASE_0
    logic         c_bank_wr;                    // A write to the SMA chip's bank register
    logic         c_rnd;                        // This read is of the random number
    logic [ 8:0]  c_page;                       // P ROM A23-A15
    logic         c_x_wr;                       // A write to Metal Slug X's chip, D0 set
    logic         c_x_rd;                       // This read is of the answer bit
    logic [ 2:0]  c_x_which;                    // The question r_x_tail ends
    logic [ 7:0]  c_x_byte;                     // The P ROM byte with the answer bit

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_sma      = (i_type == T_GREEN) || (i_type == T_WHITE) || (i_type == T_GAROU);
    assign c_check    = c_sma && i_adr[21] && (i_adr[19:1] == SMA_CHECK);
    assign c_rnd      = (i_type == T_GAROU) && i_adr[21] &&
                        ((i_adr[19:1] == SMA_RND_A) || (i_adr[19:1] == SMA_RND_B));
    assign c_bank_wr  = i_pbank_wr && c_sma &&
                        (i_adr[19:1] == ((i_type == T_GAROU) ? SMA_BANKG : SMA_BANK));
    assign c_page     = {4'd0, i_adr[19:15]} + (i_adr[21] ? r_base : 9'd0);

    always_comb begin : SMA_UNSCRAMBLE
        c_sma_base = 8'd0;
        case (i_type)
            T_GAROU: begin
                c_num = {i_wdat[12], i_wdat[14], i_wdat[6], i_wdat[7], i_wdat[9], i_wdat[5]};
                if (c_num <= 6'd54) c_sma_base = SMA_BASE_K[c_num];
            end
            T_WHITE: begin
                c_num = {i_wdat[11], i_wdat[12], i_wdat[6], i_wdat[1], i_wdat[3], i_wdat[15]};
                if (c_num <= 6'd48) c_sma_base = SMA_BASE_W[c_num] << 1;
            end
            default: begin
                c_num = {i_wdat[9], i_wdat[3], i_wdat[6], i_wdat[15], i_wdat[12], i_wdat[14]};
                if (c_num <= 6'd48) c_sma_base = SMA_BASE_G[c_num] << 1;
            end
        endcase
    end : SMA_UNSCRAMBLE

    // Metal Slug X
    assign c_x_wr     = i_pbank_wr && (i_type == T_MSLUGX) && (i_adr[19:4] == MSX_REGS) && i_wdat[0];
    assign c_x_rd     = (i_type == T_MSLUGX) && i_adr[21] && (i_adr[19:1] == {MSX_REGS, 3'd4});
    assign c_x_byte   = r_x_pos[3] ? i_prom_dat[7:0] : i_prom_dat[15:8];

    always_comb begin : QUESTION
        case (r_x_tail)
            5'h14:   c_x_which = 3'd1;
            5'h1B:   c_x_which = 3'd2;
            5'h12:   c_x_which = 3'd3;
            5'h0B:   c_x_which = 3'd4;
            5'h08:   c_x_which = 3'd5;
            5'h07:   c_x_which = 3'd6;
            5'h13:   c_x_which = 3'd7;
            default: c_x_which = 3'd0;          // 5'h00
        endcase
    end : QUESTION

    assign o_prom_req = i_rd && !r_rd_q;
    assign o_prom_adr = c_x_rd ? {4'd0, r_x_adr} : {c_page, i_adr[14:1]};
    assign o_ready    = r_ready;
    assign o_dat      = r_dat;
    assign o_bank     = 3'(r_base[8:5] - 4'd1);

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
                r_dat   <= c_check ? SMA_WORD :
                           c_rnd   ? r_rnd :
                           c_x_rd  ? {15'd0, c_x_byte[~r_x_pos[2:0]]} : i_prom_dat;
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
            r_base <= BASE_0 + {1'b0, i_wdat[2:0], 5'd0};
        else if (c_bank_wr)
            r_base <= BASE_0 + {1'b0, c_sma_base};
    end : BANK_LATCH

    // Garou's random number moves on as a read takes it
    always_ff @(posedge i_clk) begin : RANDOM
        if (!i_rst_n)
            r_rnd <= SMA_SEED;
        else if (i_prom_ack && c_rnd)
            r_rnd <= {r_rnd[14:0], r_rnd[2] ^ r_rnd[3] ^ r_rnd[5] ^ r_rnd[6] ^ r_rnd[7] ^
                                   r_rnd[11] ^ r_rnd[12] ^ r_rnd[15]};
    end : RANDOM

    // Metal Slug X's chip
    always_ff @(posedge i_clk) begin : ANSWERS
        if (!i_rst_n) begin
            r_x_bit   <= 1'b0;
            r_x_tail  <= 5'd0;
            r_x_which <= 3'd0;
            r_x_pos   <= 11'h7FF;
            r_x_adr   <= MSX_TABLE[19:1];
        end
        else begin
            // The answer follows its question's 256 bytes
            r_x_adr <= MSX_TABLE[19:1] + {8'd0, r_x_which, 1'b1, r_x_pos[10:4]};
            if (i_pbank_wr && (i_adr[19:1] == {MSX_REGS, 3'd0})) r_x_bit <= i_wdat[0];
            if (c_x_wr)
                case (i_adr[3:1])
                    3'd1: r_x_tail <= {r_x_tail[3:0], r_x_bit};
                    3'd2: r_x_pos  <= r_x_pos + 11'd1;
                    3'd3: begin r_x_which <= c_x_which; r_x_pos <= 11'h7FF; end
                    default: ;
                endcase
            if (i_pbank_wr && (i_adr[19:1] == {MSX_REGS, 3'd5})) begin
                r_x_tail <= 5'd0;
                r_x_pos  <= 11'h7FF;
            end
        end
    end : ANSWERS

endmodule : ng_cart
`default_nettype wire
