//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        z80_register_file.sv
//  Module:      z80_register_file
//  Description:
//      Phase-1 register file/state storage for Z80 scaffold.
//---------------------------------------------------------------------------------------
`default_nettype none
module z80_register_file (
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_ce,
    input  wire [2:0]  i_read_sel_a,
    input  wire [2:0]  i_read_sel_b,
    input  wire [1:0]  i_hl_idx,       // 1: selects 4/5 mean IXH/IXL, 2: IYH/IYL (undocumented DD/FD forms)
    output logic [7:0] o_read_a,
    output logic [7:0] o_read_b,
    input  wire        i_we_reg,
    input  wire [2:0]  i_we_sel,
    input  wire [7:0]  i_we_data,
    input  wire        i_ex_af,   // Swap AF with AF'
    input  wire        i_exx,     // Swap BC, DE and HL with BC', DE' and HL'
    input  wire        i_we_a,
    input  wire [7:0]  i_a_data,
    input  wire        i_we_f,
    input  wire [7:0]  i_f_data,
    input  wire        i_we_i,
    input  wire [7:0]  i_i_data,
    input  wire        i_we_r,
    input  wire [7:0]  i_r_data,
    input  wire        i_we_sp,
    input  wire [15:0] i_sp_data,
    input  wire        i_we_iff1,
    input  wire        i_iff1_data,
    input  wire        i_we_iff2,
    input  wire        i_iff2_data,
    input  wire        i_we_im,
    input  wire [1:0]  i_im_data,
    input  wire        i_we_reg2,      // Second general register write port (for 16-bit pair low byte)
    input  wire [2:0]  i_we_sel2,
    input  wire [7:0]  i_we_data2,
    input  wire        i_we_ix,        // IX register write enable
    input  wire [15:0] i_ix_data,      // IX register write data
    input  wire        i_we_iy,        // IY register write enable
    input  wire [15:0] i_iy_data,      // IY register write data
    input  wire        i_we_hl,        // HL 16-bit atomic write (for LDI/LDD block ops)
    input  wire [15:0] i_hl_data,      // HL write data
    output logic [7:0] o_a,
    output logic [7:0] o_f,
    output logic [7:0] o_b,
    output logic [7:0] o_c,
    output logic [7:0] o_d,
    output logic [7:0] o_e,
    output logic [7:0] o_h,
    output logic [7:0] o_l,
    output logic [7:0] o_i,
    output logic [7:0] o_r,
    output logic [15:0] o_sp,
    output logic        o_iff1,
    output logic        o_iff2,
    output logic [1:0]  o_im,
    output logic [15:0] o_ix,          // IX register
    output logic [15:0] o_iy           // IY register
);

    logic [7:0] r_a2_q;
    logic [7:0] r_f2_q;
    logic [7:0] r_b2_q;
    logic [7:0] r_c2_q;
    logic [7:0] r_d2_q;
    logic [7:0] r_e2_q;
    logic [7:0] r_h2_q;
    logic [7:0] r_l2_q;
    logic [7:0] r_a_q;
    logic [7:0] r_f_q;
    logic [7:0] r_b_q;
    logic [7:0] r_c_q;
    logic [7:0] r_d_q;
    logic [7:0] r_e_q;
    logic [7:0] r_h_q;
    logic [7:0] r_l_q;
    logic [7:0] r_i_q;
    logic [7:0] r_r_q;
    logic [15:0] r_sp_q;
    logic        r_iff1_q;
    logic        r_iff2_q;
    logic [1:0]  r_im_q;
    logic [15:0] r_ix_q;
    logic [15:0] r_iy_q;

    always @* begin
        case (i_read_sel_a)
            3'd0: o_read_a = r_b_q;
            3'd1: o_read_a = r_c_q;
            3'd2: o_read_a = r_d_q;
            3'd3: o_read_a = r_e_q;
            3'd4: o_read_a = (i_hl_idx == 2'd1) ? r_ix_q[15:8] :
                             (i_hl_idx == 2'd2) ? r_iy_q[15:8] : r_h_q;
            3'd5: o_read_a = (i_hl_idx == 2'd1) ? r_ix_q[7:0] :
                             (i_hl_idx == 2'd2) ? r_iy_q[7:0] : r_l_q;
            3'd7: o_read_a = r_a_q;
            default: o_read_a = 8'h00;
        endcase

        case (i_read_sel_b)
            3'd0: o_read_b = r_b_q;
            3'd1: o_read_b = r_c_q;
            3'd2: o_read_b = r_d_q;
            3'd3: o_read_b = r_e_q;
            3'd4: o_read_b = (i_hl_idx == 2'd1) ? r_ix_q[15:8] :
                             (i_hl_idx == 2'd2) ? r_iy_q[15:8] : r_h_q;
            3'd5: o_read_b = (i_hl_idx == 2'd1) ? r_ix_q[7:0] :
                             (i_hl_idx == 2'd2) ? r_iy_q[7:0] : r_l_q;
            3'd7: o_read_b = r_a_q;
            default: o_read_b = 8'h00;
        endcase
    end

    always_ff @(posedge i_clk, negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_a_q <= 8'h00;
            r_f_q <= 8'h00;
            r_b_q <= 8'h00;
            r_c_q <= 8'h00;
            r_d_q <= 8'h00;
            r_e_q <= 8'h00;
            r_h_q <= 8'h00;
            r_l_q <= 8'h00;
            r_i_q <= 8'h00;
            r_r_q <= 8'h00;
            r_sp_q <= 16'hFFFF;
            r_iff1_q <= 1'b0;
            r_iff2_q <= 1'b0;
            r_im_q <= 2'b00;
            r_ix_q <= 16'h0000;
            r_iy_q <= 16'h0000;
            r_a2_q <= 8'h00;
            r_f2_q <= 8'h00;
            r_b2_q <= 8'h00;
            r_c2_q <= 8'h00;
            r_d2_q <= 8'h00;
            r_e2_q <= 8'h00;
            r_h2_q <= 8'h00;
            r_l2_q <= 8'h00;
        end else if (i_ce) begin
            if (i_we_reg) begin
                case (i_we_sel)
                    3'd0: r_b_q <= i_we_data;
                    3'd1: r_c_q <= i_we_data;
                    3'd2: r_d_q <= i_we_data;
                    3'd3: r_e_q <= i_we_data;
                    3'd4: if (i_hl_idx == 2'd1)      r_ix_q[15:8] <= i_we_data;
                          else if (i_hl_idx == 2'd2) r_iy_q[15:8] <= i_we_data;
                          else                       r_h_q        <= i_we_data;
                    3'd5: if (i_hl_idx == 2'd1)      r_ix_q[7:0]  <= i_we_data;
                          else if (i_hl_idx == 2'd2) r_iy_q[7:0]  <= i_we_data;
                          else                       r_l_q        <= i_we_data;
                    3'd7: r_a_q <= i_we_data;
                    default: begin end
                endcase
            end

            if (i_we_reg2) begin
                case (i_we_sel2)
                    3'd0: r_b_q <= i_we_data2;
                    3'd1: r_c_q <= i_we_data2;
                    3'd2: r_d_q <= i_we_data2;
                    3'd3: r_e_q <= i_we_data2;
                    3'd4: r_h_q <= i_we_data2;
                    3'd5: r_l_q <= i_we_data2;
                    3'd7: r_a_q <= i_we_data2;
                    default: begin end
                endcase
            end

            if (i_we_a)
                r_a_q <= i_a_data;

            if (i_we_f)
                r_f_q <= i_f_data;

            if (i_we_i)
                r_i_q <= i_i_data;

            if (i_we_r)
                r_r_q <= i_r_data;

            if (i_we_sp)
                r_sp_q <= i_sp_data;

            if (i_we_iff1)
                r_iff1_q <= i_iff1_data;

            if (i_we_iff2)
                r_iff2_q <= i_iff2_data;

            if (i_we_im)
                r_im_q <= i_im_data;

            if (i_we_ix)
                r_ix_q <= i_ix_data;

            if (i_we_iy)
                r_iy_q <= i_iy_data;

            if (i_we_hl) begin
                r_h_q <= i_hl_data[15:8];
                r_l_q <= i_hl_data[7:0];
            end

            if (i_ex_af) begin
                r_a_q  <= r_a2_q;
                r_f_q  <= r_f2_q;
                r_a2_q <= r_a_q;
                r_f2_q <= r_f_q;
            end

            if (i_exx) begin
                r_b_q  <= r_b2_q;
                r_c_q  <= r_c2_q;
                r_d_q  <= r_d2_q;
                r_e_q  <= r_e2_q;
                r_h_q  <= r_h2_q;
                r_l_q  <= r_l2_q;
                r_b2_q <= r_b_q;
                r_c2_q <= r_c_q;
                r_d2_q <= r_d_q;
                r_e2_q <= r_e_q;
                r_h2_q <= r_h_q;
                r_l2_q <= r_l_q;
            end
        end
    end

    assign o_a = r_a_q;
    assign o_f = r_f_q;
    assign o_b = r_b_q;
    assign o_c = r_c_q;
    assign o_d = r_d_q;
    assign o_e = r_e_q;
    assign o_h = r_h_q;
    assign o_l = r_l_q;
    assign o_i = r_i_q;
    assign o_r = r_r_q;
    assign o_sp = r_sp_q;
    assign o_iff1 = r_iff1_q;
    assign o_iff2 = r_iff2_q;
    assign o_im = r_im_q;
    assign o_ix = r_ix_q;
    assign o_iy = r_iy_q;

endmodule : z80_register_file
`default_nettype wire
