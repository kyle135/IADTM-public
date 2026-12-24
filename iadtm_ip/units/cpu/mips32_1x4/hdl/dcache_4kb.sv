//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        dcache_4kb.sv
//  Module:      dcache_4kb
//  Description:
//      Per-core L1 data cache (FEAT-015 steps 4-5): 4 KB, direct mapped, 16-byte lines (256
//      lines), write-through with no write allocate, in block RAM. It sits between one
//      mips32_1 data port (data_memory) and the data arbiter.
//
//      data_memory issues one beat at a time: an address phase, then a data phase it
//      holds until HREADY, then at least one idle cycle. Address and data phases never
//      overlap, so the cache takes each request in its address phase (i_HREADY is high
//      whenever the cache is idle) and holds i_HREADY low through the data phase until
//      it has the answer.
//
//      Per request, decided in its address phase:
//        load hit    The tag and data RAMs are read in the address phase; the data phase
//                    returns the word with no wait state (one with HIT_PIPE).
//        load miss   The line is filled with four word beats downstream (NONSEQ, then SEQ
//                    x3, each address phase followed by its data phase, as
//                    instruction_memory does), then the requested word is returned. The
//                    line becomes valid only after all four words have arrived and no
//                    invalidate, and no snoop of that line, has happened since the miss
//                    started.
//        store       Always forwarded downstream (write-through): its address phase is
//                    passed to the arbiter as it is and completes when the arbiter accepts
//                    it. If the line is cached, the word is updated by byte lane in the
//                    first data-phase cycle; a word store that is not word aligned invalidates
//                    the line instead, because the bus carries no byte strobes for it.
//                    (Since BUG-038, mips32_1 sends SWL/SWR as aligned byte/halfword/word
//                    beats, which merge like SB/SH; the drop remains as a safeguard.)
//                    This applies to every store in the window, uncached (HPROT[3] = 0,
//                    e.g. kseg1) ones included, so the cache never disagrees with memory.
//        bypass      HPROT[3] clear (uncached) or an address outside the window
//                    CACHEABLE_BASE / CACHEABLE_MASK: the request is forwarded unchanged.
//      Forwarded requests (stores and bypasses) cost no wait state over a direct
//      connection, and an SC commits only when it has the bus, as without a cache.
//
//      Tags and data are in block RAM; the valid bits are flip-flops, so reset and
//      i_invalidate clear every line in one cycle.
//
//      Coherency (snoop invalidation): i_snoop marks a store from another master, at
//      i_snoop_addr, accepted on the shared data bus. It clears the valid bit of that
//      index without reading the tag (so an unrelated line on the same index can be lost,
//      never kept stale) and poisons a fill of that index in progress. Memory is always
//      current (write-through), so invalidation is all coherency needs. The top must not
//      snoop this cache's own stores: they have already updated the line.
//
//      HIT_PIPE = 1 registers the tag compare and the word read, so nothing goes from the RAMs
//      to the core in one clock: a load hit takes one wait state and a miss starts one clock
//      later. A store costs nothing more; its line is updated or dropped one clock later, from
//      a copy of the store data, which is the idle cycle data_memory leaves after a data phase
//      at the latest.
//
//      ENABLE = 0 builds the module as wires from the core to the arbiter.
//
//      ASIC builds define CACHE_SRAM_MACRO: tags and data are then cache_sram_1r1w instances
//      (iadtm_asic/IADTM_1000/hdl), read only in address phases, and a store hit writes its
//      byte lanes instead of merging them with the word read. Nothing else changes, and
//      without the define neither does the block RAM.
//---------------------------------------------------------------------------------------
`timescale 1 ps / 1 ps
`default_nettype none

