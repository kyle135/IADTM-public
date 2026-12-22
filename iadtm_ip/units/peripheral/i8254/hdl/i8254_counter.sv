//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        i8254_counter.sv
//  Module:      i8254_counter
//  Description:
//      One of the three 16-bit counters of an Intel 8254 interval timer: modes 0 to 5,
//      binary or BCD, the count and status latches, and the gate. Everything runs on
//      i_clk. One i_clk_en pulse stands for one falling edge of the counter's CLK pin,
//      where the 8254 loads and decrements its counting element. OUT and the count
//      change on the i_clk edge that ends the pulse.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module i8254_counter
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Counter pins                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_en,             // One pulse per CLK falling edge
    input  wire           i_gate,               // GATE, synchronous to i_clk
    output logic          o_out,                // OUT
    //------------------------------------------//---------------------------------------
    // Register access (one-clock strobes)      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_ctrl_wr,            // Control word for this counter
    input  wire           i_latch_count,        // Latch the count
    input  wire           i_latch_status,       // Latch the status byte
    input  wire           i_count_wr,           // Write a count byte
    input  wire           i_count_rd,           // Read a byte (moves the byte pointer)
    input  wire  [7:0]    i_wdat,               // Write data
    output logic [7:0]    o_rdat                // Read data, combinational
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [1:0] RW_LSB  = 2'b01;     // Least significant byte only
    localparam logic [1:0] RW_MSB  = 2'b10;     // Most significant byte only
    localparam logic [1:0] RW_BOTH = 2'b11;     // Least, then most significant byte

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [ 5:0] r_ctrl;                        // Control word: RW, M, BCD
    logic [15:0] r_cr;                          // Count register, as written
    logic [ 7:0] r_lsb;                         // Low byte, held until the high byte comes
    logic [15:0] r_ce;                          // Counting element
    logic [15:0] r_ol;                          // Output latch
    logic [ 7:0] r_status;                      // Status latch
    logic        r_ol_valid;                    // The count is latched
    logic        r_status_valid;                // The status is latched
    logic        r_wr_msb;                      // The next count write is the high byte
    logic        r_rd_msb;                      // The next count read is the high byte
    logic        r_null;                        // The count written is not in r_ce yet
    logic        r_armed;                       // A whole count was written since the mode
    logic        r_load;                        // Load r_ce on the next CLK
    logic        r_run;                         // r_ce holds a count and is counting
    logic        r_live;                        // The end of this count is still to come
    logic        r_odd;                         // Mode 3: the count loaded was odd
    logic        r_trig;                        // GATE rose since the last CLK
    logic        r_gate;                        // GATE on the previous i_clk
    logic        r_out;                         // OUT before the gate's forcing

    logic [ 2:0] c_mode;                        // Mode 0 to 5
    logic        c_count_done;                  // This write completes a count
    logic        c_reload;                      // Modes 2 and 3: this CLK reloads
    logic [15:0] c_ce_1;                        // r_ce - 1
    logic [15:0] c_ce_2;                        // r_ce - 2
    logic [15:0] c_count;                       // The count a read sees
    logic        w_bcd;                         // Count in BCD
    logic [ 1:0] w_rw;                          // Byte access of the control word
    logic        w_triggered;                   // Modes 1 and 5 start on the gate

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Count down by one, 0 wrapping to FFFF or 9999.
    function automatic logic [15:0] decrement(input logic [15:0] v, input logic bcd);
        logic borrow;
        decrement = v - 16'd1;
        if (bcd) begin
            borrow = 1'b1;
            for (int d = 0; d < 4; d++) begin
                decrement[4*d +: 4] = !borrow             ? v[4*d +: 4] :
                                      (v[4*d +: 4] == 0)  ? 4'd9        : v[4*d +: 4] - 4'd1;
                borrow              = borrow && (v[4*d +: 4] == 0);
            end
        end
    endfunction

    assign w_rw         = r_ctrl[5:4];
    assign w_bcd        = r_ctrl[0];
    assign c_mode       = r_ctrl[2] ? {1'b0, r_ctrl[2:1]} : r_ctrl[3:1];   // x10 is 2, x11 is 3
    assign w_triggered  = (c_mode == 3'd1) || (c_mode == 3'd5);
    assign c_ce_1       = decrement(r_ce, w_bcd);
    assign c_ce_2       = decrement(c_ce_1, w_bcd);
    assign c_count_done = i_count_wr && ((w_rw != RW_BOTH) || r_wr_msb);

    // Mode 2 reloads from 1. Mode 3 counts by twos and reloads from 2, except that the
    // high half of an odd count has one more CLK, at 0.
    assign c_reload     = (c_mode == 3'd2) ? (r_ce == 16'd1) :
                                             (r_ce == ((r_odd && r_out) ? 16'd0 : 16'd2));

    // Modes 2 and 3: a low gate forces OUT high at once.
    assign o_out        = r_out || (!i_gate && ((c_mode == 3'd2) || (c_mode == 3'd3)));

    assign c_count      = r_ol_valid ? r_ol : r_ce;
    assign o_rdat       = r_status_valid                                       ? r_status :
                          ((w_rw == RW_MSB) || ((w_rw == RW_BOTH) && r_rd_msb)) ? c_count[15:8] :
                                                                                 c_count[7:0];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : COUNTER
        if (!i_rst_n) begin
            r_ctrl  <= {RW_BOTH, 3'd0, 1'b0};
            r_cr    <= '0;
            r_lsb   <= '0;
            r_ce    <= '0;
            r_null  <= 1'b1;
            r_armed <= 1'b0;
            r_load  <= 1'b0;
            r_run   <= 1'b0;
            r_live  <= 1'b0;
            r_odd   <= 1'b0;
            r_trig  <= 1'b0;
            r_gate  <= 1'b1;
            r_out   <= 1'b0;
        end
        else begin
            r_gate <= i_gate;
            if (i_gate && !r_gate)
                r_trig <= 1'b1;
            if (!i_gate && ((c_mode == 3'd2) || (c_mode == 3'd3)))
                r_out <= 1'b1;                  // Still high when the gate comes back

            if (i_clk_en) begin
                // A trigger on this very clock waits for the next CLK.
                r_trig <= i_gate && !r_gate;
                if (r_load || (r_trig && r_armed && (c_mode != 3'd0) && (c_mode != 3'd4))) begin
                    r_ce   <= (c_mode == 3'd3) ? {r_cr[15:1], 1'b0} : r_cr;
                    r_odd  <= r_cr[0];
                    r_null <= 1'b0;
                    r_load <= 1'b0;
                    r_run  <= 1'b1;
                    r_live <= 1'b1;
                    r_out  <= (c_mode != 3'd0) && (c_mode != 3'd1);
                end
                else if (r_run && (i_gate || w_triggered)) begin
                    case (c_mode)
                        3'd2, 3'd3: begin
                            if (c_reload) begin
                                r_ce   <= (c_mode == 3'd3) ? {r_cr[15:1], 1'b0} : r_cr;
                                r_odd  <= r_cr[0];
                                r_null <= 1'b0;
                                r_out  <= (c_mode == 3'd2) || !r_out;
                            end
                            else begin
                                r_ce <= (c_mode == 3'd3) ? c_ce_2 : c_ce_1;
                                if ((c_mode == 3'd2) && (c_ce_1 == 16'd1))
                                    r_out <= 1'b0;
                            end
                        end
                        default: begin
                            // Modes 0 and 1 end high; 4 and 5 give one low CLK. All count on.
                            r_ce <= c_ce_1;
                            if (r_live && (c_ce_1 == 16'd0)) begin
                                r_live <= 1'b0;
                                r_out  <= (c_mode == 3'd0) || (c_mode == 3'd1);
                            end
                            else if (c_mode[2])
                                r_out <= 1'b1;
                        end
                    endcase
                end
                else if (c_mode[2])
                    r_out <= 1'b1;              // The strobe is one CLK even if the gate falls
            end

            if (i_count_wr) begin
                case (w_rw)
                    RW_LSB:  r_cr <= {8'h00, i_wdat};
                    RW_MSB:  r_cr <= {i_wdat, 8'h00};
                    default: if (r_wr_msb) r_cr  <= {i_wdat, r_lsb};
                             else          r_lsb <= i_wdat;
                endcase
                // Mode 0: the first byte stops the count, and any write takes OUT low.
                if (c_mode == 3'd0) begin
                    r_run <= 1'b0;
                    r_out <= 1'b0;
                end
                if (c_count_done) begin
                    r_null  <= 1'b1;
                    r_armed <= 1'b1;
                    // Modes 2 and 3 take a new count at their next reload once running.
                    if ((c_mode == 3'd0) || (c_mode == 3'd4) || (!w_triggered && !r_armed))
                        r_load <= 1'b1;
                end
                else if (c_mode == 3'd0)
                    r_load <= 1'b0;
            end

            if (i_ctrl_wr) begin
                r_ctrl  <= i_wdat[5:0];
                r_null  <= 1'b1;
                r_armed <= 1'b0;
                r_load  <= 1'b0;
                r_run   <= 1'b0;
                r_live  <= 1'b0;
                r_trig  <= 1'b0;
                r_out   <= (i_wdat[3:1] != 3'd0);
            end
        end
    end : COUNTER

    always_ff @(posedge i_clk) begin : READ_WRITE_STATE
        if (!i_rst_n) begin
            r_ol           <= '0;
            r_status       <= '0;
            r_ol_valid     <= 1'b0;
            r_status_valid <= 1'b0;
            r_wr_msb       <= 1'b0;
            r_rd_msb       <= 1'b0;
        end
        else if (i_ctrl_wr) begin
            r_ol_valid     <= 1'b0;
            r_status_valid <= 1'b0;
            r_wr_msb       <= 1'b0;
            r_rd_msb       <= 1'b0;
        end
        else begin
            if (i_count_wr)
                r_wr_msb <= (w_rw == RW_BOTH) && !r_wr_msb;
            if (i_count_rd) begin
                if (r_status_valid)
                    r_status_valid <= 1'b0;
                else begin
                    r_rd_msb <= (w_rw == RW_BOTH) && !r_rd_msb;
                    if ((w_rw != RW_BOTH) || r_rd_msb)
                        r_ol_valid <= 1'b0;
                end
            end
            // A second latch command before the first is read is ignored.
            if (i_latch_count && !r_ol_valid) begin
                r_ol       <= r_ce;
                r_ol_valid <= 1'b1;
            end
            if (i_latch_status && !r_status_valid) begin
                r_status       <= {o_out, r_null, r_ctrl};
                r_status_valid <= 1'b1;
            end
        end
    end : READ_WRITE_STATE

endmodule : i8254_counter
`default_nettype wire
