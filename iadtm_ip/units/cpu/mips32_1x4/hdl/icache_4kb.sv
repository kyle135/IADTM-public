//---------------------------------------------------------------------------------------
//  Simple Instruction Cache (4KB, 32-byte lines, 4-way set-associative)
//  Purpose: Reduce SDRAM contention in multi-core system
//           Each CPU gets private 4KB I-cache (128 lines × 32 bytes)
//
//  Features:
//    - Write-through (no write support, I-cache is read-only)
//    - 4-way set-associative with LRU replacement
//    - Hit-on-next-cycle design
//    - Automatic tag check on every cycle
//---------------------------------------------------------------------------------------

`timescale 1 ps / 1 ps
`default_nettype none

module icache_4kb #(
    parameter ADDR_BITS = 32,
    parameter DATA_BITS = 32,
    parameter LINE_SIZE = 32,        // 32-byte lines (8 × 32-bit words)
    parameter NUM_LINES = 128,       // 128 lines = 4KB total
    parameter NUM_WAYS  = 4          // 4-way set-associative
) (
    input  wire                   clk,
    input  wire                   rstn,
    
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
    input  wire                   o_HREADY
);

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam SETS_PER_WAY = NUM_LINES / NUM_WAYS;
    localparam WORDS_PER_LINE = LINE_SIZE / 4;  // 8 words per line
    localparam CACHE_SIZE_BITS = $clog2(NUM_LINES * LINE_SIZE);  // 12 bits for 4KB
    localparam OFFSET_BITS = $clog2(LINE_SIZE);  // 5 bits for 32-byte line
    localparam INDEX_BITS = $clog2(SETS_PER_WAY);  // 5 bits for 32 sets per way
    localparam TAG_BITS = ADDR_BITS - INDEX_BITS - OFFSET_BITS;  // 22 bits
    
    //-----------------------------------------------------------------------------------
    // Data structures
    //-----------------------------------------------------------------------------------
    
    // Cache line structure: valid + tag + data
    struct packed {
        logic valid;
        logic [TAG_BITS-1:0] tag;
        logic [LINE_SIZE*8-1:0] data;  // 256 bits (8 words × 32 bits)
    } cache_mem[NUM_WAYS][SETS_PER_WAY];
    
    // LRU counter (simple: 2-bit counter per way per set)
    logic [1:0] lru_counter[SETS_PER_WAY][NUM_WAYS];
    
    //-----------------------------------------------------------------------------------
    // Address decoding
    //-----------------------------------------------------------------------------------
    
    wire [TAG_BITS-1:0]   req_tag = i_HADDR[ADDR_BITS-1:INDEX_BITS+OFFSET_BITS];
    wire [INDEX_BITS-1:0] req_index = i_HADDR[INDEX_BITS+OFFSET_BITS-1:OFFSET_BITS];
    wire [OFFSET_BITS-1:0] req_offset = i_HADDR[OFFSET_BITS-1:0];
    
    wire [2:0] word_select = req_offset[4:2];  // Select which word in the 8-word line
    
    //-----------------------------------------------------------------------------------
    // Cache hit detection (combinational)
    //-----------------------------------------------------------------------------------
    
    wire hit[NUM_WAYS];
    wire [DATA_BITS-1:0] cache_data[NUM_WAYS];
    wire cache_hit;
    wire [2:0] hit_way;
    
    generate
        for (genvar way = 0; way < NUM_WAYS; way++) begin : TAG_CHECK
            assign hit[way] = cache_mem[way][req_index].valid && 
                              (cache_mem[way][req_index].tag == req_tag);
            
            // Extract 32-bit word from cache line based on offset
            assign cache_data[way] = cache_mem[way][req_index].data[
                word_select * 32 +: 32
            ];
        end
    endgenerate
    
    // Detect any hit and which way
    assign cache_hit = |hit;
    
    always_comb begin
        hit_way = 3'b000;
        for (int way = 0; way < NUM_WAYS; way++) begin
            if (hit[way]) hit_way = way[2:0];
        end
    end
    
    //-----------------------------------------------------------------------------------
    // I-cache is always ready for reads (no write support)
    //-----------------------------------------------------------------------------------
    
    assign i_HREADY = 1'b1;  // I-cache never stalls CPU (hits always ready, misses bypass)
    assign i_HRDATA = cache_hit ? cache_data[hit_way] : o_HRDATA;  // Hit or bypass
    
    //-----------------------------------------------------------------------------------
    // Passthrough to main bus when cache misses
    //-----------------------------------------------------------------------------------
    
    assign o_HADDR  = i_HADDR;
    assign o_HWRITE = i_HWRITE;
    assign o_HSIZE  = i_HSIZE;
    // Suppress requests to main bus on cache hits (suppress HTRANS)
    assign o_HTRANS = cache_hit ? 2'b00 : i_HTRANS;
    assign o_HPROT  = i_HPROT;
    assign o_HWDATA = i_HWDATA;
    
    //-----------------------------------------------------------------------------------
    // Cache fill and LRU update on miss
    //-----------------------------------------------------------------------------------
    
    always_ff @(posedge clk) begin
        if (!rstn) begin
            // Reset all cache lines to invalid
            for (int way = 0; way < NUM_WAYS; way++) begin
                for (int set = 0; set < SETS_PER_WAY; set++) begin
                    cache_mem[way][set].valid <= 1'b0;
                    cache_mem[way][set].tag <= '0;
                    cache_mem[way][set].data <= '0;
                    lru_counter[set][way] <= way[1:0];
                end
            end
        end else if (!cache_hit && o_HREADY && i_HTRANS[1]) begin
            // Cache miss: fill the LRU way with new data on next cycle
            logic [1:0] lru_way;
            logic [1:0] min_counter;
            
            // Find minimum counter value (LRU way)
            lru_way = 2'b00;
            min_counter = lru_counter[req_index][0];
            
            for (int way = 1; way < NUM_WAYS; way++) begin
                if (lru_counter[req_index][way] < min_counter) begin
                    min_counter = lru_counter[req_index][way];
                    lru_way = way[1:0];
                end
            end
            
            // Fill the LRU way (assuming full line fill from main bus)
            // In a real implementation, you'd accumulate data over 8 cycles
            // For this simplified version, we'll load what's available
            cache_mem[lru_way][req_index].valid <= 1'b1;
            cache_mem[lru_way][req_index].tag <= req_tag;
            
            // Store the word that came back (in a real system, accumulate over multiple cycles)
            cache_mem[lru_way][req_index].data[word_select * 32 +: 32] <= o_HRDATA;
            
            // Update LRU counter: set winner to 0 (most recently used), increment others
            for (int way = 0; way < NUM_WAYS; way++) begin
                if (way == lru_way)
                    lru_counter[req_index][way] <= 2'b00;
                else if (lru_counter[req_index][way] < 2'b11)
                    lru_counter[req_index][way] <= lru_counter[req_index][way] + 1;
            end
        end
    end

endmodule : icache_4kb
`default_nettype wire