module dcache_4kb #(
    parameter bit          ENABLE         = 1'b1,
    parameter int          ADDR_BITS      = 32,
    parameter int          DATA_BITS      = 32,
    parameter int          LINE_BYTES     = 16,           // Four words per line
    parameter int          NUM_LINES      = 256,
    parameter logic [31:0] CACHEABLE_BASE = 32'h0000_0000,
    parameter logic [31:0] CACHEABLE_MASK = 32'hF000_0000,
    parameter bit          HIT_PIPE       = 1'b0          // 1: the tag compare is registered
) (
    input  wire                   clk,
    input  wire                   rst_n,

    input  wire                   i_invalidate,     // Clear every line (one-cycle pulse)
    input  wire                   i_snoop,          // Another master's store is on the bus
    input  wire [ADDR_BITS-1:0]   i_snoop_addr,     // ...at this address

    // AHB slave interface (from data_memory)
    input  wire                   i_HSEL,
    input  wire [ADDR_BITS-1:0]   i_HADDR,
    input  wire                   i_HWRITE,
    input  wire [2:0]             i_HSIZE,
    input  wire [1:0]             i_HTRANS,
    input  wire [3:0]             i_HPROT,
    input  wire [DATA_BITS-1:0]   i_HWDATA,
    output logic [DATA_BITS-1:0]  i_HRDATA,
    output logic                  i_HREADY,

    // AHB master interface (to the data arbiter)
    output logic [ADDR_BITS-1:0]  o_HADDR,
    output logic                  o_HWRITE,
    output logic [2:0]            o_HSIZE,
    output logic [1:0]            o_HTRANS,
    output logic [3:0]            o_HPROT,
    output logic [DATA_BITS-1:0]  o_HWDATA,
    input  wire  [DATA_BITS-1:0]  o_HRDATA,
    input  wire                   o_HREADY,

    // Performance-counter events (FEAT-026); 0 while ENABLE = 0
    output logic                  o_load_hit,       // A cacheable load hits
    output logic                  o_load_miss       // A cacheable load misses (a line fill starts)
);

generate if (!ENABLE) begin : g_wire

    assign o_HADDR  = i_HADDR;
    assign o_HWRITE = i_HWRITE;
    assign o_HSIZE  = i_HSIZE;
    assign o_HTRANS = i_HTRANS;
    assign o_HPROT  = i_HPROT;
    assign o_HWDATA = i_HWDATA;
    assign i_HRDATA = o_HRDATA;
    assign i_HREADY = o_HREADY;
    assign o_load_hit  = 1'b0;
    assign o_load_miss = 1'b0;

end else begin : g_cache

    localparam int WORDS_PER_LINE = LINE_BYTES / 4;
    localparam int OFFSET_BITS    = $clog2(LINE_BYTES);
    localparam int INDEX_BITS     = $clog2(NUM_LINES);
    localparam int TAG_BITS       = ADDR_BITS - INDEX_BITS - OFFSET_BITS;
    localparam int DEPTH_WORDS    = NUM_LINES * WORDS_PER_LINE;

    localparam logic [1:0] HTRANS_IDLE   = 2'b00;
    localparam logic [1:0] HTRANS_NONSEQ = 2'b10;
    localparam logic [1:0] HTRANS_SEQ    = 2'b11;

    typedef enum logic [2:0] {
        S_IDLE   = 3'd0,    // Ready for an address phase
        S_LOOKUP = 3'd1,    // Cacheable load: tags and data in tag_q / data_q
        S_FDATA  = 3'd3,    // Forwarded request: downstream data phase
        S_LADDR  = 3'd4,    // Line fill: downstream address phase of beat fill_beat_r
        S_LDATA  = 3'd5     // Line fill: downstream data phase of beat fill_beat_r
    } state_t;

    //-----------------------------------------------------------------------------------
    // Block RAMs
    //-----------------------------------------------------------------------------------
`ifdef CACHE_SRAM_MACRO
    wire  [TAG_BITS-1:0]  tag_q;     // tag read one cycle ago
    wire  [DATA_BITS-1:0] data_q;    // word read one cycle ago
`else
    (* ramstyle = "M9K, no_rw_check" *) logic [TAG_BITS-1:0]  tag_mem  [0:NUM_LINES-1];
    (* ramstyle = "M9K, no_rw_check" *) logic [DATA_BITS-1:0] data_mem [0:DEPTH_WORDS-1];

    logic [TAG_BITS-1:0]  tag_q;     // tag read one cycle ago
    logic [DATA_BITS-1:0] data_q;    // word read one cycle ago
