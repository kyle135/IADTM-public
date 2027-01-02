//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_scu.sv
//  Module:      ss_scu
//  Description:
//      System Control Unit: the bridge from the C-bus to the A-bus (cartridge CS0/CS1,
//      dummy, CD block CS2) and the B-bus (SCSP, VDP1, VDP2), its own registers, the
//      interrupt controller in front of the master SH-2, DMA levels 0-2 (a C-bus master
//      and an A/B-bus master), timers 0 and 1, and the SCU DSP (ss_scu_dsp).
//
//      CPU cycles to the A- and B-bus pass straight through (region and offset from
//      ss_map). DMA (direct mode, Gate 4 step 3) is a master on the C-bus (o_dma_*,
//      ss_cbus master 0); its A- and B-bus cycles come back through ss_map to this
//      module's CPU port. The timers and DMA are described where they are built below.
//
//      Interrupts (SCU manual 2.2 and 3.5; Gate 4 step 1, doc/SS_GATE4.md). Each source
//      sets its IST bit on its rising edge and leaves a request pending: bits 0-13 as in
//      the manual's table 2.1 (V-blank in and out, H-blank in, timer 0 and 1, DSP end,
//      sound, SMPC, pad, the DMA ends of levels 2, 1 and 0, DMA illegal, sprite draw
//      end), and bits 16-31 the A-bus's external interrupts 0-15. An A-bus request
//      (i_abus_irq) is taken while AIACK is 1: its type data (i_abus_ivec) sets those
//      bits and AIACK drops until the CPU writes 1 again (decision C). o_irl is the
//      highest level among the pending requests that IMS lets through (IMS bit 15 masks
//      all sixteen A-bus ones). When the master fetches the vector (i_iack, at the
//      level it took) the SCU answers the pending unmasked source of that level with
//      the lowest bit (vector H'40 + bit), holds o_ivec_ready until i_iack drops, and
//      that request ends; IST keeps the bit until the CPU writes 0 to it (a write ANDs,
//      decision A). Bit 5 is the DSP's end (ENDI).
//
//      Registers (manual 3.1): the DMA set registers of levels 0-2 (H'00-H'54), the
//      timers (H'90-H'98), IMS (H'A0, H'BFFF after reset), IST (H'A4), AIACK (H'A8), the
//      A-bus setting and refresh registers (H'B0-H'B8, AREF H'10 after reset), RSEL
//      (H'C4) and VER (H'C8, SCU_VER). DxAD is H'101 and DxMD H'7 after reset. The
//      writable fields read back what was written, even those the manual calls
//      write-only (decision B); unused bits and addresses read 0. DSTP (H'60) and DSTA
//      (H'7C) as decision D. H'80-H'8C are the DSP's ports PPAF, PPD, PDA, PDD
//      (ss_scu_dsp, Gate 4 step 6).
//
//      The DSP's D0 transfers share the DMA engine's C-bus master port: a cycle keeps
//      the port until its ready is taken; between cycles the engine goes first, so a
//      level transfer and a DSP transfer running together take turns (decision I).
//
//      Every port uses the core's req/ready handshake (see ss_cbus).
//  Date:        2026-12-17
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_scu
#(  parameter logic [3:0] SCU_VER = 4'h4      // VER H'C8 (VERIFY)
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // System clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // CPU side: A-bus, B-bus and SCU regions   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_cpu_req,            // Cycle request
    input  wire  [4:0]    i_cpu_rgn,            // Region (SS_RGN_*)
    input  wire  [24:0]   i_cpu_ofs,            // Offset in the region
    input  wire           i_cpu_we,             // Write
    input  wire  [3:0]    i_cpu_be,             // Byte enables
    input  wire  [31:0]   i_cpu_wdat,           // Write data
    output logic          o_cpu_ready,          // Cycle done
    output logic [31:0]   o_cpu_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // DMA on the C-bus (to ss_cbus master 0)   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_dma_req,            // Cycle request
    output logic [26:0]   o_dma_adr,            // Byte address
    output logic          o_dma_we,             // Write
    output logic [3:0]    o_dma_be,             // Byte enables
    output logic [31:0]   o_dma_wdat,           // Write data
    output logic          o_dma_burst,          // A read from WRAM-H, and the next longword follows
    output logic          o_dma_busy,           // The engine has a transfer running or waiting
    input  wire           i_dma_ready,          // Cycle done
    input  wire  [31:0]   i_dma_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // A-bus (cartridge, CD block)              // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_a_req,              // Cycle request
    output logic [4:0]    o_a_rgn,              // SS_RGN_CS0/CS1/DUMMY/CS2
    output logic [24:0]   o_a_ofs,              // Offset in the region
    output logic          o_a_we,               // Write
    output logic [3:0]    o_a_be,               // Byte enables
    output logic [31:0]   o_a_wdat,             // Write data
    input  wire           i_a_ready,            // Cycle done
    input  wire  [31:0]   i_a_rdat,             // Read data
    //------------------------------------------//---------------------------------------
    // B-bus (SCSP, VDP1, VDP2)                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_b_req,              // Cycle request
    output logic [4:0]    o_b_rgn,              // SS_RGN_SNDRAM .. SS_RGN_VDP2_REG
    output logic [24:0]   o_b_ofs,              // Offset in the region
    output logic          o_b_we,               // Write
    output logic [3:0]    o_b_be,               // Byte enables
    output logic [31:0]   o_b_wdat,             // Write data
    input  wire           i_b_ready,            // Cycle done
    input  wire  [31:0]   i_b_rdat,             // Read data
    //------------------------------------------//---------------------------------------
    // Interrupt sources                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_vblank_in,          // VDP2: V-blank start
    input  wire           i_vblank_out,         // VDP2: V-blank end
    input  wire           i_hblank_in,          // VDP2: H-blank start
    input  wire           i_vdp1_end,           // VDP1: sprite draw end
    input  wire           i_scsp_irq,           // SCSP: sound request
    input  wire           i_smpc_irq,           // SMPC: system manager
    input  wire           i_pad_irq,            // SMPC: pad interrupt
    input  wire           i_abus_irq,           // A-bus interrupt request (level)
    input  wire  [15:0]   i_abus_ivec,          // A-bus interrupt type data: the
                                                // external interrupts 0-15 it raises
    //------------------------------------------//---------------------------------------
    // Master SH-2 interrupt lines              // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [3:0]    o_irl,                // Level on the master's IRL3-0
    input  wire           i_iack,               // Master's external vector fetch
    input  wire  [3:0]    i_iack_lvl,           // Level acknowledged
    output logic          o_ivec_ready,         // Vector valid
    output logic [7:0]    o_ivec                // Vector number
);
    `include "ss_defs.svh"

    wire to_scu = (i_cpu_rgn == SS_RGN_SCU);
    wire to_a   = (i_cpu_rgn == SS_RGN_CS0) || (i_cpu_rgn == SS_RGN_CS1) ||
                  (i_cpu_rgn == SS_RGN_DUMMY) || (i_cpu_rgn == SS_RGN_CS2);

    //-----------------------------------------------------------------------------------
    // Registers (SCU manual 3.1-3.7). A cycle is taken in the first clock its request is
    // seen and ready comes the clock after (as Gate 3's ss_regfile did).
    // Writable fields read back what was written (decision B, doc/SS_GATE4.md); bits
    // the manual leaves unused read 0, and so do unused addresses.
    //-----------------------------------------------------------------------------------
    logic        r_ack;
    logic [31:0] r_rdat;
    wire        w_rq     = i_cpu_req && to_scu;
    wire  [5:0] w_idx    = i_cpu_ofs[7:2];
    wire        w_take   = w_rq && !r_ack;
    wire        w_wr     = w_take && i_cpu_we;
    wire [31:0] w_bem    = {{8{i_cpu_be[3]}}, {8{i_cpu_be[2]}}, {8{i_cpu_be[1]}}, {8{i_cpu_be[0]}}};

    // DMA set registers, levels 0-2 (offsets H'00, H'20, H'40)
    logic [26:0] r_dr  [3], r_dw [3];
    logic [19:0] r_dc  [3];
    logic        r_dra [3], r_den [3], r_dmod [3], r_drup [3], r_dwup [3];
    logic [2:0]  r_dwa [3], r_dft [3];
    logic [2:0]  w_go;                          // DxGO written 1 with DxEN set
    // Timers
    logic [9:0]  r_t0c;
    logic [8:0]  r_t1s;
    logic        r_t1md, r_tenb;
    // Interrupts, A-bus, SCU control
    logic [15:0] r_ims;
    logic [31:0] r_ist, r_pend, r_src_q;
    logic        r_aiack;
    logic [31:0] r_asr0, r_asr1;
    logic [4:0]  r_aref;
    logic        r_rsel;
    logic        r_iack_q, r_vok;
    logic [4:0]  r_vbit;

    localparam logic [31:0] ASR0_BITS = 32'h7FFD_7FFD;   // figure 3.24
    localparam logic [31:0] ASR1_BITS = 32'h700D_7FFD;   // figure 3.25

    function automatic logic [31:0] f_merge(input logic [31:0] old, input logic [31:0] d,
                                            input logic [31:0] m);
        return (old & ~m) | (d & m);
    endfunction

    // The internal sources, IST bits 0-13 (table 2.1)
    logic        w_t0_irq, w_t1_irq;            // the timers' events (below)
    logic [2:0]  w_dma_end;                     // DMA end, [l] for level l (below)
    logic        w_dma_ill;                     // DMA illegal (below)
    logic        w_dsp_end;
    wire  [31:0] w_src = {16'd0, 2'b00, i_vdp1_end, w_dma_ill, w_dma_end[0], w_dma_end[1],
                          w_dma_end[2], i_pad_irq, i_smpc_irq, i_scsp_irq, w_dsp_end,
                          w_t1_irq, w_t0_irq, i_hblank_in, i_vblank_out, i_vblank_in};
    // Each bit's level (table 2.1)
    function automatic logic [3:0] f_lvl(input int b);
        case (b)
            0: return 4'hF;  1: return 4'hE;  2: return 4'hD;  3: return 4'hC;
            4: return 4'hB;  5: return 4'hA;  6: return 4'h9;  7: return 4'h8;
            8: return 4'h8;  9: return 4'h6; 10: return 4'h6; 11: return 4'h5;
           12: return 4'h3; 13: return 4'h2;
           16, 17, 18, 19: return 4'h7;
           20, 21, 22, 23: return 4'h4;
           24, 25, 26, 27, 28, 29, 30, 31: return 4'h1;
            default: return 4'h0;
        endcase
    endfunction
    // IMS bit 15 masks all sixteen A-bus interrupts
    wire  [31:0] w_masked = {{16{r_ims[15]}}, 2'b11, r_ims[13:0]};
    wire  [31:0] w_live   = r_pend & ~w_masked;
    logic [3:0]  w_lvl;                         // the level o_irl shows
    logic [4:0]  w_pick;                        // the bit answered at i_iack_lvl
    logic        w_pick_ok;
    logic [4:0]  w_top;                         // the live bit with the highest level
    always_comb begin
        w_lvl = 4'h0; w_pick = 5'd0; w_pick_ok = 1'b0; w_top = 5'd0;
        for (int b = 31; b >= 0; b--) begin
            if (w_live[b] && f_lvl(b) >= w_lvl) begin w_lvl = f_lvl(b); w_top = 5'(b); end
            if (w_live[b] && f_lvl(b) == i_iack_lvl) begin w_pick = 5'(b); w_pick_ok = 1'b1; end
        end
    end

    //-----------------------------------------------------------------------------------
    // Timers (manual 2.2 and 3.4; Gate 4 step 2). Timer 0 counts H-blank-in and clears at
    // V-blank-out; it fires when it becomes equal to T0C (T0C = 0: with V-blank-out).
    // Timer 1 loads T1S (0 is 512) at an H-blank-in that finds it stopped, then counts
    // down one each 4 system clocks (a dot); at 0 it stops and fires, on every line
    // (T1MD = 0) or only while timer 0 equals T0C (T1MD = 1). The counters always run;
    // TENB lets their events through (decision E). An event is a one-clock pulse: an
    // IST bit and, from step 3, a DMA start factor.
    //-----------------------------------------------------------------------------------
    logic [9:0]  r_t0;
    logic [9:0]  r_t1;
    logic        r_t1run;
    logic [1:0]  r_t1div;
    logic        r_t0_ev, r_t1_ev;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_t0 <= '0; r_t1 <= '0; r_t1run <= 1'b0; r_t1div <= '0;
            r_t0_ev <= 1'b0; r_t1_ev <= 1'b0;
        end else begin
            r_t0_ev <= 1'b0; r_t1_ev <= 1'b0;
            if (i_vblank_out) begin
                r_t0 <= '0;
                r_t0_ev <= r_tenb && (r_t0c == 10'd0);
            end else if (i_hblank_in) begin
                r_t0 <= r_t0 + 10'd1;
                r_t0_ev <= r_tenb && (r_t0 + 10'd1 == r_t0c);
            end
            if (i_hblank_in && !r_t1run) begin
                r_t1    <= (r_t1s == 9'd0) ? 10'd512 : {1'b0, r_t1s};
                r_t1run <= 1'b1;
                r_t1div <= '0;
            end else if (r_t1run && i_ce) begin
                r_t1div <= r_t1div + 2'd1;
                if (r_t1div == 2'd3) begin
                    r_t1 <= r_t1 - 10'd1;
                    if (r_t1 == 10'd1) begin
                        r_t1run <= 1'b0;
                        r_t1_ev <= r_tenb && (!r_t1md || r_t0 == r_t0c);
                    end
                end
            end
        end
    end
    assign w_t0_irq = r_t0_ev;
    assign w_t1_irq = r_t1_ev;

    //-----------------------------------------------------------------------------------
    // DMA, direct mode (manual 2.1 and 3.2; Gate 4 step 3). One engine serves the three
    // levels: a level starts when DxEN is set and its start factor comes (DxFT, latched
    // here until the engine takes it) or, with DxFT = 7, when DxGO is written; when the
    // engine is free it takes the highest level waiting (2, then 1, then 0) and runs
    // that transfer to its end (decision F). Every cycle is a C-bus master cycle
    // (ss_cbus master 0), which ss_map sends to WRAM-H or back through this module's
    // CPU port to the A- or B-bus. Like the SH-2s, the engine steps only on i_ce clocks:
    // ss_cbus holds a cycle's ready until one.
    //
    // The transfer moves bytes through an 8-byte buffer (figure 2.1). Reads are aligned
    // longwords (from WRAM-H as parts of a line fill, o_dma_burst, so that the DDR is read
    // 16 bytes at a time): the first takes the bytes from DxR's offset, and after each the read
    // address moves to the next longword (DxRA = 1) or stays (DxRA = 0, a FIFO). Writes
    // are units of 4 bytes, or 2 on the B-bus, each with the byte enables of the bytes
    // it holds (fewer at an unaligned start or at the end). Two B-bus units that make an
    // aligned longword (an add value of 2) go out as one cycle, as an SH-2's longword write
    // to the B-bus does; after each the write
    // address moves from the unit's start by DxWA's add value (0, 2, 4, ... 128 bytes).
    // DxC counts bytes; 0 means 1 MB at level 0 and 4 KB at levels 1 and 2. At the end
    // DxR and DxW take the final addresses if DxRUP / DxWUP are set, and the level's
    // end interrupt fires. The C-bus side is WRAM-H only, and a write there always adds
    // 4. A transfer the SCU cannot make (decision G: anything but WRAM-H, the A-bus and
    // the B-bus on either side, a write to the A-bus, a read from the VDP2, both sides
    // on one bus) moves nothing and raises DMA illegal instead.
    //
    // Indirect mode (DxMOD = 1, Gate 4 step 4): DxW points to a table in memory of
    // three longwords per transfer: the count, the write address, the read address,
    // whose bit 31 marks the last entry. The engine reads an entry, makes that transfer
    // as above (DxAD's add values; each entry checked as a direct start is), and goes
    // on to the next until the last; then the level's end interrupt. With DxWUP, DxW
    // takes the address after the last entry; DxR is not changed (decision H).
    //
    // While a transfer runs or waits (o_dma_busy), ss_cbus holds an SH-2's accesses to the A-
    // and B-bus (ST-210, No. 12) and its writes to the levels' registers. Sega forbids the
    // latter (No. 23), yet the US BIOS starts a second transfer right after a first.
    //
    // DSTP (H'60) bit 0 stops the transfer and drops every waiting start; DSTA (H'7C)
    // shows DxMV (running) and DxWT (waiting) per level (decision D).
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] { E_IDLE, E_RUN, E_END, E_TBL } e_state_t;
    e_state_t    e_st;
    logic [1:0]  e_lvl;
    logic [26:0] e_src, e_dst;
    logic [20:0] e_cnt, e_rd_rem;               // bytes still to write / to read
    logic        e_ra, e_b;                     // read add; destination on the B-bus
    logic [7:0]  e_add;                         // write add, bytes
    logic [7:0]  e_buf [8];
    logic [3:0]  e_n;                           // bytes in the buffer
    logic        e_req, e_we;                   // a cycle out; it is a write
    logic [3:0]  e_be;
    logic [31:0] e_wdat;
    logic [26:0] e_adr;
    logic [2:0]  e_take;                        // bytes the cycle moves
    logic [2:0]  r_trig;                        // a start waiting, per level
    logic        e_ind, e_last;                 // indirect; this entry is the last
    logic [26:0] e_tbl;                         // indirect: the next entry's address
    logic [1:0]  e_ti;                          // indirect: longwords of it read
    logic [31:0] e_tc, e_tw;                    // indirect: its count, write address
    logic        e_ra_l;                        // DxRA, DxWA of the level running
    logic [2:0]  e_wa_l;
    logic        r_end_ev [3];
    logic        r_ill_ev;

    // Where an address goes (ss_map's windows, SS_HARDWARE.md)
    function automatic logic [2:0] f_bus(input logic [26:0] a);  // 0 C, 1 A, 2 B, 3 none
        if (a >= 27'h600_0000 && a < 27'h610_0000) return 3'd0;   // WRAM-H
        if (a >= 27'h200_0000 && a < 27'h590_0000) return 3'd1;   // A-bus CS0-CS2
        if (a >= 27'h5A0_0000 && a < 27'h5FC_0000) return 3'd2;   // B-bus
        return 3'd3;            // the BIOS, SMPC, backup RAM, WRAM-L, MINIT/SINIT, the
                                // SCU, and addresses outside every window (ss_map)
    endfunction
    function automatic logic [7:0] f_add(input logic [2:0] bd, input logic [2:0] wa);
        if (bd == 3'd0) return 8'd4;                              // WRAM-H: 4
        return (wa == 3'd0) ? 8'd0 : 8'd1 << wa;
    endfunction
    function automatic bit f_illegal(input logic [26:0] r, input logic [26:0] w);
        logic [2:0] bs, bd;
        bs = f_bus(r); bd = f_bus(w);
        return bs == 3'd3 || bd == 3'd3 || bd == 3'd1 || bs == bd ||
               (r >= 27'h5E0_0000 && r < 27'h5FC_0000);         // a read from the VDP2
    endfunction
    function automatic logic [20:0] f_count(input int l, input logic [19:0] c);
        if (l == 0) return (c == 20'd0) ? 21'h10_0000 : {1'b0, c};
        return (c[11:0] == 12'd0) ? 21'h1000 : {9'd0, c[11:0]};
    endfunction

    // The C-bus master port: its owner, the engine (0) or the DSP (1). The owner keeps
    // it while its request is up; between cycles the engine goes first.
    logic        d_req, d_we;
    logic [26:0] d_adr;
    logic [3:0]  d_be;
    logic [31:0] d_wdat;
    logic        r_own;
    wire         w_own   = (r_own ? d_req : e_req) ? r_own : !e_req;
    wire         w_e_rdy = i_dma_ready && !w_own;
    wire         w_d_rdy = i_dma_ready &&  w_own;
    always_ff @(posedge i_clk)
        if (!i_rst_n) r_own <= 1'b0;
        else          r_own <= w_own;

    // The start factors, DxFT 0-6
    wire  [6:0]  w_fact = {i_vdp1_end, i_scsp_irq, r_t1_ev, r_t0_ev, i_hblank_in,
                           i_vblank_out, i_vblank_in};
    wire         w_stop = w_wr && w_idx == 6'h18 && i_cpu_be[0] && i_cpu_wdat[0];  // DSTP

    // The write unit at e_dst: its size, the bytes it takes, its lanes
    wire         w_wide  = e_b && e_add == 8'd2 && e_dst[1:0] == 2'd0 && e_cnt >= 21'd4;
    wire         w_half  = e_b && !w_wide;
    wire  [2:0]  w_unit  = w_half ? 3'd2 : 3'd4;
    wire  [1:0]  w_off   = w_half ? {1'b0, e_dst[0]} : e_dst[1:0];
    wire  [2:0]  w_room  = w_unit - {1'b0, w_off};
    wire  [2:0]  w_wn    = (e_cnt < 21'(w_room)) ? e_cnt[2:0] : w_room;
    wire  [1:0]  w_lane0 = e_dst[1:0];       // the first byte's lane
    wire  [2:0]  w_rn    = (e_rd_rem < 21'(3'd4 - {1'b0, e_src[1:0]}))
                           ? e_rd_rem[2:0] : (3'd4 - {1'b0, e_src[1:0]});

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            e_st <= E_IDLE; e_lvl <= '0; e_src <= '0; e_dst <= '0; e_cnt <= '0;
            e_rd_rem <= '0; e_ra <= 1'b0; e_b <= 1'b0; e_add <= '0; e_n <= '0;
            e_req <= 1'b0; e_we <= 1'b0; e_be <= '0; e_wdat <= '0;
            e_adr <= '0; e_take <= '0; r_trig <= '0; r_ill_ev <= 1'b0;
            e_ind <= 1'b0; e_last <= 1'b0; e_tbl <= '0; e_ti <= '0; e_tc <= '0; e_tw <= '0;
            e_ra_l <= 1'b0; e_wa_l <= '0;
            for (int l = 0; l < 3; l++) r_end_ev[l] <= 1'b0;
            for (int k = 0; k < 8; k++) e_buf[k] <= '0;
        end else begin
            r_ill_ev <= 1'b0;
            for (int l = 0; l < 3; l++) r_end_ev[l] <= 1'b0;
            // the starts: a factor (any clock) or DxGO, while DxEN is set
            for (int l = 0; l < 3; l++)
                if ((r_dft[l] == 3'd7) ? w_go[l] : (r_den[l] && w_fact[r_dft[l]]))
                    r_trig[l] <= 1'b1;
            if (w_stop) begin
                r_trig <= '0;
                e_st <= E_IDLE; e_req <= 1'b0;
            end else if (i_ce) begin
                case (e_st)
                    E_IDLE: begin
                        logic [1:0] l;
                        l = r_trig[2] ? 2'd2 : r_trig[1] ? 2'd1 : 2'd0;
                        if (r_trig != 3'b000) begin
                            r_trig[l] <= 1'b0;
                            e_lvl <= l; e_ra_l <= r_dra[l]; e_wa_l <= r_dwa[l];
                            e_ind <= r_dmod[l]; e_last <= 1'b1;
                            if (r_dmod[l]) begin                // indirect: the table
                                e_tbl <= {r_dw[l][26:2], 2'b00}; e_ti <= '0;
                                e_st <= E_TBL;
                            end else if (f_illegal(r_dr[l], r_dw[l])) begin
                                r_ill_ev <= 1'b1;               // moves nothing
                            end else begin
                                e_src <= r_dr[l]; e_dst <= r_dw[l];
                                e_cnt <= f_count(int'(l), r_dc[l]); e_rd_rem <= f_count(int'(l), r_dc[l]);
                                e_ra <= r_dra[l]; e_b <= (f_bus(r_dw[l]) == 3'd2);
                                e_add <= f_add(f_bus(r_dw[l]), r_dwa[l]);
                                e_n <= '0; e_st <= E_RUN;
                            end
                        end
                    end
                    E_RUN: begin
                        if (e_req) begin
                            if (w_e_rdy) begin
                                e_req <= 1'b0;
                                if (e_we) begin                 // drop the bytes written
                                    for (int k = 0; k < 8; k++)
                                        e_buf[k] <= (k + int'(e_take) < 8) ? e_buf[k + int'(e_take)] : 8'h00;
                                    e_n   <= e_n - {1'b0, e_take};
                                    e_cnt <= e_cnt - 21'(e_take);
                                    e_dst <= (w_half ? {e_dst[26:1], 1'b0} : {e_dst[26:2], 2'b00})
                                             + {19'd0, w_wide ? 8'd4 : e_add};
                                end else begin                  // keep the bytes read
                                    for (int k = 0; k < 4; k++)
                                        if (k < int'(e_take))
                                            e_buf[int'(e_n) + k] <= i_dma_rdat[8*(3 - (int'(e_src[1:0]) + k)) +: 8];
                                    e_n      <= e_n + {1'b0, e_take};
                                    e_rd_rem <= e_rd_rem - 21'(e_take);
                                    e_src    <= {e_src[26:2], 2'b00} + (e_ra ? 27'd4 : 27'd0);
                                end
                            end
                        end else if (e_cnt == 21'd0) begin
                            if (e_last) e_st <= E_END;
                            else begin e_st <= E_TBL; e_ti <= '0; end
                        end else if ({1'b0, e_n} >= {2'b00, w_wn}) begin   // write a unit
                            logic [31:0] d;
                            logic [3:0]  b;
                            d = '0; b = '0;
                            for (int k = 0; k < 4; k++)
                                if (k < int'(w_wn)) begin
                                    d[8*(3 - (int'(w_lane0) + k)) +: 8] = e_buf[k];
                                    b[3 - (int'(w_lane0) + k)] = 1'b1;
                                end
                            e_req <= 1'b1; e_we <= 1'b1; e_adr <= {e_dst[26:2], 2'b00};
                            e_be <= b; e_wdat <= d; e_take <= w_wn;
                        end else if (e_rd_rem != 21'd0 && e_n <= 4'd4) begin  // read
                            e_req <= 1'b1; e_we <= 1'b0; e_adr <= {e_src[26:2], 2'b00};
                            e_be <= 4'b1111; e_take <= w_rn;
                        end
                    end
                    E_TBL: begin                            // read an entry
                        if (e_req) begin
                            if (w_e_rdy) begin
                                e_req <= 1'b0;
                                e_ti  <= e_ti + 2'd1;
                                if (e_ti == 2'd0) e_tc <= i_dma_rdat;
                                if (e_ti == 2'd1) e_tw <= i_dma_rdat;
                                if (e_ti == 2'd2) begin         // the read address: start
                                    if (f_illegal(i_dma_rdat[26:0], e_tw[26:0])) begin
                                        r_ill_ev <= 1'b1;       // the rest is dropped
                                        e_st <= E_IDLE;
                                    end else begin
                                        e_src <= i_dma_rdat[26:0]; e_dst <= e_tw[26:0];
                                        e_last <= i_dma_rdat[31];
                                        e_cnt <= f_count(int'(e_lvl), e_tc[19:0]);
                                        e_rd_rem <= f_count(int'(e_lvl), e_tc[19:0]);
                                        e_ra <= e_ra_l; e_b <= (f_bus(e_tw[26:0]) == 3'd2);
                                        e_add <= f_add(f_bus(e_tw[26:0]), e_wa_l);
                                        e_n <= '0; e_tbl <= e_tbl + 27'd12;
                                        e_st <= E_RUN;
                                    end
                                end
                            end
                        end else begin
                            e_req <= 1'b1; e_we <= 1'b0; e_be <= 4'b1111;
                            e_adr <= e_tbl + {23'd0, e_ti, 2'b00};
                        end
                    end
                    E_END: begin
                        r_end_ev[e_lvl] <= 1'b1;
                        e_st <= E_IDLE;
                    end
                    default: e_st <= E_IDLE;
                endcase
            end
        end
    end
    wire w_e_busy = (e_st != E_IDLE);
    assign w_dma_end = {r_end_ev[2], r_end_ev[1], r_end_ev[0]};
    assign w_dma_ill = r_ill_ev;

    assign o_dma_req  = w_own ? d_req  : e_req;
    assign o_dma_burst = !w_own && !e_we && e_ra && e_st == E_RUN;
    assign o_dma_busy  = e_st != E_IDLE || r_trig != 3'b000;
    assign o_dma_adr  = w_own ? d_adr  : e_adr;
    assign o_dma_we   = w_own ? d_we   : e_we;
    assign o_dma_be   = w_own ? d_be   : e_be;
    assign o_dma_wdat = w_own ? d_wdat : e_wdat;

    // A register's value as read
    logic [31:0] w_dsp_rdat;
    logic [31:0] w_reg;
    always_comb begin
        w_reg = 32'd0;
        case (w_idx)
            6'h00, 6'h08, 6'h10: w_reg = {5'd0, r_dr[w_idx[4:3]]};
            6'h01, 6'h09, 6'h11: w_reg = {5'd0, r_dw[w_idx[4:3]]};
            6'h02:               w_reg = {12'd0, r_dc[0]};
            6'h0A:               w_reg = {20'd0, r_dc[1][11:0]};
            6'h12:               w_reg = {20'd0, r_dc[2][11:0]};
            6'h03, 6'h0B, 6'h13: w_reg = {23'd0, r_dra[w_idx[4:3]], 5'd0, r_dwa[w_idx[4:3]]};
            6'h04, 6'h0C, 6'h14: w_reg = {23'd0, r_den[w_idx[4:3]], 8'd0};
            6'h05, 6'h0D, 6'h15: w_reg = {7'd0, r_dmod[w_idx[4:3]], 7'd0, r_drup[w_idx[4:3]],
                                          7'd0, r_dwup[w_idx[4:3]], 5'd0, r_dft[w_idx[4:3]]};
            6'h1F: w_reg = {18'd0, r_trig[2], w_e_busy && e_lvl == 2'd2, 2'd0,   // DSTA H'7C
                            r_trig[1], w_e_busy && e_lvl == 2'd1, 2'd0,
                            r_trig[0], w_e_busy && e_lvl == 2'd0, 4'd0};
            6'h20, 6'h21, 6'h22, 6'h23: w_reg = w_dsp_rdat;      // PPAF-PDD H'80-H'8C
            6'h24: w_reg = {22'd0, r_t0c};                       // T0C  H'90
            6'h25: w_reg = {23'd0, r_t1s};                       // T1S  H'94
            6'h26: w_reg = {23'd0, r_t1md, 7'd0, r_tenb};        // T1MD H'98
            6'h28: w_reg = {16'd0, r_ims};                       // IMS  H'A0
            6'h29: w_reg = r_ist;                                // IST  H'A4
            6'h2A: w_reg = {31'd0, r_aiack};                     // AIACK H'A8
            6'h2C: w_reg = r_asr0;                               // ASR0 H'B0
            6'h2D: w_reg = r_asr1;                               // ASR1 H'B4
            6'h2E: w_reg = {27'd0, r_aref};                      // AREF H'B8
            6'h31: w_reg = {31'd0, r_rsel};                      // RSEL H'C4
            6'h32: w_reg = {28'd0, SCU_VER};                     // VER  H'C8
            default: w_reg = 32'd0;
        endcase
    end

    always_comb begin
        w_go = 3'b000;
        for (int l = 0; l < 3; l++)
            if (w_wr && w_idx == 6'(8*l + 4) && i_cpu_be[0] && i_cpu_wdat[0] &&
                (i_cpu_be[1] ? i_cpu_wdat[8] : r_den[l]))       // DxEN as written with it
                w_go[l] = 1'b1;
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_ack <= 1'b0; r_rdat <= '0;
            for (int l = 0; l < 3; l++) begin
                r_dr[l] <= '0; r_dw[l] <= '0; r_dc[l] <= '0;
                r_dra[l] <= 1'b1; r_dwa[l] <= 3'b001;            // DxAD H'101
                r_den[l] <= 1'b0;
                r_dmod[l] <= 1'b0; r_drup[l] <= 1'b0; r_dwup[l] <= 1'b0;
                r_dft[l] <= 3'b111;                              // DxMD H'7
            end
            r_t0c <= '0; r_t1s <= '0; r_t1md <= 1'b0; r_tenb <= 1'b0;
            r_ims <= 16'hBFFF;
            r_ist <= '0; r_pend <= '0; r_src_q <= '0;
            r_aiack <= 1'b0;
            r_asr0 <= '0; r_asr1 <= '0; r_aref <= 5'h10; r_rsel <= 1'b0;
            r_iack_q <= 1'b0; r_vok <= 1'b0; r_vbit <= '0;
        end else begin
            logic [31:0] ist, pend, m;
            ist  = r_ist  | (w_src & ~r_src_q);
            pend = r_pend | (w_src & ~r_src_q);
            r_src_q <= w_src;
            // an A-bus interrupt, taken while AIACK allows: its 16-bit type data sets
            // IST bits 16-31, and AIACK drops until the CPU sets it again
            if (i_abus_irq && r_aiack) begin
                ist[31:16]  = ist[31:16]  | i_abus_ivec;
                pend[31:16] = pend[31:16] | i_abus_ivec;
                r_aiack <= 1'b0;
            end
            // the vector fetch: pick at its start, hold until it ends
            r_iack_q <= i_iack;
            if (i_iack && !r_iack_q) begin                // none at that level (it
                r_vok  <= 1'b1;                           // changed): the top one
                r_vbit <= w_pick_ok ? w_pick : w_top;
                pend[w_pick_ok ? w_pick : w_top] = 1'b0;
            end
            if (!i_iack) r_vok <= 1'b0;

            // a transfer's end: DxR and DxW take its final addresses if DxRUP / DxWUP
            for (int l = 0; l < 3; l++)
                if (r_end_ev[l]) begin
                    if (r_drup[l] && !e_ind) r_dr[l] <= e_src;
                    if (r_dwup[l]) r_dw[l] <= e_ind ? e_tbl : e_dst;
                end
            r_ack <= w_take;
            if (w_take) r_rdat <= w_reg;
            if (w_wr) begin
                m = w_bem;
                for (int l = 0; l < 3; l++) begin
                    /* verilator lint_off UNUSEDSIGNAL */
                    logic [31:0] v;                     // a register's merged value
                    /* verilator lint_on UNUSEDSIGNAL */
                    if (w_e_busy && e_lvl == 2'(l)) continue;   // a running level's are kept
                    if (w_idx == 6'(8*l)) begin
                        v = f_merge({5'd0, r_dr[l]}, i_cpu_wdat, m); r_dr[l] <= v[26:0];
                    end
                    if (w_idx == 6'(8*l + 1)) begin
                        v = f_merge({5'd0, r_dw[l]}, i_cpu_wdat, m); r_dw[l] <= v[26:0];
                    end
                    if (w_idx == 6'(8*l + 2)) begin
                        v = f_merge({12'd0, r_dc[l]}, i_cpu_wdat, m);
                        r_dc[l] <= v[19:0] & ((l == 0) ? 20'hF_FFFF : 20'h0_0FFF);
                    end
                    if (w_idx == 6'(8*l + 3)) begin
                        v = f_merge({23'd0, r_dra[l], 5'd0, r_dwa[l]}, i_cpu_wdat, m);
                        r_dra[l] <= v[8]; r_dwa[l] <= v[2:0];
                    end
                    if (w_idx == 6'(8*l + 4)) begin
                        v = f_merge({23'd0, r_den[l], 8'd0}, i_cpu_wdat, m);
                        r_den[l] <= v[8];
                    end
                    if (w_idx == 6'(8*l + 5)) begin
                        v = f_merge({7'd0, r_dmod[l], 7'd0, r_drup[l], 7'd0, r_dwup[l],
                                     5'd0, r_dft[l]}, i_cpu_wdat, m);
                        r_dmod[l] <= v[24]; r_drup[l] <= v[16]; r_dwup[l] <= v[8];
                        r_dft[l] <= v[2:0];
                    end
                end
                case (w_idx)
                    6'h24: begin m = f_merge({22'd0, r_t0c}, i_cpu_wdat, w_bem); r_t0c <= m[9:0]; end
                    6'h25: begin m = f_merge({23'd0, r_t1s}, i_cpu_wdat, w_bem); r_t1s <= m[8:0]; end
                    6'h26: begin
                        m = f_merge({23'd0, r_t1md, 7'd0, r_tenb}, i_cpu_wdat, w_bem);
                        r_t1md <= m[8]; r_tenb <= m[0];
                    end
                    6'h28: begin
                        m = f_merge({16'd0, r_ims}, i_cpu_wdat, w_bem);
                        r_ims <= m[15:0] & 16'hBFFF;
                    end
                    6'h29: begin                             // IST: a write ANDs (decision A)
                        ist  = ist  & (i_cpu_wdat | ~w_bem);
                        pend = pend & (i_cpu_wdat | ~w_bem);
                    end
                    6'h2A: if (i_cpu_be[0]) r_aiack <= i_cpu_wdat[0];
                    6'h2C: r_asr0 <= f_merge(r_asr0, i_cpu_wdat, w_bem) & ASR0_BITS;
                    6'h2D: r_asr1 <= f_merge(r_asr1, i_cpu_wdat, w_bem) & ASR1_BITS;
                    6'h2E: begin m = f_merge({27'd0, r_aref}, i_cpu_wdat, w_bem); r_aref <= m[4:0]; end
                    6'h31: if (i_cpu_be[0]) r_rsel <= i_cpu_wdat[0];
                    default: ;
                endcase
            end
            r_ist  <= ist  & 32'hFFFF_3FFF;
            r_pend <= pend & 32'hFFFF_3FFF;
        end
    end

    // pass-through to the A- and B-bus
    assign o_a_req  = i_cpu_req && to_a;
    assign o_b_req  = i_cpu_req && !to_a && !to_scu;
    assign o_a_rgn  = i_cpu_rgn;  assign o_b_rgn  = i_cpu_rgn;
    assign o_a_ofs  = i_cpu_ofs;  assign o_b_ofs  = i_cpu_ofs;
    assign o_a_we   = i_cpu_we;   assign o_b_we   = i_cpu_we;
    assign o_a_be   = i_cpu_be;   assign o_b_be   = i_cpu_be;
    assign o_a_wdat = i_cpu_wdat; assign o_b_wdat = i_cpu_wdat;

    assign o_cpu_ready = to_scu ? r_ack  : to_a ? i_a_ready : i_b_ready;
    assign o_cpu_rdat  = to_scu ? r_rdat : to_a ? i_a_rdat  : i_b_rdat;


    assign o_irl        = w_lvl;
    assign o_ivec_ready = i_iack && r_iack_q && r_vok;
    assign o_ivec       = 8'h40 + {3'd0, r_vbit};

    // The DSP (Gate 4 step 6): its ports at H'80-H'8C, taken in the clock the SCU
    // takes the cycle, so its read data goes out with the other registers'.
    /* verilator lint_off PINCONNECTEMPTY */
    ss_scu_dsp u_dsp
    (   .i_clk      ( i_clk   ),
        .i_ce       ( i_ce    ),
        .i_rst_n    ( i_rst_n ),
        .i_reg_req  ( w_take && w_idx[5:2] == 4'h8 ),
        .i_reg_adr  ( w_idx[1:0] ),
        .i_reg_we   ( i_cpu_we ),
        .i_reg_wdat ( i_cpu_wdat ),
        .o_reg_ready(         ),
        .o_reg_rdat ( w_dsp_rdat ),
        .o_dma_req  ( d_req   ),
        .o_dma_adr  ( d_adr   ),
        .o_dma_we   ( d_we    ),
        .o_dma_be   ( d_be    ),
        .o_dma_wdat ( d_wdat  ),
        .i_dma_ready( w_d_rdy ),
        .i_dma_rdat ( i_dma_rdat ),
        .o_end_irq  ( w_dsp_end ));
    /* verilator lint_on PINCONNECTEMPTY */

    wire unused = &{1'b0, e_tc[31:20], e_tw[31:27]};
endmodule
`default_nettype wire
