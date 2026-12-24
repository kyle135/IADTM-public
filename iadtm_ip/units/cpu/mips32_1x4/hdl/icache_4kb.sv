//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        icache_4kb.sv
//  Module:      icache_4kb
//  Description:
//      Per-core L1 instruction cache: 4 KB, direct mapped, 16-byte lines (256 lines), in
//      block RAM. It sits between one mips32_1 instruction port and the instruction
//      arbiter.
//
//      The line is the core's own refill burst: instruction_memory fetches a 16-byte line
//      as four word beats (NONSEQ, then SEQ x3) and issues the address and data phase of
//      each beat in separate cycles. The cache relies on that, so it does not support an
//      address phase that overlaps the previous beat's data phase. LINE_BYTES must be 16
//      and NUM_LINES a power of two.
//
//      Block RAM, not logic: the tag array (20-bit tags) and the data array (1024 words)
//      are written through one port each and read synchronously, with no reset, so
//      Quartus maps them to M9K. The earlier logic-built 4-way cache overflowed the
//      EP4CGX150 (see 7ccc556b). The 256 valid bits are flip-flops, so reset and
//      i_invalidate clear every line in one cycle, and a snoop can clear one at any time.
//
//      Per burst, decided on its first (NONSEQ) beat:
//        bypass  Not cacheable (see below): every beat is forwarded unchanged and the
//                cache is not touched.
//        hit     The first beat costs one extra address-phase wait while the tags are read
//                (i_HREADY low, nothing sent downstream); the other three beats have no
//                wait. Every data phase returns the word with i_HREADY high and no bus
//                access.
//        miss    Every beat is forwarded and the line is filled from the returned words.
//                The line becomes valid only after all four words have arrived and no
//                invalidate, and no snoop of that line, has happened since the miss
//                started.
//
//      HIT_PIPE = 1 registers the tag compare, so the first beat of a hit or a miss costs two
//      waits, not one, and no path runs from the tags through the bus arbiter. For a clock
//      too fast for both (the ASIC, whose SRAM macros give the tags half a clock late).
//
//      Line port (FEAT-039 step 3): beside the AHB slave, the core's fetch unit can ask
//      for a whole line. i_line_req in cycle t (with a line address and its cacheable
//      attribute) reads the tags and all four data banks; in cycle t+1 o_line_hit says
//      whether the line is valid here and o_line_data holds its four words (word 0 in the
//      low bits). The lookup changes nothing; on a miss the core runs its AHB refill as
//      before and the cache fills from it. The data array is four 256 x 32 banks, one per
//      word of a line, so a line reads in one cycle and an AHB beat reads one bank.
//
//      Coherency (FEAT-015 step 5): i_snoop marks a store accepted on the shared data bus
//      at i_snoop_addr, from any master including this core. It clears the valid bit of
//      that index without reading the tag (an unrelated line on the index may be lost,
//      never kept stale) and poisons a fill of that index in progress, so code written by
//      any core is fetched fresh. The core still needs SYNCI (or CACHE) and a hazard
//      barrier for its own pipeline and fetch line buffer.
//
//      A burst is cached only if the core marks it cacheable (HPROT[3], set by the core's
//      MMU for kseg0 and for mapped pages with N=0) and its physical address is inside the
//      window CACHEABLE_BASE / CACHEABLE_MASK (SDRAM by default). Anything else, such as
//      a kseg1 fetch, is forwarded, even when the line is valid in the cache.
//      A one-cycle pulse on i_invalidate clears every line. A transfer that is already
//      past its tag read when the pulse arrives may still hit.
//
//      ASIC builds define CACHE_SRAM_MACRO: the tag array and the four banks are then
//      cache_sram_1r1w instances (iadtm_asic/IADTM_1000/hdl), read only in the cycles whose
//      answer is used and never at an address being written. Nothing else changes, and
//      without the define neither does the block RAM.
//---------------------------------------------------------------------------------------
`timescale 1 ps / 1 ps
`default_nettype none

