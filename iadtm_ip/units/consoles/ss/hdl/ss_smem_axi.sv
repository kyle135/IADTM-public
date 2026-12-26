//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_smem_axi.sv
//  Module:      ss_smem_axi
//  Description:
//      Sound RAM (512 KB) in an external DDR through an AXI3 master of its own, 64 bits
//      (the ZedBoard's S_AXI_HP2), with a cache in front: Saturn Gate 7 step 6
//      (doc/SS_GATE7.md). It answers ss's o_smem_* port (ss_scsp's memory arbiter: the
//      slots, the 68000, the DMA, the B-bus and the DSP).
//
//      The layout is ss_ddr's: the byte at sound RAM address a is at BASE + a, so a dump
//      of the DDR from BASE is sound RAM as it is. A 16-bit word at an even address a is
//      lanes a[2:0] (D15-D8) and a[2:0] + 1 (D7-D0) of the beat at a & ~7; be[1] is
//      D15-D8.
//
//      The cache: LINES lines of 32 bytes (four beats), two-way set associative (LINES / 2
//      sets; the way used longer ago is refilled), in block RAM (one per way, LINES / 2 x
//      4 beats of 64 bits) with the tags, valid bits and the last-used way beside it (in
//      distributed RAM, cleared in the SETS clocks after reset, when it answers nothing). The
//      set is the address's bits 5 up, crossed (XOR) with its tag moved up two bits, so
//      that blocks on round boundaries (sound data often is) fall in different sets.
//      Nothing else writes sound RAM in the DDR, so it never goes stale. A request is
//      registered first (one clock), so nothing from the requester reaches the cache's
//      memories or o_ready in its own clock; the times below count from that clock.
//        * A read in the beat read last (kept in a register: the slots read a word and
//          the next, the 68000 runs through its code) answers at once.
//        * Another read that hits answers a clock later.
//        * A read that misses (the tags are read at once) waits for any write still in
//          flight to be answered (AXI does not order a read after a write), then reads the line as one INCR burst of four beats from its
//          start, writing each beat into the cache; it answers when its own beat
//          arrives, and takes no new request until the last (the line being filled is
//          its own register: the reader may move on meanwhile).
//        * A write goes through: one beat with its two byte strobes. It answers at once
//          unless the last write is still in flight, and updates the
//          line and the kept beat if they hold it (a miss does not fill). The next
//          write, or a read miss, waits for the last one's response.
//      Errors (o_err, sticky until reset): a response other than OKAY, or no handshake
//      for TIMEOUT clocks (the DDR is not up). After a timeout the transaction is
//      dropped, a read answers 0 and the line is left invalid.
//  Date:        2026-12-25
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_smem_axi
#(  parameter logic [31:0] BASE    = 32'h0240_0000,     // Sound RAM's first byte in the DDR
    parameter int          LINES   = 256,               // 32-byte lines (256: 8 KB), two ways
    parameter int          TIMEOUT = 1 << 16            // Clocks without a handshake
)
(   //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock, also the AXI clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    output logic          o_err,                // AXI error or timeout (sticky)
    //------------------------------------------//---------------------------------------
    // Sound RAM, as ss's o_smem_* port         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_req,                // Held until o_ready
    input  wire  [18:0]   i_adr,                // Byte address (bit 0 ignored)
    input  wire           i_we,
    input  wire  [1:0]    i_be,                 // [1] D15-D8 (the even byte)
    input  wire  [15:0]   i_wdat,
    output logic          o_ready,
    output logic [15:0]   o_rdat,
    //------------------------------------------//---------------------------------------
    // AXI3 master, 64 bits                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_araddr,
    output logic [5:0]    o_arid,
    output logic [3:0]    o_arlen,
    output logic [1:0]    o_arsize,
    output logic [1:0]    o_arburst,
    output logic          o_arvalid,
    input  wire           i_arready,
    input  wire  [63:0]   i_rdata,
    input  wire  [5:0]    i_rid,
    input  wire  [1:0]    i_rresp,
    input  wire           i_rlast,
    input  wire           i_rvalid,
    output logic          o_rready,
    output logic [31:0]   o_awaddr,
    output logic [5:0]    o_awid,
    output logic [3:0]    o_awlen,
    output logic [1:0]    o_awsize,
    output logic [1:0]    o_awburst,
    output logic          o_awvalid,
    input  wire           i_awready,
    output logic [63:0]   o_wdata,
    output logic [5:0]    o_wid,
    output logic [7:0]    o_wstrb,
    output logic          o_wlast,
    output logic          o_wvalid,
    input  wire           i_wready,
    input  wire  [5:0]    i_bid,
    input  wire  [1:0]    i_bresp,
    input  wire           i_bvalid,
    output logic          o_bready
);
    localparam int SETS = LINES / 2;

    // The request, registered: nothing from the requester (the arbiter, behind it the
    // C-bus and the SH-2s) reaches the tags, the block RAMs, the controller or o_ready in
    // its own clock. The arbiter holds a request until o_ready. One that goes away (the
    // 68000 put in reset) is dropped a clock later; in that clock the arbiter has no
    // request and takes no ready, and the controller may still start it (a write then
    // goes to the DDR, a read fills its line and answers no one).
    logic        r_qv;                          // r_q* hold a request not yet answered
    logic [18:0] r_qa;
    logic        r_qwe;
    logic [1:0]  r_qbe;
    logic [15:0] r_qwd;
    wire         q_req = r_qv;
    always_ff @(posedge i_clk) begin
        if (!i_rst_n)               r_qv <= 1'b0;
        else if (!i_req || o_ready) r_qv <= 1'b0;
        else if (!r_qv) begin
            r_qv <= 1'b1;
            r_qa <= i_adr; r_qwe <= i_we; r_qbe <= i_be; r_qwd <= i_wdat;
        end
    end
    localparam int SW = $clog2(SETS);           // set bits
    localparam int TW = 19 - 5 - SW;            // tag bits

    wire  [TW-1:0] w_tag  = r_qa[18 -: TW];
    wire  [SW-1:0] w_set  = r_qa[5 +: SW] ^ SW'({w_tag, 2'b00});
    wire  [1:0]    w_beat = r_qa[4:3];
    wire  [1:0]    w_lane = r_qa[2:1];         // which 16 bits of the beat

    //-----------------------------------------------------------------------------------
    // The cache's memories: a block RAM a way; tags, valid bits, the last-used way
    //-----------------------------------------------------------------------------------
    (* ram_style = "block" *) logic [63:0] r_dat0 [SETS * 4];
    (* ram_style = "block" *) logic [63:0] r_dat1 [SETS * 4];
    // distributed RAM, cleared after reset (S_CLR): {valid, tag} a way, the way used last
    logic [TW:0]   r_tv0 [SETS];
    logic [TW:0]   r_tv1 [SETS];
    logic          r_lru [SETS];
    logic          w_tv0_we, w_tv1_we, w_lru_we, w_lru_d;
    logic [SW-1:0] w_tv_a, w_lru_a;
    logic [TW:0]   w_tv_d;
    always_ff @(posedge i_clk) begin
        if (w_tv0_we) r_tv0[w_tv_a] <= w_tv_d;
        if (w_tv1_we) r_tv1[w_tv_a] <= w_tv_d;
        if (w_lru_we) r_lru[w_lru_a] <= w_lru_d;
    end
    logic [63:0]   r_q0, r_q1;                  // the beats read on the last clock
    logic [SW+1:0] w_ra, w_wa;
    logic [63:0]   w_wd;
    logic [7:0]    w_we0, w_we1;

    always_ff @(posedge i_clk) begin
        for (int k = 0; k < 8; k++) begin
            if (w_we0[k]) r_dat0[w_wa][8*k +: 8] <= w_wd[8*k +: 8];
            if (w_we1[k]) r_dat1[w_wa][8*k +: 8] <= w_wd[8*k +: 8];
        end
        r_q0 <= r_dat0[w_ra];
        r_q1 <= r_dat1[w_ra];
    end

    //-----------------------------------------------------------------------------------
    // The controller
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {S_CLR, S_IDLE, S_LOOK, S_AR, S_FILL} st_t;
    st_t         r_st;
    logic        r_wpend, r_bwait;              // AW/W not yet taken; response awaited
    logic        r_answered;                    // the fill's own beat has gone out
    logic [1:0]  r_fbeat;                       // the next beat of the fill
    logic [SW-1:0] r_fset;                      // the line being filled: its set,
    logic        r_fway;                        // way
    logic [TW-1:0] r_ftag;                      // and tag
    logic [SW-1:0] r_clr;                       // S_CLR: the set being cleared
    logic        r_way;                         // S_LOOK: the way that hit
    logic        r_l0_v;                        // the last beat read, kept
    logic [18:3] r_l0_a;
    logic [63:0] r_l0_d;
    logic [$clog2(TIMEOUT+1)-1:0] r_to;

    wire  [TW:0] w_tv0   = r_tv0[w_set];
    wire  [TW:0] w_tv1   = r_tv1[w_set];
    wire         w_h0    = w_tv0[TW] && w_tv0[TW-1:0] == w_tag;
    wire         w_h1    = w_tv1[TW] && w_tv1[TW-1:0] == w_tag;
    wire         w_hit   = w_h0 || w_h1;
    wire         w_victim = !w_tv0[TW] ? 1'b0 : !w_tv1[TW] ? 1'b1 : !r_lru[w_set];
    wire         w_miss  = r_st == S_IDLE && q_req && !r_qwe && !w_l0 && !w_hit && !w_wbusy;
    wire         w_fdone = w_rbeat && i_rlast;

    // the tag and last-used writes: one of each a clock at most
    always_comb begin
        w_tv_a = w_set; w_tv_d = {1'b0, w_tag}; w_tv0_we = 1'b0; w_tv1_we = 1'b0;
        w_lru_a = w_set; w_lru_d = w_h1; w_lru_we = 1'b0;
        if (r_st == S_CLR) begin
            w_tv_a = r_clr; w_tv_d = '0; w_tv0_we = 1'b1; w_tv1_we = 1'b1;
            w_lru_a = r_clr; w_lru_d = 1'b0; w_lru_we = 1'b1;
        end else if (w_fdone) begin                     // the line is there (if it came)
            w_tv_a = r_fset; w_tv_d = {i_rresp == 2'b00, r_ftag};
            w_tv0_we = !r_fway; w_tv1_we = r_fway;
        end else if (w_miss) begin                      // its way is invalid meanwhile
            w_tv0_we = !w_victim; w_tv1_we = w_victim;
            w_lru_d = w_victim; w_lru_we = 1'b1;
        end else if (r_st == S_IDLE && q_req && w_hit && (r_qwe ? !w_wbusy : !w_l0))
            w_lru_we = 1'b1;                            // a hit: its way used last
    end
    wire         w_l0    = r_l0_v && r_l0_a == r_qa[18:3];
    wire         w_wbusy = r_wpend || r_bwait;
    wire         w_idle  = r_st == S_IDLE && q_req;
    wire         w_wr    = w_idle && r_qwe && !w_wbusy;          // a write taken
    wire         w_rbeat = r_st == S_FILL && i_rvalid;
    wire         w_mine  = w_rbeat && r_fbeat == w_beat && !r_answered;
    wire         w_tout  = r_to == ($bits(r_to))'(TIMEOUT);
    wire  [7:0]  w_strb  = 8'(r_qbe[0] << (2 * w_lane + 1)) | 8'(r_qbe[1] << (2 * w_lane));
    wire  [63:0] w_wbeat = {4{r_qwd[7:0], r_qwd[15:8]}};

    // a 16-bit word out of a beat
    function automatic logic [15:0] f_get(input logic [63:0] b, input logic [1:0] l);
        logic [15:0] h;
        h = b[16*l +: 16];
        return {h[7:0], h[15:8]};
    endfunction

    assign w_ra = {w_set, w_beat};
    always_comb begin
        w_wa  = {w_set, w_beat};
        w_wd  = w_wbeat;
        w_we0 = '0;
        w_we1 = '0;
        if (w_rbeat) begin
            w_wa = {r_fset, r_fbeat};
            w_wd = i_rdata;
            if (r_fway) w_we1 = 8'hFF; else w_we0 = 8'hFF;
        end else if (w_wr) begin
            if (w_h0) w_we0 = w_strb;
            if (w_h1) w_we1 = w_strb;
        end
    end

    always_comb begin
        o_ready = 1'b0;
        o_rdat  = f_get(r_l0_d, w_lane);
        case (r_st)
            S_IDLE: if (q_req) o_ready = r_qwe ? !w_wbusy : w_l0;
            S_LOOK: begin
                o_ready = q_req;
                o_rdat  = f_get(r_way ? r_q1 : r_q0, w_lane);
            end
            S_FILL: begin
                o_ready = w_mine && q_req;
                o_rdat  = f_get(i_rdata, w_lane);
            end
            default: ;
        endcase
        if ((r_st == S_AR || r_st == S_FILL) && w_tout) begin
            o_ready = !r_answered && q_req; o_rdat = '0;     // the reader is still waiting
        end
    end

    // AXI's fixed fields
    assign o_arid = '0;  assign o_arlen = 4'd3; assign o_arsize = 2'd3; assign o_arburst = 2'd1;
    assign o_awid = '0;  assign o_awlen = 4'd0; assign o_awsize = 2'd3; assign o_awburst = 2'd1;
    assign o_wid  = '0;  assign o_wlast = 1'b1;
    assign o_rready = r_st == S_FILL;
    assign o_bready = 1'b1;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_st <= S_CLR; r_clr <= '0;
            r_wpend <= 1'b0; r_bwait <= 1'b0;
            r_answered <= 1'b0; r_fbeat <= '0; r_to <= '0; o_err <= 1'b0; r_l0_v <= 1'b0;
            o_arvalid <= 1'b0; o_awvalid <= 1'b0; o_wvalid <= 1'b0;
        end else begin
            // The write in flight
            if (o_awvalid && i_awready) o_awvalid <= 1'b0;
            if (o_wvalid && i_wready)   o_wvalid  <= 1'b0;
            if (r_wpend && (!o_awvalid || i_awready) && (!o_wvalid || i_wready)) begin
                r_wpend <= 1'b0; r_bwait <= 1'b1;
            end
            if (r_bwait && i_bvalid) begin
                r_bwait <= 1'b0;
                if (i_bresp != 2'b00) o_err <= 1'b1;
            end

            // A handshake awaited too long: the write is dropped here, the read below
            if (w_wbusy || r_st == S_AR || r_st == S_FILL) r_to <= w_tout ? '0 : r_to + 1'b1;
            else r_to <= '0;
            if (w_tout) begin
                o_err <= 1'b1;
                if (w_wbusy) begin
                    r_wpend <= 1'b0; r_bwait <= 1'b0; o_awvalid <= 1'b0; o_wvalid <= 1'b0;
                end
            end
            if ((o_awvalid && i_awready) || (o_wvalid && i_wready) || (r_bwait && i_bvalid) ||
                (o_arvalid && i_arready) || w_rbeat)
                r_to <= '0;

            // A write: through to the DDR, into the line and the kept beat if there
            if (w_wr) begin
                o_awaddr  <= BASE + {13'd0, r_qa[18:3], 3'b000};
                o_wdata   <= w_wbeat;
                o_wstrb   <= w_strb;
                o_awvalid <= 1'b1; o_wvalid <= 1'b1; r_wpend <= 1'b1;
                if (w_l0)
                    for (int k = 0; k < 8; k++)
                        if (w_strb[k]) r_l0_d[8*k +: 8] <= w_wbeat[8*k +: 8];
            end

            case (r_st)
                S_CLR: begin
                    r_clr <= r_clr + 1'b1;
                    if (r_clr == SW'(SETS - 1)) r_st <= S_IDLE;
                end
                S_IDLE: if (q_req && !r_qwe && !w_l0) begin
                    if (w_hit) begin
                        r_way <= w_h1;
                        r_st  <= S_LOOK;
                    end else if (!w_wbusy) begin        // a miss: the line, from its start
                        o_araddr  <= BASE + {13'd0, r_qa[18:5], 5'b00000};
                        o_arvalid <= 1'b1;
                        r_fset <= w_set; r_fway <= w_victim; r_ftag <= w_tag;
                        r_fbeat <= '0; r_answered <= 1'b0;
                        r_st <= S_AR;
                    end
                end
                S_LOOK: begin
                    r_l0_v <= 1'b1; r_l0_a <= r_qa[18:3]; r_l0_d <= r_way ? r_q1 : r_q0;
                    r_st   <= S_IDLE;
                end
                S_AR: begin
                    if (!q_req) r_answered <= 1'b1;
                    if (i_arready) begin o_arvalid <= 1'b0; r_st <= S_FILL; end
                    if (w_tout) begin o_arvalid <= 1'b0; r_st <= S_IDLE; end
                end
                S_FILL: begin
                    if (!q_req) r_answered <= 1'b1;   // its reader went away
                    if (w_rbeat) begin
                        r_fbeat <= r_fbeat + 2'd1;
                        if (i_rresp != 2'b00) o_err <= 1'b1;
                        if (w_mine) begin
                            r_answered <= 1'b1;
                            if (i_rresp == 2'b00) begin
                                r_l0_v <= 1'b1; r_l0_a <= r_qa[18:3]; r_l0_d <= i_rdata;
                            end
                        end
                        if (i_rlast) r_st <= S_IDLE;
                    end
                    if (w_tout) r_st <= S_IDLE;
                end
                default: r_st <= S_IDLE;
            endcase
        end
    end

    wire unused = &{1'b0, r_qa[0], i_rid, i_bid};
endmodule
`default_nettype wire
