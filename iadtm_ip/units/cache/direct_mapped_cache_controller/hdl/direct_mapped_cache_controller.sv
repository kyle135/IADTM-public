// Direct-mapped write-back cache controller.
//
// This module sits between a CPU and main memory.  It stores recently used
// memory words in a small array of 16 cache lines (64 bytes total).
//
// Key design choices:
//   Direct-mapped  — every address maps to exactly one cache line (index bits).
//   Write-back     — writes go into the cache only; the dirty bit tracks that
//                    the cached copy is newer than main memory.  The dirty line
//                    is flushed to memory only when it must be evicted.
//   Write-allocate — on a write miss the full cache line is first loaded from
//                    memory, then the target word is updated in cache.
//
// FSM states:
//   IDLE       — waiting for a CPU request.
//   TAG_CHECK  — read the cache array and compare tags.
//   WRITEBACK  — stream the dirty line back to memory (WORDS_PER_LINE cycles).
//   FILL       — load the new line from memory (WORDS_PER_LINE cycles).
//   RESPOND    — assert cpu_ack; apply a pending write (if any).

`default_nettype none

import direct_mapped_cache_controller_pkg::*;

module direct_mapped_cache_controller (
    input  logic                   clk,
    input  logic                   rstn,    // active-low synchronous reset

    // ── CPU interface ─────────────────────────────────────────────────────────
    input  logic                   cpu_req,    // pulse high 1 cycle to start a transaction
    input  logic [ADDR_WIDTH-1:0]  cpu_addr,   // word-aligned request address
    input  logic                   cpu_we,     // 1=write, 0=read
    input  logic [DATA_WIDTH-1:0]  cpu_wdata,  // write data (ignored on reads)
    output logic                   cpu_ack,    // high for one cycle when complete
    output logic [DATA_WIDTH-1:0]  cpu_rdata,  // read data, valid when cpu_ack & !cpu_we

    // ── Memory interface (one word per transaction) ───────────────────────────
    output logic                   mem_req,    // request in progress
    output logic [ADDR_WIDTH-1:0]  mem_addr,   // current word address
    output logic                   mem_we,     // 1=write (WRITEBACK), 0=read (FILL)
    output logic [DATA_WIDTH-1:0]  mem_wdata,  // word being written during WRITEBACK
    input  logic                   mem_ack,    // memory accepted; rdata valid on reads
    input  logic [DATA_WIDTH-1:0]  mem_rdata   // word from memory during FILL
);

    // ── Cache storage array ───────────────────────────────────────────────────
    cache_entry_t cache_array [NUM_LINES];

    // ── FSM ───────────────────────────────────────────────────────────────────
    typedef enum logic [2:0] {
        S_IDLE,
        S_TAG_CHECK,
        S_WRITEBACK,
        S_FILL,
        S_RESPOND
    } state_t;

    state_t state, next_state;

    // ── Captured request fields (latched on departure from S_IDLE) ───────────
    logic [ADDR_WIDTH-1:0]  req_addr;
    logic                   req_we;
    logic [DATA_WIDTH-1:0]  req_wdata;

    // ── Address field extraction (combinational, from latched req_addr) ───────
    logic [TAG_W-1:0]      req_tag;
    logic [INDEX_W-1:0]    req_index;
    logic [BLK_OFF_W-1:0]  req_blk_off;

    assign req_tag     = req_addr[ADDR_WIDTH-1            -: TAG_W];
    assign req_index   = req_addr[ADDR_WIDTH-TAG_W-1      -: INDEX_W];
    assign req_blk_off = req_addr[BYTE_OFF_W+BLK_OFF_W-1  -: BLK_OFF_W];

    // ── Dirty-line tag saved before the eviction begins ──────────────────────
    // We need the old tag to reconstruct the writeback address during WRITEBACK,
    // because TAG_CHECK overwrites req_tag with the incoming address's tag.
    logic [TAG_W-1:0] wb_tag;

    // ── Word counter (for WRITEBACK and FILL) ─────────────────────────────────
    logic [BLK_OFF_W-1:0] word_cnt;

    // ── Hit detection (combinational) ─────────────────────────────────────────
    // Only meaningful in S_TAG_CHECK; ignored in other states.
    logic hit;
    assign hit = cache_array[req_index].valid &&
                 (cache_array[req_index].tag == req_tag);

    // =========================================================================
    // State register
    // =========================================================================
    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) state <= S_IDLE;
        else       state <= next_state;
    end

    // =========================================================================
    // Latch incoming CPU request when leaving IDLE
    // =========================================================================
    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            req_addr  <= '0;
            req_we    <= 1'b0;
            req_wdata <= '0;
        end else if (state == S_IDLE && cpu_req) begin
            req_addr  <= cpu_addr;
            req_we    <= cpu_we;
            req_wdata <= cpu_wdata;
        end
    end

    // =========================================================================
    // Save the dirty line's tag so WRITEBACK can form the correct memory address
    // =========================================================================
    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) wb_tag <= '0;
        else if (state == S_TAG_CHECK && !hit && cache_array[req_index].dirty)
            wb_tag <= cache_array[req_index].tag;
    end

    // =========================================================================
    // Word counter — reset in TAG_CHECK so it starts at 0 when WRITEBACK/FILL begins
    // =========================================================================
    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn)
            word_cnt <= '0;
        else if (state == S_TAG_CHECK)
            word_cnt <= '0;
        else if ((state == S_WRITEBACK || state == S_FILL) && mem_ack)
            word_cnt <= word_cnt + 1'b1;
    end

    // =========================================================================
    // Cache array writes
    // =========================================================================
    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            // Only valid and dirty need to be reset; data is don't-care while valid=0.
            for (int i = 0; i < NUM_LINES; i++) begin
                cache_array[i].valid <= 1'b0;
                cache_array[i].dirty <= 1'b0;
            end
        end else begin
            unique case (state)
                S_FILL: begin
                    if (mem_ack) begin
                        cache_array[req_index].data[word_cnt] <= mem_rdata;
                        // Install the line when the last word arrives
                        if (word_cnt == BLK_OFF_W'(WORDS_PER_LINE - 1)) begin
                            cache_array[req_index].valid <= 1'b1;
                            cache_array[req_index].dirty <= 1'b0;
                            cache_array[req_index].tag   <= req_tag;
                        end
                    end
                end
                S_RESPOND: begin
                    // Apply the write (for write-hit or write-miss after fill)
                    if (req_we) begin
                        cache_array[req_index].data[req_blk_off] <= req_wdata;
                        cache_array[req_index].dirty <= 1'b1;
                    end
                end
                default: ;
            endcase
        end
    end

    // =========================================================================
    // Next-state logic
    // =========================================================================
    always_comb begin
        next_state = state;  // default: stay
        unique case (state)
            S_IDLE: begin
                if (cpu_req) next_state = S_TAG_CHECK;
            end
            S_TAG_CHECK: begin
                if (hit)
                    next_state = S_RESPOND;
                else if (cache_array[req_index].dirty)
                    next_state = S_WRITEBACK;
                else
                    next_state = S_FILL;
            end
            S_WRITEBACK: begin
                if (mem_ack && word_cnt == BLK_OFF_W'(WORDS_PER_LINE - 1))
                    next_state = S_FILL;
            end
            S_FILL: begin
                if (mem_ack && word_cnt == BLK_OFF_W'(WORDS_PER_LINE - 1))
                    next_state = S_RESPOND;
            end
            S_RESPOND: begin
                next_state = S_IDLE;
            end
        endcase
    end

    // =========================================================================
    // Output assignments
    // =========================================================================

    // cpu_ack: combinational from state so the CPU sees it in the same cycle
    // the RESPOND state is entered.
    assign cpu_ack   = (state == S_RESPOND);

    // cpu_rdata: always driven from the cache array; only meaningful on a read
    // (i.e., when cpu_ack=1 and req_we=0).
    assign cpu_rdata = cache_array[req_index].data[req_blk_off];

    // Memory interface: active only during WRITEBACK and FILL
    assign mem_req   = (state == S_WRITEBACK) || (state == S_FILL);
    assign mem_we    = (state == S_WRITEBACK);
    assign mem_wdata = cache_array[req_index].data[word_cnt];

    // Memory address:
    //   WRITEBACK — reconstruct the evicted line's address from the saved dirty tag
    //   FILL      — use the incoming request's tag to form the new line's address
    assign mem_addr  = (state == S_WRITEBACK)
                     ? {wb_tag,   req_index, word_cnt, {BYTE_OFF_W{1'b0}}}
                     : {req_tag,  req_index, word_cnt, {BYTE_OFF_W{1'b0}}};

endmodule : direct_mapped_cache_controller

`default_nettype wire