module icache_4kb #(
    parameter int          ADDR_BITS      = 32,
    parameter int          DATA_BITS      = 32,
    parameter int          LINE_BYTES     = 16,           // Fixed by the core's refill burst
    parameter int          NUM_LINES      = 256,
    parameter logic [31:0] CACHEABLE_BASE = 32'h0000_0000,
    parameter logic [31:0] CACHEABLE_MASK = 32'hF000_0000,
    parameter bit          HIT_PIPE       = 1'b0          // 1: a burst's tag compare is registered
) (
    input  wire                   clk,
    input  wire                   rst_n,

    input  wire                   i_invalidate,     // Clear every line (one-cycle pulse)
    input  wire                   i_snoop,          // A store is on the shared data bus
    input  wire [ADDR_BITS-1:0]   i_snoop_addr,     // ...at this address

    // Line port (from the core's fetch unit): lookup in cycle t, answer in cycle t+1
    input  wire                   i_line_req,       // Look up the line at i_line_addr
    input  wire [ADDR_BITS-1:0]   i_line_addr,      // Line address (low 4 bits ignored)
    input  wire                   i_line_cacheable, // The fetch is cacheable (HPROT[3])
    output logic                  o_line_hit,       // The line looked up last cycle is valid here
    output logic [4*DATA_BITS-1:0] o_line_data,     // ...and these are its words (word 0 low)

    // AHB slave interface (from CPU)
    input  wire [ADDR_BITS-1:0]   i_HADDR,
    input  wire                   i_HWRITE,
    input  wire [2:0]             i_HSIZE,
    input  wire [1:0]             i_HTRANS,
    input  wire [3:0]             i_HPROT,
    input  wire [DATA_BITS-1:0]   i_HWDATA,
    output wire [DATA_BITS-1:0]   i_HRDATA,
    output wire                   i_HREADY,

    // AHB master interface (to main bus / SDRAM)
    output wire [ADDR_BITS-1:0]   o_HADDR,
    output wire                   o_HWRITE,
    output wire [2:0]             o_HSIZE,
    output wire [1:0]             o_HTRANS,
    output wire [3:0]             o_HPROT,
    output wire [DATA_BITS-1:0]   o_HWDATA,
    input  wire [DATA_BITS-1:0]   o_HRDATA,
    input  wire                   o_HREADY,

    // Performance-counter event (FEAT-026)
    output wire                   o_fill_start      // A line fill starts (an I-cache miss)
);

    localparam int WORDS_PER_LINE = LINE_BYTES / 4;
    localparam int OFFSET_BITS    = $clog2(LINE_BYTES);
    localparam int INDEX_BITS     = $clog2(NUM_LINES);
    localparam int TAG_BITS       = ADDR_BITS - INDEX_BITS - OFFSET_BITS;

    localparam logic [1:0] HTRANS_IDLE = 2'b00;

    typedef enum logic [1:0] {
        M_BYPASS = 2'd0,
        M_HIT    = 2'd1,
        M_FILL   = 2'd2
    } mode_t;

    //-----------------------------------------------------------------------------------
    // Block RAMs
    //-----------------------------------------------------------------------------------
`ifdef CACHE_SRAM_MACRO
    wire  [TAG_BITS-1:0]  tag_q;     // tag of the line addressed one cycle ago
`else
    (* ramstyle = "M9K, no_rw_check" *) logic [TAG_BITS-1:0]  tag_mem  [0:NUM_LINES-1];

    logic [TAG_BITS-1:0]  tag_q;     // tag of the line addressed one cycle ago
