// Author: Kyle D. Gilsdorf
// Direct-mapped cache controller, write-back by default.
//
// Parameters:
//   NUM_LINES      Lines of WORDS_PER_LINE (4) words, a power of two (default 4: 64 bytes).
//   WRITE_THROUGH  0: write-back with write allocate (the original controller).
//                  1: every write also goes to memory as one word, after the line is
//                     filled (a write miss allocates) and the bytes merged, so no line is
//                     ever dirty and memory always holds what the cache holds.
//
// invalidate: a one-clock pulse clears every line's valid (and dirty) bit. A write-back
// cache loses its dirty lines; WRITE_THROUGH has none. A fill in progress finishes and its
// line stays valid: it reads memory after the pulse.

`default_nettype wire

module direct_mapped_cache_controller
#(
    parameter integer NUM_LINES     = 4,
    parameter bit     WRITE_THROUGH = 1'b0
)(
    input clk,
    input rst_n,
    input invalidate,               // Clear every line (CACHE invalidate)
    input cpu_req,
    input [31:0] cpu_addr,
    input cpu_we,
    input [31:0] cpu_wdata,
    input [3:0] cpu_be,             // Byte enables of a write (bit n: cpu_wdata[8*n +: 8])
    output cpu_ack,
    output [31:0] cpu_rdata,
    output mem_req,
    output [31:0] mem_addr,
    output mem_we,
    output [31:0] mem_wdata,
    input mem_ack,
    input [31:0] mem_rdata
);

    localparam integer WORDS_PER_LINE = 4;
    localparam integer ADDR_WIDTH = 32;
    localparam integer DATA_WIDTH = 32;
    localparam integer BYTE_OFF_W = 2;
    localparam integer BLK_OFF_W = 2;
    localparam integer INDEX_W = (NUM_LINES > 1) ? $clog2(NUM_LINES) : 1;
    localparam integer TAG_W = ADDR_WIDTH - INDEX_W - BLK_OFF_W - BYTE_OFF_W;

    reg [2:0] state;
    localparam [2:0] S_IDLE = 3'd0;
    localparam [2:0] S_WRITEBACK = 3'd1;
    localparam [2:0] S_FILL = 3'd2;
    localparam [2:0] S_RESPOND = 3'd3;
    localparam [2:0] S_WTWRITE = 3'd4;  // WRITE_THROUGH: the merged word goes to memory

    reg valid_array [0:NUM_LINES-1];
    reg dirty_array [0:NUM_LINES-1];
    reg [TAG_W-1:0] tag_array [0:NUM_LINES-1];
    reg [DATA_WIDTH-1:0] data_array [0:NUM_LINES-1][0:WORDS_PER_LINE-1];

    reg [DATA_WIDTH-1:0] cpu_rdata_reg;
    reg [ADDR_WIDTH-1:0] req_addr;
    reg req_we;
    reg [DATA_WIDTH-1:0] req_wdata;
    reg [3:0] req_be;

    // The enabled bytes of a write over the word it changes
    function automatic [DATA_WIDTH-1:0] merge_bytes(
        input [DATA_WIDTH-1:0] old_word,
        input [DATA_WIDTH-1:0] new_word,
        input [3:0]            be
    );
        merge_bytes = {be[3] ? new_word[31:24] : old_word[31:24],
                       be[2] ? new_word[23:16] : old_word[23:16],
                       be[1] ? new_word[15: 8] : old_word[15: 8],
                       be[0] ? new_word[ 7: 0] : old_word[ 7: 0]};
    endfunction

    reg [TAG_W-1:0] req_tag;
    reg [INDEX_W-1:0] req_index;
    reg [BLK_OFF_W-1:0] req_blk_off;
    reg [TAG_W-1:0] wb_tag;
    reg [BLK_OFF_W-1:0] word_cnt;

    wire [INDEX_W-1:0]   cpu_index   = cpu_addr[ADDR_WIDTH-TAG_W-1 -: INDEX_W];
    wire [TAG_W-1:0]     cpu_tag     = cpu_addr[ADDR_WIDTH-1 -: TAG_W];
    wire [BLK_OFF_W-1:0] cpu_blk_off = cpu_addr[BYTE_OFF_W+BLK_OFF_W-1 -: BLK_OFF_W];
    wire                 cpu_hit     = valid_array[cpu_index] && tag_array[cpu_index] == cpu_tag;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            cpu_rdata_reg <= 0;
            req_addr <= 0;
            req_we <= 0;
            req_wdata <= 0;
            req_be <= 0;
            req_tag <= 0;
            req_index <= 0;
            req_blk_off <= 0;
            wb_tag <= 0;
            word_cnt <= 0;
            for (integer i = 0; i < NUM_LINES; i = i + 1) begin
                valid_array[i] <= 1'b0;
                dirty_array[i] <= 1'b0;
            end
        end else begin
            case (state)
                S_IDLE: begin
                    if (cpu_req) begin
                        req_addr <= cpu_addr;
                        req_we <= cpu_we;
                        req_wdata <= cpu_wdata;
                        req_be <= cpu_be;
                        req_tag <= cpu_tag;
                        req_index <= cpu_index;
                        req_blk_off <= cpu_blk_off;

                        if (cpu_hit) begin
                            if (cpu_we) begin
                                data_array[cpu_index][cpu_blk_off] <= merge_bytes(data_array[cpu_index][cpu_blk_off], cpu_wdata, cpu_be);
                                cpu_rdata_reg <= merge_bytes(data_array[cpu_index][cpu_blk_off], cpu_wdata, cpu_be);
                                if (WRITE_THROUGH) begin
                                    word_cnt <= cpu_blk_off;
                                    state <= S_WTWRITE;
                                end else begin
                                    dirty_array[cpu_index] <= 1'b1;
                                    state <= S_RESPOND;
                                end
                            end else begin
                                cpu_rdata_reg <= data_array[cpu_index][cpu_blk_off];
                                state <= S_RESPOND;
                            end
                        end else if (!WRITE_THROUGH && dirty_array[cpu_index]) begin
                            wb_tag <= tag_array[cpu_index];
                            word_cnt <= 0;
                            state <= S_WRITEBACK;
                        end else begin
                            word_cnt <= 0;
                            state <= S_FILL;
                        end
                    end
                end

                S_WRITEBACK: begin
                    if (mem_ack) begin
                        if (word_cnt == WORDS_PER_LINE-1) begin
                            word_cnt <= 0;
                            state <= S_FILL;
                        end else begin
                            word_cnt <= word_cnt + 1;
                        end
                    end
                end

                S_FILL: begin
                    if (mem_ack) begin
                        data_array[req_index][word_cnt] <= mem_rdata;
                        if (word_cnt == req_blk_off) begin
                            cpu_rdata_reg <= mem_rdata;
                        end
                        if (word_cnt == WORDS_PER_LINE-1) begin
                            valid_array[req_index] <= 1'b1;
                            dirty_array[req_index] <= 1'b0;
                            tag_array[req_index] <= req_tag;
                            state <= S_RESPOND;
                            if (req_we) begin
                                // The word itself may be the one arriving now
                                data_array[req_index][req_blk_off] <= merge_bytes(
                                    (word_cnt == req_blk_off) ? mem_rdata : data_array[req_index][req_blk_off],
                                    req_wdata, req_be);
                                cpu_rdata_reg <= merge_bytes(
                                    (word_cnt == req_blk_off) ? mem_rdata : data_array[req_index][req_blk_off],
                                    req_wdata, req_be);
                                if (WRITE_THROUGH) begin
                                    word_cnt <= req_blk_off;
                                    state <= S_WTWRITE;
                                end else begin
                                    dirty_array[req_index] <= 1'b1;
                                end
                            end
                        end else begin
                            word_cnt <= word_cnt + 1;
                        end
                    end
                end

                S_WTWRITE: begin
                    if (mem_ack) state <= S_RESPOND;
                end

                S_RESPOND: begin
                    state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase

            // After the state machine, so a fill ending in the same clock is cleared too
            if (invalidate)
                for (integer i = 0; i < NUM_LINES; i = i + 1) begin
                    valid_array[i] <= 1'b0;
                    dirty_array[i] <= 1'b0;
                end
        end
    end

    assign cpu_ack = (state == S_RESPOND);
    assign cpu_rdata = cpu_rdata_reg;
    assign mem_req = (state == S_WRITEBACK) || (state == S_FILL) || (state == S_WTWRITE);
    assign mem_we = (state == S_WRITEBACK) || (state == S_WTWRITE);
    assign mem_addr = (state == S_WRITEBACK)
        ? {wb_tag, req_index, word_cnt, {BYTE_OFF_W{1'b0}}}
        : {req_tag, req_index, word_cnt, {BYTE_OFF_W{1'b0}}};
    assign mem_wdata = data_array[req_index][word_cnt];

endmodule

`default_nettype wire
