//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        uart_timing_generator.sv
//  Module:      uart_timing_generator
//  Description:
//      Generates the tx_clk/rx_clk oversample-tick clocks from a runtime
//      baud_rate + oversampling_mode. baud_period = CLK_FREQ / (baud_rate *
//      oversample_factor) is a constant divided by a value built from two
//      runtime signals, which XST cannot synthesize as a plain "/" (it only
//      infers dividers for a constant divisor, not a runtime one). Original
//      code recomputed this division combinationally every clock, which
//      simulated fine but is not synthesizable on that toolchain.
//
//      REWORK (2026-09-20): baud_period is now only recomputed when
//      baud_rate/oversampling_mode actually change (which is rare - an APB
//      register write, not every clock), using a multi-cycle restoring
//      shift-subtract divider FSM (S_IDLE -> DW cycles of S_RUN -> S_DONE).
//      Multiplication (baud_rate * oversample_factor) is left as "*": XST
//      infers multiplier hardware for that without issue, unlike division.
//      baud_period resets directly to the divide-by-constant value for the
//      default 9600/16x case (both operands are elaboration-time constants,
//      so XST folds that one to a literal), so the divider FSM only runs
//      after a real configuration change, and TX/RX keep their old timing
//      until it completes (~DW clocks later).
//
//  Date:        2026-09-20
//---------------------------------------------------------------------------------------
`default_nettype none
module uart_timing_generator
#(  //--------------------------------------//---------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//---------------------------------
    parameter int CLK_FREQ = 100_000_000    // Clock frequency in Hz
)  (//--------------------------------------//---------------------------------
    // Global Signals                       //
    //--------------------------------------//---------------------------------
    input wire        clk,                  // Clock signal
    input wire        rst_n,                 // Active-low reset signal
    //--------------------------------------//---------------------------------
    // Configuration Signals                // Descriptions
    //--------------------------------------//---------------------------------
    input wire [15:0] baud_rate,            // Baud rate for uart communication
    input wire        oversampling_mode,    // Oversampling mode (0: 16x, 1: 13x)
    //--------------------------------------//---------------------------------
    // Timing Strobes and clocks            // Descriptions
    //--------------------------------------//---------------------------------
    output reg        tx_clk,               // Transmit clock signal
    output reg        rx_clk,               // Receive clock signal
    output reg        clk_en                // Clock enable signal
);

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    localparam integer DW            = 32;           // Divider width (bits)
    localparam [15:0]  DEFAULT_BAUD  = 16'd9600;      // Matches apb_uart's reset default
    // Both operands are elaboration-time constants, so this folds to a
    // literal - only a runtime divisor is unsynthesizable, not this one.
    /* verilator lint_off WIDTH */
    localparam [15:0]  DEFAULT_PERIOD = CLK_FREQ / (16 * DEFAULT_BAUD);
    /* verilator lint_on WIDTH */

    //-------------------------------------------------------------------------
    // Type definitions
    //-------------------------------------------------------------------------
    typedef enum int { S_IDLE, S_RUN, S_DONE } div_state_t;

    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------
    reg [15:0]     baud_period;
    reg [15:0]     clk_div;

    div_state_t    r_dstate;
    reg [15:0]     r_baud_rate_latched;      // Config this run's divisor was built from
    reg            r_oversampling_latched;   // "
    reg [DW-1:0]   r_divisor;                // baud_rate * oversample_factor
    /* verilator lint_off UNUSED */
    reg [DW-1:0]   r_remainder;              // Restoring-divider remainder: sized to DW for
                                              // safety margin, but structurally never exceeds
                                              // the divisor's ~21-bit magnitude, so bit [31] is
                                              // provably always 0.
    /* verilator lint_on UNUSED */
    reg [DW-1:0]   r_quotient;               // Dividend shift register / final quotient
    reg [5:0]      r_iter_cnt;               // Iterations remaining (counts DW..1)

    wire           w_config_changed;         // baud_rate/oversampling_mode differ from the latched run
    wire [DW-1:0]  w_shift_remainder;        // Combinational: remainder shifted, next dividend bit pulled in
    wire [15:0]    baud_duty;                // Half of baud_period (plain constant-2 divide: a shift, always fine)

    //-------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-------------------------------------------------------------------------
    assign w_config_changed  = (baud_rate != r_baud_rate_latched) ||
                               (oversampling_mode != r_oversampling_latched);
    assign w_shift_remainder = {r_remainder[DW-2:0], r_quotient[DW-1]};
    assign baud_duty         = baud_period >> 1;

    //-------------------------------------------------------------------------
    // Sequential Logic
    //-------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            baud_period            <= DEFAULT_PERIOD;
            r_dstate                <= S_IDLE;
            r_baud_rate_latched     <= DEFAULT_BAUD;
            r_oversampling_latched  <= 1'b0;
            r_divisor               <= '0;
            r_remainder             <= '0;
            r_quotient              <= '0;
            r_iter_cnt              <= 6'd0;
        end
        else begin
            case (r_dstate)
                S_IDLE: begin
                    if (w_config_changed) begin
                        r_baud_rate_latched    <= baud_rate;
                        r_oversampling_latched <= oversampling_mode;
                        /* verilator lint_off WIDTH */
                        r_divisor              <= baud_rate * (oversampling_mode ? 32'd13 : 32'd16);
                        r_iter_cnt             <= DW;
                        /* verilator lint_on WIDTH */
                        r_remainder            <= '0;
                        r_quotient             <= CLK_FREQ;   // dividend, shifted out MSB-first below
                        r_dstate               <= S_RUN;
                    end
                end
                S_RUN: begin
                    if (w_shift_remainder >= r_divisor) begin
                        r_remainder <= w_shift_remainder - r_divisor;
                        r_quotient  <= {r_quotient[DW-2:0], 1'b1};
                    end
                    else begin
                        r_remainder <= w_shift_remainder;
                        r_quotient  <= {r_quotient[DW-2:0], 1'b0};
                    end
                    r_iter_cnt <= r_iter_cnt - 6'd1;
                    if (r_iter_cnt == 6'd1)
                        r_dstate <= S_DONE;
                end
                S_DONE: begin
                    // One cycle after the last shift, r_quotient holds the
                    // final result (updated at the previous edge).
                    baud_period <= (r_quotient[15:0] == 16'd0) ? 16'd1 : r_quotient[15:0];
                    r_dstate    <= S_IDLE;
                end
                default: begin
                    r_dstate <= S_IDLE;
                end
            endcase
        end
    end

    always@(posedge clk, negedge rst_n)
        if (~rst_n) begin
            tx_clk  <= 1'b0;
            rx_clk  <= 1'b0;
            clk_en  <= 1'b0;
            clk_div <= 16'd0;
        end else begin
            clk_en <= (clk_div == baud_duty - 1);
            if (clk_div == baud_duty - 1) begin
                tx_clk  <= ~tx_clk;
                rx_clk  <= ~rx_clk;
                clk_div <= 16'd0;
            end else begin
                clk_div <= clk_div + 1'b1;
            end
        end

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------

endmodule : uart_timing_generator
`default_nettype wire
