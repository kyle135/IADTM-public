// Author: Kyle D. Gilsdorf
`default_nettype none
module huc_6280_decoder (
    input  wire  [7:0] i_opcode,
    output logic [3:0] o_alu_op,
    output logic [2:0] o_addr_mode,
    output logic [3:0] o_instr_class,
    output logic [2:0] o_reg_dest,
    output logic       o_is_write,
    output logic       o_is_rmw,
    output logic       o_is_branch,
    output logic       o_is_jump,
    output logic       o_is_indirect_jump,
    output logic [2:0] o_bytes,
    output logic [3:0] o_min_cycles,
    output logic       o_valid,
    output logic       o_is_cmos,
    output logic       o_is_huc
);
    logic [31:0] w_base_flags;
    logic        w_base_decoded;

    mos_6502_decoder u_base_decoder (
        .i_opcode(i_opcode),
        .o_alu_op(o_alu_op), .o_addr_mode(o_addr_mode),
        .o_instr_class(o_instr_class), .o_reg_dest(o_reg_dest),
        .o_is_write(o_is_write), .o_is_rmw(o_is_rmw),
        .o_is_branch(o_is_branch), .o_is_jump(o_is_jump),
        .o_is_indirect_jump(o_is_indirect_jump),
        .o_is_pha(w_base_flags[0]), .o_is_pla(w_base_flags[1]),
        .o_is_php(w_base_flags[2]), .o_is_plp(w_base_flags[3]),
        .o_is_tax(w_base_flags[4]), .o_is_txa(w_base_flags[5]),
        .o_is_tay(w_base_flags[6]), .o_is_tya(w_base_flags[7]),
        .o_is_tsx(w_base_flags[8]), .o_is_txs(w_base_flags[9]),
        .o_is_inx(w_base_flags[10]), .o_is_iny(w_base_flags[11]),
        .o_is_dex(w_base_flags[12]), .o_is_dey(w_base_flags[13]),
        .o_is_jsr(w_base_flags[14]), .o_is_rts(w_base_flags[15]),
        .o_is_brk(w_base_flags[16]), .o_is_rti(w_base_flags[17]),
        .o_abs_x_mode(w_base_flags[18]), .o_abs_y_mode(w_base_flags[19]),
        .o_izx_mode(w_base_flags[20]), .o_izy_mode(w_base_flags[21]),
        .o_is_clc(w_base_flags[22]), .o_is_sec(w_base_flags[23]),
        .o_is_clv(w_base_flags[24]), .o_is_cli(w_base_flags[25]),
        .o_is_sei(w_base_flags[26]), .o_is_cld(w_base_flags[27]),
        .o_is_sed(w_base_flags[28]), .o_is_status_ctl(w_base_flags[29]),
        .o_is_sta(w_base_flags[30]), .o_is_stx(w_base_flags[31]),
        .o_is_sty(), .o_undoc()
    );

    assign w_base_decoded = (o_alu_op != 4'hF) || (o_reg_dest != 3'h7) ||
                            o_is_write || o_is_rmw || o_is_branch || o_is_jump ||
                            o_is_indirect_jump || (|w_base_flags) || (i_opcode == 8'hEA);

    always_comb begin : EXTENSION_METADATA
        o_bytes      = 3'd1;
        o_min_cycles = 4'd2;
        o_valid      = w_base_decoded;
        o_is_cmos    = 1'b0;
        o_is_huc     = 1'b0;

        case (o_addr_mode)
            3'd1, 3'd2, 3'd3, 3'd4, 3'd5, 3'd6: o_bytes = 3'd2;
            3'd7:                               o_bytes = 3'd3;
            default:                            o_bytes = 3'd1;
        endcase

        if (o_is_branch) begin
            o_bytes      = 3'd2;
            o_min_cycles = 4'd2;
        end

        case (i_opcode)
            // CMOS 65C02 additions implemented at Gate 4.
            8'h04, 8'h14, 8'h34, 8'h64, 8'h74, 8'h80, 8'h89,
            8'hDA, 8'hFA, 8'h5A, 8'h7A: begin
                o_valid = 1'b1; o_is_cmos = 1'b1; o_bytes = (i_opcode[7:4] == 4'hD || i_opcode[7:4] == 4'hF || i_opcode == 8'h5A || i_opcode == 8'h7A) ? 3'd1 : 3'd2;
            end
            8'h0C, 8'h1C, 8'h3C, 8'h7C, 8'h9C, 8'h9E: begin
                o_valid = 1'b1; o_is_cmos = 1'b1; o_bytes = 3'd3;
            end
            8'h07, 8'h17, 8'h27, 8'h37, 8'h47, 8'h57, 8'h67, 8'h77,
            8'h87, 8'h97, 8'hA7, 8'hB7, 8'hC7, 8'hD7, 8'hE7, 8'hF7: begin
                o_valid = 1'b1; o_is_cmos = 1'b1; o_bytes = 3'd2; o_min_cycles = 4'd7;
            end
            8'h0F, 8'h1F, 8'h2F, 8'h3F, 8'h4F, 8'h5F, 8'h6F, 8'h7F,
            8'h8F, 8'h9F, 8'hAF, 8'hBF, 8'hCF, 8'hDF, 8'hEF, 8'hFF: begin
                o_valid = 1'b1; o_is_cmos = 1'b1; o_bytes = 3'd3; o_min_cycles = 4'd6;
            end

            // HuC6280 register, speed, VDC, test, and transfer instructions.
            8'h02, 8'h22, 8'h42, 8'h62, 8'h82, 8'hC2, 8'hD4, 8'hF4,
            8'h54: begin
                o_valid = 1'b1; o_is_huc = 1'b1; o_bytes = 3'd1;
            end
            8'h03, 8'h13, 8'h23, 8'h43, 8'h53: begin
                o_valid = 1'b1; o_is_huc = 1'b1; o_bytes = 3'd2;
            end
            8'h44: begin
                o_valid = 1'b1; o_is_huc = 1'b1; o_bytes = 3'd2; o_min_cycles = 4'd8;
            end
            8'h83, 8'hA3: begin
                o_valid = 1'b1; o_is_huc = 1'b1; o_bytes = 3'd3;
            end
            8'h93, 8'hB3: begin
                o_valid = 1'b1; o_is_huc = 1'b1; o_bytes = 3'd4;
            end
            8'h73, 8'hC3, 8'hD3, 8'hE3, 8'hF3: begin
                o_valid = 1'b1; o_is_huc = 1'b1; o_bytes = 3'd7; o_min_cycles = 4'd7;
            end
            default: begin end
        endcase
    end : EXTENSION_METADATA

endmodule : huc_6280_decoder
`default_nettype wire