`endif
    logic [NUM_LINES-1:0] valid_r;   // valid bit per line (flip-flops)
    wire  [DATA_BITS-1:0] line_q [WORDS_PER_LINE];  // the line addressed one cycle ago
    logic [1:0]           word_q;    // AHB word addressed one cycle ago
    wire  [DATA_BITS-1:0] data_q = line_q[word_q];

    wire [INDEX_BITS-1:0]  a_index = i_HADDR[OFFSET_BITS +: INDEX_BITS];
    wire [1:0]             a_word  = i_HADDR[3:2];
    wire [TAG_BITS-1:0]    a_tag   = i_HADDR[ADDR_BITS-1 -: TAG_BITS];

    // The read ports follow the CPU address every cycle (the line port's address while it
    // looks up; the fetch unit makes no AHB transfer then). The core holds a beat's address
    // through its address and data phases, so the read issued in the last address-phase
    // cycle is the word the data phase returns.
    wire [INDEX_BITS-1:0] l_index  = i_line_addr[OFFSET_BITS +: INDEX_BITS];
    wire [INDEX_BITS-1:0] rd_index = i_line_req ? l_index : a_index;

    always_ff @(posedge clk) begin
`ifndef CACHE_SRAM_MACRO
        tag_q  <= tag_mem[rd_index];
