//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sky130_prefix_add.sv
//  Module:      sky130_prefix_add
//  Description:
//      The Kogge-Stone adder of alu_fast_add, built from sky130_fd_sc_hd cells. Synthesis does
//      not look inside library cells, so the prefix tree reaches the layout as written here. The
//      generic one does not: Yosys's first clean-up (the abc pass inside LibreLane's synthesis)
//      rebuilds it for area, as a chain of about 36 gates.
//
//      Every level inverts, so the levels alternate between two forms:
//        inputs active low   g' = ~(g_n & (p_n | glow_n))   o21ai     p' = nor2
//        inputs active high  g' = ~(g | (p & glow))         a21oi     p' = nand2
//      The carry in goes into the generate of bit 0, so a position whose carry is already
//      complete needs only an inverter. The layout tools choose the final drive strengths.
//
//      Only LibreLane builds define FAST_ADD_SKY130; without it this file is empty and
//      alu_fast_add uses kogge_stone_add. `make check-fast-add` proves the two equal.
//
//  Date:        2026-12-25
//---------------------------------------------------------------------------------------
`ifdef FAST_ADD_SKY130
`default_nettype none
module sky130_prefix_add
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 32                    // Width in bits, at least 2
)  (//------------------------------------------//---------------------------------------
    input  wire [D-1:0] i_a,                    // Operand A
    input  wire [D-1:0] i_b,                    // Operand B
    input  wire         i_carry,                // Carry in
    output wire [D-1:0] o_sum,                  // i_a + i_b + i_carry
    output wire         o_carry                 // Carry out
);

    localparam integer L = $clog2(D);           // Prefix levels

    // Level l is active low when l is even
    wire [D-1:0] w_g [0:L];                     // Generate of the group that ends at this bit
    wire [D-1:0] w_p [0:L];                     // Propagate; 0 and unused once the group reaches bit 0
    wire [D-1:0] w_half;                        // a ^ b
    wire         w_both_n;                      // Bit 0: ~(a & b)
    wire         w_pass_n;                      // Bit 0: ~((a | b) & carry in)
    wire         w_carry0;                      // Carry out of bit 0

    genvar i, l;

    //-------------------------------------------------------------------------
    // Level 0
    //-------------------------------------------------------------------------
    sky130_fd_sc_hd__nand2_1 u_both  (.A(i_a[0]), .B(i_b[0]), .Y(w_both_n));
    sky130_fd_sc_hd__o21ai_1 u_pass  (.A1(i_a[0]), .A2(i_b[0]), .B1(i_carry), .Y(w_pass_n));
    sky130_fd_sc_hd__nand2_1 u_carry (.A(w_both_n), .B(w_pass_n), .Y(w_carry0));
    sky130_fd_sc_hd__inv_1   u_seed  (.A(w_carry0), .Y(w_g[0][0]));
    assign w_p[0][0] = 1'b0;

    generate
        for (i = 0; i < D; i = i + 1) begin : g_half
            sky130_fd_sc_hd__xor2_1 u_half (.A(i_a[i]), .B(i_b[i]), .X(w_half[i]));
        end
        for (i = 1; i < D; i = i + 1) begin : g_seed
            sky130_fd_sc_hd__nand2_1 u_g (.A(i_a[i]), .B(i_b[i]), .Y(w_g[0][i]));
            sky130_fd_sc_hd__nor2_1  u_p (.A(i_a[i]), .B(i_b[i]), .Y(w_p[0][i]));
        end
    endgenerate

    //-------------------------------------------------------------------------
    // Prefix levels; level l joins groups K bits apart
    //-------------------------------------------------------------------------
    generate
        for (l = 0; l < L; l = l + 1) begin : g_level
            localparam integer K = 1 << l;
            for (i = 0; i < D; i = i + 1) begin : g_bit
                if (i < K) begin : g_done
                    sky130_fd_sc_hd__inv_1 u_g (.A(w_g[l][i]), .Y(w_g[l+1][i]));
                end else if (l % 2 == 0) begin : g_low
                    sky130_fd_sc_hd__o21ai_1 u_g
                    (   .A1(w_p[l][i]), .A2(w_g[l][i-K]), .B1(w_g[l][i]), .Y(w_g[l+1][i]));
                end else begin : g_high
                    sky130_fd_sc_hd__a21oi_1 u_g
                    (   .A1(w_p[l][i]), .A2(w_g[l][i-K]), .B1(w_g[l][i]), .Y(w_g[l+1][i]));
                end

                if (i < 2 * K) begin : g_no_propagate
                    assign w_p[l+1][i] = 1'b0;
                end else if (l % 2 == 0) begin : g_propagate_low
                    sky130_fd_sc_hd__nor2_1  u_p (.A(w_p[l][i]), .B(w_p[l][i-K]), .Y(w_p[l+1][i]));
                end else begin : g_propagate_high
                    sky130_fd_sc_hd__nand2_1 u_p (.A(w_p[l][i]), .B(w_p[l][i-K]), .Y(w_p[l+1][i]));
                end
            end
        end
    endgenerate

    //-------------------------------------------------------------------------
    // Sums and carry out
    //-------------------------------------------------------------------------
    sky130_fd_sc_hd__xor2_1 u_sum0 (.A(w_half[0]), .B(i_carry), .X(o_sum[0]));
    generate
        for (i = 1; i < D; i = i + 1) begin : g_sum
            if (L % 2 == 1) begin : g_high
                sky130_fd_sc_hd__xor2_2  u_sum (.A(w_half[i]), .B(w_g[L][i-1]), .X(o_sum[i]));
            end else begin : g_low
                sky130_fd_sc_hd__xnor2_2 u_sum (.A(w_half[i]), .B(w_g[L][i-1]), .Y(o_sum[i]));
            end
        end
        if (L % 2 == 1) begin : g_carry_high
            assign o_carry = w_g[L][D-1];
        end else begin : g_carry_low
            sky130_fd_sc_hd__inv_2 u_carry_out (.A(w_g[L][D-1]), .Y(o_carry));
        end
    endgenerate

endmodule : sky130_prefix_add
`default_nettype wire
`endif