`endif
    logic [NUM_LINES-1:0] valid_r;   // valid bit per line (flip-flops)

    //-----------------------------------------------------------------------------------
    // State
    //-----------------------------------------------------------------------------------
    state_t                state_r;
    logic [ADDR_BITS-1:0]  req_addr_r;     // Request captured in its address phase
    logic                  req_write_r;
    logic [2:0]            req_size_r;
    logic [3:0]            req_prot_r;
    logic                  req_cached_r;   // Load: cacheable; store: in the window
    logic                  fwd_first_r;    // First S_FDATA cycle: tag_q / data_q are valid
    logic                  ck_r;           // The compare of the request is in match_r (HIT_PIPE)
    logic                  match_r;
    logic [DATA_BITS-1:0]  word_r;         // ...and the word read is here
    logic [DATA_BITS-1:0]  wdata_r;        // ...and the store data is here
    logic [1:0]            fill_beat_r;
    logic                  fill_poison_r;  // An invalidate arrived during this fill
    logic [DATA_BITS-1:0]  fill_word_r;    // The requested word, captured during the fill

    //-----------------------------------------------------------------------------------
    // Address phase decode
    //-----------------------------------------------------------------------------------
    wire addr_phase_c = (state_r == S_IDLE) && i_HSEL && i_HTRANS[1];
    wire in_window_c  = ((i_HADDR & CACHEABLE_MASK) == CACHEABLE_BASE);
    wire cacheable_c  = i_HPROT[3] && in_window_c;
    // Stores and uncached requests are forwarded: their address phase goes straight to the
    // arbiter and completes only when the arbiter accepts it, exactly as with no cache. An
    // SC therefore commits only once it has the bus, and data_memory keeps re-checking its
    // link (and can withdraw the SC) while the arbiter holds it off.
    wire fwd_c        = addr_phase_c && (i_HWRITE || !cacheable_c);

    // RAM read address: the core's address in its address phase, then the held request
    wire [ADDR_BITS-1:0]   rd_addr  = (state_r == S_IDLE) ? i_HADDR : req_addr_r;
    wire [INDEX_BITS-1:0]  rd_index = rd_addr[OFFSET_BITS +: INDEX_BITS];
    wire [1:0]             rd_word  = rd_addr[3:2];

`ifndef CACHE_SRAM_MACRO
    always_ff @(posedge clk) begin
        tag_q  <= tag_mem[rd_index];
        data_q <= data_mem[{rd_index, rd_word}];
    end
