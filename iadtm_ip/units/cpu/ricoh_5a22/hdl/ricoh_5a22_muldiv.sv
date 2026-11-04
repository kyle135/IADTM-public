//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ricoh_5a22_muldiv.sv
//  Module:      ricoh_5a22_muldiv
//  Description:
//      5A22 hardware multiply/divide registers.
//        $4202 WRMPYA  multiplicand (write, resets to $FF)
//        $4203 WRMPYB  multiplier; the write starts an unsigned 8x8 multiply
//        $4204 WRDIVL  dividend low  (write, resets to $FF)
//        $4205 WRDIVH  dividend high (write, resets to $FF)
//        $4206 WRDIVB  divisor; the write starts an unsigned 16/8 divide
//        $4214 RDDIVL / $4215 RDDIVH  quotient
//        $4216 RDMPYL / $4217 RDMPYH  product, or the remainder after a divide
//      A multiply takes 8 i_tick cycles (shift-add) and a divide 16 (restoring
//      shift-subtract). Results are published when the operation completes: a read while
//      busy returns the previous value. A divide by zero gives quotient $FFFF and a
//      remainder equal to the dividend. A new start restarts the operation.
//
//  Date:        2026-11-04
//---------------------------------------------------------------------------------------
`default_nettype none
module ricoh_5a22_muldiv
(   //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // [CLK] System clock
    input  wire          i_rst_n,               // [/RST] Asynchronous reset (active-low)
    input  wire          i_tick,                // One CPU machine cycle elapsed
    input  wire          i_we,                  // Register write strobe
    input  wire  [15:0]  i_adr,                 // Register address ($42xx)
    input  wire  [7:0]   i_dat,                 // Write data
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [7:0]   o_dat,                 // Read data for $4214-$4217
    output logic         o_hit,                 // i_adr is one of the readable registers
    output logic         o_busy                 // A multiply or divide is in progress
);

    logic [7:0]  r_a;                           // WRMPYA
    logic [15:0] r_dividend;                    // WRDIVH:WRDIVL
    logic [15:0] r_quot;                        // RDDIV
    logic [15:0] r_prod;                        // RDMPY / remainder
    logic [4:0]  r_cnt;                         // Cycles left
    logic        r_is_div;                      // The pending operation is a divide
    logic [15:0] r_w_acc;                       // Multiply accumulator / divide remainder
    logic [15:0] r_w_op;                        // Shifting multiplicand / dividend (quotient bits shift in)
    logic [7:0]  r_w_b;                         // Shifting multiplier / divisor
    logic [7:0]  r_div;                         // Divisor
    logic [16:0] w_rem_sh;                      // Next partial remainder
    logic [15:0] w_mul_acc;                     // Next multiply accumulator

    always_comb begin : READ_MUX
        o_hit = 1'b1;
        case (i_adr)
            16'h4214: o_dat = r_quot[7:0];
            16'h4215: o_dat = r_quot[15:8];
            16'h4216: o_dat = r_prod[7:0];
            16'h4217: o_dat = r_prod[15:8];
            default: begin o_dat = 8'h00; o_hit = 1'b0; end
        endcase
    end : READ_MUX

    assign o_busy = (r_cnt != 5'd0);

    assign w_rem_sh  = {r_w_acc, r_w_op[15]};
    assign w_mul_acc = r_w_acc + (r_w_b[0] ? r_w_op : 16'h0000);

    always_ff @(posedge i_clk, negedge i_rst_n) begin : MULDIV
        if (!i_rst_n) begin
            r_a        <= 8'hFF;
            r_dividend <= 16'hFFFF;
            r_quot     <= 16'h0000;
            r_prod     <= 16'h0000;
            r_cnt      <= 5'd0;
            r_is_div   <= 1'b0;
            r_w_acc    <= 16'h0000;
            r_w_op     <= 16'h0000;
            r_w_b      <= 8'h00;
            r_div      <= 8'h00;
        end
        else begin
            if (i_tick && r_cnt != 5'd0) begin
                r_cnt <= r_cnt - 5'd1;
                if (r_is_div) begin
                    // Restoring division, one quotient bit per cycle.
                    if (w_rem_sh >= {9'h000, r_div}) begin
                        r_w_acc <= 16'(w_rem_sh - {9'h000, r_div});
                        r_w_op  <= {r_w_op[14:0], 1'b1};
                    end
                    else begin
                        r_w_acc <= w_rem_sh[15:0];
                        r_w_op  <= {r_w_op[14:0], 1'b0};
                    end
                    if (r_cnt == 5'd1) begin
                        r_quot <= (w_rem_sh >= {9'h000, r_div}) ? {r_w_op[14:0], 1'b1} : {r_w_op[14:0], 1'b0};
                        r_prod <= (w_rem_sh >= {9'h000, r_div}) ? 16'(w_rem_sh - {9'h000, r_div}) : w_rem_sh[15:0];
                    end
                end
                else begin
                    // Shift-and-add multiply, one multiplier bit per cycle.
                    r_w_acc <= w_mul_acc;
                    r_w_op  <= {r_w_op[14:0], 1'b0};
                    r_w_b   <= {1'b0, r_w_b[7:1]};
                    if (r_cnt == 5'd1) r_prod <= w_mul_acc;
                end
            end
            if (i_we) begin
                case (i_adr)
                    16'h4202: r_a              <= i_dat;
                    16'h4204: r_dividend[7:0]  <= i_dat;
                    16'h4205: r_dividend[15:8] <= i_dat;
                    16'h4203: begin
                        r_w_b    <= i_dat;
                        r_w_op   <= {8'h00, r_a};
                        r_w_acc  <= 16'h0000;
                        r_is_div <= 1'b0;
                        r_cnt    <= 5'd8;
                    end
                    16'h4206: begin
                        r_div    <= i_dat;
                        r_w_op   <= r_dividend;
                        r_w_acc  <= 16'h0000;
                        r_is_div <= 1'b1;
                        r_cnt    <= 5'd16;
                    end
                    default: ;
                endcase
            end
        end
    end : MULDIV

endmodule
`default_nettype wire
