//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ddr3_mem_test.sv
//  Module:      ddr3_mem_test
//  Description:
//      A whole-memory test on the native (app_*) port of the 7-series memory controller:
//      128 bits a burst of eight on a 16-bit DDR3. Each pass takes four steps over every
//      burst address: write a pattern, read it all back, write its inverse with a byte
//      mask that changes with the address, read the merge back. The pattern changes each
//      pass: the address itself (finds address lines), all lines toggling every beat,
//      a hash of the address, and a walking one (finds single data lines). Writing the
//      whole memory before reading it also leaves every burst for a whole step (at least
//      0.17 s at 100 MHz) before it is read, over twice the 64 ms refresh period. Errors are counted, and the first
//      one's address, step and XOR are kept until reset. o_stalled says the port stopped
//      answering. i_inject flips one bit of the next burst checked, to show that an error
//      is seen.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ddr3_mem_test
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer     A = 24,               // Burst-address bits: 2^24 x 16 bytes = 256 MB
    parameter integer     STALL_BITS = 20       // Clocks without progress before o_stalled: 2^N
)  (//------------------------------------------//---------------------------------------
    // Clock and reset (the controller's)       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // ui_clk, 100 MHz
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Control                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_calib_done,         // init_calib_complete: start
    input  wire           i_inject,             // One-clock pulse: flip a bit of the next check
    //------------------------------------------//---------------------------------------
    // Controller's user port (UG586)           // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [27:0]   o_app_addr,           // Rank, bank, row, column (16-bit words)
    output wire  [2:0]    o_app_cmd,            // 0 write, 1 read
    output wire           o_app_en,             // Command valid
    input  wire           i_app_rdy,            // Command taken
    output wire  [127:0]  o_app_wdf_data,       // Write data, beat 0 in bits 15:0
    output wire  [15:0]   o_app_wdf_mask,       // 1: this byte is not written
    output wire           o_app_wdf_wren,       // Write data valid
    output wire           o_app_wdf_end,        // Last data of the burst (always, at 4:1)
    input  wire           i_app_wdf_rdy,        // Write data taken
    input  wire  [127:0]  i_app_rd_data,        // Read data
    input  wire           i_app_rd_data_valid,  // Read data valid, in command order
    //------------------------------------------//---------------------------------------
    // Results                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [1:0]    o_step,               // 0 write, 1 check, 2 masked write, 3 check
    output wire           o_stalled,            // The port stopped answering
    output wire  [31:0]   o_pass_count,         // Whole passes finished
    output wire  [31:0]   o_err_count,          // Bursts read wrong (stops at all ones)
    output wire  [15:0]   o_err_dq,             // Data lines ever wrong
    output wire  [23:0]   o_first_adr,          // First error: burst address
    output wire  [1:0]    o_first_step,         // First error: step (1 or 3)
    output wire  [3:0]    o_first_pass,         // First error: pass count's low bits
    output wire  [127:0]  o_first_xor           // First error: read XOR expected
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [2:0]  CMD_WR = 3'b000;    // app_cmd: write
    localparam logic [2:0]  CMD_RD = 3'b001;    // app_cmd: read
    localparam logic [A-1:0] LAST  = '1;        // Last burst address
    localparam logic [5:0]  AHEAD  = 6'd24;     // Write data sent ahead of its commands, at most

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {                  // Sequencer state
        S_WAIT  = 2'b00,                        // Wait for calibration
        S_PRIME = 2'b01,                        // Load the first burst's data
        S_ISSUE = 2'b10,                        // Send the step's commands
        S_DRAIN = 2'b11                         // Wait for the last read data
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    state_t               r_state;              // Sequencer state
    logic [1:0]           r_step;               // Step of the pass
    logic [31:0]          r_pass_count;         // Passes finished
    logic [A-1:0]         r_adr;                // Command's burst address
    logic [5:0]           r_credit;             // Bursts whose data went before their command
    logic [A-1:0]         r_dat_adr;            // Write data's burst address
    logic                 r_dat_valid;          // r_wr_data is offered
    logic                 r_dat_all;            // The step's last write data has gone
    logic [127:0]         r_wr_data;            // Write data for r_dat_adr
    logic [15:0]          r_wr_mask;            // Write mask for r_dat_adr
    logic [A-1:0]         r_chk_adr;            // Address of the next read data
    logic                 r_chk_all;            // The step's last read data has come
    logic [127:0]         r_rd_data;            // Read data, one clock later
    logic [127:0]         r_expected;           // What it should be
    logic [A-1:0]         r_rd_adr;             // Its address
    logic                 r_rd_valid;           // r_rd_data is new
    logic [127:0]         r_xor;                // Read XOR expected
    logic [A-1:0]         r_xor_adr;            // Its address
    logic                 r_xor_valid;          // r_xor is new
    logic                 r_inject;             // An injected error is waiting
    logic [STALL_BITS:0]  r_stall_count;        // Clocks without progress
    logic [31:0]          r_err_count;          // Bursts read wrong
    logic [15:0]          r_err_dq;             // Data lines ever wrong
    logic [A-1:0]         r_first_adr;          // First error's address
    logic [1:0]           r_first_step;         // First error's step
    logic [3:0]           r_first_pass;         // First error's pass
    logic [127:0]         r_first_xor;          // First error's XOR

    // Combinational signals
    logic                 c_cmd_take;           // The command goes
    logic                 c_dat_take;           // The write data goes
    logic [A-1:0]         c_next_dat;           // Burst address of the data to prepare
    logic                 c_wr_step;            // This step writes
    logic                 c_step_done;          // This step is over
    logic                 c_progress;           // Something moved this clock
    logic [15:0]          c_xor_dq;             // r_xor by data line
    logic                 c_err;                // r_xor holds an error

    //-----------------------------------------------------------------------------------
    // Pattern functions
    //-----------------------------------------------------------------------------------
    // The pass's pattern for one burst: beat b (16 bits) is bits 16b+15:16b.
    function automatic logic [127:0] pattern(input logic [23:0] adr, input logic [7:0] pass);
        logic [31:0] x;
        pattern = '0;
        case (pass[1:0])
            2'd0:                               // The address, in each 32-bit lane
                for (int l = 0; l < 4; l++)
                    pattern[32*l +: 32] = {pass[7:2], adr, l[1:0]};
            2'd1:                               // Every line toggles every beat
                for (int b = 0; b < 8; b++)
                    pattern[16*b +: 16] = {16{b[0] ^ adr[0] ^ pass[2]}};
            2'd2:                               // A hash of the address (xorshift32)
                for (int l = 0; l < 4; l++) begin
                    x = {pass[7:2], adr, l[1:0]} ^ 32'h9E37_79B9;
                    x = x ^ (x << 13);
                    x = x ^ (x >> 17);
                    x = x ^ (x << 5);
                    pattern[32*l +: 32] = x;
                end
            default:                            // A one (or a zero) walking over the lines
                for (int b = 0; b < 8; b++)
                    pattern[16*b +: 16] = (16'd1 << 4'(adr[3:0] + 4'(b))) ^ {16{pass[2]}};
        endcase
    endfunction

    // The masked write's byte mask: every line takes both values at every byte position.
    function automatic logic [15:0] byte_mask(input logic [23:0] adr);
        byte_mask = adr[15:0] ^ {adr[23:16], adr[23:16]} ^ 16'hA5C3;
    endfunction

    // What a burst holds after the masked write: the pattern where the mask was 1.
    function automatic logic [127:0] merged(input logic [127:0] data, input logic [15:0] mask);
        for (int i = 0; i < 16; i++)
            merged[8*i +: 8] = mask[i] ? data[8*i +: 8] : ~data[8*i +: 8];
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_wr_step      = ~r_step[0];

    // A write's data goes first and its command only once the data has been taken, so
    // the data is never late, and what is offered stays until it is taken (UG586).
    assign o_app_addr     = {{(25-A){1'b0}}, r_adr, 3'b000};
    assign o_app_cmd      = c_wr_step ? CMD_WR : CMD_RD;
    assign o_app_en       = (r_state == S_ISSUE) & (~c_wr_step | (r_credit != '0));
    assign o_app_wdf_wren = r_dat_valid;
    assign o_app_wdf_end  = r_dat_valid;
    assign o_app_wdf_data = r_wr_data;
    assign o_app_wdf_mask = r_wr_mask;

    assign c_cmd_take     = o_app_en    & i_app_rdy;
    assign c_dat_take     = r_dat_valid & i_app_wdf_rdy;
    assign c_next_dat     = r_dat_adr + A'(c_dat_take);
    assign c_step_done    = (r_state == S_DRAIN) & (c_wr_step | (r_chk_all & ~r_rd_valid & ~r_xor_valid));
    assign c_progress     = c_cmd_take | i_app_rd_data_valid | (r_state != S_ISSUE && r_state != S_DRAIN);

    always_comb begin : XOR_BY_LINE
        c_xor_dq = '0;
        for (int b = 0; b < 8; b++)
            c_xor_dq |= r_xor[16*b +: 16];
    end : XOR_BY_LINE
    assign c_err          = r_xor_valid & (|c_xor_dq);

    assign o_step         = r_step;
    assign o_stalled      = r_stall_count[STALL_BITS];
    assign o_pass_count   = r_pass_count;
    assign o_err_count    = r_err_count;
    assign o_err_dq       = r_err_dq;
    assign o_first_adr    = 24'(r_first_adr);
    assign o_first_step   = r_first_step;
    assign o_first_pass   = r_first_pass;
    assign o_first_xor    = r_first_xor;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : SEQUENCER
        if (!i_rst_n) begin
            r_state      <= S_WAIT;
            r_step       <= 2'd0;
            r_pass_count <= '0;
            r_adr        <= '0;
        end
        else begin
            if (c_cmd_take) r_adr <= r_adr + 1'b1;  // Wraps to 0 after LAST
            case (r_state)
                S_WAIT:  if (i_calib_done) r_state <= S_PRIME;
                S_PRIME: r_state <= S_ISSUE;
                S_ISSUE: if (c_cmd_take && r_adr == LAST) r_state <= S_DRAIN;
                S_DRAIN: if (c_step_done) begin
                    r_state <= S_PRIME;
                    r_step  <= r_step + 2'd1;
                    if (r_step == 2'd3) r_pass_count <= r_pass_count + 32'd1;
                end
                default: r_state <= S_WAIT;
            endcase
        end
    end : SEQUENCER

    // The write data: r_wr_data and r_wr_mask always belong to r_dat_adr.
    always_ff @(posedge i_clk) begin : WRITE_DATA
        if (!i_rst_n) begin
            r_credit    <= '0;
            r_dat_adr   <= '0;
            r_dat_valid <= 1'b0;
            r_dat_all   <= 1'b0;
            r_wr_data   <= '0;
            r_wr_mask   <= '0;
        end
        else begin
            r_credit  <= r_credit + {5'd0, c_dat_take} - {5'd0, c_cmd_take & c_wr_step};
            r_dat_adr <= c_next_dat;                // Wraps to 0 after LAST
            r_wr_data <= pattern(24'(c_next_dat), r_pass_count[7:0]) ^ {128{r_step[1]}};
            r_wr_mask <= r_step[1] ? byte_mask(24'(c_next_dat)) : 16'h0000;
            if (r_state == S_PRIME) begin
                r_dat_valid <= c_wr_step;
                r_dat_all   <= ~c_wr_step;
            end
            else if (c_dat_take) begin
                r_dat_valid <= (r_dat_adr != LAST) & (r_credit < AHEAD);
                r_dat_all   <= (r_dat_adr == LAST);
            end
            else if (!r_dat_valid)
                r_dat_valid <= ~r_dat_all & (r_credit < AHEAD) & (r_state == S_ISSUE);
        end
    end : WRITE_DATA

    // The checker: read data comes back in command order, so its address is a count.
    always_ff @(posedge i_clk) begin : CHECKER
        if (!i_rst_n) begin
            r_chk_adr   <= '0;
            r_chk_all   <= 1'b0;
            r_rd_data   <= '0;
            r_expected  <= '0;
            r_rd_adr    <= '0;
            r_rd_valid  <= 1'b0;
            r_xor       <= '0;
            r_xor_adr   <= '0;
            r_xor_valid <= 1'b0;
            r_inject    <= 1'b0;
        end
        else begin
            if (r_state == S_PRIME) begin
                r_chk_adr <= '0;
                r_chk_all <= 1'b0;
            end
            else if (i_app_rd_data_valid) begin
                r_chk_adr <= r_chk_adr + 1'b1;
                if (r_chk_adr == LAST) r_chk_all <= 1'b1;
            end

            r_rd_valid  <= i_app_rd_data_valid;
            r_rd_data   <= i_app_rd_data;
            r_rd_adr    <= r_chk_adr;
            r_expected  <= r_step[1] ? merged(pattern(24'(r_chk_adr), r_pass_count[7:0]),
                                              byte_mask(24'(r_chk_adr)))
                                     : pattern(24'(r_chk_adr), r_pass_count[7:0]);

            r_xor_valid <= r_rd_valid;
            r_xor       <= r_rd_data ^ r_expected ^ 128'(r_inject);
            r_xor_adr   <= r_rd_adr;

            if (i_inject)        r_inject <= 1'b1;
            else if (r_rd_valid) r_inject <= 1'b0;
        end
    end : CHECKER

    always_ff @(posedge i_clk) begin : ERRORS
        if (!i_rst_n) begin
            r_err_count  <= '0;
            r_err_dq     <= '0;
            r_first_adr  <= '0;
            r_first_step <= '0;
            r_first_pass <= '0;
            r_first_xor  <= '0;
        end
        else if (c_err) begin
            if (r_err_count != '1) r_err_count <= r_err_count + 32'd1;
            r_err_dq <= r_err_dq | c_xor_dq;
            if (r_err_count == '0) begin
                r_first_adr  <= r_xor_adr;
                r_first_step <= r_step;
                r_first_pass <= r_pass_count[3:0];
                r_first_xor  <= r_xor;
            end
        end
    end : ERRORS

    // Stays set until reset: a port that stopped answering is not trusted again.
    always_ff @(posedge i_clk) begin : STALL
        if (!i_rst_n)                       r_stall_count <= '0;
        else if (r_stall_count[STALL_BITS]) r_stall_count <= r_stall_count;
        else if (c_progress)                r_stall_count <= '0;
        else                                r_stall_count <= r_stall_count + 1'b1;
    end : STALL

endmodule : ddr3_mem_test
`default_nettype wire
