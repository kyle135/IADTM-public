//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
//
// Company:         It's All Digital To Me
// Author:          Kyle D. Gilsdorf
// Module Name:     instruction_memory
// Description:     AHB-Lite instruction fetch unit for the mips32_1 CPU.
//
//                  Improvements over previous version:
//                  1. AHB-Lite 2-phase protocol (address phase -> data phase FSM)
//                  2. HSEL gated — only asserted during active fetch requests
//                  3. Pipeline hold register — holds fetched instruction during stalls
//                  4. Flush suppression — in-flight fetches discarded on flush
//                  5. HPROT set correctly for instruction fetch (opcode fetch, bit[0]=1)
//                  6. instructionValid properly qualified by stall/flush state
//                  7. Registered outputs for improved timing closure
//                  8. Word-alignment enforcement on program counter
//                  9. 4-word sequential line buffer refill using NONSEQ/SEQ beats
//                 10. With a line port, two line buffers and an early lookup of the next
//                     line, so cached straight-line code needs no bubble between lines
//
// Dependencies:    None
//---------------------------------------------------------------------------------------
`default_nettype wire
module instruction_memory
#(  //--------------------------------------//---------------------------------------
    // Parameters                           // Description(s)
    //--------------------------------------//---------------------------------------
    parameter int       A = 32,             // Address width in bits
    parameter int       D = 32,             // Data width in bits
    parameter bit       LINE_PORT = 1'b0,   // 1: look a missing cacheable line up on the line port first
    parameter bit       NEXT_LINE = 1'b1,   // 1: with LINE_PORT, look the next line up early (two line buffers)
    parameter bit       UNCACHED_WORD = 1'b0, // 1: an uncacheable miss reads only the word fetched
                                            //    (one beat), as the R3000A does
    parameter bit       FAST_ADD = 1'b0     // 1: prefix adders, which an ASIC synthesis keeps
)  (//--------------------------------------//---------------------------------------
    // Global Signals                       // Direction, Size & Description(s)
    //--------------------------------------//---------------------------------------
    input  wire         i_clk,                // Core Clock
    input  wire         i_rst_n,               // Asynchronous Reset, Synchronous Set (Active-Low)
    //--------------------------------------//----------------------------------------
    // Pipeline Control                     // Direction, Size & Description(s)
    //--------------------------------------//----------------------------------------
    input  wire         Stall,              // Stall: hold current instruction, suppress new fetch
    input  wire         Flush,              // Flush: discard in-flight fetch, invalidate output
    input  wire         Invalidate,         // CACHE/SYNCI: drop the line buffer (one-cycle pulse)
    input  wire         Redirect,           // Taken branch/jump: the PC is on the wrong path this cycle
    input  wire         Defer,              // ID holds a branch/jump: hold a line refill one cycle
    input  wire [A-1:0] program_counter,     // instruction Address (from Program counter)
    input  wire         program_counter_buffer, // Bit 4 of it, which may come early: the line buffer
    input  wire         program_counter_cacheable, // Fetch address is cacheable (from IMMU)
    input  wire         program_counter_once,  // Fetch this word from the bus every time (EJTAG dmseg):
                                               // one beat, used once, dropped on a flush
    //--------------------------------------//----------------------------------------
    // AHB-Lite instruction Interface       // Direction, Size & Description(s)
    //--------------------------------------//----------------------------------------
    output logic        HSEL,               // Requester Select
    output logic        HWRITE,             // Requester Write Enable (always 0)
    output logic [  1:0] HTRANS,            // Requester Transfer Type
    output logic [  2:0] HSIZE,             // Requester Burst Size
    output logic [  3:0] HPROT,             // Requester Protection
    output logic [A-1:0] HADDR,             // Requester Address
    output logic [D-1:0] HWDATA,            // Requester Write Data (always 0)
    input  wire  [D-1:0] HRDATA,            // Completer Read Data
    input  wire          HREADY,            // Completer Ready
    input  wire          HRESP,             // Completer error, sampled with HREADY (tie 0 if unused)
    //--------------------------------------//---------------------------------------
    // Pipeline Outputs                     // Direction, Size & Description(s)
    //--------------------------------------//---------------------------------------
    output logic        instructionValid,   // instruction Valid (qualified)
    output logic [D-1:0] instruction,       // Fetched instruction
    output logic        instructionError,   // Its read ended in a bus error (instruction reads 0)
    output logic        pc_hold,            // Hold PC while fetch in-flight or stalled
    //--------------------------------------//---------------------------------------
    // Line port (to the I-cache, FEAT-039)  // Direction, Size & Description(s)
    //--------------------------------------//---------------------------------------
    output logic        o_line_req,         // Look up the line at o_line_addr this cycle
    output logic [A-1:0] o_line_addr,       // Line address of the missing line
    output logic        o_line_cacheable,   // That fetch is cacheable
    input  wire         i_line_hit,         // Next cycle: the I-cache holds the line...
    input  wire  [4*D-1:0] i_line_data,     // ...and these are its words (word 0 low)
    output logic [A-1:0] o_line_base,       // The line buffered, or being refilled (for snooping)
    output logic [A-1:0] o_line_base2       // The second buffer's line (o_line_base without NEXT_LINE)
);

    //-----------------------------------------------------------------------------------
    // AHB-Lite Transfer Types
    //-----------------------------------------------------------------------------------
    localparam logic [1:0] HTRANS_IDLE   = 2'b00;
    localparam logic [1:0] HTRANS_NONSEQ = 2'b10;
    localparam logic [1:0] HTRANS_SEQ    = 2'b11;

    //-----------------------------------------------------------------------------------
    // FSM States — AHB-Lite 2-phase instruction fetch
    //-----------------------------------------------------------------------------------
    // S_IDLE:     No refill in progress. Issue refill address phase on line miss.
    // S_ADDR:     Address phase for current refill beat.
    // S_DATA:     Data phase for current refill beat.
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {
        S_IDLE = 2'b00,
        S_ADDR = 2'b01,
        S_DATA = 2'b10,
        S_LOOK = 2'b11      // Line port lookup answered this cycle
    } state_t;

    state_t state_r, state_next;

    //-----------------------------------------------------------------------------------
    // Pipeline registers
    //-----------------------------------------------------------------------------------
    logic         instr_valid_r;       // Registered instruction-valid
    logic [D-1:0] instr_r;             // Hold register for fetched instruction

    // Line buffers of 4 words; line_base_r is 16-byte aligned. One buffer, or with NEXT_LINE
    // two, chosen by address bit 4: a line and the one after it never share a buffer, and
    // the delivered word is selected by PC bits alone.
    localparam bit NL = LINE_PORT && NEXT_LINE;
    logic [1:0]   line_valid_r;
    logic [A-1:0] line_base_r [0:1];
    logic [D-1:0] line_data_r [0:1][0:3];
    // Set by Invalidate during a refill: the words already captured may predate the
    // store that SYNCI/CACHE is publishing, so that refill must not mark the line valid.
    logic         line_poison_r;
    // Words of the line being refilled that have arrived (early restart, FEAT-039 step 4)
    logic [3:0]   word_arrived_r [0:1];
    // Words whose read ended in a bus error (HRESP); they are held as 0 (NOP)
    logic [3:0]   word_err_r [0:1];
    logic         instr_err_r;         // ...and the word in instr_r was one
    // Cacheable attribute of each line, sampled with line_base_r → HPROT[3] of its refill.
    logic [1:0]   line_cacheable_r;
    // UNCACHED_WORD: the buffer holds the one word an uncacheable miss read (word_arrived_r
    // names it); the other words of its line miss.
    logic [1:0]   line_single_r;
    // ONCE (FEAT-086): the word came from the EJTAG probe (dmseg) or stands in for one
    // (EJTAGBOOT): it is delivered once and then dropped, and a flush drops it too, so a
    // later fetch of that address reaches the probe again.
    logic [1:0]   line_once_r;
    logic         fb_r;                // The buffer being refilled

    // Early lookup of the next line (NEXT_LINE)
    logic         nl_busy_r;           // The line port answers an early lookup this cycle
    logic         nl_last_r;           // ...made with the last word of a line: the PC is on the new line
    logic         nl_buf_r;            // ...and this buffer takes the answer
    logic [1:0]   nl_done_r;           // The line after this buffer's line has been looked up
    logic         nl_miss_r;           // The last one missed: the next miss goes straight to the bus

    // Refill tracking for sequential beat issue/capture.
    logic [1:0]   beat_idx_r;          // Current refill beat [0..3]

    //-----------------------------------------------------------------------------------
    // Combinational: should we start a new fetch?
    //-----------------------------------------------------------------------------------
    // No fetch in a redirect cycle: the PC is past the delay slot, on the path the branch
    // skips, and is replaced at this edge. Fetching it delivered a word the pipeline then
    // squashed, or, on a line-buffer miss, started a refill that evicted the buffered line,
    // so a loop inside one line fetched two lines per iteration (FEAT-039). The bubble
    // delivered instead is squashed where that word was.
    wire fetch_request_c   = ~Stall & ~Flush & ~Redirect;
    wire [A-1:0] pc_word_c = {program_counter[A-1:2], 2'b00};
    wire [A-1:0] pc_line_c = {program_counter[A-1:4], 4'b0000};
    wire [1:0]   pc_widx_c = program_counter[3:2];

    wire         pb_c      = NL && program_counter_buffer;    // the buffer the PC's line uses

    // With a line port, a cacheable line is not used for an uncacheable fetch: it may have come
    // from the I-cache, which can be older than memory.
    wire line_hit_c = line_valid_r[pb_c] && (pc_line_c == line_base_r[pb_c])
                      && (!line_single_r[pb_c] || word_arrived_r[pb_c][pc_widx_c])
                      && (!line_once_r[pb_c] || program_counter_once)
                      && (!LINE_PORT || !line_cacheable_r[pb_c] || program_counter_cacheable);
    wire single_c   = (UNCACHED_WORD && !program_counter_cacheable) || program_counter_once;
    // A flush drops a once word as CACHE/SYNCI drops the line buffer (an in-flight refill
    // of one completes invalid)
    wire [1:0] inval_c = {2{Invalidate}} | (line_once_r & {2{Flush}});

    // Defer: ID holds a branch or jump and its delay slot is already in the output register,
    // so the PC is on the word after the delay slot, needed only if the branch is not
    // taken. A refill for it would replace the buffered line before the branch resolves
    // in RD next cycle; hold the PC one cycle instead. Taken: the redirect replaces the PC
    // and the buffered line survives (a loop inside one line needs no refill). Not taken:
    // the refill starts one cycle late. A hit is not deferred.
    wire defer_c    = Defer && instr_valid_r && !line_hit_c;
    // nl_wait_c: the line port is answering for this very line; it is buffered next cycle.
    wire nl_wait_c  = nl_busy_r && nl_last_r;
    wire miss_start_c = (state_r == S_IDLE) && fetch_request_c && !line_hit_c && !defer_c && !nl_wait_c;

    // Line port (FEAT-039 step 3): a missing cacheable line is first looked up in the
    // I-cache as a whole, which answers next cycle. A hit loads the line buffer in one go
    // (2 cycles instead of four AHB beats); a miss falls through to the AHB refill.
    wire look_start_c = LINE_PORT && miss_start_c && program_counter_cacheable && !nl_miss_r;

    // Early lookup (NEXT_LINE): while word 2 (or 3) of a cacheable line is delivered, the
    // line port is idle, so the next line is looked up and goes to the other buffer. Asked
    // at word 2 it is there when the PC reaches it, and straight-line code runs without a
    // bubble. The lookup reads the I-cache only and the buffer is checked against the
    // physical PC, so a wrong guess (a taken branch, the end of a page) costs nothing but the
    // other buffer's line. To keep that line for a loop across two lines, the answer is
    // dropped while a branch is resolving (Defer), and after a word that looks like a jump or
    // a backward branch; that is a hint, so it may be wrong (MIPS16e words).
    // With FAST_ADD both lines' successors are ready before pb_c, which waits for the MMU. The
    // adders are modules of their own, or synthesis would put one behind the choice.
    wire [A-1:0] nl_addr_c;
    generate
        if (FAST_ADD) begin : g_fast_next
            wire [A-1:0] w_next [0:1];
            genvar b;
            for (b = 0; b < 2; b++) begin : g_buffer
                alu_fast_add #(.D(A)) u_next
                    (.i_a(line_base_r[b]), .i_b(A'(16)), .i_carry(1'b0), .o_sum(w_next[b]), .o_carry());
            end
            assign nl_addr_c = w_next[pb_c];
        end else begin : g_next
            assign nl_addr_c = line_base_r[pb_c] + A'(16);
        end
    endgenerate
    wire nl_req_c   = NL && (state_r == S_IDLE) && fetch_request_c && line_hit_c && pc_widx_c[1]
                      && line_cacheable_r[pb_c] && !nl_done_r[pb_c] && !nl_busy_r;
    wire [5:0] op_c = instr_r[D-1 -: 6];
    wire leaves_c   = instr_valid_r
                      && ((op_c[5:1] == 5'b00001)                                         // J, JAL
                       || (op_c == 6'h00 && instr_r[5:1] == 5'b00100)                     // JR, JALR
                       || (op_c == 6'h04 && instr_r[25:21] == instr_r[20:16])             // B
                       || ((op_c == 6'h01 || (!op_c[5] && !op_c[3] && op_c[2])) && instr_r[15])); // backward
    wire nl_keep_c  = nl_busy_r && !(leaves_c && !nl_last_r) && !inval_c[0] && !inval_c[1];

    // Early restart (FEAT-039 step 4): during an AHB refill, a fetch of a word of that line
    // that has already arrived (been captured into line_data_r) is delivered at once and
    // the PC moves on, instead of waiting for the whole line. Words are delivered from the
    // line buffer, never from HRDATA in the beat that brings them (that path sent one word
    // down the pipeline twice, BUG-028). A refill that saw an invalidate delivers nothing.
    wire refill_c    = (state_r == S_ADDR) || (state_r == S_DATA);
    wire early_hit_c = refill_c && fetch_request_c && (pb_c == fb_r) && (pc_line_c == line_base_r[fb_r])
                       && word_arrived_r[fb_r][pc_widx_c] && !line_poison_r;
    assign o_line_req       = look_start_c || nl_req_c;
    assign o_line_addr      = (NL && line_hit_c) ? nl_addr_c : pc_line_c;
    assign o_line_cacheable = program_counter_cacheable;
    assign o_line_base      = line_base_r[0];
    assign o_line_base2     = line_base_r[NL];

    // Address for current refill beat (16-byte line, 4 words).
    // Line bases are 16-byte aligned, so the beat needs no adder.
    wire [A-1:0] refill_addr_c = {line_base_r[fb_r][A-1:4], beat_idx_r, 2'b00};

    //-----------------------------------------------------------------------------------
    // FSM — next-state logic
    //-----------------------------------------------------------------------------------
    always_comb begin : p_fsm_next
        state_next = state_r;

        case (state_r)
            S_IDLE: begin
                if (look_start_c)
                    state_next = S_LOOK;
                else if (miss_start_c)
                    state_next = S_ADDR;
            end
            S_LOOK: begin
                state_next = i_line_hit ? S_IDLE : S_ADDR;
            end
            S_ADDR: begin
                if (HREADY)
                    state_next = S_DATA;
            end
            S_DATA: begin
                if (HREADY) begin
                    // Completed current beat; continue refill until beat 3.
                    if (beat_idx_r == 2'd3 || line_single_r[fb_r])
                        state_next = S_IDLE;
                    else
                        state_next = S_ADDR;
                end
                // else: slave inserting wait states, stay in S_DATA
            end
            default:
                state_next = S_IDLE;
        endcase
    end : p_fsm_next

    //-----------------------------------------------------------------------------------
    // FSM — state register
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin : p_fsm_state
        if (~i_rst_n)
            state_r <= S_IDLE;
        else
            state_r <= state_next;
    end : p_fsm_state

    //-----------------------------------------------------------------------------------
    // Track refill control and flush during in-flight transactions.
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin : p_capture
        if (~i_rst_n) begin
            line_valid_r     <= 2'b00;
            line_poison_r    <= 1'b0;
            line_cacheable_r <= 2'b00;
            line_single_r    <= 2'b00;
            line_once_r      <= 2'b00;
            beat_idx_r       <= 2'b00;
            fb_r             <= 1'b0;
            nl_busy_r        <= 1'b0;
            nl_last_r        <= 1'b0;
            nl_buf_r         <= 1'b0;
            nl_done_r        <= 2'b00;
            nl_miss_r        <= 1'b0;
            for (int b = 0; b < 2; b++) begin
                word_arrived_r[b] <= 4'b0000;
                word_err_r[b]     <= 4'b0000;
                line_base_r[b]    <= {A{1'b0}};
                for (int w = 0; w < 4; w++) line_data_r[b][w] <= {D{1'b0}};
            end
        end
        else begin
            // Miss start: capture the requested line base, begin refill at beat 0.
            if (miss_start_c) begin
                fb_r                   <= pb_c;
                line_base_r[pb_c]      <= pc_line_c;
                line_cacheable_r[pb_c] <= program_counter_cacheable;
                line_single_r[pb_c]    <= single_c;
                line_once_r[pb_c]      <= program_counter_once;
                beat_idx_r             <= single_c ? pc_widx_c : 2'b00;
                line_valid_r[pb_c]     <= 1'b0;
                line_poison_r          <= 1'b0;
                word_arrived_r[pb_c]   <= 4'b0000;
                word_err_r[pb_c]       <= 4'b0000;
                nl_done_r              <= 2'b00;
                // Only one word fetched alone is held at a time: every pass of an uncached
                // delay loop reaches the bus, as on the R3000A, wherever its words lie
                if (NL && single_c && line_single_r[!pb_c]) line_valid_r[!pb_c] <= 1'b0;
            end

            // Line port hit: the whole line at once
            if (state_r == S_LOOK && i_line_hit) begin
                for (int w = 0; w < 4; w++) line_data_r[fb_r][w] <= i_line_data[w*D +: D];
                line_valid_r[fb_r] <= !line_poison_r && !inval_c[fb_r];
            end

            // Early lookup: ask, then buffer the answer. nl_miss_r lasts until the PC goes
            // somewhere else or the miss it is for starts.
            nl_busy_r <= nl_req_c && !Defer && !leaves_c && !inval_c[0] && !inval_c[1];
            nl_last_r <= pc_widx_c[0];
            nl_buf_r  <= !pb_c;
            if (nl_keep_c) begin
                nl_done_r[!nl_buf_r] <= 1'b1;
                if (i_line_hit) begin
                    for (int w = 0; w < 4; w++) line_data_r[nl_buf_r][w] <= i_line_data[w*D +: D];
                    line_base_r[nl_buf_r]      <= line_base_r[!nl_buf_r] + A'(16);
                    line_cacheable_r[nl_buf_r] <= 1'b1;
                    line_single_r[nl_buf_r]    <= 1'b0;
                    line_once_r[nl_buf_r]      <= 1'b0;
                    line_valid_r[nl_buf_r]     <= 1'b1;
                    word_err_r[nl_buf_r]       <= 4'b0000;
                    nl_done_r[nl_buf_r]        <= 1'b0;
                end
            end
            if (miss_start_c || Redirect || Flush || (|inval_c)) nl_miss_r <= 1'b0;
            else if (nl_keep_c)                                  nl_miss_r <= !i_line_hit;

            // Refill data capture per completed beat.
            if (state_r == S_DATA && HREADY) begin
                line_data_r[fb_r][beat_idx_r]    <= HRESP ? {D{1'b0}} : HRDATA;
                word_err_r[fb_r][beat_idx_r]     <= HRESP;
                word_arrived_r[fb_r][beat_idx_r] <= 1'b1;
                if (beat_idx_r == 2'd3 || line_single_r[fb_r]) begin
                    // Refill complete; the next cycle's line hit delivers the word.
                    // A poisoned refill stays invalid, so the next fetch refills again.
                    line_valid_r[fb_r] <= !line_poison_r && !inval_c[fb_r];
                end
                else begin
                    beat_idx_r <= beat_idx_r + 2'd1;
                end
            end

            // CACHE/SYNCI: the buffered lines may hold the words just rewritten.
            for (int b = 0; b < 2; b++)
                if (inval_c[b]) begin
                    line_valid_r[b] <= 1'b0;
                    nl_done_r       <= 2'b00;
                end
            if (inval_c[fb_r] && state_r != S_IDLE) line_poison_r <= 1'b1;
            // A once word is used once
            if (line_once_r[pb_c] && fetch_request_c && line_hit_c && (state_r == S_IDLE))
                line_valid_r[pb_c] <= 1'b0;
        end
    end : p_capture

    //-----------------------------------------------------------------------------------
    // AHB-Lite output drivers
    //-----------------------------------------------------------------------------------
    // HWRITE — instruction memory is read-only
    assign HWRITE = 1'b0;
    // HWDATA — no write data
    assign HWDATA = {D{1'b0}};
    // HSIZE — always word (32-bit instruction)
    assign HSIZE  = 3'b010;
    // HPROT — non-privileged, non-bufferable; bit 3 (cacheable) from the IMMU, sampled per line
    //         Bit[0]=1 (opcode fetch), Bit[1]=1 (privileged=0, but non-secure)
    assign HPROT  = {line_cacheable_r[fb_r], 3'b011};  // HPROT[3]: cacheable

    always_comb begin : p_ahb_outputs
        // Defaults — idle bus
        HSEL   = 1'b0;
        HTRANS = HTRANS_IDLE;
        HADDR  = {A{1'b0}};

        case (state_r)
            S_IDLE: begin
                // A miss starts the refill FSM; S_ADDR presents its first beat.
            end
            S_ADDR: begin
                // Address phase for current refill beat.
                HSEL   = 1'b1;
                HTRANS = (beat_idx_r == 2'd0 || line_single_r[fb_r]) ? HTRANS_NONSEQ : HTRANS_SEQ;
                HADDR  = refill_addr_c;
            end
            S_DATA: begin
                // Data phase; hold current beat context stable.
                HSEL   = 1'b1;
                HTRANS = HTRANS_IDLE;
                HADDR  = refill_addr_c;
            end
            default: ;
        endcase
    end : p_ahb_outputs

    //-----------------------------------------------------------------------------------
    // instruction capture and hold register
    //-----------------------------------------------------------------------------------
    // A line hit latches the word into instr_r; a refill delivers its requested word that
    // way too, on the cycle after the last beat.
    // When the pipeline is stalled, hold the previous instruction.
    // When the pipeline is flushed, invalidate.
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin : p_instr_hold
        if (~i_rst_n) begin
            instr_r       <= {D{1'b0}};
            instr_valid_r <= 1'b0;
            instr_err_r   <= 1'b0;
        end
        else if (Flush) begin
            // Flush pipeline — invalidate held instruction
            instr_valid_r <= 1'b0;
            instr_r       <= {D{1'b0}};
        end
        else if (fetch_request_c && line_hit_c && state_r == S_IDLE) begin
            // Hit in local line buffer: deliver in one cycle without AHB traffic. After a
            // refill this delivers the requested word: pc_hold keeps the PC on it until the
            // refill is done, so delivering it from HRDATA at the last beat as well sent it
            // down the pipeline twice (BUG-028). A flush during the refill moves the PC, so
            // this hit (or a new refill) is for the new PC.
            instr_r       <= line_data_r[pb_c][pc_widx_c];
            instr_err_r   <= word_err_r[pb_c][pc_widx_c];
            instr_valid_r <= 1'b1;
        end
        else if (early_hit_c) begin
            // Early restart: this word of the line being refilled has already arrived
            instr_r       <= line_data_r[pb_c][pc_widx_c];
            instr_err_r   <= word_err_r[pb_c][pc_widx_c];
            instr_valid_r <= 1'b1;
        end
        else if (~Stall) begin
            // Not stalled and no new fetch completing — clear valid
            // (prevents re-executing the same instruction)
            instr_valid_r <= 1'b0;
        end
        // else: Stall is active — hold current instr_r and instr_valid_r
    end : p_instr_hold

    //-----------------------------------------------------------------------------------
    // Pipeline outputs
    //-----------------------------------------------------------------------------------
    assign instruction      = instr_r;
    assign instructionError = instr_err_r;
    assign instructionValid = instr_valid_r;

    // pc_hold: asserted whenever the program counter must not advance.
    //   (state_r != S_IDLE) && !early_hit_c    — refill in flight, word not yet arrived
    //   (S_IDLE && fetch_request_c && !hit)    — miss accepted this cycle
    //   Stall                                  — downstream pipeline back-pressure
    assign pc_hold = ((state_r != S_IDLE) && !early_hit_c) || (state_r == S_IDLE && fetch_request_c && !line_hit_c) || Stall;

endmodule : instruction_memory
`default_nettype wire
