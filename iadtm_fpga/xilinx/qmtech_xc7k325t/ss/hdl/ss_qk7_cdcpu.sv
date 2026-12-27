//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_qk7_cdcpu.sv
//  Module:      ss_qk7_cdcpu
//  Description:
//      The Saturn CD block's processor (Saturn Gate 10 step 4, doc/SS_GATE10.md): mips32_1
//      with its program and data in one block RAM, the registers through which the firmware
//      (iadtm_ip/units/consoles/ss/sw/cdblock/fw.c) works ss_qk7_cdbuf, and the CD audio.
//
//      Memory: 2^RAM_AW words from H'1FC0_0000 (the reset vector; the firmware is linked in
//      kseg1), little-endian; the bitstream holds the program (ss_qk7_cdfw_pkg). It has no
//      initialised data, so a reset starts it again as it was. Instruction fetches have a
//      port of their own; a load behind a store waits a clock. ADDRESS_PIPE: without it the
//      path from the address translation to the multiplier misses 57 MHz.
//      Registers, 32 bits, from H'1F80_0000 (whole words only):
//        00 W  ask for a sector {now, header, 0, 0, slot[7:0], sector[19:0]}
//           R  {late[7:0], 0, asked[4:0], read[4:0], 0 .. aud room, word, delivery, ready, card}
//                bit 0 the card is set up, 1 a sector can be asked for, 2 a delivery waits,
//                3 a word of a slot is there, 4 the audio takes a slot, 5 a byte came in (T),
//                6 a byte can go out (T)
//        04 W  bit 0 play, 1 2x (both stay); once: 8 flush, 9 ask the card again
//        08 R  the next delivery {there, header, bad, 0, slot, sector}, and it is taken
//        0C R  the clock counter
//        10 W  read a slot {0, slot[7:0], first word[9:0], words[9:0]}, up to 64 words
//           R  the next word, the slot's first byte in bits 31-24, and it is taken
//        14 W  play a slot as audio;  R  {there, 0, slot} a slot the audio is done with
//        18 W  o_status
//        1C W/R  a byte to / from the test port (T): the benches' console, nothing on the board
//      Audio: i_smp is the SCSP's sample. The slots play one behind the other without a gap;
//      the first after a silence waits LEAD samples, so that the next may come that late.
//      o_cdda_ce follows each i_smp, with zeros when nothing plays.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_qk7_cdcpu
#(  parameter int RAM_AW = 13,                  // 32 KB
    parameter int LEAD   = 294                  // Half a sector
)
(   input  wire                 i_clk,
    input  wire                 i_rst_n,
    // ss_qk7_cdbuf: requests and deliveries
    output logic                o_rq_valid,
    output logic                o_rq_hdr,
    output logic                o_rq_now,
    output logic [19:0]         o_rq_lba,
    output logic [7:0]          o_rq_slot,
    input  wire                 i_rq_ready,
    output logic                o_flush,
    output logic                o_recheck,
    input  wire                 i_present,
    input  wire  [4:0]          i_asked,
    input  wire  [4:0]          i_read,
    output logic                o_play,
    output logic                o_fast,
    input  wire                 i_dl_valid,
    input  wire                 i_dl_hdr,
    input  wire  [19:0]         i_dl_lba,
    input  wire  [7:0]          i_dl_slot,
    input  wire                 i_dl_err,
    input  wire                 i_late,
    // Its channels: 0 the audio, 1 the firmware
    output logic [1:0]          o_ch_valid,
    output logic [1:0][7:0]     o_ch_slot,
    output logic [1:0][11:2]    o_ch_ofs,
    output logic [1:0][11:2]    o_ch_len,
    input  wire  [1:0]          i_ch_ready,
    input  wire  [1:0]          i_ch_valid,
    input  wire  [1:0][31:0]    i_ch_data,
    input  wire  [1:0]          i_ch_last,
    output logic [1:0]          o_ch_ready,
    // CD audio
    input  wire                 i_smp,
    output logic                o_cdda_ce,
    output logic [15:0]         o_cdda_l,
    output logic [15:0]         o_cdda_r,
    output logic [31:0]         o_status,
    // The test port
    input  wire                 i_t_valid,
    input  wire  [7:0]          i_t_data,
    output logic                o_t_ready,
    output logic                o_t_valid,
    output logic [7:0]          o_t_data,
    input  wire                 i_t_ready
);
    //-----------------------------------------------------------------------------------
    // The processor
    //-----------------------------------------------------------------------------------
    wire         i_hsel, d_hsel, d_hwrite;
    wire  [1:0]  i_htrans, d_htrans;
    wire  [31:0] i_haddr, d_haddr, d_hwdata;
    wire  [3:0]  d_hwstrb;
    logic [31:0] d_hrdata, r_iq;
    logic        d_hready, r_if;

    mips32_1 #(.FPU_ENABLE(1'b0), .ADDRESS_PIPE(1'b1)) u_cpu (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .ll_invalidate(1'b0),
        .i_HSEL(i_hsel), .i_HWRITE(), .i_HTRANS(i_htrans), .i_HSIZE(), .i_HPROT(), .i_HADDR(i_haddr),
        .i_HWDATA(), .i_HRDATA(r_if ? r_iq : 32'd0), .i_HREADY(1'b1), .i_HRESP(1'b0),
        .d_HSEL(d_hsel), .d_HWRITE(d_hwrite), .d_HTRANS(d_htrans), .d_HSIZE(), .d_HPROT(), .d_HADDR(d_haddr),
        .d_HWDATA(d_hwdata), .d_HWSTRB(d_hwstrb), .d_HRDATA(d_hrdata), .d_HREADY(d_hready), .d_HRESP(1'b0),
        .hw_irq(6'd0), .perf_ext(4'd0), .nmi(1'b0), .soft_reset(1'b0), .dint(1'b0), .eic_ss(4'd0),
        .eic_local(), .eic_ack(), .o_store_pending(), .o_icache_invalidate(), .o_dcache_invalidate(),
        .o_iline_req(), .o_iline_addr(), .o_iline_cacheable(), .i_iline_hit(1'b0), .i_iline_data(128'd0),
        .o_cop2_reg_adr(), .o_cop2_cn(), .o_cop2_wr(), .o_cop2_rd(), .o_cop2_wdat(), .i_cop2_rdat(32'd0),
        .o_cop2_cmd(), .o_cop2_cmd_valid(), .i_cop2_busy(1'b0), .i_cop2_cond(8'd0),
        .o_isc_store(), .o_isc_addr(), .o_cache_isolate(), .o_cache_swap(), .o_cache_pz(),
        .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0), .o_sleep(),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0),
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    //-----------------------------------------------------------------------------------
    // The memory: port A for the fetches, port B for loads and stores. A store is written in
    // its data phase; a load whose address comes then is read a clock later.
    //-----------------------------------------------------------------------------------
    (* ram_style = "block" *) logic [31:0] mem [1 << RAM_AW];
    initial for (int i = 0; i < (1 << RAM_AW); i++)
        mem[i] = (i < ss_qk7_cdfw_pkg::WORDS) ? ss_qk7_cdfw_pkg::FW[i % ss_qk7_cdfw_pkg::WORDS] : 32'd0;

    logic        r_d, r_dw, r_dreg, r_wait;     // The data phase: there, a store, a register's, not yet read
    logic [31:0] r_da, r_dq;
    wire         w_ap   = d_hsel && d_htrans[1] && d_hready;
    wire         w_bwe  = r_d && r_dw && !r_dreg;
    wire [RAM_AW-1:0] w_ba = (w_bwe || r_wait) ? r_da[RAM_AW+1:2] : d_haddr[RAM_AW+1:2];
    assign d_hready = !r_wait;

    always_ff @(posedge i_clk) r_iq <= mem[i_haddr[RAM_AW+1:2]];
    always_ff @(posedge i_clk) begin
        for (int b = 0; b < 4; b++) if (w_bwe && d_hwstrb[b]) mem[w_ba][8*b +: 8] <= d_hwdata[8*b +: 8];
        r_dq <= mem[w_ba];
    end
    always_ff @(posedge i_clk) begin : PHASES
        r_if <= i_hsel && i_htrans[1];
        if (d_hready) begin
            r_d <= w_ap; r_dw <= d_hwrite; r_dreg <= !d_haddr[22]; r_da <= d_haddr;
            r_wait <= w_ap && !d_hwrite && d_haddr[22] && w_bwe;
        end
        else r_wait <= 1'b0;
        if (!i_rst_n) begin r_if <= 1'b0; r_d <= 1'b0; r_wait <= 1'b0; end
    end : PHASES

    //-----------------------------------------------------------------------------------
    // The registers
    //-----------------------------------------------------------------------------------
    wire         w_rw = r_d && r_dreg && r_dw;
    wire         w_rr = r_d && r_dreg && !r_dw;
    wire  [2:0]  w_ra = r_da[4:2];
    logic [30:0] r_dl [16];                     // Deliveries: no more than are asked for
    logic [4:0]  r_dlw, r_dlr;
    wire         w_dl = r_dlw != r_dlr;
    logic [7:0]  r_aq [8], r_dn [8];            // Slots to play; slots done with
    logic [3:0]  r_aqw, r_aqr, r_dnw, r_dnr;
    wire         w_aroom = (r_aqw - r_dnr) != 4'd8;     // Counted until taken back, so neither overflows
    logic [31:0] r_clocks;
    logic [7:0]  r_late;

    always_comb begin
        case (w_ra)
            3'd0:    d_hrdata = {r_late, 3'd0, i_asked, 3'd0, i_read, 1'b0, i_t_ready, i_t_valid, w_aroom,
                                 i_ch_valid[1], w_dl, i_rq_ready && !o_rq_valid, i_present};
            3'd2:    d_hrdata = {w_dl, r_dl[r_dlr[3:0]]};
            3'd3:    d_hrdata = r_clocks;
            3'd4:    d_hrdata = i_ch_data[1];
            3'd5:    d_hrdata = {r_dnw != r_dnr, 23'd0, r_dn[r_dnr[2:0]]};
            3'd7:    d_hrdata = {i_t_valid, 23'd0, i_t_data};
            default: d_hrdata = 32'd0;
        endcase
        if (!r_dreg) d_hrdata = r_dq;
        o_ch_ready[1] = w_rr && w_ra == 3'd4;
        o_t_ready     = w_rr && w_ra == 3'd7;
        o_t_valid     = w_rw && w_ra == 3'd7;
        o_t_data      = d_hwdata[7:0];
    end

    always_ff @(posedge i_clk) begin : REGISTERS
        r_clocks   <= r_clocks + 32'd1;
        o_flush    <= w_rw && w_ra == 3'd1 && d_hwdata[8];
        o_recheck  <= w_rw && w_ra == 3'd1 && d_hwdata[9];
        o_rq_valid <= w_rw && w_ra == 3'd0;
        if (w_rw && w_ra == 3'd0) {o_rq_now, o_rq_hdr, o_rq_slot, o_rq_lba} <= {d_hwdata[31:30], d_hwdata[27:0]};
        if (w_rw && w_ra == 3'd1) {o_fast, o_play} <= d_hwdata[1:0];
        if (w_rw && w_ra == 3'd6) o_status <= d_hwdata;
        if (i_late) r_late <= r_late + 8'd1;
        if (i_dl_valid) begin
            r_dl[r_dlw[3:0]] <= {i_dl_hdr, i_dl_err, 1'b0, i_dl_slot, i_dl_lba};
            r_dlw <= r_dlw + 5'd1;
        end
        if (w_rr && w_ra == 3'd2 && w_dl) r_dlr <= r_dlr + 5'd1;
        if (o_flush) begin r_dlw <= '0; r_dlr <= '0; end        // Those of before it too
        if (w_rw && w_ra == 3'd4) begin
            o_ch_valid[1] <= 1'b1;
            {o_ch_slot[1], o_ch_ofs[1], o_ch_len[1]} <= d_hwdata[27:0];
        end
        else if (i_ch_ready[1]) o_ch_valid[1] <= 1'b0;
        if (w_rw && w_ra == 3'd5) begin r_aq[r_aqw[2:0]] <= d_hwdata[7:0]; r_aqw <= r_aqw + 4'd1; end
        if (w_rr && w_ra == 3'd5 && r_dnw != r_dnr) r_dnr <= r_dnr + 4'd1;
        if (!i_rst_n) begin
            r_clocks <= '0; r_late <= '0; o_flush <= 1'b0; o_recheck <= 1'b0; o_rq_valid <= 1'b0;
            o_fast <= 1'b0; o_play <= 1'b0; o_status <= '0; r_dlw <= '0; r_dlr <= '0;
            o_ch_valid[1] <= 1'b0; r_aqw <= '0; r_dnr <= '0;
        end
    end : REGISTERS

    //-----------------------------------------------------------------------------------
    // The audio: a sector's 588 words, one a sample
    //-----------------------------------------------------------------------------------
    logic [3:0]  r_askd;                        // Slots whose words were asked for
    logic        r_on;                          // Playing
    logic [$clog2(LEAD+1)-1:0] r_lead;
    logic        r_take;
    wire [31:0]  w_a = i_ch_data[0];            // {L low, L high, R low, R high}
    assign o_ch_ofs[0]   = '0;
    assign o_ch_len[0]   = 10'd588;
    assign o_ch_slot[0]  = r_aq[r_askd[2:0]];
    assign o_ch_valid[0] = r_askd != r_aqw;
    assign o_ch_ready[0] = r_take;

    always_ff @(posedge i_clk) begin : AUDIO
        r_take    <= 1'b0;
        o_cdda_ce <= i_smp;
        if (o_ch_valid[0] && i_ch_ready[0]) r_askd <= r_askd + 4'd1;
        if (i_smp) begin
            {o_cdda_l, o_cdda_r} <= '0;
            if (r_aqw == r_aqr) begin r_on <= 1'b0; r_lead <= '0; end
            else if (!r_on) begin
                r_lead <= r_lead + 1'b1;
                if (r_lead == $bits(r_lead)'(LEAD - 1)) r_on <= 1'b1;
            end
            else if (i_ch_valid[0]) begin
                {o_cdda_l, o_cdda_r} <= {w_a[23:16], w_a[31:24], w_a[7:0], w_a[15:8]};
                r_take <= 1'b1;
                if (i_ch_last[0]) begin
                    r_aqr <= r_aqr + 4'd1;
                    r_dn[r_dnw[2:0]] <= r_aq[r_aqr[2:0]];
                    r_dnw <= r_dnw + 4'd1;
                end
            end
        end
        if (!i_rst_n) begin
            r_askd <= '0; r_aqr <= '0; r_dnw <= '0; r_on <= 1'b0; r_lead <= '0; r_take <= 1'b0;
            o_cdda_ce <= 1'b0; o_cdda_l <= '0; o_cdda_r <= '0;
        end
    end : AUDIO

    wire w_unused_ok = &{1'b0, i_htrans[0], d_htrans[0], i_ch_last[1], i_haddr, r_da};
endmodule : ss_qk7_cdcpu
`default_nettype wire