`endif
        word_q <= a_word;
    end

    // Line port answer
    logic                 lreq_q;
    logic [INDEX_BITS-1:0] lidx_q;
    logic [TAG_BITS-1:0]  ltag_q;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            lreq_q <= 1'b0;
            lidx_q <= '0;
            ltag_q <= '0;
        end else begin
            lreq_q <= i_line_req && i_line_cacheable && ((i_line_addr & CACHEABLE_MASK) == CACHEABLE_BASE);
            lidx_q <= l_index;
            ltag_q <= i_line_addr[ADDR_BITS-1 -: TAG_BITS];
        end
    end
    assign o_line_hit = lreq_q && valid_r[lidx_q] && (tag_q == ltag_q);
    always_comb for (int w = 0; w < WORDS_PER_LINE; w++) o_line_data[DATA_BITS*w +: DATA_BITS] = line_q[w];

    //-----------------------------------------------------------------------------------
    // State
    //-----------------------------------------------------------------------------------
    mode_t                     mode_r;         // Mode of the burst in progress
    mode_t                     dmode_r;        // Mode of the beat in its data phase
    logic                      lk_r;           // Tag-read cycle done for the pending NONSEQ
    logic                      ck_r;           // ...and its compare is in hit_r (HIT_PIPE)
    logic                      hit_r;
    logic                      dp_r;           // A beat is in its data phase
    logic [INDEX_BITS+1:0]     dwr_addr_r;     // {index, word} of the beat in its data phase
    logic [INDEX_BITS-1:0]     fill_idx_r;
    logic [TAG_BITS-1:0]       fill_tag_r;
    logic [WORDS_PER_LINE-1:0] fill_mask_r;
    logic                      fill_poison_r;  // An invalidate or snoop hit while the line was filling

    //-----------------------------------------------------------------------------------
    // Address phase decode
    //-----------------------------------------------------------------------------------
    wire req_c       = i_HTRANS[1];
    wire nonseq_c    = req_c && !i_HTRANS[0];
    wire seq_c       = req_c && i_HTRANS[0];
    wire cacheable_c = i_HPROT[3] && ((i_HADDR & CACHEABLE_MASK) == CACHEABLE_BASE);

    wire bypass_ns_c = nonseq_c && !cacheable_c;
    wire lookup_c    = nonseq_c && !bypass_ns_c && !lk_r;     // tags are being read
    wire check_c     = HIT_PIPE && nonseq_c && !bypass_ns_c && lk_r && !ck_r; // tag_q is compared
    wire resolve_c   = nonseq_c && !bypass_ns_c && lk_r && !check_c;          // hit or miss is known
    wire match_c     = valid_r[a_index] && (tag_q == a_tag);
    wire tag_hit_c   = resolve_c && (HIT_PIPE ? hit_r : match_c);
    wire wait_c      = lookup_c || check_c;                   // not decided: the core waits

    // Snoop: a store in the window
    wire                  snp_c      = i_snoop && ((i_snoop_addr & CACHEABLE_MASK) == CACHEABLE_BASE);
    wire [INDEX_BITS-1:0] snp_index  = i_snoop_addr[OFFSET_BITS +: INDEX_BITS];
    wire miss_c      = resolve_c && !tag_hit_c;

    // Beats served from the arrays: no downstream address phase and no wait
    wire serve_addr_c = tag_hit_c || (seq_c && mode_r == M_HIT);
    wire fwd_addr_c   = req_c && !wait_c && !serve_addr_c;
    wire serve_data_c = !req_c && dp_r && (dmode_r == M_HIT);
    wire fwd_data_c   = !req_c && dp_r && (dmode_r != M_HIT);

    wire acc_c = req_c && !wait_c && i_HREADY;                 // address phase accepted

    mode_t next_mode_c;
    always_comb begin
        if (bypass_ns_c)    next_mode_c = M_BYPASS;
        else if (tag_hit_c) next_mode_c = M_HIT;
        else if (miss_c)    next_mode_c = M_FILL;
        else                next_mode_c = mode_r;             // SEQ beat
    end

    // Toward the core
    assign i_HREADY = wait_c                    ? 1'b0 :
                      serve_addr_c              ? 1'b1 :
                      (fwd_addr_c || fwd_data_c) ? o_HREADY : 1'b1;
    assign i_HRDATA = serve_data_c ? data_q : o_HRDATA;

    // Toward the arbiter: transparent except for the beats served locally
    assign o_HADDR  = i_HADDR;
    assign o_HWRITE = i_HWRITE;
    assign o_HSIZE  = i_HSIZE;
    assign o_HPROT  = i_HPROT;
    assign o_HWDATA = i_HWDATA;
    assign o_HTRANS = fwd_addr_c ? i_HTRANS : HTRANS_IDLE;

    //-----------------------------------------------------------------------------------
    // Fill and tag/data writes
    //-----------------------------------------------------------------------------------
    wire fill_start_c = acc_c && miss_c;
    assign o_fill_start = fill_start_c;
    wire fill_wr_c    = dp_r && (dmode_r == M_FILL) && o_HREADY && !req_c;
    wire [WORDS_PER_LINE-1:0] fill_mask_n = fill_mask_r | (WORDS_PER_LINE'(1) << dwr_addr_r[1:0]);
    // A snoop of the line being filled, from the miss cycle on, poisons the fill
    wire snp_fill_c   = snp_c && (snp_index == (fill_start_c ? a_index : fill_idx_r));
    wire fill_done_c  = fill_wr_c && (&fill_mask_n) && !fill_poison_r && !i_invalidate && !snp_fill_c;

    // The tag is written when a fill starts; valid_r says when the line may be used
    wire                  tag_we    = fill_start_c;
    wire [INDEX_BITS-1:0] tag_waddr = a_index;
    wire [TAG_BITS-1:0]   tag_wdata = a_tag;

`ifdef CACHE_SRAM_MACRO
    // tag_q is used in the cycle after a lookup, and for as long as a miss waits for the bus.
    // A miss is accepted (and the tag written) only with o_HREADY high, so never in a cycle
    // that also reads. With HIT_PIPE a waiting miss needs only hit_r.
    wire tag_re_c  = lookup_c || (!HIT_PIPE && resolve_c && !o_HREADY) || (i_line_req && !req_c);
    // line_q is used in the cycle after an address phase or a line lookup; fills write in
    // data phases
    wire data_re_c = req_c || (i_line_req && !fill_wr_c);

    cache_sram_1r1w #(.WIDTH(TAG_BITS), .DEPTH(NUM_LINES)) u_tag_sram (
        .i_clk   ( clk       ),
        .i_we    ( tag_we    ),
        .i_wmask ( '1        ),
        .i_waddr ( tag_waddr ),
        .i_wdata ( tag_wdata ),
        .i_re    ( tag_re_c  ),
        .i_raddr ( rd_index  ),
        .o_rdata ( tag_q     )
    );