`endif

    wire [INDEX_BITS-1:0]  r_index = req_addr_r[OFFSET_BITS +: INDEX_BITS];
    wire [1:0]             r_word  = req_addr_r[3:2];
    wire [TAG_BITS-1:0]    r_tag   = req_addr_r[ADDR_BITS-1 -: TAG_BITS];
    wire                   match_c = (tag_q == r_tag);
    // The valid bit is read as the hit is used, so a snoop in the clock between counts
    wire                   tag_hit_c = valid_r[r_index] && (HIT_PIPE ? match_r : match_c);

    // Snoop: another master's store in the window
    wire                   snp_c     = i_snoop && ((i_snoop_addr & CACHEABLE_MASK) == CACHEABLE_BASE);
    wire [INDEX_BITS-1:0]  snp_index = i_snoop_addr[OFFSET_BITS +: INDEX_BITS];
    wire                   snp_fill_c = snp_c && (snp_index == r_index);

    //-----------------------------------------------------------------------------------
    // Store merge: byte lanes from HSIZE and the address, as the downstream slave
    // decodes them. A word store must be word aligned to update the line in place.
    //-----------------------------------------------------------------------------------
    logic [3:0] lanes_c;
    logic       merge_ok_c;
    always_comb begin
        lanes_c    = 4'b0000;
        merge_ok_c = 1'b0;
        case (req_size_r)
            3'b000: begin lanes_c = 4'b0001 << req_addr_r[1:0];        merge_ok_c = 1'b1;               end
            3'b001: begin lanes_c = 4'b0011 << {req_addr_r[1], 1'b0};  merge_ok_c = !req_addr_r[0];     end
            3'b010: begin lanes_c = 4'b1111;                           merge_ok_c = (req_addr_r[1:0] == 2'b00); end
            default: ;
        endcase
    end

    wire  [DATA_BITS-1:0] st_wdata_c = HIT_PIPE ? wdata_r : i_HWDATA;
    logic [DATA_BITS-1:0] merged_c;
    always_comb begin
        for (int b = 0; b < 4; b++)
            merged_c[8*b +: 8] = lanes_c[b] ? st_wdata_c[8*b +: 8] : data_q[8*b +: 8];
    end

    // First data-phase cycle of a store in the window: update or drop a cached line. The
    // tags and the old word were read in the address phase that the arbiter accepted. With
    // HIT_PIPE it is the cycle after that one, in S_FDATA still or already in S_IDLE.
    wire st_check_c  = (HIT_PIPE ? ck_r : fwd_first_r) && req_write_r && req_cached_r;
    wire st_update_c = st_check_c && tag_hit_c &&  merge_ok_c;
    wire st_drop_c   = st_check_c && tag_hit_c && !merge_ok_c;

    //-----------------------------------------------------------------------------------
    // Fill
    //-----------------------------------------------------------------------------------
    wire resolve_c    = (state_r == S_LOOKUP) && (!HIT_PIPE || ck_r);
    wire fill_start_c = resolve_c && !tag_hit_c;
    assign o_load_hit  = resolve_c && tag_hit_c;
    assign o_load_miss = fill_start_c;
    wire fill_wr_c    = (state_r == S_LDATA) && o_HREADY;
    wire fill_last_c  = fill_wr_c && (fill_beat_r == 2'd3);
    wire fill_done_c  = fill_last_c && !fill_poison_r && !i_invalidate && !snp_fill_c;

    //-----------------------------------------------------------------------------------
    // Tag and data writes (the tag is written when a fill starts; valid_r says when the
    // line may be used)
    //-----------------------------------------------------------------------------------
    wire                  tag_we    = fill_start_c;
    wire [INDEX_BITS-1:0] tag_waddr = r_index;
    wire [TAG_BITS-1:0]   tag_wdata = r_tag;

    wire                       data_we    = fill_wr_c || st_update_c;
    wire [INDEX_BITS+1:0]      data_waddr = fill_wr_c ? {r_index, fill_beat_r} : {r_index, r_word};
    wire [DATA_BITS-1:0]       data_wdata = fill_wr_c ? o_HRDATA : merged_c;

`ifdef CACHE_SRAM_MACRO
    // tag_q and data_q are used only in the cycle after an address phase, and no address phase
    // comes in a cycle that writes: every write is outside S_IDLE, or with HIT_PIPE a store's in
    // the idle cycle after its data phase
    cache_sram_1r1w #(.WIDTH(TAG_BITS), .DEPTH(NUM_LINES)) u_tag_sram (
        .i_clk   ( clk          ),
        .i_we    ( tag_we       ),
        .i_wmask ( '1           ),
        .i_waddr ( tag_waddr    ),
        .i_wdata ( tag_wdata    ),
        .i_re    ( addr_phase_c ),
        .i_raddr ( rd_index     ),
        .o_rdata ( tag_q        )
    );

    cache_sram_1r1w #(.WIDTH(DATA_BITS), .DEPTH(DEPTH_WORDS)) u_data_sram (
        .i_clk   ( clk                              ),
        .i_we    ( data_we                          ),
        .i_wmask ( fill_wr_c ? 4'b1111 : lanes_c    ),
        .i_waddr ( data_waddr                       ),
        .i_wdata ( fill_wr_c ? o_HRDATA : st_wdata_c ),
        .i_re    ( addr_phase_c                     ),
        .i_raddr ( {rd_index, rd_word}              ),
        .o_rdata ( data_q                           )
    );
