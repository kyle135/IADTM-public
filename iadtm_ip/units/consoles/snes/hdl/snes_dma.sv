//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_dma.sv
//  Module:      snes_dma
//  Description:
//      5A22 general-purpose DMA ($420B) and H-blank DMA ($420C) with the eight channel
//      register sets $43x0-$43xA ($43xB/$43xF share one scratch byte).
//        $43x0 DMAP  bit7 direction (0 = A->B), bit6 HDMA indirect, bits4:3 A-bus step
//                    (00 +1, 10 -1, 01/11 fixed), bits2:0 transfer mode
//        $43x1 BBAD  B-bus register $21xx       $43x2-$43x4 A1T/A1B A-bus address
//        $43x5-$43x6 DAS byte count (0 = 65536) / HDMA indirect address
//        $43x7 DASB  HDMA indirect bank         $43x8-$43x9 A2A HDMA table address
//        $43xA NLTR  HDMA line counter (bit7 = repeat)
//      Transfer modes (B-bus offsets): 0 {0}, 1 {0,1}, 2/6 {0,0}, 3/7 {0,0,1,1},
//      4 {0,1,2,3}, 5 {0,1,0,1}.
//      The engine owns the buses while o_busy is high: the system must hold the CPU
//      (i_hold of snes_cpu_io) and switch its bus to o_a_*/o_b_*. One byte takes an 8
//      master clock slot: A-bus (or B-bus) read in clocks 0-5, data latched in clock 4,
//      destination write pulse in clock 6. HDMA runs at the start of H-blank on every
//      visible line (init at line 0) and between GP DMA bytes. Start-up overhead and
//      DRAM refresh alignment are not modelled.
//      i_wait (the A-bus data is not valid yet, e.g. a cartridge cache miss) holds the
//      slot at clock 4, before the latch, until it falls; the read stays on the bus.
//
//  Date:        2026-11-04
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_dma
(   //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // [CLK] 21.477 MHz master clock
    input  wire          i_rst_n,               // Active-low synchronous reset
    input  wire          i_we,                  // CPU register write strobe (banks $00-$3F/$80-$BF)
    input  wire          i_re,                  // CPU register read cycle (level)
    input  wire  [15:0]  i_adr,                 // CPU address (bits 15:0)
    input  wire  [7:0]   i_dat,                 // CPU write data
    input  wire  [8:0]   i_v,                   // V counter
    input  wire          i_hblank,              // In H-blank
    input  wire          i_vblank,              // In V-blank
    input  wire  [7:0]   i_a_dat,               // A-bus read data
    input  wire  [7:0]   i_b_dat,               // B-bus read data
    input  wire          i_wait,                // A-bus data not valid yet: hold at the latch
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [7:0]   o_dat,                 // Register read data
    output logic         o_hit,                 // Read of a $43xx register
    output logic         o_busy,                // DMA owns the bus (hold the CPU)
    output logic [23:0]  o_a_adr,               // A-bus address
    output logic         o_a_rd,                // A-bus read
    output logic         o_a_wr,                // A-bus write pulse
    output logic [7:0]   o_b_adr,               // B-bus address ($21xx low byte)
    output logic         o_b_rd,                // B-bus read
    output logic         o_b_wr,                // B-bus write pulse
    output logic [7:0]   o_wdat                 // Write data for either bus
);

    typedef enum logic [3:0] {
        S_IDLE, S_GP, S_CHSTART, S_CHECK, S_XFER, S_HDR, S_IND0, S_IND1, S_CHNEXT
    } state_t;

    state_t      r_st;
    logic [2:0]  r_ch;
    logic [2:0]  r_slot;
    logic [1:0]  r_gidx, r_hidx;
    logic [7:0]  r_dat;
    logic        r_init;
    logic        r_hi_req, r_hd_req;
    logic [8:0]  r_v_q;
    logic        r_hb_q;
    logic [7:0]  r_gp_en, r_hd_en, r_hd_act, r_do_xfer;

    logic [7:0]  r_dmap  [8];
    logic [7:0]  r_bbad  [8];
    logic [15:0] r_a1t   [8];
    logic [7:0]  r_a1b   [8];
    logic [15:0] r_das   [8];
    logic [7:0]  r_dasb  [8];
    logic [15:0] r_a2a   [8];
    logic [7:0]  r_nltr  [8];
    logic [7:0]  r_unus  [8];

    //-----------------------------------------------------------------------------------
    // Register decode
    //-----------------------------------------------------------------------------------
    logic        w_is43;
    logic [2:0]  w_rch;
    logic [3:0]  w_rreg;
    assign w_is43 = (i_adr[15:7] == 9'h086);
    assign w_rch  = i_adr[6:4];
    assign w_rreg = i_adr[3:0];

    assign o_hit = i_re && w_is43;
    always_comb begin : READ
        case (w_rreg)
            4'h0:    o_dat = r_dmap[w_rch];
            4'h1:    o_dat = r_bbad[w_rch];
            4'h2:    o_dat = r_a1t[w_rch][7:0];
            4'h3:    o_dat = r_a1t[w_rch][15:8];
            4'h4:    o_dat = r_a1b[w_rch];
            4'h5:    o_dat = r_das[w_rch][7:0];
            4'h6:    o_dat = r_das[w_rch][15:8];
            4'h7:    o_dat = r_dasb[w_rch];
            4'h8:    o_dat = r_a2a[w_rch][7:0];
            4'h9:    o_dat = r_a2a[w_rch][15:8];
            4'hA:    o_dat = r_nltr[w_rch];
            4'hB,
            4'hF:    o_dat = r_unus[w_rch];
            default: o_dat = 8'h00;
        endcase
    end : READ

    //-----------------------------------------------------------------------------------
    // Current channel view and bus drive
    //-----------------------------------------------------------------------------------
    /* verilator lint_off UNUSEDSIGNAL */
    logic [7:0]  w_dmap;                // bit 5 is unused by the hardware
    /* verilator lint_on UNUSEDSIGNAL */
    logic [7:0]  w_nltr;
    logic [15:0] w_a1t, w_das, w_a2a;
    logic        w_fetch, w_op, w_dir, w_src_b, w_hold;
    logic [1:0]  w_idx;
    logic [2:0]  w_ulen;
    logic [7:0]  w_off;
    logic [23:0] w_a;
    logic [7:0]  w_dec;
    logic [15:0] w_das_n;
    logic [7:0]  w_gp_en_n;
    logic [2:0]  w_gp_ch;
    logic        w_done;

    assign w_dmap  = r_dmap[r_ch];
    assign w_nltr  = r_nltr[r_ch];
    assign w_a1t   = r_a1t[r_ch];
    assign w_das   = r_das[r_ch];
    assign w_a2a   = r_a2a[r_ch];
    assign w_fetch = (r_st == S_HDR) || (r_st == S_IND0) || (r_st == S_IND1);
    assign w_op    = (r_st == S_GP) || (r_st == S_XFER) || w_fetch;
    assign w_hold  = i_wait && !w_src_b && (r_slot == 3'd4);
    assign w_dir   = w_dmap[7] && !w_fetch;
    assign w_src_b = w_dir;
    assign w_idx   = (r_st == S_GP) ? r_gidx : r_hidx;

    always_comb begin : UNIT
        case (w_dmap[2:0])
            3'd0:         begin w_ulen = 3'd1; w_off = 8'd0; end
            3'd1:         begin w_ulen = 3'd2; w_off = {7'd0, w_idx[0]}; end
            3'd2, 3'd6:   begin w_ulen = 3'd2; w_off = 8'd0; end
            3'd3, 3'd7:   begin w_ulen = 3'd4; w_off = {7'd0, w_idx[1]}; end
            3'd4:         begin w_ulen = 3'd4; w_off = {6'd0, w_idx}; end
            default:      begin w_ulen = 3'd4; w_off = {7'd0, w_idx[0]}; end   // mode 5
        endcase
    end : UNIT

    always_comb begin : A_ADDR
        if (r_st == S_GP)            w_a = {r_a1b[r_ch], w_a1t};
        else if (r_st == S_XFER && w_dmap[6]) w_a = {r_dasb[r_ch], w_das};
        else                         w_a = {r_a1b[r_ch], w_a2a};
    end : A_ADDR

    assign o_a_adr = w_a;
    assign o_b_adr = r_bbad[r_ch] + w_off;
    assign o_a_rd  = w_op && !w_src_b && (r_slot <= 3'd5);
    assign o_b_rd  = w_op &&  w_src_b && (r_slot <= 3'd5);
    assign o_a_wr  = w_op && !w_fetch &&  w_dir && (r_slot == 3'd6);
    assign o_b_wr  = w_op && !w_fetch && !w_dir && (r_slot == 3'd6);
    assign o_wdat  = r_dat;

    assign o_busy  = (r_st != S_IDLE) || r_hi_req || r_hd_req || (r_gp_en != 8'h00);

    assign w_dec   = w_nltr - 8'd1;
    assign w_das_n = w_das - 16'd1;
    assign w_done  = (w_das_n == 16'd0);
    assign w_gp_en_n = r_gp_en & ~(w_done ? (8'd1 << r_ch) : 8'd0);

    function automatic logic [2:0] lowest(input logic [7:0] m);
        logic [2:0] r;
        r = 3'd0;
        for (int i = 7; i >= 0; i--) if (m[i]) r = 3'(i);
        return r;
    endfunction
    assign w_gp_ch = lowest(r_gp_en);

    //-----------------------------------------------------------------------------------
    // Sequencer
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : ENGINE
        if (!i_rst_n) begin
            r_st      <= S_IDLE;
            r_ch      <= 3'd0;
            r_slot    <= 3'd0;
            r_gidx    <= 2'd0;
            r_hidx    <= 2'd0;
            r_dat     <= 8'h00;
            r_init    <= 1'b0;
            r_hi_req  <= 1'b0;
            r_hd_req  <= 1'b0;
            r_v_q     <= 9'd0;
            r_hb_q    <= 1'b0;
            r_gp_en   <= 8'h00;
            r_hd_en   <= 8'h00;
            r_hd_act  <= 8'h00;
            r_do_xfer <= 8'h00;
            for (int i = 0; i < 8; i++) begin
                r_dmap[i] <= 8'hFF; r_bbad[i] <= 8'hFF; r_a1t[i] <= 16'hFFFF;
                r_a1b[i]  <= 8'hFF; r_das[i]  <= 16'hFFFF; r_dasb[i] <= 8'hFF;
                r_a2a[i]  <= 16'hFFFF; r_nltr[i] <= 8'hFF; r_unus[i] <= 8'hFF;
            end
        end
        else begin
            r_v_q  <= i_v;
            r_hb_q <= i_hblank;
            if (r_hd_en != 8'h00 && i_v == 9'd0 && r_v_q != 9'd0) r_hi_req <= 1'b1;
            if (r_hd_en != 8'h00 && i_hblank && !r_hb_q && !i_vblank) r_hd_req <= 1'b1;

            if (w_op && r_slot == 3'd4 && !w_hold) r_dat <= w_src_b ? i_b_dat : i_a_dat;
            if (w_op && !w_hold) r_slot <= r_slot + 3'd1;

            //---------------------------------------------------------------------------
            // CPU register writes (the CPU is held whenever the engine is busy)
            //---------------------------------------------------------------------------
            if (i_we) begin
                if (i_adr == 16'h420B) r_gp_en <= i_dat;
                else if (i_adr == 16'h420C) r_hd_en <= i_dat;
                else if (w_is43) begin
                    case (w_rreg)
                        4'h0:    r_dmap[w_rch] <= i_dat;
                        4'h1:    r_bbad[w_rch] <= i_dat;
                        4'h2:    r_a1t[w_rch][7:0]  <= i_dat;
                        4'h3:    r_a1t[w_rch][15:8] <= i_dat;
                        4'h4:    r_a1b[w_rch] <= i_dat;
                        4'h5:    r_das[w_rch][7:0]  <= i_dat;
                        4'h6:    r_das[w_rch][15:8] <= i_dat;
                        4'h7:    r_dasb[w_rch] <= i_dat;
                        4'h8:    r_a2a[w_rch][7:0]  <= i_dat;
                        4'h9:    r_a2a[w_rch][15:8] <= i_dat;
                        4'hA:    r_nltr[w_rch] <= i_dat;
                        4'hB,
                        4'hF:    r_unus[w_rch] <= i_dat;
                        default: ;
                    endcase
                end
            end

            //---------------------------------------------------------------------------
            // Engine
            //---------------------------------------------------------------------------
            case (r_st)
                S_IDLE: begin
                    if (r_hi_req) begin
                        r_hi_req <= 1'b0; r_init <= 1'b1; r_ch <= 3'd0; r_st <= S_CHSTART;
                    end
                    else if (r_hd_req) begin
                        r_hd_req <= 1'b0; r_init <= 1'b0; r_ch <= 3'd0; r_st <= S_CHSTART;
                    end
                    else if (r_gp_en != 8'h00) begin
                        r_ch <= w_gp_ch; r_st <= S_GP;
                    end
                end

                S_GP: if (r_slot == 3'd7) begin
                    case (w_dmap[4:3])
                        2'b00:   r_a1t[r_ch] <= w_a1t + 16'd1;
                        2'b10:   r_a1t[r_ch] <= w_a1t - 16'd1;
                        default: ;
                    endcase
                    r_das[r_ch] <= w_das_n;
                    r_gidx <= w_done ? 2'd0 : ({1'b0, r_gidx} + 3'd1 == w_ulen) ? 2'd0 : r_gidx + 2'd1;
                    r_gp_en <= w_gp_en_n;
                    if (r_hi_req || r_hd_req) r_st <= S_IDLE;
                    else if (w_done) begin
                        if (w_gp_en_n == 8'h00) r_st <= S_IDLE;
                        else r_ch <= lowest(w_gp_en_n);
                    end
                end

                S_CHSTART: begin
                    if (r_init) begin
                        if (r_hd_en[r_ch]) begin
                            r_a2a[r_ch] <= w_a1t;
                            r_hidx <= 2'd0;
                            r_st <= S_HDR;
                        end
                        else begin
                            r_hd_act[r_ch] <= 1'b0;
                            r_st <= S_CHNEXT;
                        end
                    end
                    else if (r_hd_en[r_ch] && r_hd_act[r_ch]) begin
                        r_hidx <= 2'd0;
                        r_st <= r_do_xfer[r_ch] ? S_XFER : S_CHECK;
                    end
                    else r_st <= S_CHNEXT;
                end

                S_XFER: if (r_slot == 3'd7) begin
                    if (w_dmap[6]) r_das[r_ch] <= w_das + 16'd1;
                    else           r_a2a[r_ch] <= w_a2a + 16'd1;
                    if ({1'b0, r_hidx} + 3'd1 == w_ulen) begin
                        r_hidx <= 2'd0;
                        r_st <= S_CHECK;
                    end
                    else r_hidx <= r_hidx + 2'd1;
                end

                S_CHECK: begin
                    // All eight bits count, so $80 means 128 lines with one write, not repeat.
                    r_nltr[r_ch] <= w_dec;
                    if (w_dec[6:0] == 7'd0) r_st <= S_HDR;
                    else begin
                        r_do_xfer[r_ch] <= w_dec[7];
                        r_st <= S_CHNEXT;
                    end
                end

                S_HDR: if (r_slot == 3'd7) begin
                    r_nltr[r_ch] <= r_dat;
                    r_a2a[r_ch]  <= w_a2a + 16'd1;
                    if (r_dat == 8'h00) begin
                        r_hd_act[r_ch]  <= 1'b0;
                        r_do_xfer[r_ch] <= 1'b0;
                        r_st <= S_CHNEXT;
                    end
                    else begin
                        r_hd_act[r_ch]  <= 1'b1;
                        r_do_xfer[r_ch] <= 1'b1;
                        r_st <= w_dmap[6] ? S_IND0 : S_CHNEXT;
                    end
                end

                S_IND0: if (r_slot == 3'd7) begin
                    r_das[r_ch][7:0] <= r_dat;
                    r_a2a[r_ch] <= w_a2a + 16'd1;
                    r_st <= S_IND1;
                end

                S_IND1: if (r_slot == 3'd7) begin
                    r_das[r_ch][15:8] <= r_dat;
                    r_a2a[r_ch] <= w_a2a + 16'd1;
                    r_st <= S_CHNEXT;
                end

                S_CHNEXT: begin
                    if (r_ch == 3'd7) r_st <= S_IDLE;
                    else begin
                        r_ch <= r_ch + 3'd1;
                        r_st <= S_CHSTART;
                    end
                end

                default: r_st <= S_IDLE;
            endcase
        end
    end : ENGINE

endmodule
`default_nettype wire