`else
    always_ff @(posedge clk) begin
        if (tag_we)    tag_mem[tag_waddr]   <= tag_wdata;
    end
`endif

    // Data banks: one per word of a line, written by fills, all read at rd_index
    // (genvar declared outside and the loop in a generate block for Quartus 18)
    genvar w;
    generate for (w = 0; w < WORDS_PER_LINE; w++) begin : g_bank
`ifdef CACHE_SRAM_MACRO
        cache_sram_1r1w #(.WIDTH(DATA_BITS), .DEPTH(NUM_LINES)) u_data_sram (
            .i_clk   ( clk                                      ),
            .i_we    ( fill_wr_c && (dwr_addr_r[1:0] == 2'(w))  ),
            .i_wmask ( '1                                       ),
            .i_waddr ( dwr_addr_r[INDEX_BITS+1:2]               ),
            .i_wdata ( o_HRDATA                                 ),
            .i_re    ( data_re_c                                ),
            .i_raddr ( rd_index                                 ),
            .o_rdata ( line_q[w]                                )
        );
`else
        (* ramstyle = "M9K, no_rw_check" *) logic [DATA_BITS-1:0] mem [0:NUM_LINES-1];
        logic [DATA_BITS-1:0] q;
        always_ff @(posedge clk) begin
            if (fill_wr_c && dwr_addr_r[1:0] == 2'(w)) mem[dwr_addr_r[INDEX_BITS+1:2]] <= o_HRDATA;
            q <= mem[rd_index];
        end
        assign line_q[w] = q;
`endif
    end endgenerate

    //-----------------------------------------------------------------------------------
    // Control registers
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin : p_ctrl
        if (!rst_n) begin
            mode_r        <= M_BYPASS;
            dmode_r       <= M_BYPASS;
            lk_r          <= 1'b0;
            ck_r          <= 1'b0;
            hit_r         <= 1'b0;
            dp_r          <= 1'b0;
            dwr_addr_r    <= '0;
            fill_idx_r    <= '0;
            fill_tag_r    <= '0;
            fill_mask_r   <= '0;
            fill_poison_r <= 1'b0;
            valid_r       <= '0;
        end else begin
            if (lookup_c)                lk_r <= 1'b1;
            else if (acc_c || !req_c)    lk_r <= 1'b0;
            // An invalidate or a snoop in the compare's cycle clears the valid bit it read, so
            // the hit is lost with it: hit_r is what the next cycle's compare would have found
            if (check_c) begin
                ck_r  <= 1'b1;
                hit_r <= match_c && !i_invalidate && !(snp_c && (snp_index == a_index));
            end else if (acc_c || !req_c) ck_r <= 1'b0;

            if (acc_c) begin
                mode_r     <= next_mode_c;
                dmode_r    <= next_mode_c;
                dp_r       <= 1'b1;
                dwr_addr_r <= {a_index, a_word};
            end else if (dp_r && !req_c && i_HREADY) begin
                dp_r       <= 1'b0;
            end

            if (fill_start_c) begin
                fill_idx_r    <= a_index;
                fill_tag_r    <= a_tag;
                fill_mask_r   <= '0;
                fill_poison_r <= 1'b0;
            end else if (fill_wr_c) begin
                fill_mask_r   <= fill_mask_n;
            end

            if (i_invalidate || snp_fill_c) fill_poison_r <= 1'b1;

            // Valid bits; later statements win (fill start clears, a completed fill sets,
            // a snoop clears its index, an invalidate clears all)
            if (fill_start_c) valid_r[a_index]    <= 1'b0;
            if (fill_done_c)  valid_r[fill_idx_r] <= 1'b1;
            if (snp_c)        valid_r[snp_index]  <= 1'b0;
            if (i_invalidate) valid_r <= '0;
        end
    end : p_ctrl

endmodule : icache_4kb
`default_nettype wire