`else
    always_ff @(posedge clk) begin
        if (tag_we)  tag_mem[tag_waddr]   <= tag_wdata;
        if (data_we) data_mem[data_waddr] <= data_wdata;
    end
`endif

    //-----------------------------------------------------------------------------------
    // Bus outputs
    //-----------------------------------------------------------------------------------
    always_comb begin
        // Toward the core
        i_HREADY = 1'b1;
        i_HRDATA = o_HRDATA;
        // Toward the arbiter
        o_HADDR  = req_addr_r;
        o_HWRITE = 1'b0;
        o_HSIZE  = 3'b010;
        o_HTRANS = HTRANS_IDLE;
        o_HPROT  = req_prot_r;
        o_HWDATA = i_HWDATA;

        case (state_r)
            S_IDLE: if (fwd_c) begin
                i_HREADY = o_HREADY;
                o_HADDR  = i_HADDR;
                o_HWRITE = i_HWRITE;
                o_HSIZE  = i_HSIZE;
                o_HTRANS = i_HTRANS;
                o_HPROT  = i_HPROT;
            end
            S_LOOKUP: begin
                i_HREADY = o_load_hit;
                i_HRDATA = HIT_PIPE ? word_r : data_q;
            end
            S_FDATA: begin
                i_HREADY = o_HREADY;
                o_HWRITE = req_write_r;
                o_HSIZE  = req_size_r;
            end
            S_LADDR: begin
                i_HREADY = 1'b0;
                o_HADDR  = {req_addr_r[ADDR_BITS-1:4], fill_beat_r, 2'b00};
                o_HTRANS = (fill_beat_r == 2'd0) ? HTRANS_NONSEQ : HTRANS_SEQ;
            end
            S_LDATA: begin
                i_HREADY = fill_last_c;
                i_HRDATA = (r_word == 2'd3) ? o_HRDATA : fill_word_r;
                o_HADDR  = {req_addr_r[ADDR_BITS-1:4], fill_beat_r, 2'b00};
            end
            default: ;
        endcase
    end

    //-----------------------------------------------------------------------------------
    // Control registers
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin : p_ctrl
        if (!rst_n) begin
            state_r       <= S_IDLE;
            req_addr_r    <= '0;
            req_write_r   <= 1'b0;
            req_size_r    <= 3'b010;
            req_prot_r    <= 4'b0011;
            req_cached_r  <= 1'b0;
            fwd_first_r   <= 1'b0;
            ck_r          <= 1'b0;
            match_r       <= 1'b0;
            word_r        <= '0;
            wdata_r       <= '0;
            fill_beat_r   <= 2'd0;
            fill_poison_r <= 1'b0;
            fill_word_r   <= '0;
            valid_r       <= '0;
        end else begin
            fwd_first_r <= 1'b0;
            ck_r        <= HIT_PIPE && !ck_r && (fwd_first_r || (state_r == S_LOOKUP));
            if (HIT_PIPE && !ck_r) begin
                match_r <= match_c;
                word_r  <= data_q;
                wdata_r <= i_HWDATA;
            end

            case (state_r)
                S_IDLE: if (addr_phase_c && (!fwd_c || o_HREADY)) begin
                    req_addr_r   <= i_HADDR;
                    req_write_r  <= i_HWRITE;
                    req_size_r   <= i_HSIZE;
                    req_prot_r   <= i_HPROT;
                    // A store in the window checks the tags whatever its HPROT, so an
                    // uncached alias (kseg1) of a cached line keeps the line current.
                    req_cached_r <= i_HWRITE ? in_window_c : cacheable_c;
                    if (cacheable_c && !i_HWRITE) begin
                        state_r <= S_LOOKUP;
                    end else begin
                        state_r     <= S_FDATA;     // the arbiter accepted the address phase
                        fwd_first_r <= 1'b1;
                    end
                end
                S_LOOKUP: if (resolve_c) begin
                    if (tag_hit_c) begin
                        state_r <= S_IDLE;
                    end else begin
                        state_r       <= S_LADDR;
                        fill_beat_r   <= 2'd0;
                        fill_poison_r <= 1'b0;
                    end
                end
                S_FDATA: if (o_HREADY) state_r <= S_IDLE;
                S_LADDR: if (o_HREADY) state_r <= S_LDATA;
                S_LDATA: if (o_HREADY) begin
                    if (fill_beat_r == r_word) fill_word_r <= o_HRDATA;
                    if (fill_beat_r == 2'd3) begin
                        state_r <= S_IDLE;
                    end else begin
                        fill_beat_r <= fill_beat_r + 2'd1;
                        state_r     <= S_LADDR;
                    end
                end
                default: state_r <= S_IDLE;
            endcase

            // An invalidate, or a snoop of the line being filled (from the miss cycle on),
            // means words already fetched may be stale: the fill must not validate it.
            if (i_invalidate || snp_fill_c) fill_poison_r <= 1'b1;

            // Valid bits. Later statements win: a fill start clears its line (so a
            // half-written line is never read), a completed fill sets it, an unaligned
            // store drops it, a snoop clears its index, and an invalidate clears all.
            if (fill_start_c) valid_r[r_index] <= 1'b0;
            if (fill_done_c)  valid_r[r_index] <= 1'b1;
            if (st_drop_c)    valid_r[r_index] <= 1'b0;
            if (snp_c)        valid_r[snp_index] <= 1'b0;
            if (i_invalidate) valid_r <= '0;
        end
    end : p_ctrl

`ifndef SYNTHESIS
    always @(posedge clk)
        if (rst_n && HIT_PIPE && st_check_c && addr_phase_c)
            $error("dcache_4kb: an address phase in the cycle that updates the line of the store before it");
`endif

end endgenerate

endmodule : dcache_4kb
`default_nettype wire
