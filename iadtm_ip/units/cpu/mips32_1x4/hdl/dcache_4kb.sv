//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        dcache_4kb.sv
//  Module:      dcache_4kb
//  Description:
//      Per-core L1 data cache (FEAT-015 step 4): 4 KB, direct mapped, 16-byte lines (256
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
//                    returns the word with no wait state.
//        load miss   The line is filled with four word beats downstream (NONSEQ, then SEQ
//                    x3, each address phase followed by its data phase, as
//                    instruction_memory does), then the requested word is returned. The
//                    line becomes valid only after all four words have arrived and no
//                    invalidate has happened since the miss started.
//        store       Always forwarded downstream (write-through). If the line is cached,
//                    the word is updated by byte lane in the first cycle after the address
//                    phase; a word store that is not word aligned (SWL/SWR) invalidates
//                    the line instead, because the bus carries no byte strobes for it.
//                    This applies to every store in the window, uncached (HPROT[3] = 0,
//                    e.g. kseg1) ones included, so the cache never disagrees with memory.
//        bypass      HPROT[3] clear (uncached), an address outside the window
//                    CACHEABLE_BASE / CACHEABLE_MASK, or an invalidate sweep in progress:
//                    the request is forwarded unchanged.
//      A forwarded request costs one wait state over a direct connection.
//
//      Valid bits live in the tag RAM, so reset and i_invalidate clear them with a sweep
//      of NUM_LINES cycles during which every request is forwarded.
//
//      ENABLE = 0 builds the module as wires from the core to the arbiter.
//
//      Coherency: none yet. Other masters' stores do not invalidate lines here, so the
//      four-core top keeps ENABLE = 0 until snooping (FEAT-015 step 5) lands.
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
    parameter logic [31:0] CACHEABLE_MASK = 32'hF000_0000
) (
    input  wire                   clk,
    input  wire                   rst_n,

    input  wire                   i_invalidate,     // Clear every line (one-cycle pulse)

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
    input  wire                   o_HREADY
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
        S_FADDR  = 3'd2,    // Forwarded request: downstream address phase
        S_FDATA  = 3'd3,    // Forwarded request: downstream data phase
        S_LADDR  = 3'd4,    // Line fill: downstream address phase of beat fill_beat_r
        S_LDATA  = 3'd5     // Line fill: downstream data phase of beat fill_beat_r
    } state_t;

    //-----------------------------------------------------------------------------------
    // Block RAMs
    //-----------------------------------------------------------------------------------
    (* ramstyle = "M9K, no_rw_check" *) logic [TAG_BITS:0]    tag_mem  [0:NUM_LINES-1];
    (* ramstyle = "M9K, no_rw_check" *) logic [DATA_BITS-1:0] data_mem [0:DEPTH_WORDS-1];

    logic [TAG_BITS:0]    tag_q;     // {valid, tag} read one cycle ago
    logic [DATA_BITS-1:0] data_q;    // word read one cycle ago

    //-----------------------------------------------------------------------------------
    // State
    //-----------------------------------------------------------------------------------
    state_t                state_r;
    logic [ADDR_BITS-1:0]  req_addr_r;     // Request captured in its address phase
    logic                  req_write_r;
    logic [2:0]            req_size_r;
    logic [3:0]            req_prot_r;
    logic                  req_cached_r;   // Load: cacheable; store: in the window (no sweep)
    logic                  fwd_first_r;    // First S_FADDR cycle: tag_q / data_q are valid
    logic [1:0]            fill_beat_r;
    logic                  fill_poison_r;  // An invalidate arrived during this fill
    logic [DATA_BITS-1:0]  fill_word_r;    // The requested word, captured during the fill
    logic                  sweep_r;
    logic [INDEX_BITS-1:0] sweep_idx_r;

    //-----------------------------------------------------------------------------------
    // Address phase decode
    //-----------------------------------------------------------------------------------
    wire addr_phase_c = (state_r == S_IDLE) && i_HSEL && i_HTRANS[1];
    wire in_window_c  = ((i_HADDR & CACHEABLE_MASK) == CACHEABLE_BASE) && !sweep_r;
    wire cacheable_c  = i_HPROT[3] && in_window_c;

    // RAM read address: the core's address in its address phase, then the held request
    wire [ADDR_BITS-1:0]   rd_addr  = (state_r == S_IDLE) ? i_HADDR : req_addr_r;
    wire [INDEX_BITS-1:0]  rd_index = rd_addr[OFFSET_BITS +: INDEX_BITS];
    wire [1:0]             rd_word  = rd_addr[3:2];

    always_ff @(posedge clk) begin
        tag_q  <= tag_mem[rd_index];
        data_q <= data_mem[{rd_index, rd_word}];
    end

    wire [INDEX_BITS-1:0]  r_index = req_addr_r[OFFSET_BITS +: INDEX_BITS];
    wire [1:0]             r_word  = req_addr_r[3:2];
    wire [TAG_BITS-1:0]    r_tag   = req_addr_r[ADDR_BITS-1 -: TAG_BITS];
    wire                   tag_hit_c = tag_q[TAG_BITS] && (tag_q[TAG_BITS-1:0] == r_tag);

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

    logic [DATA_BITS-1:0] merged_c;
    always_comb begin
        for (int b = 0; b < 4; b++)
            merged_c[8*b +: 8] = lanes_c[b] ? i_HWDATA[8*b +: 8] : data_q[8*b +: 8];
    end

    // First cycle after a cacheable store's address phase: update or drop a cached line
    wire st_check_c  = (state_r == S_FADDR) && fwd_first_r && req_write_r && req_cached_r && !sweep_r;
    wire st_update_c = st_check_c && tag_hit_c &&  merge_ok_c;
    wire st_drop_c   = st_check_c && tag_hit_c && !merge_ok_c;

    //-----------------------------------------------------------------------------------
    // Fill
    //-----------------------------------------------------------------------------------
    wire fill_start_c = (state_r == S_LOOKUP) && !tag_hit_c;
    wire fill_wr_c    = (state_r == S_LDATA) && o_HREADY;
    wire fill_last_c  = fill_wr_c && (fill_beat_r == 2'd3);
    wire fill_done_c  = fill_last_c && !fill_poison_r && !i_invalidate && !sweep_r;

    //-----------------------------------------------------------------------------------
    // Tag and data writes
    //-----------------------------------------------------------------------------------
    // A fill start clears the line's valid bit, so a half-written line is never read.
    wire                  tag_we    = sweep_r || fill_start_c || fill_done_c || st_drop_c;
    wire [INDEX_BITS-1:0] tag_waddr = sweep_r ? sweep_idx_r : r_index;
    wire [TAG_BITS:0]     tag_wdata = (sweep_r || st_drop_c) ? '0 :
                                      fill_done_c            ? {1'b1, r_tag} : {1'b0, r_tag};

    wire                       data_we    = fill_wr_c || st_update_c;
    wire [INDEX_BITS+1:0]      data_waddr = fill_wr_c ? {r_index, fill_beat_r} : {r_index, r_word};
    wire [DATA_BITS-1:0]       data_wdata = fill_wr_c ? o_HRDATA : merged_c;

    always_ff @(posedge clk) begin
        if (tag_we)  tag_mem[tag_waddr]   <= tag_wdata;
        if (data_we) data_mem[data_waddr] <= data_wdata;
    end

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
            S_LOOKUP: begin
                i_HREADY = tag_hit_c;
                i_HRDATA = data_q;
            end
            S_FADDR: begin
                i_HREADY = 1'b0;
                o_HTRANS = HTRANS_NONSEQ;
                o_HWRITE = req_write_r;
                o_HSIZE  = req_size_r;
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
            fill_beat_r   <= 2'd0;
            fill_poison_r <= 1'b0;
            fill_word_r   <= '0;
            sweep_r       <= 1'b1;
            sweep_idx_r   <= '0;
        end else begin
            fwd_first_r <= 1'b0;

            case (state_r)
                S_IDLE: if (addr_phase_c) begin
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
                        state_r     <= S_FADDR;
                        fwd_first_r <= 1'b1;
                    end
                end
                S_LOOKUP: begin
                    if (tag_hit_c) begin
                        state_r <= S_IDLE;
                    end else begin
                        state_r       <= S_LADDR;
                        fill_beat_r   <= 2'd0;
                        fill_poison_r <= sweep_r;
                    end
                end
                S_FADDR: if (o_HREADY) state_r <= S_FDATA;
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

            if (i_invalidate) begin
                sweep_r       <= 1'b1;
                sweep_idx_r   <= '0;
                fill_poison_r <= 1'b1;
            end else if (sweep_r) begin
                sweep_idx_r   <= sweep_idx_r + 1'b1;
                if (sweep_idx_r == INDEX_BITS'(NUM_LINES - 1)) sweep_r <= 1'b0;
            end
        end
    end : p_ctrl

end endgenerate

endmodule : dcache_4kb
`default_nettype wire
