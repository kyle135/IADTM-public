`default_nettype none
`default_nettype wire
`default_nettype none
module z80 (
	i_clk,
	i_rstn,
	i_wait_n,
	i_int_n,
	i_nmi_n,
	i_busrq_n,
	i_dat,
	o_dat,
	o_adr,
	o_m1_n,
	o_mreq_n,
	o_iorq_n,
	o_rd_n,
	o_wr_n,
	o_rfsh_n,
	o_halt_n,
	o_busak_n
);
	parameter integer A = 16;
	parameter integer D = 8;
	input wire i_clk;
	input wire i_rstn;
	input wire i_wait_n;
	input wire i_int_n;
	input wire i_nmi_n;
	input wire i_busrq_n;
	input wire [D - 1:0] i_dat;
	output reg [D - 1:0] o_dat;
	output reg [A - 1:0] o_adr;
	output reg o_m1_n;
	output reg o_mreq_n;
	output reg o_iorq_n;
	output reg o_rd_n;
	output reg o_wr_n;
	output reg o_rfsh_n;
	output reg o_halt_n;
	output reg o_busak_n;
	reg [3:0] r_state_q;
	reg [3:0] r_state_next;
	reg [A - 1:0] r_pc_q;
	reg [A - 1:0] r_pc_next;
	reg [D - 1:0] r_ir_q;
	reg [D - 1:0] r_ir_next;
	reg [D - 1:0] r_prefix_q;
	reg [D - 1:0] r_prefix_next;
	wire [D - 1:0] w_a_q;
	wire [D - 1:0] w_f_q;
	wire [D - 1:0] w_b_q;
	wire [D - 1:0] w_c_q;
	wire [D - 1:0] w_d_q;
	wire [D - 1:0] w_e_q;
	wire [D - 1:0] w_h_q;
	wire [D - 1:0] w_l_q;
	wire [D - 1:0] w_i_q;
	wire [D - 1:0] w_r_q;
	wire [A - 1:0] w_sp_q;
	wire w_iff1_q;
	wire w_iff2_q;
	wire [1:0] w_im_q;
	reg [D - 1:0] r_op_lo_q;
	reg [D - 1:0] r_op_hi_q;
	reg [D - 1:0] r_fetch_dat_q;
	reg [D - 1:0] r_ld_lo_q;
	reg [D - 1:0] r_mem_wr_data_q;
	reg r_ei_delay_q;
	reg r_nmi_prev_q;
	reg r_nmi_edge_q;
	reg [1:0] r_tstate_q;
	reg w_tstate_last;
	wire w_ctrl_wait_stall;
	wire [D - 1:0] w_ctrl_dat;
	reg [6:0] r_exec_q;
	reg [6:0] r_exec_next;
	reg [2:0] r_dst_sel_q;
	reg [2:0] r_src_sel_q;
	reg [1:0] r_op_bytes_q;
	reg [1:0] r_rrpair_sel_q;
	reg [2:0] r_dst_sel_next;
	reg [2:0] r_src_sel_next;
	reg [1:0] r_op_bytes_next;
	reg [1:0] r_rrpair_sel_next;
	wire w_wait_stall;
	wire w_int_request;
	wire w_nmi_request;
	wire w_busrq_request;
	reg r_busak_q;
	wire [7:0] w_src_val;
	wire [7:0] w_alu_src;
	wire [7:0] w_alu_dst;
	wire [7:0] w_dst_val;
	wire [15:0] w_hl;
	wire [6:0] w_dec_exec;
	wire [2:0] w_dec_dst_sel;
	wire [2:0] w_dec_src_sel;
	wire [1:0] w_dec_op_bytes;
	wire [1:0] w_dec_rrpair_sel;
	wire [3:0] w_dec_next_state;
	wire [3:0] w_ctrl_state_next;
	wire [6:0] w_ctrl_exec_next;
	wire [7:0] w_ctrl_ir_next;
	wire [7:0] w_ctrl_prefix_next;
	wire [15:0] w_ctrl_pc_next;
	wire [2:0] w_ctrl_dst_sel_next;
	wire [2:0] w_ctrl_src_sel_next;
	wire [1:0] w_ctrl_op_bytes_next;
	wire [1:0] w_ctrl_rrpair_sel_next;
	wire [7:0] w_bus_dat;
	wire [15:0] w_bus_adr;
	wire w_bus_m1_n;
	wire w_bus_mreq_n;
	wire w_bus_iorq_n;
	wire w_bus_rd_n;
	wire w_bus_wr_n;
	wire w_bus_rfsh_n;
	wire w_bus_halt_n;
	wire w_bus_busak_n;
	wire [7:0] w_alu_result;
	wire [15:0] w_alu_result_16;
	wire [7:0] w_alu_flags;
	wire w_alu_write_a;
	wire w_alu_write_flags;
	wire w_alu_write_16;
	wire [15:0] w_rr_pair;
	wire [15:0] w_push_data;
	wire w_rf_we_reg2;
	wire [2:0] w_rf_we_sel2;
	wire [7:0] w_rf_we_data2;
	wire w_pc_we;
	wire [15:0] w_pc_exec_next;
	wire w_rf_we_reg;
	wire [2:0] w_rf_we_sel;
	wire [7:0] w_rf_we_data;
	wire w_rf_we_a;
	wire [7:0] w_rf_a_data;
	wire w_rf_we_f;
	wire [7:0] w_rf_f_data;
	wire w_rf_we_i;
	wire [7:0] w_rf_i_data;
	wire w_rf_we_r;
	wire [7:0] w_rf_r_data;
	wire w_rf_we_sp;
	wire [15:0] w_rf_sp_data;
	wire w_rf_we_iff1;
	wire w_rf_iff1_data;
	wire w_rf_we_iff2;
	wire w_rf_iff2_data;
	wire w_rf_we_im;
	wire [1:0] w_rf_im_data;
	wire [15:0] w_ix_q;
	wire [15:0] w_iy_q;
	wire w_rf_we_ix;
	wire [15:0] w_rf_ix_data;
	wire w_rf_we_iy;
	wire [15:0] w_rf_iy_data;
	wire w_rf_we_hl;
	wire [15:0] w_rf_hl_data;
	reg [1:0] r_idx_sel_q;
	reg [1:0] r_idx_sel_next;
	wire [15:0] w_idx_ea;
	wire [15:0] w_de;
	wire [15:0] w_bc;
	assign w_wait_stall = ~i_wait_n;
	assign w_busrq_request = ~i_busrq_n;
	assign w_int_request = (~i_int_n & w_iff1_q) & ~r_ei_delay_q;
	assign w_nmi_request = r_nmi_edge_q;
	localparam [3:0] z80_pkg_S_FETCH = 4'd0;
	localparam [3:0] z80_pkg_S_IO_RD = 4'd6;
	localparam [3:0] z80_pkg_S_IO_WR = 4'd7;
	localparam [3:0] z80_pkg_S_MEM_RD = 4'd4;
	localparam [3:0] z80_pkg_S_MEM_WR = 4'd5;
	localparam [3:0] z80_pkg_S_OP_FETCH1 = 4'd9;
	localparam [3:0] z80_pkg_S_OP_FETCH2 = 4'd10;
	localparam [3:0] z80_pkg_S_PREFIX = 4'd1;
	localparam [3:0] z80_pkg_S_STACK_RD1 = 4'd13;
	localparam [3:0] z80_pkg_S_STACK_RD2 = 4'd14;
	localparam [3:0] z80_pkg_S_STACK_WR1 = 4'd11;
	localparam [3:0] z80_pkg_S_STACK_WR2 = 4'd12;
	always @(*)
		case (r_state_q)
			z80_pkg_S_FETCH, z80_pkg_S_PREFIX: w_tstate_last = ((r_tstate_q == 2'd3) | w_nmi_request) | w_int_request;
			z80_pkg_S_OP_FETCH1, z80_pkg_S_OP_FETCH2, z80_pkg_S_MEM_RD, z80_pkg_S_MEM_WR, z80_pkg_S_STACK_WR1, z80_pkg_S_STACK_WR2, z80_pkg_S_STACK_RD1, z80_pkg_S_STACK_RD2: w_tstate_last = r_tstate_q == 2'd2;
			z80_pkg_S_IO_RD, z80_pkg_S_IO_WR: w_tstate_last = r_tstate_q == 2'd3;
			default: w_tstate_last = 1'b1;
		endcase
	assign w_ctrl_wait_stall = !w_tstate_last | ((r_tstate_q == 2'd1) & w_wait_stall);
	assign w_ctrl_dat = ((r_state_q == z80_pkg_S_FETCH) || (r_state_q == z80_pkg_S_PREFIX) ? r_fetch_dat_q : i_dat);
	wire w_busak_assert;
	wire w_busak_hold;
	wire w_busak_next;
	assign w_busak_assert = w_busrq_request & w_tstate_last;
	assign w_busak_hold = r_busak_q & w_busrq_request;
	assign w_busak_next = w_busak_assert | w_busak_hold;
	assign w_hl = {w_h_q, w_l_q};
	assign w_de = {w_d_q, w_e_q};
	assign w_bc = {w_b_q, w_c_q};
	localparam [1:0] z80_pkg_IDX_IX = 2'd1;
	localparam [1:0] z80_pkg_IDX_IY = 2'd2;
	assign w_idx_ea = (r_idx_sel_q == z80_pkg_IDX_IX ? w_ix_q + {{8 {r_op_lo_q[7]}}, r_op_lo_q} : (r_idx_sel_q == z80_pkg_IDX_IY ? w_iy_q + {{8 {r_op_lo_q[7]}}, r_op_lo_q} : w_hl));
	localparam [1:0] z80_pkg_RRPAIR_BC = 2'd0;
	localparam [1:0] z80_pkg_RRPAIR_DE = 2'd1;
	localparam [1:0] z80_pkg_RRPAIR_HL = 2'd2;
	localparam [6:0] z80_pkg_X_ADC_HL_RR = 7'd70;
	localparam [6:0] z80_pkg_X_ADD_IX_RR = 7'd91;
	localparam [6:0] z80_pkg_X_ADD_IY_RR = 7'd92;
	localparam [6:0] z80_pkg_X_SBC_HL_RR = 7'd71;
	assign w_rr_pair = (r_rrpair_sel_q == z80_pkg_RRPAIR_BC ? w_bc : (r_rrpair_sel_q == z80_pkg_RRPAIR_DE ? w_de : (r_rrpair_sel_q == z80_pkg_RRPAIR_HL ? (((r_exec_q == z80_pkg_X_ADD_IX_RR) || (r_exec_q == z80_pkg_X_ADC_HL_RR)) || (r_exec_q == z80_pkg_X_SBC_HL_RR) ? w_hl : (r_exec_q == z80_pkg_X_ADD_IY_RR ? w_iy_q : w_hl)) : w_sp_q)));
	localparam [6:0] z80_pkg_X_ADC_A_IDX_D = 7'd107;
	localparam [6:0] z80_pkg_X_ADD_A_IDX_D = 7'd106;
	localparam [6:0] z80_pkg_X_ADD_A_IMM8 = 6'd16;
	localparam [6:0] z80_pkg_X_ADD_A_R = 6'd4;
	localparam [6:0] z80_pkg_X_AND_IDX_D = 7'd110;
	localparam [6:0] z80_pkg_X_AND_IMM8 = 6'd18;
	localparam [6:0] z80_pkg_X_AND_R = 6'd6;
	localparam [6:0] z80_pkg_X_BIT = 6'd48;
	localparam [6:0] z80_pkg_X_CP_IDX_D = 7'd113;
	localparam [6:0] z80_pkg_X_CP_IMM8 = 6'd21;
	localparam [6:0] z80_pkg_X_CP_R = 6'd9;
	localparam [6:0] z80_pkg_X_LD_A_I = 7'd68;
	localparam [6:0] z80_pkg_X_LD_A_R = 7'd69;
	localparam [6:0] z80_pkg_X_OR_IDX_D = 7'd112;
	localparam [6:0] z80_pkg_X_OR_IMM8 = 6'd20;
	localparam [6:0] z80_pkg_X_OR_R = 6'd8;
	localparam [6:0] z80_pkg_X_RES = 6'd50;
	localparam [6:0] z80_pkg_X_SBC_A_IDX_D = 7'd109;
	localparam [6:0] z80_pkg_X_SET = 6'd49;
	localparam [6:0] z80_pkg_X_SUB_IDX_D = 7'd108;
	localparam [6:0] z80_pkg_X_SUB_IMM8 = 6'd17;
	localparam [6:0] z80_pkg_X_SUB_R = 6'd5;
	localparam [6:0] z80_pkg_X_XOR_IDX_D = 7'd111;
	localparam [6:0] z80_pkg_X_XOR_IMM8 = 6'd19;
	localparam [6:0] z80_pkg_X_XOR_R = 6'd7;
	assign w_alu_src = (((r_exec_q == z80_pkg_X_BIT) || (r_exec_q == z80_pkg_X_SET)) || (r_exec_q == z80_pkg_X_RES) ? {5'b00000, r_src_sel_q} : ((((((((r_exec_q == z80_pkg_X_ADD_A_R) || (r_exec_q == z80_pkg_X_SUB_R)) || (r_exec_q == z80_pkg_X_AND_R)) || (r_exec_q == z80_pkg_X_XOR_R)) || (r_exec_q == z80_pkg_X_OR_R)) || (r_exec_q == z80_pkg_X_CP_R)) && (r_src_sel_q == 3'd6)) && (r_state_q == z80_pkg_S_MEM_RD) ? i_dat : ((((((((r_exec_q == z80_pkg_X_ADD_A_IDX_D) || (r_exec_q == z80_pkg_X_ADC_A_IDX_D)) || (r_exec_q == z80_pkg_X_SUB_IDX_D)) || (r_exec_q == z80_pkg_X_SBC_A_IDX_D)) || (r_exec_q == z80_pkg_X_AND_IDX_D)) || (r_exec_q == z80_pkg_X_XOR_IDX_D)) || (r_exec_q == z80_pkg_X_OR_IDX_D)) || (r_exec_q == z80_pkg_X_CP_IDX_D) ? (r_state_q == z80_pkg_S_MEM_RD ? i_dat : w_src_val) : ((((((r_exec_q == z80_pkg_X_ADD_A_IMM8) || (r_exec_q == z80_pkg_X_SUB_IMM8)) || (r_exec_q == z80_pkg_X_AND_IMM8)) || (r_exec_q == z80_pkg_X_XOR_IMM8)) || (r_exec_q == z80_pkg_X_OR_IMM8)) || (r_exec_q == z80_pkg_X_CP_IMM8) ? r_op_lo_q : (r_exec_q == z80_pkg_X_LD_A_I ? w_i_q : (r_exec_q == z80_pkg_X_LD_A_R ? w_r_q : w_src_val))))));
	localparam [1:0] z80_pkg_RRPAIR_SP = 2'd3;
	localparam [6:0] z80_pkg_X_CALL = 6'd39;
	localparam [6:0] z80_pkg_X_INT_IM1 = 7'd118;
	localparam [6:0] z80_pkg_X_INT_NMI = 7'd119;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_IX = 7'd85;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_IY = 7'd86;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_RR = 7'd72;
	localparam [6:0] z80_pkg_X_PUSH_IX = 7'd95;
	localparam [6:0] z80_pkg_X_PUSH_IY = 7'd96;
	assign w_push_data = (r_exec_q == z80_pkg_X_CALL ? r_pc_q : (r_exec_q == z80_pkg_X_INT_IM1 ? r_pc_q : (r_exec_q == z80_pkg_X_INT_NMI ? r_pc_q : (r_exec_q == z80_pkg_X_PUSH_IX ? w_ix_q : (r_exec_q == z80_pkg_X_PUSH_IY ? w_iy_q : (r_exec_q == z80_pkg_X_LD_MEM_NN_IX ? w_ix_q : (r_exec_q == z80_pkg_X_LD_MEM_NN_IY ? w_iy_q : (r_exec_q == z80_pkg_X_LD_MEM_NN_RR ? w_rr_pair : (r_rrpair_sel_q == z80_pkg_RRPAIR_SP ? {w_a_q, w_f_q} : w_rr_pair)))))))));
	localparam [6:0] z80_pkg_X_DEC_IDX_D = 7'd105;
	localparam [6:0] z80_pkg_X_DEC_MEM_HL = 6'd27;
	localparam [6:0] z80_pkg_X_INC_IDX_D = 7'd104;
	localparam [6:0] z80_pkg_X_INC_MEM_HL = 6'd26;
	assign w_alu_dst = (((((r_exec_q == z80_pkg_X_INC_MEM_HL) || (r_exec_q == z80_pkg_X_DEC_MEM_HL)) || (r_exec_q == z80_pkg_X_INC_IDX_D)) || (r_exec_q == z80_pkg_X_DEC_IDX_D)) && (r_state_q == z80_pkg_S_MEM_RD) ? i_dat : w_dst_val);
	z80_instruction_decode u_instruction_decode(
		.i_opcode(r_ir_q),
		.i_prefix(r_prefix_q),
		.o_exec(w_dec_exec),
		.o_dst_sel(w_dec_dst_sel),
		.o_src_sel(w_dec_src_sel),
		.o_op_bytes(w_dec_op_bytes),
		.o_next_state(w_dec_next_state),
		.o_rrpair_sel(w_dec_rrpair_sel)
	);
	z80_register_file u_register_file(
		.i_clk(i_clk),
		.i_rstn(i_rstn),
		.i_read_sel_a(r_src_sel_q),
		.i_read_sel_b(r_dst_sel_q),
		.o_read_a(w_src_val),
		.o_read_b(w_dst_val),
		.i_we_reg(w_rf_we_reg),
		.i_we_sel(w_rf_we_sel),
		.i_we_data(w_rf_we_data),
		.i_we_a(w_rf_we_a),
		.i_a_data(w_rf_a_data),
		.i_we_f(w_rf_we_f),
		.i_f_data(w_rf_f_data),
		.i_we_i(w_rf_we_i),
		.i_i_data(w_rf_i_data),
		.i_we_r(w_rf_we_r),
		.i_r_data(w_rf_r_data),
		.i_we_sp(w_rf_we_sp),
		.i_sp_data(w_rf_sp_data),
		.i_we_iff1(w_rf_we_iff1),
		.i_iff1_data(w_rf_iff1_data),
		.i_we_iff2(w_rf_we_iff2),
		.i_iff2_data(w_rf_iff2_data),
		.i_we_im(w_rf_we_im),
		.i_im_data(w_rf_im_data),
		.i_we_reg2(w_rf_we_reg2),
		.i_we_sel2(w_rf_we_sel2),
		.i_we_data2(w_rf_we_data2),
		.i_we_ix(w_rf_we_ix),
		.i_ix_data(w_rf_ix_data),
		.i_we_iy(w_rf_we_iy),
		.i_iy_data(w_rf_iy_data),
		.i_we_hl(w_rf_we_hl),
		.i_hl_data(w_rf_hl_data),
		.o_a(w_a_q),
		.o_f(w_f_q),
		.o_b(w_b_q),
		.o_c(w_c_q),
		.o_d(w_d_q),
		.o_e(w_e_q),
		.o_h(w_h_q),
		.o_l(w_l_q),
		.o_i(w_i_q),
		.o_r(w_r_q),
		.o_sp(w_sp_q),
		.o_iff1(w_iff1_q),
		.o_iff2(w_iff2_q),
		.o_im(w_im_q),
		.o_ix(w_ix_q),
		.o_iy(w_iy_q)
	);
	z80_control_unit u_control_unit(
		.i_state(r_state_q),
		.i_exec(r_exec_q),
		.i_ir(r_ir_q),
		.i_prefix(r_prefix_q),
		.i_pc(r_pc_q),
		.i_dat(w_ctrl_dat),
		.i_dst_sel(r_dst_sel_q),
		.i_src_sel(r_src_sel_q),
		.i_op_bytes(r_op_bytes_q),
		.i_rrpair_sel(r_rrpair_sel_q),
		.i_wait_stall(w_ctrl_wait_stall),
		.i_busrq_request(w_busrq_request),
		.i_int_request(w_int_request),
		.i_nmi_request(w_nmi_request),
		.i_dec_exec(w_dec_exec),
		.i_dec_dst_sel(w_dec_dst_sel),
		.i_dec_src_sel(w_dec_src_sel),
		.i_dec_op_bytes(w_dec_op_bytes),
		.i_dec_next_state(w_dec_next_state),
		.o_state_next(w_ctrl_state_next),
		.o_exec_next(w_ctrl_exec_next),
		.o_ir_next(w_ctrl_ir_next),
		.o_prefix_next(w_ctrl_prefix_next),
		.o_pc_next(w_ctrl_pc_next),
		.o_dst_sel_next(w_ctrl_dst_sel_next),
		.o_src_sel_next(w_ctrl_src_sel_next),
		.o_op_bytes_next(w_ctrl_op_bytes_next)
	);
	z80_bus_interface u_bus_interface(
		.i_tstate(r_tstate_q),
		.i_state(r_state_q),
		.i_exec(r_exec_q),
		.i_ir(r_ir_q),
		.i_dst_sel(r_dst_sel_q),
		.i_src_sel(r_src_sel_q),
		.i_rrpair_sel(r_rrpair_sel_q),
		.i_pc(r_pc_q),
		.i_hl(w_hl),
		.i_de(w_de),
		.i_idx_ea(w_idx_ea),
		.i_ix(w_ix_q),
		.i_iy(w_iy_q),
		.i_src_val(w_src_val),
		.i_op_lo(r_op_lo_q),
		.i_op_hi(r_op_hi_q),
		.i_mem_wr_data(r_mem_wr_data_q),
		.i_dat(i_dat),
		.i_busrq_request(w_busrq_request),
		.i_busak_hold(w_busak_hold),
		.i_sp(w_sp_q),
		.i_push_data(w_push_data),
		.i_bc(w_bc),
		.i_r(w_r_q),
		.o_dat(w_bus_dat),
		.o_adr(w_bus_adr),
		.o_m1_n(w_bus_m1_n),
		.o_mreq_n(w_bus_mreq_n),
		.o_iorq_n(w_bus_iorq_n),
		.o_rd_n(w_bus_rd_n),
		.o_wr_n(w_bus_wr_n),
		.o_rfsh_n(w_bus_rfsh_n),
		.o_halt_n(w_bus_halt_n),
		.o_busak_n(w_bus_busak_n)
	);
	z80_alu u_alu(
		.i_exec(r_exec_q),
		.i_a(w_a_q),
		.i_src(w_alu_src),
		.i_dst(w_alu_dst),
		.i_f(w_f_q),
		.i_hl(w_hl),
		.i_ix(w_ix_q),
		.i_iy(w_iy_q),
		.i_rr(w_rr_pair),
		.o_result(w_alu_result),
		.o_result_16(w_alu_result_16),
		.o_flags(w_alu_flags),
		.o_write_a(w_alu_write_a),
		.o_write_flags(w_alu_write_flags),
		.o_write_16(w_alu_write_16)
	);
	z80_pc_control u_pc_control(
		.i_exec(r_exec_q),
		.i_ir(r_ir_q),
		.i_hl(w_hl),
		.i_ix(w_ix_q),
		.i_iy(w_iy_q),
		.i_b(w_b_q),
		.i_f(w_f_q),
		.i_pc(r_pc_q),
		.i_op_lo(r_op_lo_q),
		.i_op_hi(r_op_hi_q),
		.o_pc_we(w_pc_we),
		.o_pc_next(w_pc_exec_next)
	);
	z80_writeback_unit u_writeback_unit(
		.i_state(r_state_q),
		.i_exec(r_exec_q),
		.i_dst_sel(r_dst_sel_q),
		.i_src_sel(r_src_sel_q),
		.i_rrpair_sel(r_rrpair_sel_q),
		.i_src_val(w_src_val),
		.i_op_lo(r_op_lo_q),
		.i_op_hi(r_op_hi_q),
		.i_ld_lo(r_ld_lo_q),
		.i_mem_lo(r_op_lo_q),
		.i_alu_result(w_alu_result),
		.i_alu_result_16(w_alu_result_16),
		.i_alu_flags(w_alu_flags),
		.i_alu_write_a(w_alu_write_a),
		.i_alu_write_flags(w_alu_write_flags),
		.i_alu_write_16(w_alu_write_16),
		.i_wait_stall(w_ctrl_wait_stall),
		.i_dat(i_dat),
		.i_a_q(w_a_q),
		.i_f_q(w_f_q),
		.i_i_q(w_i_q),
		.i_r_q(w_r_q),
		.i_sp_q(w_sp_q),
		.i_hl_q(w_hl),
		.i_de_q(w_de),
		.i_bc_q(w_bc),
		.i_ix_q(w_ix_q),
		.i_iy_q(w_iy_q),
		.i_iff1_q(w_iff1_q),
		.i_iff2_q(w_iff2_q),
		.i_im_q(w_im_q),
		.o_rf_we_reg(w_rf_we_reg),
		.o_rf_we_sel(w_rf_we_sel),
		.o_rf_we_data(w_rf_we_data),
		.o_rf_we_a(w_rf_we_a),
		.o_rf_a_data(w_rf_a_data),
		.o_rf_we_f(w_rf_we_f),
		.o_rf_f_data(w_rf_f_data),
		.o_rf_we_i(w_rf_we_i),
		.o_rf_i_data(w_rf_i_data),
		.o_rf_we_r(w_rf_we_r),
		.o_rf_r_data(w_rf_r_data),
		.o_rf_we_sp(w_rf_we_sp),
		.o_rf_sp_data(w_rf_sp_data),
		.o_rf_we_iff1(w_rf_we_iff1),
		.o_rf_iff1_data(w_rf_iff1_data),
		.o_rf_we_iff2(w_rf_we_iff2),
		.o_rf_iff2_data(w_rf_iff2_data),
		.o_rf_we_im(w_rf_we_im),
		.o_rf_im_data(w_rf_im_data),
		.o_rf_we_ix(w_rf_we_ix),
		.o_rf_ix_data(w_rf_ix_data),
		.o_rf_we_iy(w_rf_we_iy),
		.o_rf_iy_data(w_rf_iy_data),
		.o_rf_we_hl(w_rf_we_hl),
		.o_rf_hl_data(w_rf_hl_data),
		.o_rf_we_reg2(w_rf_we_reg2),
		.o_rf_we_sel2(w_rf_we_sel2),
		.o_rf_we_data2(w_rf_we_data2)
	);
	localparam [1:0] z80_pkg_IDX_HL = 2'd0;
	localparam [3:0] z80_pkg_S_DECODE = 4'd2;
	localparam [3:0] z80_pkg_S_LDI_WB = 4'd15;
	localparam [6:0] z80_pkg_X_LDDR = 7'd77;
	localparam [6:0] z80_pkg_X_LDIR = 7'd76;
	always @(*) begin : Z80_CONTROL
		r_state_next = w_ctrl_state_next;
		r_pc_next = w_ctrl_pc_next;
		r_ir_next = w_ctrl_ir_next;
		r_prefix_next = w_ctrl_prefix_next;
		r_exec_next = w_ctrl_exec_next;
		r_dst_sel_next = w_ctrl_dst_sel_next;
		r_src_sel_next = w_ctrl_src_sel_next;
		r_op_bytes_next = w_ctrl_op_bytes_next;
		r_rrpair_sel_next = (r_state_q == z80_pkg_S_DECODE ? w_dec_rrpair_sel : r_rrpair_sel_q);
		r_idx_sel_next = (r_state_q == z80_pkg_S_DECODE ? (r_prefix_q == 8'hdd ? z80_pkg_IDX_IX : (r_prefix_q == 8'hfd ? z80_pkg_IDX_IY : z80_pkg_IDX_HL)) : (r_state_q == z80_pkg_S_FETCH ? z80_pkg_IDX_HL : r_idx_sel_q));
		if ((((r_state_q == z80_pkg_S_LDI_WB) && !w_ctrl_wait_stall) && ((r_exec_q == z80_pkg_X_LDIR) || (r_exec_q == z80_pkg_X_LDDR))) && (w_bc != 16'd1))
			r_pc_next = r_pc_q - 16'd2;
		o_dat = w_bus_dat;
		o_adr = w_bus_adr;
		o_m1_n = w_bus_m1_n;
		o_mreq_n = w_bus_mreq_n;
		o_iorq_n = w_bus_iorq_n;
		o_rd_n = w_bus_rd_n;
		o_wr_n = w_bus_wr_n;
		o_rfsh_n = w_bus_rfsh_n;
		o_halt_n = w_bus_halt_n;
		o_busak_n = w_bus_busak_n;
	end
	localparam [3:0] z80_pkg_S_EXEC = 4'd3;
	localparam [6:0] z80_pkg_X_DEC_R = 6'd11;
	localparam [6:0] z80_pkg_X_DJNZ = 6'd31;
	localparam [6:0] z80_pkg_X_EI = 7'd114;
	localparam [6:0] z80_pkg_X_HALT = 6'd1;
	localparam [6:0] z80_pkg_X_INC_R = 6'd10;
	localparam [6:0] z80_pkg_X_JP = 6'd12;
	localparam [6:0] z80_pkg_X_JP_CC = 6'd23;
	localparam [6:0] z80_pkg_X_JP_HL = 6'd30;
	localparam [6:0] z80_pkg_X_JP_IX = 7'd99;
	localparam [6:0] z80_pkg_X_JP_IY = 7'd100;
	localparam [6:0] z80_pkg_X_JR = 6'd13;
	localparam [6:0] z80_pkg_X_JR_CC = 6'd24;
	localparam [6:0] z80_pkg_X_LDD = 7'd75;
	localparam [6:0] z80_pkg_X_LDI = 7'd74;
	localparam [6:0] z80_pkg_X_LD_IX_MEM_NN = 7'd83;
	localparam [6:0] z80_pkg_X_LD_IY_MEM_NN = 7'd84;
	localparam [6:0] z80_pkg_X_LD_RR_MEM_NN = 7'd73;
	localparam [6:0] z80_pkg_X_LD_R_IMM8 = 6'd3;
	localparam [6:0] z80_pkg_X_LD_R_R = 6'd2;
	localparam [6:0] z80_pkg_X_NOP = 6'd0;
	localparam [6:0] z80_pkg_X_RET = 6'd40;
	localparam [6:0] z80_pkg_X_RETI = 7'd116;
	localparam [6:0] z80_pkg_X_RETN = 7'd117;
	always @(posedge i_clk or negedge i_rstn) begin : Z80_TOP_LEVEL
		if (!i_rstn) begin
			r_state_q <= z80_pkg_S_FETCH;
			r_pc_q <= 1'sb0;
			r_ir_q <= 1'sb0;
			r_prefix_q <= 1'sb0;
			r_op_lo_q <= 1'sb0;
			r_op_hi_q <= 1'sb0;
			r_fetch_dat_q <= 1'sb0;
			r_ld_lo_q <= 1'sb0;
			r_mem_wr_data_q <= 1'sb0;
			r_exec_q <= z80_pkg_X_NOP;
			r_dst_sel_q <= 3'd0;
			r_src_sel_q <= 3'd0;
			r_op_bytes_q <= 2'd0;
			r_rrpair_sel_q <= z80_pkg_RRPAIR_BC;
			r_idx_sel_q <= z80_pkg_IDX_HL;
			r_ei_delay_q <= 1'b0;
			r_nmi_prev_q <= 1'b1;
			r_nmi_edge_q <= 1'b0;
			r_tstate_q <= 2'd0;
			r_busak_q <= 1'b0;
		end
		else begin
			r_state_q <= r_state_next;
			r_pc_q <= r_pc_next;
			r_ir_q <= r_ir_next;
			r_prefix_q <= r_prefix_next;
			r_exec_q <= r_exec_next;
			r_dst_sel_q <= r_dst_sel_next;
			r_src_sel_q <= r_src_sel_next;
			r_op_bytes_q <= r_op_bytes_next;
			r_rrpair_sel_q <= r_rrpair_sel_next;
			r_idx_sel_q <= r_idx_sel_next;
			if ((((r_state_q == z80_pkg_S_FETCH) || (r_state_q == z80_pkg_S_PREFIX)) && (r_tstate_q == 2'd1)) && !w_wait_stall)
				r_fetch_dat_q <= i_dat;
			if ((r_state_q == z80_pkg_S_OP_FETCH1) && !w_ctrl_wait_stall)
				r_op_lo_q <= i_dat;
			if ((r_state_q == z80_pkg_S_OP_FETCH2) && !w_ctrl_wait_stall)
				r_op_hi_q <= i_dat;
			if ((r_state_q == z80_pkg_S_STACK_RD1) && !w_ctrl_wait_stall)
				r_op_lo_q <= i_dat;
			if (((r_state_q == z80_pkg_S_MEM_RD) && !w_ctrl_wait_stall) && (((r_exec_q == z80_pkg_X_LD_RR_MEM_NN) || (r_exec_q == z80_pkg_X_LD_IX_MEM_NN)) || (r_exec_q == z80_pkg_X_LD_IY_MEM_NN)))
				r_ld_lo_q <= i_dat;
			if (((r_state_q == z80_pkg_S_MEM_RD) && !w_ctrl_wait_stall) && ((((((((r_exec_q == z80_pkg_X_INC_MEM_HL) || (r_exec_q == z80_pkg_X_DEC_MEM_HL)) || (r_exec_q == z80_pkg_X_INC_IDX_D)) || (r_exec_q == z80_pkg_X_DEC_IDX_D)) || (r_exec_q == z80_pkg_X_LDI)) || (r_exec_q == z80_pkg_X_LDD)) || (r_exec_q == z80_pkg_X_LDIR)) || (r_exec_q == z80_pkg_X_LDDR)))
				r_mem_wr_data_q <= ((r_exec_q == z80_pkg_X_INC_MEM_HL) || (r_exec_q == z80_pkg_X_INC_IDX_D) ? w_alu_result : ((r_exec_q == z80_pkg_X_DEC_MEM_HL) || (r_exec_q == z80_pkg_X_DEC_IDX_D) ? w_alu_result : i_dat));
			if (r_state_q == z80_pkg_S_EXEC)
				(* full_case, parallel_case *)
				case (r_exec_q)
					z80_pkg_X_NOP:
						;
					z80_pkg_X_HALT:
						;
					z80_pkg_X_LD_R_R:
						;
					z80_pkg_X_LD_R_IMM8:
						;
					z80_pkg_X_ADD_A_R, z80_pkg_X_SUB_R, z80_pkg_X_AND_R, z80_pkg_X_XOR_R, z80_pkg_X_OR_R:
						;
					z80_pkg_X_CP_R:
						;
					z80_pkg_X_INC_R, z80_pkg_X_DEC_R:
						;
					z80_pkg_X_JP, z80_pkg_X_JR, z80_pkg_X_JP_CC, z80_pkg_X_JR_CC, z80_pkg_X_JP_HL, z80_pkg_X_DJNZ, z80_pkg_X_JP_IX, z80_pkg_X_JP_IY:
						if (w_pc_we)
							r_pc_q <= w_pc_exec_next;
					default:
						;
				endcase
			if (((r_state_q == z80_pkg_S_STACK_WR2) && !w_ctrl_wait_stall) && (r_exec_q == z80_pkg_X_CALL))
				r_pc_q <= {r_op_hi_q, r_op_lo_q};
			if (((r_state_q == z80_pkg_S_STACK_WR2) && !w_ctrl_wait_stall) && (r_exec_q == z80_pkg_X_INT_IM1))
				r_pc_q <= 16'h0038;
			if (((r_state_q == z80_pkg_S_STACK_WR2) && !w_ctrl_wait_stall) && (r_exec_q == z80_pkg_X_INT_NMI))
				r_pc_q <= 16'h0066;
			if (((r_state_q == z80_pkg_S_STACK_RD2) && !w_ctrl_wait_stall) && (((r_exec_q == z80_pkg_X_RET) || (r_exec_q == z80_pkg_X_RETI)) || (r_exec_q == z80_pkg_X_RETN)))
				r_pc_q <= {i_dat, r_op_lo_q};
			if (((r_state_q == z80_pkg_S_EXEC) && !w_ctrl_wait_stall) && (r_exec_q == z80_pkg_X_EI))
				r_ei_delay_q <= 1'b1;
			else if ((r_state_q == z80_pkg_S_FETCH) && !w_ctrl_wait_stall)
				r_ei_delay_q <= 1'b0;
			r_nmi_prev_q <= i_nmi_n;
			if (r_nmi_prev_q && !i_nmi_n)
				r_nmi_edge_q <= 1'b1;
			else if (((r_state_q == z80_pkg_S_STACK_WR2) && !w_ctrl_wait_stall) && (r_exec_q == z80_pkg_X_INT_NMI))
				r_nmi_edge_q <= 1'b0;
			r_busak_q <= w_busak_next;
			if (w_tstate_last)
				r_tstate_q <= 2'd0;
			else if ((r_tstate_q == 2'd1) && w_wait_stall)
				r_tstate_q <= 2'd1;
			else
				r_tstate_q <= r_tstate_q + 2'd1;
		end
	end
endmodule
`default_nettype wire
`default_nettype none
module z80_alu (
	i_exec,
	i_a,
	i_src,
	i_dst,
	i_f,
	i_hl,
	i_ix,
	i_iy,
	i_rr,
	o_result,
	o_result_16,
	o_flags,
	o_write_a,
	o_write_flags,
	o_write_16
);
	input wire [6:0] i_exec;
	input wire [7:0] i_a;
	input wire [7:0] i_src;
	input wire [7:0] i_dst;
	input wire [7:0] i_f;
	input wire [15:0] i_hl;
	input wire [15:0] i_ix;
	input wire [15:0] i_iy;
	input wire [15:0] i_rr;
	output reg [7:0] o_result;
	output reg [15:0] o_result_16;
	output reg [7:0] o_flags;
	output reg o_write_a;
	output reg o_write_flags;
	output reg o_write_16;
	function automatic f_parity_even;
		input reg [7:0] value;
		f_parity_even = ~^value;
	endfunction
	reg [8:0] v_sum;
	reg [8:0] v_sub;
	reg [16:0] v_sum_16;
	reg [16:0] v_sub_16;
	localparam [6:0] z80_pkg_X_ADC_A_IDX_D = 7'd107;
	localparam [6:0] z80_pkg_X_ADC_HL_RR = 7'd70;
	localparam [6:0] z80_pkg_X_ADD_A_IDX_D = 7'd106;
	localparam [6:0] z80_pkg_X_ADD_A_IMM8 = 6'd16;
	localparam [6:0] z80_pkg_X_ADD_A_R = 6'd4;
	localparam [6:0] z80_pkg_X_ADD_HL_RR = 6'd36;
	localparam [6:0] z80_pkg_X_ADD_IX_RR = 7'd91;
	localparam [6:0] z80_pkg_X_ADD_IY_RR = 7'd92;
	localparam [6:0] z80_pkg_X_AND_IDX_D = 7'd110;
	localparam [6:0] z80_pkg_X_AND_IMM8 = 6'd18;
	localparam [6:0] z80_pkg_X_AND_R = 6'd6;
	localparam [6:0] z80_pkg_X_BIT = 6'd48;
	localparam [6:0] z80_pkg_X_CALL = 6'd39;
	localparam [6:0] z80_pkg_X_CP_IDX_D = 7'd113;
	localparam [6:0] z80_pkg_X_CP_IMM8 = 6'd21;
	localparam [6:0] z80_pkg_X_CP_R = 6'd9;
	localparam [6:0] z80_pkg_X_DEC_IDX_D = 7'd105;
	localparam [6:0] z80_pkg_X_DEC_IX = 7'd89;
	localparam [6:0] z80_pkg_X_DEC_IY = 7'd90;
	localparam [6:0] z80_pkg_X_DEC_MEM_HL = 6'd27;
	localparam [6:0] z80_pkg_X_DEC_R = 6'd11;
	localparam [6:0] z80_pkg_X_DEC_RR = 6'd33;
	localparam [6:0] z80_pkg_X_EXX = 6'd52;
	localparam [6:0] z80_pkg_X_EX_DE_HL = 6'd51;
	localparam [6:0] z80_pkg_X_IN = 6'd54;
	localparam [6:0] z80_pkg_X_INC_IDX_D = 7'd104;
	localparam [6:0] z80_pkg_X_INC_IX = 7'd87;
	localparam [6:0] z80_pkg_X_INC_IY = 7'd88;
	localparam [6:0] z80_pkg_X_INC_MEM_HL = 6'd26;
	localparam [6:0] z80_pkg_X_INC_R = 6'd10;
	localparam [6:0] z80_pkg_X_INC_RR = 6'd32;
	localparam [6:0] z80_pkg_X_LD_A_I = 7'd68;
	localparam [6:0] z80_pkg_X_LD_A_R = 7'd69;
	localparam [6:0] z80_pkg_X_LD_RR_IMM16 = 6'd34;
	localparam [6:0] z80_pkg_X_LD_SP_HL = 6'd35;
	localparam [6:0] z80_pkg_X_LD_SP_IX = 7'd93;
	localparam [6:0] z80_pkg_X_LD_SP_IY = 7'd94;
	localparam [6:0] z80_pkg_X_NEG = 7'd65;
	localparam [6:0] z80_pkg_X_OR_IDX_D = 7'd112;
	localparam [6:0] z80_pkg_X_OR_IMM8 = 6'd20;
	localparam [6:0] z80_pkg_X_OR_R = 6'd8;
	localparam [6:0] z80_pkg_X_OUT = 6'd55;
	localparam [6:0] z80_pkg_X_POP_RR = 6'd38;
	localparam [6:0] z80_pkg_X_PUSH_RR = 6'd37;
	localparam [6:0] z80_pkg_X_RES = 6'd50;
	localparam [6:0] z80_pkg_X_RET = 6'd40;
	localparam [6:0] z80_pkg_X_RLA = 6'd43;
	localparam [6:0] z80_pkg_X_RLCA = 6'd41;
	localparam [6:0] z80_pkg_X_RLC_R = 6'd56;
	localparam [6:0] z80_pkg_X_RL_R = 6'd58;
	localparam [6:0] z80_pkg_X_RRA = 6'd44;
	localparam [6:0] z80_pkg_X_RRCA = 6'd42;
	localparam [6:0] z80_pkg_X_RRC_R = 6'd57;
	localparam [6:0] z80_pkg_X_RR_R = 6'd59;
	localparam [6:0] z80_pkg_X_RST = 6'd53;
	localparam [6:0] z80_pkg_X_SBC_A_IDX_D = 7'd109;
	localparam [6:0] z80_pkg_X_SBC_HL_RR = 7'd71;
	localparam [6:0] z80_pkg_X_SET = 6'd49;
	localparam [6:0] z80_pkg_X_SLA = 6'd45;
	localparam [6:0] z80_pkg_X_SLA_R = 6'd60;
	localparam [6:0] z80_pkg_X_SRA = 6'd46;
	localparam [6:0] z80_pkg_X_SRA_R = 6'd61;
	localparam [6:0] z80_pkg_X_SRL = 6'd47;
	localparam [6:0] z80_pkg_X_SRL_R = 6'd62;
	localparam [6:0] z80_pkg_X_SUB_IDX_D = 7'd108;
	localparam [6:0] z80_pkg_X_SUB_IMM8 = 6'd17;
	localparam [6:0] z80_pkg_X_SUB_R = 6'd5;
	localparam [6:0] z80_pkg_X_XOR_IDX_D = 7'd111;
	localparam [6:0] z80_pkg_X_XOR_IMM8 = 6'd19;
	localparam [6:0] z80_pkg_X_XOR_R = 6'd7;
	always @(*) begin
		o_result = i_a;
		o_result_16 = 16'h0000;
		o_flags = i_f;
		o_write_a = 1'b0;
		o_write_flags = 1'b0;
		o_write_16 = 1'b0;
		case (i_exec)
			z80_pkg_X_ADD_A_R, z80_pkg_X_ADD_A_IMM8: begin
				v_sum = {1'b0, i_a} + {1'b0, i_src};
				o_result = v_sum[7:0];
				o_write_a = 1'b1;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = (i_a[3:0] + i_src[3:0]) > 4'hf;
				o_flags[3] = o_result[3];
				o_flags[2] = ~(i_a[7] ^ i_src[7]) & (i_a[7] ^ o_result[7]);
				o_flags[1] = 1'b0;
				o_flags[0] = v_sum[8];
			end
			z80_pkg_X_SUB_R, z80_pkg_X_CP_R, z80_pkg_X_SUB_IMM8, z80_pkg_X_CP_IMM8: begin
				v_sub = {1'b0, i_a} - {1'b0, i_src};
				o_result = v_sub[7:0];
				o_write_a = (i_exec == z80_pkg_X_SUB_R) || (i_exec == z80_pkg_X_SUB_IMM8);
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = i_a[3:0] < i_src[3:0];
				o_flags[3] = o_result[3];
				o_flags[2] = (i_a[7] ^ i_src[7]) & (i_a[7] ^ o_result[7]);
				o_flags[1] = 1'b1;
				o_flags[0] = v_sub[8];
			end
			z80_pkg_X_AND_R, z80_pkg_X_XOR_R, z80_pkg_X_OR_R, z80_pkg_X_AND_IMM8, z80_pkg_X_XOR_IMM8, z80_pkg_X_OR_IMM8: begin
				if ((i_exec == z80_pkg_X_AND_R) || (i_exec == z80_pkg_X_AND_IMM8))
					o_result = i_a & i_src;
				else if ((i_exec == z80_pkg_X_XOR_R) || (i_exec == z80_pkg_X_XOR_IMM8))
					o_result = i_a ^ i_src;
				else
					o_result = i_a | i_src;
				o_write_a = 1'b1;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = (i_exec == z80_pkg_X_AND_R) || (i_exec == z80_pkg_X_AND_IMM8);
				o_flags[3] = o_result[3];
				o_flags[2] = f_parity_even(o_result);
				o_flags[1] = 1'b0;
				o_flags[0] = 1'b0;
			end
			z80_pkg_X_INC_R, z80_pkg_X_DEC_R, z80_pkg_X_INC_MEM_HL, z80_pkg_X_DEC_MEM_HL, z80_pkg_X_INC_IDX_D, z80_pkg_X_DEC_IDX_D: begin
				o_result = (((i_exec == z80_pkg_X_INC_R) || (i_exec == z80_pkg_X_INC_MEM_HL)) || (i_exec == z80_pkg_X_INC_IDX_D) ? i_dst + 8'd1 : i_dst - 8'd1);
				o_write_a = 1'b0;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = ((i_exec == z80_pkg_X_INC_R) || (i_exec == z80_pkg_X_INC_MEM_HL) ? (i_dst[3:0] + 4'd1) > 4'hf : i_dst[3:0] == 4'h0);
				o_flags[3] = o_result[3];
				o_flags[2] = ((i_exec == z80_pkg_X_INC_R) || (i_exec == z80_pkg_X_INC_MEM_HL) ? i_dst == 8'h7f : i_dst == 8'h80);
				o_flags[1] = (i_exec == z80_pkg_X_DEC_R) || (i_exec == z80_pkg_X_DEC_MEM_HL);
				o_flags[0] = i_f[0];
			end
			z80_pkg_X_INC_RR: begin
				o_result_16 = i_rr + 16'd1;
				o_write_16 = 1'b1;
				o_write_flags = 1'b0;
			end
			z80_pkg_X_DEC_RR: begin
				o_result_16 = i_rr - 16'd1;
				o_write_16 = 1'b1;
				o_write_flags = 1'b0;
			end
			z80_pkg_X_ADD_HL_RR: begin
				v_sum_16 = {1'b0, i_hl} + {1'b0, i_rr};
				o_result_16 = v_sum_16[15:0];
				o_write_16 = 1'b1;
				o_write_flags = 1'b1;
				o_flags[1] = 1'b0;
				o_flags[0] = v_sum_16[16];
				o_flags[4] = (i_hl[11:0] + i_rr[11:0]) > 12'hfff;
				o_flags[7] = i_f[7];
				o_flags[6] = i_f[6];
				o_flags[5] = i_f[5];
				o_flags[3] = i_f[3];
				o_flags[2] = i_f[2];
			end
			z80_pkg_X_LD_RR_IMM16: begin
				o_write_16 = 1'b1;
				o_result_16 = {i_src, i_dst};
			end
			z80_pkg_X_LD_SP_HL: begin
				o_result_16 = i_hl;
				o_write_16 = 1'b1;
			end
			z80_pkg_X_PUSH_RR, z80_pkg_X_POP_RR, z80_pkg_X_CALL, z80_pkg_X_RET: begin
				o_result = i_a;
				o_write_a = 1'b0;
				o_write_flags = 1'b0;
			end
			z80_pkg_X_RLCA, z80_pkg_X_RRCA, z80_pkg_X_RLA, z80_pkg_X_RRA: begin
				o_result = i_a;
				o_write_a = 1'b1;
				o_write_flags = 1'b1;
				o_flags = i_f;
			end
			z80_pkg_X_RLC_R: begin
				o_result = {i_dst[6:0], i_dst[7]};
				o_write_a = 1'b0;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = 1'b0;
				o_flags[3] = o_result[3];
				o_flags[2] = f_parity_even(o_result);
				o_flags[1] = 1'b0;
				o_flags[0] = i_dst[7];
			end
			z80_pkg_X_RRC_R: begin
				o_result = {i_dst[0], i_dst[7:1]};
				o_write_a = 1'b0;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = 1'b0;
				o_flags[3] = o_result[3];
				o_flags[2] = f_parity_even(o_result);
				o_flags[1] = 1'b0;
				o_flags[0] = i_dst[0];
			end
			z80_pkg_X_RL_R: begin
				o_result = {i_dst[6:0], i_f[0]};
				o_write_a = 1'b0;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = 1'b0;
				o_flags[3] = o_result[3];
				o_flags[2] = f_parity_even(o_result);
				o_flags[1] = 1'b0;
				o_flags[0] = i_dst[7];
			end
			z80_pkg_X_RR_R: begin
				o_result = {i_f[0], i_dst[7:1]};
				o_write_a = 1'b0;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = 1'b0;
				o_flags[3] = o_result[3];
				o_flags[2] = f_parity_even(o_result);
				o_flags[1] = 1'b0;
				o_flags[0] = i_dst[0];
			end
			z80_pkg_X_SLA_R, z80_pkg_X_SLA: begin
				o_result = {i_dst[6:0], 1'b0};
				o_write_a = 1'b0;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = 1'b0;
				o_flags[3] = o_result[3];
				o_flags[2] = f_parity_even(o_result);
				o_flags[1] = 1'b0;
				o_flags[0] = i_dst[7];
			end
			z80_pkg_X_SRA_R, z80_pkg_X_SRA: begin
				o_result = {i_dst[7], i_dst[7:1]};
				o_write_a = 1'b0;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = 1'b0;
				o_flags[3] = o_result[3];
				o_flags[2] = f_parity_even(o_result);
				o_flags[1] = 1'b0;
				o_flags[0] = i_dst[0];
			end
			z80_pkg_X_SRL_R, z80_pkg_X_SRL: begin
				o_result = {1'b0, i_dst[7:1]};
				o_write_a = 1'b0;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = 1'b0;
				o_flags[3] = o_result[3];
				o_flags[2] = f_parity_even(o_result);
				o_flags[1] = 1'b0;
				o_flags[0] = i_dst[0];
			end
			z80_pkg_X_BIT: begin
				o_result = i_a;
				o_write_a = 1'b0;
				o_write_flags = 1'b1;
				o_flags[6] = ~i_dst[i_src[2:0]];
				o_flags[5] = i_dst[5];
				o_flags[4] = 1'b0;
				o_flags[3] = i_dst[3];
				o_flags[2] = ~i_dst[i_src[2:0]];
				o_flags[1] = 1'b0;
				o_flags[7] = i_f[7];
				o_flags[0] = i_f[0];
			end
			z80_pkg_X_SET: begin
				o_result = i_dst | (8'd1 << i_src[2:0]);
				o_write_a = 1'b0;
				o_write_flags = 1'b0;
			end
			z80_pkg_X_RES: begin
				o_result = i_dst & ~(8'd1 << i_src[2:0]);
				o_write_a = 1'b0;
				o_write_flags = 1'b0;
			end
			z80_pkg_X_EX_DE_HL, z80_pkg_X_EXX, z80_pkg_X_RST, z80_pkg_X_IN, z80_pkg_X_OUT: begin
				o_result = i_a;
				o_write_a = 1'b0;
				o_write_flags = 1'b0;
			end
			z80_pkg_X_NEG: begin
				v_sub = 9'h000 - {1'b0, i_a};
				o_result = v_sub[7:0];
				o_write_a = 1'b1;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = 4'h0 < i_a[3:0];
				o_flags[3] = o_result[3];
				o_flags[2] = i_a == 8'h80;
				o_flags[1] = 1'b1;
				o_flags[0] = i_a != 8'h00;
			end
			z80_pkg_X_ADC_HL_RR: begin
				v_sum_16 = ({1'b0, i_hl} + {1'b0, i_rr}) + {16'h0000, i_f[0]};
				o_result_16 = v_sum_16[15:0];
				o_write_16 = 1'b1;
				o_write_flags = 1'b1;
				o_flags[7] = o_result_16[15];
				o_flags[6] = o_result_16 == 16'h0000;
				o_flags[5] = o_result_16[13];
				o_flags[4] = ((i_hl[11:0] + i_rr[11:0]) + {11'h000, i_f[0]}) > 12'hfff;
				o_flags[3] = o_result_16[11];
				o_flags[2] = ~(i_hl[15] ^ i_rr[15]) & (i_hl[15] ^ o_result_16[15]);
				o_flags[1] = 1'b0;
				o_flags[0] = v_sum_16[16];
			end
			z80_pkg_X_SBC_HL_RR: begin
				v_sub_16 = ({1'b0, i_hl} - {1'b0, i_rr}) - {16'h0000, i_f[0]};
				o_result_16 = v_sub_16[15:0];
				o_write_16 = 1'b1;
				o_write_flags = 1'b1;
				o_flags[7] = o_result_16[15];
				o_flags[6] = o_result_16 == 16'h0000;
				o_flags[5] = o_result_16[13];
				o_flags[4] = {1'b0, i_hl[11:0]} < ({1'b0, i_rr[11:0]} + {12'h000, i_f[0]});
				o_flags[3] = o_result_16[11];
				o_flags[2] = (i_hl[15] ^ i_rr[15]) & (i_hl[15] ^ o_result_16[15]);
				o_flags[1] = 1'b1;
				o_flags[0] = v_sub_16[16];
			end
			z80_pkg_X_LD_A_I, z80_pkg_X_LD_A_R: begin
				o_result = i_src;
				o_write_a = 1'b1;
				o_write_flags = 1'b1;
				o_flags[7] = i_src[7];
				o_flags[6] = i_src == 8'h00;
				o_flags[5] = i_src[5];
				o_flags[4] = 1'b0;
				o_flags[3] = i_src[3];
				o_flags[2] = 1'b0;
				o_flags[1] = 1'b0;
				o_flags[0] = i_f[0];
			end
			z80_pkg_X_INC_IX: begin
				o_result_16 = i_ix + 16'd1;
				o_write_16 = 1'b1;
			end
			z80_pkg_X_DEC_IX: begin
				o_result_16 = i_ix - 16'd1;
				o_write_16 = 1'b1;
			end
			z80_pkg_X_INC_IY: begin
				o_result_16 = i_iy + 16'd1;
				o_write_16 = 1'b1;
			end
			z80_pkg_X_DEC_IY: begin
				o_result_16 = i_iy - 16'd1;
				o_write_16 = 1'b1;
			end
			z80_pkg_X_ADD_IX_RR: begin
				v_sum_16 = {1'b0, i_ix} + {1'b0, i_rr};
				o_result_16 = v_sum_16[15:0];
				o_write_16 = 1'b1;
				o_write_flags = 1'b1;
				o_flags[1] = 1'b0;
				o_flags[0] = v_sum_16[16];
				o_flags[4] = (i_ix[11:0] + i_rr[11:0]) > 12'hfff;
				o_flags[7] = i_f[7];
				o_flags[6] = i_f[6];
				o_flags[5] = i_f[5];
				o_flags[3] = i_f[3];
				o_flags[2] = i_f[2];
			end
			z80_pkg_X_ADD_IY_RR: begin
				v_sum_16 = {1'b0, i_iy} + {1'b0, i_rr};
				o_result_16 = v_sum_16[15:0];
				o_write_16 = 1'b1;
				o_write_flags = 1'b1;
				o_flags[1] = 1'b0;
				o_flags[0] = v_sum_16[16];
				o_flags[4] = (i_iy[11:0] + i_rr[11:0]) > 12'hfff;
				o_flags[7] = i_f[7];
				o_flags[6] = i_f[6];
				o_flags[5] = i_f[5];
				o_flags[3] = i_f[3];
				o_flags[2] = i_f[2];
			end
			z80_pkg_X_LD_SP_IX: begin
				o_result_16 = i_ix;
				o_write_16 = 1'b1;
			end
			z80_pkg_X_LD_SP_IY: begin
				o_result_16 = i_iy;
				o_write_16 = 1'b1;
			end
			z80_pkg_X_ADD_A_IDX_D: begin
				v_sum = {1'b0, i_a} + {1'b0, i_src};
				o_result = v_sum[7:0];
				o_write_a = 1'b1;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = (i_a[3:0] + i_src[3:0]) > 4'hf;
				o_flags[3] = o_result[3];
				o_flags[2] = ~(i_a[7] ^ i_src[7]) & (i_a[7] ^ o_result[7]);
				o_flags[1] = 1'b0;
				o_flags[0] = v_sum[8];
			end
			z80_pkg_X_ADC_A_IDX_D: begin
				v_sum = ({1'b0, i_a} + {1'b0, i_src}) + {8'h00, i_f[0]};
				o_result = v_sum[7:0];
				o_write_a = 1'b1;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = ((i_a[3:0] + i_src[3:0]) + {3'b000, i_f[0]}) > 4'hf;
				o_flags[3] = o_result[3];
				o_flags[2] = ~(i_a[7] ^ i_src[7]) & (i_a[7] ^ o_result[7]);
				o_flags[1] = 1'b0;
				o_flags[0] = v_sum[8];
			end
			z80_pkg_X_SUB_IDX_D: begin
				v_sub = {1'b0, i_a} - {1'b0, i_src};
				o_result = v_sub[7:0];
				o_write_a = 1'b1;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = i_a[3:0] < i_src[3:0];
				o_flags[3] = o_result[3];
				o_flags[2] = (i_a[7] ^ i_src[7]) & (i_a[7] ^ o_result[7]);
				o_flags[1] = 1'b1;
				o_flags[0] = v_sub[8];
			end
			z80_pkg_X_SBC_A_IDX_D: begin
				v_sub = ({1'b0, i_a} - {1'b0, i_src}) - {8'h00, i_f[0]};
				o_result = v_sub[7:0];
				o_write_a = 1'b1;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = {1'b0, i_a[3:0]} < ({1'b0, i_src[3:0]} + {4'h0, i_f[0]});
				o_flags[3] = o_result[3];
				o_flags[2] = (i_a[7] ^ i_src[7]) & (i_a[7] ^ o_result[7]);
				o_flags[1] = 1'b1;
				o_flags[0] = v_sub[8];
			end
			z80_pkg_X_AND_IDX_D: begin
				o_result = i_a & i_src;
				o_write_a = 1'b1;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = 1'b1;
				o_flags[3] = o_result[3];
				o_flags[2] = f_parity_even(o_result);
				o_flags[1] = 1'b0;
				o_flags[0] = 1'b0;
			end
			z80_pkg_X_XOR_IDX_D: begin
				o_result = i_a ^ i_src;
				o_write_a = 1'b1;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = 1'b0;
				o_flags[3] = o_result[3];
				o_flags[2] = f_parity_even(o_result);
				o_flags[1] = 1'b0;
				o_flags[0] = 1'b0;
			end
			z80_pkg_X_OR_IDX_D: begin
				o_result = i_a | i_src;
				o_write_a = 1'b1;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = 1'b0;
				o_flags[3] = o_result[3];
				o_flags[2] = f_parity_even(o_result);
				o_flags[1] = 1'b0;
				o_flags[0] = 1'b0;
			end
			z80_pkg_X_CP_IDX_D: begin
				v_sub = {1'b0, i_a} - {1'b0, i_src};
				o_result = v_sub[7:0];
				o_write_a = 1'b0;
				o_write_flags = 1'b1;
				o_flags[7] = o_result[7];
				o_flags[6] = o_result == 8'h00;
				o_flags[5] = o_result[5];
				o_flags[4] = i_a[3:0] < i_src[3:0];
				o_flags[3] = o_result[3];
				o_flags[2] = (i_a[7] ^ i_src[7]) & (i_a[7] ^ o_result[7]);
				o_flags[1] = 1'b1;
				o_flags[0] = v_sub[8];
			end
			default:
				;
		endcase
	end
endmodule
`default_nettype wire
`default_nettype wire
`default_nettype none
module z80_bus_interface (
	i_state,
	i_exec,
	i_ir,
	i_dst_sel,
	i_src_sel,
	i_rrpair_sel,
	i_pc,
	i_hl,
	i_de,
	i_idx_ea,
	i_ix,
	i_iy,
	i_src_val,
	i_op_lo,
	i_op_hi,
	i_mem_wr_data,
	i_dat,
	i_busrq_request,
	i_busak_hold,
	i_sp,
	i_push_data,
	i_bc,
	i_r,
	i_tstate,
	o_dat,
	o_adr,
	o_m1_n,
	o_mreq_n,
	o_iorq_n,
	o_rd_n,
	o_wr_n,
	o_rfsh_n,
	o_halt_n,
	o_busak_n
);
	input wire [3:0] i_state;
	input wire [6:0] i_exec;
	input wire [7:0] i_ir;
	input wire [2:0] i_dst_sel;
	input wire [2:0] i_src_sel;
	input wire [1:0] i_rrpair_sel;
	input wire [15:0] i_pc;
	input wire [15:0] i_hl;
	input wire [15:0] i_de;
	input wire [15:0] i_idx_ea;
	input wire [15:0] i_ix;
	input wire [15:0] i_iy;
	input wire [7:0] i_src_val;
	input wire [7:0] i_op_lo;
	input wire [7:0] i_op_hi;
	input wire [7:0] i_mem_wr_data;
	input wire [7:0] i_dat;
	input wire i_busrq_request;
	input wire i_busak_hold;
	input wire [15:0] i_sp;
	input wire [15:0] i_push_data;
	input wire [15:0] i_bc;
	input wire [7:0] i_r;
	input wire [1:0] i_tstate;
	output reg [7:0] o_dat;
	output reg [15:0] o_adr;
	output reg o_m1_n;
	output reg o_mreq_n;
	output reg o_iorq_n;
	output reg o_rd_n;
	output reg o_wr_n;
	output reg o_rfsh_n;
	output reg o_halt_n;
	output reg o_busak_n;
	localparam [3:0] z80_pkg_S_FETCH = 4'd0;
	localparam [3:0] z80_pkg_S_HALT = 4'd8;
	localparam [3:0] z80_pkg_S_IO_RD = 4'd6;
	localparam [3:0] z80_pkg_S_IO_WR = 4'd7;
	localparam [3:0] z80_pkg_S_LDI_WB = 4'd15;
	localparam [3:0] z80_pkg_S_MEM_RD = 4'd4;
	localparam [3:0] z80_pkg_S_MEM_WR = 4'd5;
	localparam [3:0] z80_pkg_S_OP_FETCH1 = 4'd9;
	localparam [3:0] z80_pkg_S_OP_FETCH2 = 4'd10;
	localparam [3:0] z80_pkg_S_PREFIX = 4'd1;
	localparam [3:0] z80_pkg_S_STACK_RD1 = 4'd13;
	localparam [3:0] z80_pkg_S_STACK_RD2 = 4'd14;
	localparam [3:0] z80_pkg_S_STACK_WR1 = 4'd11;
	localparam [3:0] z80_pkg_S_STACK_WR2 = 4'd12;
	localparam [6:0] z80_pkg_X_ADC_A_IDX_D = 7'd107;
	localparam [6:0] z80_pkg_X_ADD_A_IDX_D = 7'd106;
	localparam [6:0] z80_pkg_X_ADD_A_R = 6'd4;
	localparam [6:0] z80_pkg_X_AND_IDX_D = 7'd110;
	localparam [6:0] z80_pkg_X_AND_R = 6'd6;
	localparam [6:0] z80_pkg_X_CP_IDX_D = 7'd113;
	localparam [6:0] z80_pkg_X_CP_R = 6'd9;
	localparam [6:0] z80_pkg_X_DEC_IDX_D = 7'd105;
	localparam [6:0] z80_pkg_X_DEC_MEM_HL = 6'd27;
	localparam [6:0] z80_pkg_X_INC_IDX_D = 7'd104;
	localparam [6:0] z80_pkg_X_INC_MEM_HL = 6'd26;
	localparam [6:0] z80_pkg_X_IN_R_C = 7'd78;
	localparam [6:0] z80_pkg_X_LDD = 7'd75;
	localparam [6:0] z80_pkg_X_LDDR = 7'd77;
	localparam [6:0] z80_pkg_X_LDI = 7'd74;
	localparam [6:0] z80_pkg_X_LDIR = 7'd76;
	localparam [6:0] z80_pkg_X_LD_A_MEM_HL = 6'd14;
	localparam [6:0] z80_pkg_X_LD_A_MEM_NN = 6'd28;
	localparam [6:0] z80_pkg_X_LD_HL_MEM_NN = 7'd64;
	localparam [6:0] z80_pkg_X_LD_IDX_D_IMM8 = 7'd103;
	localparam [6:0] z80_pkg_X_LD_IDX_D_R = 7'd102;
	localparam [6:0] z80_pkg_X_LD_IX_MEM_NN = 7'd83;
	localparam [6:0] z80_pkg_X_LD_IY_MEM_NN = 7'd84;
	localparam [6:0] z80_pkg_X_LD_MEM_HL_A = 6'd15;
	localparam [6:0] z80_pkg_X_LD_MEM_HL_IMM8 = 6'd22;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_A = 6'd29;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_IX = 7'd85;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_IY = 7'd86;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_RR = 7'd72;
	localparam [6:0] z80_pkg_X_LD_RR_MEM_NN = 7'd73;
	localparam [6:0] z80_pkg_X_LD_R_IDX_D = 7'd101;
	localparam [6:0] z80_pkg_X_LD_R_MEM_HL = 6'd25;
	localparam [6:0] z80_pkg_X_OR_IDX_D = 7'd112;
	localparam [6:0] z80_pkg_X_OR_R = 6'd8;
	localparam [6:0] z80_pkg_X_OUT_C_R = 7'd79;
	localparam [6:0] z80_pkg_X_SBC_A_IDX_D = 7'd109;
	localparam [6:0] z80_pkg_X_SUB_IDX_D = 7'd108;
	localparam [6:0] z80_pkg_X_SUB_R = 6'd5;
	localparam [6:0] z80_pkg_X_XOR_IDX_D = 7'd111;
	localparam [6:0] z80_pkg_X_XOR_R = 6'd7;
	always @(*) begin
		o_dat = 8'h00;
		o_adr = i_pc;
		o_m1_n = 1'b1;
		o_mreq_n = 1'b1;
		o_iorq_n = 1'b1;
		o_rd_n = 1'b1;
		o_wr_n = 1'b1;
		o_rfsh_n = 1'b1;
		o_halt_n = 1'b1;
		o_busak_n = 1'b1;
		if (i_busrq_request | i_busak_hold) begin
			o_busak_n = 1'b0;
			o_adr = 16'h0000;
		end
		else
			(* full_case, parallel_case *)
			case (i_state)
				z80_pkg_S_FETCH, z80_pkg_S_PREFIX: begin
					o_adr = i_pc;
					case (i_tstate)
						2'd0: o_m1_n = 1'b0;
						2'd1: begin
							o_m1_n = 1'b0;
							o_mreq_n = 1'b0;
							o_rd_n = 1'b0;
						end
						default: begin
							o_mreq_n = 1'b0;
							o_rfsh_n = 1'b0;
						end
					endcase
				end
				z80_pkg_S_OP_FETCH1, z80_pkg_S_OP_FETCH2: begin
					o_adr = i_pc;
					if (i_tstate >= 2'd1) begin
						o_mreq_n = 1'b0;
						o_rd_n = 1'b0;
					end
				end
				z80_pkg_S_MEM_RD: begin
					o_adr = (((((((((i_exec == z80_pkg_X_LD_A_MEM_HL) || (i_exec == z80_pkg_X_LD_R_MEM_HL)) || (i_exec == z80_pkg_X_INC_MEM_HL)) || (i_exec == z80_pkg_X_DEC_MEM_HL)) || (i_exec == z80_pkg_X_LDI)) || (i_exec == z80_pkg_X_LDD)) || (i_exec == z80_pkg_X_LDIR)) || (i_exec == z80_pkg_X_LDDR)) || (((((((i_exec == z80_pkg_X_ADD_A_R) || (i_exec == z80_pkg_X_SUB_R)) || (i_exec == z80_pkg_X_AND_R)) || (i_exec == z80_pkg_X_XOR_R)) || (i_exec == z80_pkg_X_OR_R)) || (i_exec == z80_pkg_X_CP_R)) && (i_src_sel == 3'd6)) ? i_idx_ea : (((((((((((i_exec == z80_pkg_X_INC_IDX_D) || (i_exec == z80_pkg_X_DEC_IDX_D)) || (i_exec == z80_pkg_X_LD_R_IDX_D)) || (i_exec == z80_pkg_X_ADD_A_IDX_D)) || (i_exec == z80_pkg_X_ADC_A_IDX_D)) || (i_exec == z80_pkg_X_SUB_IDX_D)) || (i_exec == z80_pkg_X_SBC_A_IDX_D)) || (i_exec == z80_pkg_X_AND_IDX_D)) || (i_exec == z80_pkg_X_XOR_IDX_D)) || (i_exec == z80_pkg_X_OR_IDX_D)) || (i_exec == z80_pkg_X_CP_IDX_D) ? i_idx_ea : (((((i_exec == z80_pkg_X_LD_A_MEM_NN) || (i_exec == z80_pkg_X_LD_HL_MEM_NN)) || (i_exec == z80_pkg_X_LD_RR_MEM_NN)) || (i_exec == z80_pkg_X_LD_IX_MEM_NN)) || (i_exec == z80_pkg_X_LD_IY_MEM_NN) ? {i_op_hi, i_op_lo} : i_pc)));
					if (i_tstate >= 2'd1) begin
						o_mreq_n = 1'b0;
						o_rd_n = 1'b0;
					end
				end
				z80_pkg_S_MEM_WR: begin
					if ((((i_exec == z80_pkg_X_LD_MEM_HL_A) || (i_exec == z80_pkg_X_LD_MEM_HL_IMM8)) || (i_exec == z80_pkg_X_INC_MEM_HL)) || (i_exec == z80_pkg_X_DEC_MEM_HL))
						o_adr = i_idx_ea;
					else if (i_exec == z80_pkg_X_LD_MEM_NN_A)
						o_adr = {i_op_hi, i_op_lo};
					else if ((((i_exec == z80_pkg_X_LD_IDX_D_R) || (i_exec == z80_pkg_X_LD_IDX_D_IMM8)) || (i_exec == z80_pkg_X_INC_IDX_D)) || (i_exec == z80_pkg_X_DEC_IDX_D))
						o_adr = i_idx_ea;
					else if ((i_exec == z80_pkg_X_LDI) || (i_exec == z80_pkg_X_LDIR))
						o_adr = i_de;
					else if ((i_exec == z80_pkg_X_LDD) || (i_exec == z80_pkg_X_LDDR))
						o_adr = i_de;
					else
						o_adr = i_pc;
					o_dat = ((i_exec == z80_pkg_X_LD_MEM_HL_A) || (i_exec == z80_pkg_X_LD_MEM_NN_A) ? i_src_val : (i_exec == z80_pkg_X_LD_MEM_HL_IMM8 ? i_op_lo : ((((i_exec == z80_pkg_X_INC_MEM_HL) || (i_exec == z80_pkg_X_DEC_MEM_HL)) || (i_exec == z80_pkg_X_INC_IDX_D)) || (i_exec == z80_pkg_X_DEC_IDX_D) ? i_mem_wr_data : (i_exec == z80_pkg_X_LD_IDX_D_R ? i_src_val : (i_exec == z80_pkg_X_LD_IDX_D_IMM8 ? i_op_hi : ((((i_exec == z80_pkg_X_LDI) || (i_exec == z80_pkg_X_LDD)) || (i_exec == z80_pkg_X_LDIR)) || (i_exec == z80_pkg_X_LDDR) ? i_mem_wr_data : i_dat))))));
					if (i_tstate >= 2'd1) begin
						o_mreq_n = 1'b0;
						o_wr_n = 1'b0;
					end
				end
				z80_pkg_S_STACK_WR1: begin
					if ((i_exec == z80_pkg_X_LD_MEM_NN_A) && (i_ir == 8'h22)) begin
						o_adr = {i_op_hi, i_op_lo};
						o_dat = i_hl[7:0];
					end
					else if (((i_exec == z80_pkg_X_LD_MEM_NN_RR) || (i_exec == z80_pkg_X_LD_MEM_NN_IX)) || (i_exec == z80_pkg_X_LD_MEM_NN_IY)) begin
						o_adr = {i_op_hi, i_op_lo};
						o_dat = i_push_data[7:0];
					end
					else begin
						o_adr = i_sp - 16'd1;
						o_dat = i_push_data[15:8];
					end
					if (i_tstate >= 2'd1) begin
						o_mreq_n = 1'b0;
						o_wr_n = 1'b0;
					end
				end
				z80_pkg_S_STACK_WR2: begin
					if ((i_exec == z80_pkg_X_LD_MEM_NN_A) && (i_ir == 8'h22)) begin
						o_adr = {i_op_hi, i_op_lo} + 16'd1;
						o_dat = i_hl[15:8];
					end
					else if (((i_exec == z80_pkg_X_LD_MEM_NN_RR) || (i_exec == z80_pkg_X_LD_MEM_NN_IX)) || (i_exec == z80_pkg_X_LD_MEM_NN_IY)) begin
						o_adr = {i_op_hi, i_op_lo} + 16'd1;
						o_dat = i_push_data[15:8];
					end
					else begin
						o_adr = i_sp - 16'd2;
						o_dat = i_push_data[7:0];
					end
					if (i_tstate >= 2'd1) begin
						o_mreq_n = 1'b0;
						o_wr_n = 1'b0;
					end
				end
				z80_pkg_S_STACK_RD1: begin
					o_adr = i_sp;
					if (i_tstate >= 2'd1) begin
						o_mreq_n = 1'b0;
						o_rd_n = 1'b0;
					end
				end
				z80_pkg_S_STACK_RD2: begin
					if ((((i_exec == z80_pkg_X_LD_HL_MEM_NN) || (i_exec == z80_pkg_X_LD_RR_MEM_NN)) || (i_exec == z80_pkg_X_LD_IX_MEM_NN)) || (i_exec == z80_pkg_X_LD_IY_MEM_NN))
						o_adr = {i_op_hi, i_op_lo} + 16'd1;
					else
						o_adr = i_sp + 16'd1;
					if (i_tstate >= 2'd1) begin
						o_mreq_n = 1'b0;
						o_rd_n = 1'b0;
					end
				end
				z80_pkg_S_IO_RD: begin
					o_adr = (i_exec == z80_pkg_X_IN_R_C ? i_bc : i_pc);
					if (i_tstate >= 2'd1) begin
						o_iorq_n = 1'b0;
						o_rd_n = 1'b0;
					end
				end
				z80_pkg_S_IO_WR: begin
					o_adr = (i_exec == z80_pkg_X_OUT_C_R ? i_bc : {i_src_val, i_op_lo});
					o_dat = (i_exec == z80_pkg_X_OUT_C_R ? i_src_val : i_src_val);
					if (i_tstate >= 2'd1) begin
						o_iorq_n = 1'b0;
						o_wr_n = 1'b0;
					end
				end
				z80_pkg_S_HALT: begin
					o_halt_n = 1'b0;
					o_adr = i_pc;
				end
				z80_pkg_S_LDI_WB:
					;
				default:
					;
			endcase
	end
endmodule
`default_nettype wire
`default_nettype none
module z80_control_unit (
	i_state,
	i_exec,
	i_ir,
	i_prefix,
	i_pc,
	i_dat,
	i_dst_sel,
	i_src_sel,
	i_op_bytes,
	i_rrpair_sel,
	i_wait_stall,
	i_busrq_request,
	i_int_request,
	i_nmi_request,
	i_dec_exec,
	i_dec_dst_sel,
	i_dec_src_sel,
	i_dec_op_bytes,
	i_dec_next_state,
	o_state_next,
	o_exec_next,
	o_ir_next,
	o_prefix_next,
	o_pc_next,
	o_dst_sel_next,
	o_src_sel_next,
	o_op_bytes_next
);
	input wire [3:0] i_state;
	input wire [6:0] i_exec;
	input wire [7:0] i_ir;
	input wire [7:0] i_prefix;
	input wire [15:0] i_pc;
	input wire [7:0] i_dat;
	input wire [2:0] i_dst_sel;
	input wire [2:0] i_src_sel;
	input wire [1:0] i_op_bytes;
	input wire [1:0] i_rrpair_sel;
	input wire i_wait_stall;
	input wire i_busrq_request;
	input wire i_int_request;
	input wire i_nmi_request;
	input wire [6:0] i_dec_exec;
	input wire [2:0] i_dec_dst_sel;
	input wire [2:0] i_dec_src_sel;
	input wire [1:0] i_dec_op_bytes;
	input wire [3:0] i_dec_next_state;
	output reg [3:0] o_state_next;
	output reg [6:0] o_exec_next;
	output reg [7:0] o_ir_next;
	output reg [7:0] o_prefix_next;
	output reg [15:0] o_pc_next;
	output reg [2:0] o_dst_sel_next;
	output reg [2:0] o_src_sel_next;
	output reg [1:0] o_op_bytes_next;
	wire w_is_prefix_opcode;
	assign w_is_prefix_opcode = (((i_dat == 8'hdd) || (i_dat == 8'hfd)) || (i_dat == 8'hed)) || (i_dat == 8'hcb);
	localparam [3:0] z80_pkg_S_DECODE = 4'd2;
	localparam [3:0] z80_pkg_S_EXEC = 4'd3;
	localparam [3:0] z80_pkg_S_FETCH = 4'd0;
	localparam [3:0] z80_pkg_S_HALT = 4'd8;
	localparam [3:0] z80_pkg_S_IO_RD = 4'd6;
	localparam [3:0] z80_pkg_S_IO_WR = 4'd7;
	localparam [3:0] z80_pkg_S_LDI_WB = 4'd15;
	localparam [3:0] z80_pkg_S_MEM_RD = 4'd4;
	localparam [3:0] z80_pkg_S_MEM_WR = 4'd5;
	localparam [3:0] z80_pkg_S_OP_FETCH1 = 4'd9;
	localparam [3:0] z80_pkg_S_OP_FETCH2 = 4'd10;
	localparam [3:0] z80_pkg_S_PREFIX = 4'd1;
	localparam [3:0] z80_pkg_S_STACK_RD1 = 4'd13;
	localparam [3:0] z80_pkg_S_STACK_RD2 = 4'd14;
	localparam [3:0] z80_pkg_S_STACK_WR1 = 4'd11;
	localparam [3:0] z80_pkg_S_STACK_WR2 = 4'd12;
	localparam [6:0] z80_pkg_X_ADC_A_IDX_D = 7'd107;
	localparam [6:0] z80_pkg_X_ADD_A_IDX_D = 7'd106;
	localparam [6:0] z80_pkg_X_AND_IDX_D = 7'd110;
	localparam [6:0] z80_pkg_X_CALL = 6'd39;
	localparam [6:0] z80_pkg_X_CP_IDX_D = 7'd113;
	localparam [6:0] z80_pkg_X_DEC_IDX_D = 7'd105;
	localparam [6:0] z80_pkg_X_DEC_MEM_HL = 6'd27;
	localparam [6:0] z80_pkg_X_HALT = 6'd1;
	localparam [6:0] z80_pkg_X_INC_IDX_D = 7'd104;
	localparam [6:0] z80_pkg_X_INC_MEM_HL = 6'd26;
	localparam [6:0] z80_pkg_X_INT_IM1 = 7'd118;
	localparam [6:0] z80_pkg_X_INT_NMI = 7'd119;
	localparam [6:0] z80_pkg_X_IN_R_C = 7'd78;
	localparam [6:0] z80_pkg_X_LDD = 7'd75;
	localparam [6:0] z80_pkg_X_LDDR = 7'd77;
	localparam [6:0] z80_pkg_X_LDI = 7'd74;
	localparam [6:0] z80_pkg_X_LDIR = 7'd76;
	localparam [6:0] z80_pkg_X_LD_A_MEM_NN = 6'd28;
	localparam [6:0] z80_pkg_X_LD_HL_MEM_NN = 7'd64;
	localparam [6:0] z80_pkg_X_LD_IDX_D_IMM8 = 7'd103;
	localparam [6:0] z80_pkg_X_LD_IDX_D_R = 7'd102;
	localparam [6:0] z80_pkg_X_LD_IX_MEM_NN = 7'd83;
	localparam [6:0] z80_pkg_X_LD_IY_MEM_NN = 7'd84;
	localparam [6:0] z80_pkg_X_LD_MEM_HL_IMM8 = 6'd22;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_A = 6'd29;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_IX = 7'd85;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_IY = 7'd86;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_RR = 7'd72;
	localparam [6:0] z80_pkg_X_LD_RR_IMM16 = 6'd34;
	localparam [6:0] z80_pkg_X_LD_RR_MEM_NN = 7'd73;
	localparam [6:0] z80_pkg_X_LD_R_IDX_D = 7'd101;
	localparam [6:0] z80_pkg_X_OR_IDX_D = 7'd112;
	localparam [6:0] z80_pkg_X_OUT = 6'd55;
	localparam [6:0] z80_pkg_X_OUT_C_R = 7'd79;
	localparam [6:0] z80_pkg_X_POP_IX = 7'd97;
	localparam [6:0] z80_pkg_X_POP_IY = 7'd98;
	localparam [6:0] z80_pkg_X_POP_RR = 6'd38;
	localparam [6:0] z80_pkg_X_PUSH_IX = 7'd95;
	localparam [6:0] z80_pkg_X_PUSH_IY = 7'd96;
	localparam [6:0] z80_pkg_X_PUSH_RR = 6'd37;
	localparam [6:0] z80_pkg_X_RET = 6'd40;
	localparam [6:0] z80_pkg_X_RETI = 7'd116;
	localparam [6:0] z80_pkg_X_RETN = 7'd117;
	localparam [6:0] z80_pkg_X_SBC_A_IDX_D = 7'd109;
	localparam [6:0] z80_pkg_X_SUB_IDX_D = 7'd108;
	localparam [6:0] z80_pkg_X_XOR_IDX_D = 7'd111;
	always @(*) begin
		o_state_next = i_state;
		o_exec_next = i_exec;
		o_ir_next = i_ir;
		o_prefix_next = i_prefix;
		o_pc_next = i_pc;
		o_dst_sel_next = i_dst_sel;
		o_src_sel_next = i_src_sel;
		o_op_bytes_next = i_op_bytes;
		if (!i_busrq_request)
			(* full_case, parallel_case *)
			case (i_state)
				z80_pkg_S_FETCH:
					if (!i_wait_stall) begin
						if (i_nmi_request) begin
							o_exec_next = z80_pkg_X_INT_NMI;
							o_state_next = z80_pkg_S_STACK_WR1;
						end
						else if (i_int_request) begin
							o_exec_next = z80_pkg_X_INT_IM1;
							o_state_next = z80_pkg_S_STACK_WR1;
						end
						else begin
							o_ir_next = i_dat;
							o_pc_next = i_pc + 16'd1;
							if (w_is_prefix_opcode) begin
								o_prefix_next = i_dat;
								o_state_next = z80_pkg_S_PREFIX;
							end
							else begin
								o_prefix_next = 8'h00;
								o_state_next = z80_pkg_S_DECODE;
							end
						end
					end
				z80_pkg_S_PREFIX:
					if (!i_wait_stall) begin
						o_ir_next = i_dat;
						o_pc_next = i_pc + 16'd1;
						if (w_is_prefix_opcode) begin
							o_prefix_next = i_dat;
							o_state_next = z80_pkg_S_PREFIX;
						end
						else begin
							o_prefix_next = i_prefix;
							o_state_next = z80_pkg_S_DECODE;
						end
					end
				z80_pkg_S_DECODE: begin
					o_exec_next = i_dec_exec;
					o_dst_sel_next = i_dec_dst_sel;
					o_src_sel_next = i_dec_src_sel;
					o_op_bytes_next = i_dec_op_bytes;
					o_prefix_next = 8'h00;
					o_state_next = i_dec_next_state;
				end
				z80_pkg_S_EXEC: begin
					if (i_exec == z80_pkg_X_HALT)
						o_state_next = z80_pkg_S_HALT;
					else if ((((i_exec == z80_pkg_X_PUSH_RR) || (i_exec == z80_pkg_X_CALL)) || (i_exec == z80_pkg_X_PUSH_IX)) || (i_exec == z80_pkg_X_PUSH_IY))
						o_state_next = z80_pkg_S_STACK_WR1;
					else if ((((((i_exec == z80_pkg_X_POP_RR) || (i_exec == z80_pkg_X_RET)) || (i_exec == z80_pkg_X_RETI)) || (i_exec == z80_pkg_X_RETN)) || (i_exec == z80_pkg_X_POP_IX)) || (i_exec == z80_pkg_X_POP_IY))
						o_state_next = z80_pkg_S_STACK_RD1;
					else if ((((i_exec == z80_pkg_X_LDI) || (i_exec == z80_pkg_X_LDD)) || (i_exec == z80_pkg_X_LDIR)) || (i_exec == z80_pkg_X_LDDR))
						o_state_next = z80_pkg_S_MEM_RD;
					else if (i_exec == z80_pkg_X_IN_R_C)
						o_state_next = z80_pkg_S_IO_RD;
					else if ((i_exec == z80_pkg_X_OUT_C_R) || (i_exec == z80_pkg_X_OUT))
						o_state_next = z80_pkg_S_IO_WR;
					else
						o_state_next = z80_pkg_S_FETCH;
					o_prefix_next = 8'h00;
				end
				z80_pkg_S_OP_FETCH1:
					if (!i_wait_stall) begin
						o_pc_next = i_pc + 16'd1;
						if (i_op_bytes == 2'd2)
							o_state_next = z80_pkg_S_OP_FETCH2;
						else if (i_exec == z80_pkg_X_LD_MEM_HL_IMM8)
							o_state_next = z80_pkg_S_MEM_WR;
						else if (((((((((((i_exec == z80_pkg_X_LD_R_IDX_D) || (i_exec == z80_pkg_X_INC_IDX_D)) || (i_exec == z80_pkg_X_DEC_IDX_D)) || (i_exec == z80_pkg_X_ADD_A_IDX_D)) || (i_exec == z80_pkg_X_ADC_A_IDX_D)) || (i_exec == z80_pkg_X_SUB_IDX_D)) || (i_exec == z80_pkg_X_SBC_A_IDX_D)) || (i_exec == z80_pkg_X_AND_IDX_D)) || (i_exec == z80_pkg_X_XOR_IDX_D)) || (i_exec == z80_pkg_X_OR_IDX_D)) || (i_exec == z80_pkg_X_CP_IDX_D))
							o_state_next = z80_pkg_S_MEM_RD;
						else if (i_exec == z80_pkg_X_LD_IDX_D_R)
							o_state_next = z80_pkg_S_MEM_WR;
						else
							o_state_next = z80_pkg_S_EXEC;
					end
				z80_pkg_S_OP_FETCH2:
					if (!i_wait_stall) begin
						o_pc_next = i_pc + 16'd1;
						if (((i_exec == z80_pkg_X_LD_A_MEM_NN) || (i_exec == z80_pkg_X_LD_HL_MEM_NN)) || (i_exec == z80_pkg_X_LD_RR_MEM_NN))
							o_state_next = z80_pkg_S_MEM_RD;
						else if (i_exec == z80_pkg_X_LD_MEM_NN_A) begin
							if (i_ir == 8'h22)
								o_state_next = z80_pkg_S_STACK_WR1;
							else
								o_state_next = z80_pkg_S_MEM_WR;
						end
						else if (((i_exec == z80_pkg_X_LD_MEM_NN_RR) || (i_exec == z80_pkg_X_LD_MEM_NN_IX)) || (i_exec == z80_pkg_X_LD_MEM_NN_IY))
							o_state_next = z80_pkg_S_STACK_WR1;
						else if (i_exec == z80_pkg_X_LD_IDX_D_IMM8)
							o_state_next = z80_pkg_S_MEM_WR;
						else if ((i_exec == z80_pkg_X_LD_IX_MEM_NN) || (i_exec == z80_pkg_X_LD_IY_MEM_NN))
							o_state_next = z80_pkg_S_MEM_RD;
						else if ((i_exec == z80_pkg_X_LD_RR_IMM16) || (i_exec == z80_pkg_X_CALL))
							o_state_next = z80_pkg_S_EXEC;
						else
							o_state_next = z80_pkg_S_EXEC;
					end
				z80_pkg_S_MEM_RD:
					if (!i_wait_stall) begin
						if ((((i_exec == z80_pkg_X_LD_HL_MEM_NN) || (i_exec == z80_pkg_X_LD_RR_MEM_NN)) || (i_exec == z80_pkg_X_LD_IX_MEM_NN)) || (i_exec == z80_pkg_X_LD_IY_MEM_NN))
							o_state_next = z80_pkg_S_STACK_RD2;
						else if ((((((((i_exec == z80_pkg_X_INC_MEM_HL) || (i_exec == z80_pkg_X_DEC_MEM_HL)) || (i_exec == z80_pkg_X_INC_IDX_D)) || (i_exec == z80_pkg_X_DEC_IDX_D)) || (i_exec == z80_pkg_X_LDI)) || (i_exec == z80_pkg_X_LDD)) || (i_exec == z80_pkg_X_LDIR)) || (i_exec == z80_pkg_X_LDDR))
							o_state_next = z80_pkg_S_MEM_WR;
						else
							o_state_next = z80_pkg_S_FETCH;
					end
				z80_pkg_S_MEM_WR:
					if (!i_wait_stall) begin
						if ((((i_exec == z80_pkg_X_LDI) || (i_exec == z80_pkg_X_LDD)) || (i_exec == z80_pkg_X_LDIR)) || (i_exec == z80_pkg_X_LDDR))
							o_state_next = z80_pkg_S_LDI_WB;
						else
							o_state_next = z80_pkg_S_FETCH;
					end
				z80_pkg_S_LDI_WB:
					if (!i_wait_stall)
						o_state_next = z80_pkg_S_FETCH;
				z80_pkg_S_IO_RD:
					if (!i_wait_stall)
						o_state_next = z80_pkg_S_FETCH;
				z80_pkg_S_IO_WR:
					if (!i_wait_stall)
						o_state_next = z80_pkg_S_FETCH;
				z80_pkg_S_STACK_WR1:
					if (!i_wait_stall)
						o_state_next = z80_pkg_S_STACK_WR2;
				z80_pkg_S_STACK_WR2:
					if (!i_wait_stall) begin
						o_state_next = z80_pkg_S_FETCH;
						o_prefix_next = 8'h00;
					end
				z80_pkg_S_STACK_RD1:
					if (!i_wait_stall)
						o_state_next = z80_pkg_S_STACK_RD2;
				z80_pkg_S_STACK_RD2:
					if (!i_wait_stall)
						o_state_next = z80_pkg_S_FETCH;
				z80_pkg_S_HALT:
					if (i_nmi_request || i_int_request) begin
						o_prefix_next = 8'h00;
						o_state_next = z80_pkg_S_FETCH;
					end
				default: o_state_next = z80_pkg_S_FETCH;
			endcase
	end
endmodule
`default_nettype wire
`default_nettype none
module z80_instruction_decode (
	i_opcode,
	i_prefix,
	o_exec,
	o_dst_sel,
	o_src_sel,
	o_op_bytes,
	o_next_state,
	o_rrpair_sel
);
	input wire [7:0] i_opcode;
	input wire [7:0] i_prefix;
	output reg [6:0] o_exec;
	output reg [2:0] o_dst_sel;
	output reg [2:0] o_src_sel;
	output reg [1:0] o_op_bytes;
	output reg [3:0] o_next_state;
	output reg [1:0] o_rrpair_sel;
	wire w_is_prefix_opcode;
	assign w_is_prefix_opcode = (((i_opcode == 8'hdd) || (i_opcode == 8'hfd)) || (i_opcode == 8'hed)) || (i_opcode == 8'hcb);
	localparam [2:0] z80_pkg_REG_A = 3'd7;
	localparam [2:0] z80_pkg_REG_B = 3'd0;
	localparam [2:0] z80_pkg_REG_C = 3'd1;
	localparam [2:0] z80_pkg_REG_D = 3'd2;
	localparam [2:0] z80_pkg_REG_E = 3'd3;
	localparam [2:0] z80_pkg_REG_H = 3'd4;
	localparam [2:0] z80_pkg_REG_L = 3'd5;
	localparam [1:0] z80_pkg_RRPAIR_BC = 2'd0;
	localparam [1:0] z80_pkg_RRPAIR_DE = 2'd1;
	localparam [1:0] z80_pkg_RRPAIR_HL = 2'd2;
	localparam [1:0] z80_pkg_RRPAIR_SP = 2'd3;
	localparam [3:0] z80_pkg_S_EXEC = 4'd3;
	localparam [3:0] z80_pkg_S_MEM_RD = 4'd4;
	localparam [3:0] z80_pkg_S_MEM_WR = 4'd5;
	localparam [3:0] z80_pkg_S_OP_FETCH1 = 4'd9;
	localparam [3:0] z80_pkg_S_PREFIX = 4'd1;
	localparam [6:0] z80_pkg_X_ADC_A_IDX_D = 7'd107;
	localparam [6:0] z80_pkg_X_ADC_HL_RR = 7'd70;
	localparam [6:0] z80_pkg_X_ADD_A_IDX_D = 7'd106;
	localparam [6:0] z80_pkg_X_ADD_A_IMM8 = 6'd16;
	localparam [6:0] z80_pkg_X_ADD_A_R = 6'd4;
	localparam [6:0] z80_pkg_X_ADD_HL_RR = 6'd36;
	localparam [6:0] z80_pkg_X_ADD_IX_RR = 7'd91;
	localparam [6:0] z80_pkg_X_ADD_IY_RR = 7'd92;
	localparam [6:0] z80_pkg_X_AND_IDX_D = 7'd110;
	localparam [6:0] z80_pkg_X_AND_IMM8 = 6'd18;
	localparam [6:0] z80_pkg_X_AND_R = 6'd6;
	localparam [6:0] z80_pkg_X_BIT = 6'd48;
	localparam [6:0] z80_pkg_X_CALL = 6'd39;
	localparam [6:0] z80_pkg_X_CP_IDX_D = 7'd113;
	localparam [6:0] z80_pkg_X_CP_IMM8 = 6'd21;
	localparam [6:0] z80_pkg_X_CP_R = 6'd9;
	localparam [6:0] z80_pkg_X_DEC_IDX_D = 7'd105;
	localparam [6:0] z80_pkg_X_DEC_IX = 7'd89;
	localparam [6:0] z80_pkg_X_DEC_IY = 7'd90;
	localparam [6:0] z80_pkg_X_DEC_MEM_HL = 6'd27;
	localparam [6:0] z80_pkg_X_DEC_R = 6'd11;
	localparam [6:0] z80_pkg_X_DEC_RR = 6'd33;
	localparam [6:0] z80_pkg_X_DI = 7'd115;
	localparam [6:0] z80_pkg_X_DJNZ = 6'd31;
	localparam [6:0] z80_pkg_X_EI = 7'd114;
	localparam [6:0] z80_pkg_X_EXX = 6'd52;
	localparam [6:0] z80_pkg_X_EX_DE_HL = 6'd51;
	localparam [6:0] z80_pkg_X_HALT = 6'd1;
	localparam [6:0] z80_pkg_X_IM = 7'd80;
	localparam [6:0] z80_pkg_X_INC_IDX_D = 7'd104;
	localparam [6:0] z80_pkg_X_INC_IX = 7'd87;
	localparam [6:0] z80_pkg_X_INC_IY = 7'd88;
	localparam [6:0] z80_pkg_X_INC_MEM_HL = 6'd26;
	localparam [6:0] z80_pkg_X_INC_R = 6'd10;
	localparam [6:0] z80_pkg_X_INC_RR = 6'd32;
	localparam [6:0] z80_pkg_X_IN_R_C = 7'd78;
	localparam [6:0] z80_pkg_X_JP = 6'd12;
	localparam [6:0] z80_pkg_X_JP_CC = 6'd23;
	localparam [6:0] z80_pkg_X_JP_HL = 6'd30;
	localparam [6:0] z80_pkg_X_JP_IX = 7'd99;
	localparam [6:0] z80_pkg_X_JP_IY = 7'd100;
	localparam [6:0] z80_pkg_X_JR = 6'd13;
	localparam [6:0] z80_pkg_X_JR_CC = 6'd24;
	localparam [6:0] z80_pkg_X_LDD = 7'd75;
	localparam [6:0] z80_pkg_X_LDDR = 7'd77;
	localparam [6:0] z80_pkg_X_LDI = 7'd74;
	localparam [6:0] z80_pkg_X_LDIR = 7'd76;
	localparam [6:0] z80_pkg_X_LD_A_I = 7'd68;
	localparam [6:0] z80_pkg_X_LD_A_MEM_NN = 6'd28;
	localparam [6:0] z80_pkg_X_LD_A_R = 7'd69;
	localparam [6:0] z80_pkg_X_LD_HL_MEM_NN = 7'd64;
	localparam [6:0] z80_pkg_X_LD_IDX_D_IMM8 = 7'd103;
	localparam [6:0] z80_pkg_X_LD_IDX_D_R = 7'd102;
	localparam [6:0] z80_pkg_X_LD_IX_IMM16 = 7'd81;
	localparam [6:0] z80_pkg_X_LD_IX_MEM_NN = 7'd83;
	localparam [6:0] z80_pkg_X_LD_IY_IMM16 = 7'd82;
	localparam [6:0] z80_pkg_X_LD_IY_MEM_NN = 7'd84;
	localparam [6:0] z80_pkg_X_LD_I_A = 7'd66;
	localparam [6:0] z80_pkg_X_LD_MEM_HL_A = 6'd15;
	localparam [6:0] z80_pkg_X_LD_MEM_HL_IMM8 = 6'd22;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_A = 6'd29;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_IX = 7'd85;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_IY = 7'd86;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_RR = 7'd72;
	localparam [6:0] z80_pkg_X_LD_RR_IMM16 = 6'd34;
	localparam [6:0] z80_pkg_X_LD_RR_MEM_NN = 7'd73;
	localparam [6:0] z80_pkg_X_LD_R_A = 7'd67;
	localparam [6:0] z80_pkg_X_LD_R_IDX_D = 7'd101;
	localparam [6:0] z80_pkg_X_LD_R_IMM8 = 6'd3;
	localparam [6:0] z80_pkg_X_LD_R_MEM_HL = 6'd25;
	localparam [6:0] z80_pkg_X_LD_R_R = 6'd2;
	localparam [6:0] z80_pkg_X_LD_SP_HL = 6'd35;
	localparam [6:0] z80_pkg_X_LD_SP_IX = 7'd93;
	localparam [6:0] z80_pkg_X_LD_SP_IY = 7'd94;
	localparam [6:0] z80_pkg_X_NEG = 7'd65;
	localparam [6:0] z80_pkg_X_NOP = 6'd0;
	localparam [6:0] z80_pkg_X_OR_IDX_D = 7'd112;
	localparam [6:0] z80_pkg_X_OR_IMM8 = 6'd20;
	localparam [6:0] z80_pkg_X_OR_R = 6'd8;
	localparam [6:0] z80_pkg_X_OUT = 6'd55;
	localparam [6:0] z80_pkg_X_OUT_C_R = 7'd79;
	localparam [6:0] z80_pkg_X_POP_IX = 7'd97;
	localparam [6:0] z80_pkg_X_POP_IY = 7'd98;
	localparam [6:0] z80_pkg_X_POP_RR = 6'd38;
	localparam [6:0] z80_pkg_X_PUSH_IX = 7'd95;
	localparam [6:0] z80_pkg_X_PUSH_IY = 7'd96;
	localparam [6:0] z80_pkg_X_PUSH_RR = 6'd37;
	localparam [6:0] z80_pkg_X_RES = 6'd50;
	localparam [6:0] z80_pkg_X_RET = 6'd40;
	localparam [6:0] z80_pkg_X_RETI = 7'd116;
	localparam [6:0] z80_pkg_X_RETN = 7'd117;
	localparam [6:0] z80_pkg_X_RLA = 6'd43;
	localparam [6:0] z80_pkg_X_RLCA = 6'd41;
	localparam [6:0] z80_pkg_X_RLC_R = 6'd56;
	localparam [6:0] z80_pkg_X_RL_R = 6'd58;
	localparam [6:0] z80_pkg_X_RRA = 6'd44;
	localparam [6:0] z80_pkg_X_RRCA = 6'd42;
	localparam [6:0] z80_pkg_X_RRC_R = 6'd57;
	localparam [6:0] z80_pkg_X_RR_R = 6'd59;
	localparam [6:0] z80_pkg_X_RST = 6'd53;
	localparam [6:0] z80_pkg_X_SBC_A_IDX_D = 7'd109;
	localparam [6:0] z80_pkg_X_SBC_HL_RR = 7'd71;
	localparam [6:0] z80_pkg_X_SET = 6'd49;
	localparam [6:0] z80_pkg_X_SLA_R = 6'd60;
	localparam [6:0] z80_pkg_X_SRA_R = 6'd61;
	localparam [6:0] z80_pkg_X_SRL_R = 6'd62;
	localparam [6:0] z80_pkg_X_SUB_IDX_D = 7'd108;
	localparam [6:0] z80_pkg_X_SUB_IMM8 = 6'd17;
	localparam [6:0] z80_pkg_X_SUB_R = 6'd5;
	localparam [6:0] z80_pkg_X_XOR_IDX_D = 7'd111;
	localparam [6:0] z80_pkg_X_XOR_IMM8 = 6'd19;
	localparam [6:0] z80_pkg_X_XOR_R = 6'd7;
	always @(*) begin
		o_exec = z80_pkg_X_NOP;
		o_op_bytes = 2'd0;
		o_dst_sel = i_opcode[5:3];
		o_src_sel = i_opcode[2:0];
		o_next_state = z80_pkg_S_EXEC;
		o_rrpair_sel = i_opcode[5:4];
		if (w_is_prefix_opcode)
			o_next_state = z80_pkg_S_PREFIX;
		else if (i_opcode == 8'h00) begin
			o_exec = z80_pkg_X_NOP;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'h76)
			o_exec = z80_pkg_X_HALT;
		else if (i_opcode == 8'h2a) begin
			o_exec = z80_pkg_X_LD_HL_MEM_NN;
			o_rrpair_sel = z80_pkg_RRPAIR_HL;
			o_op_bytes = 2'd2;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if ((((i_opcode[7:6] == 2'b01) && (i_opcode != 8'h76)) && (i_opcode[5:3] != 3'd6)) && (i_opcode[2:0] != 3'd6)) begin
			o_exec = z80_pkg_X_LD_R_R;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (((((((i_opcode == 8'h3e) || (i_opcode == 8'h06)) || (i_opcode == 8'h0e)) || (i_opcode == 8'h16)) || (i_opcode == 8'h1e)) || (i_opcode == 8'h26)) || (i_opcode == 8'h2e)) begin
			o_exec = z80_pkg_X_LD_R_IMM8;
			o_op_bytes = 2'd1;
			o_dst_sel = i_opcode[5:3];
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (((i_opcode >= 8'h80) && (i_opcode <= 8'h87)) && (i_opcode[2:0] != 3'd6)) begin
			o_exec = z80_pkg_X_ADD_A_R;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'h86) begin
			o_exec = z80_pkg_X_ADD_A_R;
			o_src_sel = 3'd6;
			o_next_state = z80_pkg_S_MEM_RD;
		end
		else if (((i_opcode >= 8'h90) && (i_opcode <= 8'h97)) && (i_opcode[2:0] != 3'd6)) begin
			o_exec = z80_pkg_X_SUB_R;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'h96) begin
			o_exec = z80_pkg_X_SUB_R;
			o_src_sel = 3'd6;
			o_next_state = z80_pkg_S_MEM_RD;
		end
		else if (((i_opcode >= 8'ha0) && (i_opcode <= 8'ha7)) && (i_opcode[2:0] != 3'd6)) begin
			o_exec = z80_pkg_X_AND_R;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'ha6) begin
			o_exec = z80_pkg_X_AND_R;
			o_src_sel = 3'd6;
			o_next_state = z80_pkg_S_MEM_RD;
		end
		else if (((i_opcode >= 8'ha8) && (i_opcode <= 8'haf)) && (i_opcode[2:0] != 3'd6)) begin
			o_exec = z80_pkg_X_XOR_R;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'hae) begin
			o_exec = z80_pkg_X_XOR_R;
			o_src_sel = 3'd6;
			o_next_state = z80_pkg_S_MEM_RD;
		end
		else if (((i_opcode >= 8'hb0) && (i_opcode <= 8'hb7)) && (i_opcode[2:0] != 3'd6)) begin
			o_exec = z80_pkg_X_OR_R;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'hb6) begin
			o_exec = z80_pkg_X_OR_R;
			o_src_sel = 3'd6;
			o_next_state = z80_pkg_S_MEM_RD;
		end
		else if (((i_opcode >= 8'hb8) && (i_opcode <= 8'hbf)) && (i_opcode[2:0] != 3'd6)) begin
			o_exec = z80_pkg_X_CP_R;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'hbe) begin
			o_exec = z80_pkg_X_CP_R;
			o_src_sel = 3'd6;
			o_next_state = z80_pkg_S_MEM_RD;
		end
		else if (((((((i_opcode == 8'h04) || (i_opcode == 8'h0c)) || (i_opcode == 8'h14)) || (i_opcode == 8'h1c)) || (i_opcode == 8'h24)) || (i_opcode == 8'h2c)) || (i_opcode == 8'h3c)) begin
			o_exec = z80_pkg_X_INC_R;
			o_dst_sel = i_opcode[5:3];
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'h34) begin
			o_exec = z80_pkg_X_INC_MEM_HL;
			o_next_state = z80_pkg_S_MEM_RD;
		end
		else if (((((((i_opcode == 8'h05) || (i_opcode == 8'h0d)) || (i_opcode == 8'h15)) || (i_opcode == 8'h1d)) || (i_opcode == 8'h25)) || (i_opcode == 8'h2d)) || (i_opcode == 8'h3d)) begin
			o_exec = z80_pkg_X_DEC_R;
			o_dst_sel = i_opcode[5:3];
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'h35) begin
			o_exec = z80_pkg_X_DEC_MEM_HL;
			o_next_state = z80_pkg_S_MEM_RD;
		end
		else if (i_opcode == 8'hc3) begin
			o_exec = z80_pkg_X_JP;
			o_op_bytes = 2'd2;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (i_opcode == 8'he9) begin
			o_exec = z80_pkg_X_JP_HL;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'h18) begin
			o_exec = z80_pkg_X_JR;
			o_op_bytes = 2'd1;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (i_opcode == 8'h10) begin
			o_exec = z80_pkg_X_DJNZ;
			o_op_bytes = 2'd1;
			o_src_sel = z80_pkg_REG_B;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if ((((i_opcode == 8'h20) || (i_opcode == 8'h28)) || (i_opcode == 8'h30)) || (i_opcode == 8'h38)) begin
			o_exec = z80_pkg_X_JR_CC;
			o_op_bytes = 2'd1;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if ((((((((i_opcode == 8'hc2) || (i_opcode == 8'hca)) || (i_opcode == 8'hd2)) || (i_opcode == 8'hda)) || (i_opcode == 8'he2)) || (i_opcode == 8'hea)) || (i_opcode == 8'hf2)) || (i_opcode == 8'hfa)) begin
			o_exec = z80_pkg_X_JP_CC;
			o_op_bytes = 2'd2;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (i_opcode == 8'hc6) begin
			o_exec = z80_pkg_X_ADD_A_IMM8;
			o_op_bytes = 2'd1;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (i_opcode == 8'hd3) begin
			o_exec = z80_pkg_X_OUT;
			o_src_sel = z80_pkg_REG_A;
			o_op_bytes = 2'd1;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (i_opcode == 8'hd6) begin
			o_exec = z80_pkg_X_SUB_IMM8;
			o_op_bytes = 2'd1;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (i_opcode == 8'he6) begin
			o_exec = z80_pkg_X_AND_IMM8;
			o_op_bytes = 2'd1;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (i_opcode == 8'hee) begin
			o_exec = z80_pkg_X_XOR_IMM8;
			o_op_bytes = 2'd1;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (i_opcode == 8'hf6) begin
			o_exec = z80_pkg_X_OR_IMM8;
			o_op_bytes = 2'd1;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (i_opcode == 8'hfe) begin
			o_exec = z80_pkg_X_CP_IMM8;
			o_op_bytes = 2'd1;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (i_opcode == 8'h36) begin
			o_exec = z80_pkg_X_LD_MEM_HL_IMM8;
			o_op_bytes = 2'd1;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (i_opcode == 8'h3a) begin
			o_exec = z80_pkg_X_LD_A_MEM_NN;
			o_op_bytes = 2'd2;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (i_opcode == 8'h32) begin
			o_exec = z80_pkg_X_LD_MEM_NN_A;
			o_src_sel = z80_pkg_REG_A;
			o_op_bytes = 2'd2;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (i_opcode == 8'h22) begin
			o_exec = z80_pkg_X_LD_MEM_NN_A;
			o_rrpair_sel = z80_pkg_RRPAIR_HL;
			o_op_bytes = 2'd2;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (((((((i_opcode == 8'h46) || (i_opcode == 8'h4e)) || (i_opcode == 8'h56)) || (i_opcode == 8'h5e)) || (i_opcode == 8'h66)) || (i_opcode == 8'h6e)) || (i_opcode == 8'h7e)) begin
			o_exec = z80_pkg_X_LD_R_MEM_HL;
			o_dst_sel = i_opcode[5:3];
			o_next_state = z80_pkg_S_MEM_RD;
		end
		else if (((i_opcode >= 8'h70) && (i_opcode <= 8'h75)) || (i_opcode == 8'h77)) begin
			o_exec = z80_pkg_X_LD_MEM_HL_A;
			o_src_sel = i_opcode[2:0];
			o_next_state = z80_pkg_S_MEM_WR;
		end
		else if ((((i_opcode == 8'h03) || (i_opcode == 8'h13)) || (i_opcode == 8'h23)) || (i_opcode == 8'h33)) begin
			o_exec = z80_pkg_X_INC_RR;
			o_rrpair_sel = i_opcode[5:4];
			o_next_state = z80_pkg_S_EXEC;
		end
		else if ((((i_opcode == 8'h0b) || (i_opcode == 8'h1b)) || (i_opcode == 8'h2b)) || (i_opcode == 8'h3b)) begin
			o_exec = z80_pkg_X_DEC_RR;
			o_rrpair_sel = i_opcode[5:4];
			o_next_state = z80_pkg_S_EXEC;
		end
		else if ((((i_opcode == 8'h01) || (i_opcode == 8'h11)) || (i_opcode == 8'h21)) || (i_opcode == 8'h31)) begin
			o_exec = z80_pkg_X_LD_RR_IMM16;
			o_rrpair_sel = i_opcode[5:4];
			o_op_bytes = 2'd2;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (i_opcode == 8'hf9) begin
			o_exec = z80_pkg_X_LD_SP_HL;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if ((((i_opcode == 8'h09) || (i_opcode == 8'h19)) || (i_opcode == 8'h29)) || (i_opcode == 8'h39)) begin
			o_exec = z80_pkg_X_ADD_HL_RR;
			o_rrpair_sel = i_opcode[5:4];
			o_next_state = z80_pkg_S_EXEC;
		end
		else if ((((i_opcode == 8'hc5) || (i_opcode == 8'hd5)) || (i_opcode == 8'he5)) || (i_opcode == 8'hf5)) begin
			o_exec = z80_pkg_X_PUSH_RR;
			o_rrpair_sel = i_opcode[5:4];
			o_next_state = z80_pkg_S_EXEC;
		end
		else if ((((i_opcode == 8'hc1) || (i_opcode == 8'hd1)) || (i_opcode == 8'he1)) || (i_opcode == 8'hf1)) begin
			o_exec = z80_pkg_X_POP_RR;
			o_rrpair_sel = i_opcode[5:4];
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'hcd) begin
			o_exec = z80_pkg_X_CALL;
			o_op_bytes = 2'd2;
			o_next_state = z80_pkg_S_OP_FETCH1;
		end
		else if (i_opcode == 8'hc9) begin
			o_exec = z80_pkg_X_RET;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'h07) begin
			o_exec = z80_pkg_X_RLCA;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'h0f) begin
			o_exec = z80_pkg_X_RRCA;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'h17) begin
			o_exec = z80_pkg_X_RLA;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'h1f) begin
			o_exec = z80_pkg_X_RRA;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'heb) begin
			o_exec = z80_pkg_X_EX_DE_HL;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'hd9) begin
			o_exec = z80_pkg_X_EXX;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'hfb) begin
			o_exec = z80_pkg_X_EI;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if (i_opcode == 8'hf3) begin
			o_exec = z80_pkg_X_DI;
			o_next_state = z80_pkg_S_EXEC;
		end
		else if ((((((((i_opcode == 8'hc7) || (i_opcode == 8'hcf)) || (i_opcode == 8'hd7)) || (i_opcode == 8'hdf)) || (i_opcode == 8'he7)) || (i_opcode == 8'hef)) || (i_opcode == 8'hf7)) || (i_opcode == 8'hff)) begin
			o_exec = z80_pkg_X_RST;
			o_op_bytes = 2'd0;
			o_next_state = z80_pkg_S_EXEC;
		end
		if ((((i_prefix == 8'hcb) || (i_prefix == 8'hed)) || (i_prefix == 8'hdd)) || (i_prefix == 8'hfd)) begin
			if ((i_prefix == 8'hcb) && !w_is_prefix_opcode) begin
				o_dst_sel = i_opcode[2:0];
				case (i_opcode[7:6])
					2'b00: begin
						case (i_opcode[5:3])
							3'b000: o_exec = z80_pkg_X_RLC_R;
							3'b001: o_exec = z80_pkg_X_RRC_R;
							3'b010: o_exec = z80_pkg_X_RL_R;
							3'b011: o_exec = z80_pkg_X_RR_R;
							3'b100: o_exec = z80_pkg_X_SLA_R;
							3'b101: o_exec = z80_pkg_X_SRA_R;
							3'b110: o_exec = z80_pkg_X_NOP;
							3'b111: o_exec = z80_pkg_X_SRL_R;
						endcase
						o_next_state = (i_opcode[2:0] == 3'd6 ? z80_pkg_S_MEM_RD : z80_pkg_S_EXEC);
					end
					2'b01: begin
						o_exec = z80_pkg_X_BIT;
						o_src_sel = i_opcode[5:3];
						o_next_state = (i_opcode[2:0] == 3'd6 ? z80_pkg_S_MEM_RD : z80_pkg_S_EXEC);
					end
					2'b10: begin
						o_exec = z80_pkg_X_RES;
						o_src_sel = i_opcode[5:3];
						o_next_state = (i_opcode[2:0] == 3'd6 ? z80_pkg_S_MEM_RD : z80_pkg_S_EXEC);
					end
					2'b11: begin
						o_exec = z80_pkg_X_SET;
						o_src_sel = i_opcode[5:3];
						o_next_state = (i_opcode[2:0] == 3'd6 ? z80_pkg_S_MEM_RD : z80_pkg_S_EXEC);
					end
				endcase
			end
			else if ((i_prefix == 8'hed) && !w_is_prefix_opcode)
				case (i_opcode)
					8'h47: begin
						o_exec = z80_pkg_X_LD_I_A;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h4f: begin
						o_exec = z80_pkg_X_LD_R_A;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h57: begin
						o_exec = z80_pkg_X_LD_A_I;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h5f: begin
						o_exec = z80_pkg_X_LD_A_R;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h44: begin
						o_exec = z80_pkg_X_NEG;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h45: begin
						o_exec = z80_pkg_X_RETN;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h4d: begin
						o_exec = z80_pkg_X_RETI;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h46: begin
						o_exec = z80_pkg_X_IM;
						o_src_sel = 3'd0;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h56: begin
						o_exec = z80_pkg_X_IM;
						o_src_sel = 3'd1;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h5e: begin
						o_exec = z80_pkg_X_IM;
						o_src_sel = 3'd2;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h4a: begin
						o_exec = z80_pkg_X_ADC_HL_RR;
						o_rrpair_sel = z80_pkg_RRPAIR_BC;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h5a: begin
						o_exec = z80_pkg_X_ADC_HL_RR;
						o_rrpair_sel = z80_pkg_RRPAIR_DE;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h6a: begin
						o_exec = z80_pkg_X_ADC_HL_RR;
						o_rrpair_sel = z80_pkg_RRPAIR_HL;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h7a: begin
						o_exec = z80_pkg_X_ADC_HL_RR;
						o_rrpair_sel = z80_pkg_RRPAIR_SP;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h42: begin
						o_exec = z80_pkg_X_SBC_HL_RR;
						o_rrpair_sel = z80_pkg_RRPAIR_BC;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h52: begin
						o_exec = z80_pkg_X_SBC_HL_RR;
						o_rrpair_sel = z80_pkg_RRPAIR_DE;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h62: begin
						o_exec = z80_pkg_X_SBC_HL_RR;
						o_rrpair_sel = z80_pkg_RRPAIR_HL;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h72: begin
						o_exec = z80_pkg_X_SBC_HL_RR;
						o_rrpair_sel = z80_pkg_RRPAIR_SP;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h43: begin
						o_exec = z80_pkg_X_LD_MEM_NN_RR;
						o_rrpair_sel = z80_pkg_RRPAIR_BC;
						o_op_bytes = 2'd2;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h53: begin
						o_exec = z80_pkg_X_LD_MEM_NN_RR;
						o_rrpair_sel = z80_pkg_RRPAIR_DE;
						o_op_bytes = 2'd2;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h63: begin
						o_exec = z80_pkg_X_LD_MEM_NN_RR;
						o_rrpair_sel = z80_pkg_RRPAIR_HL;
						o_op_bytes = 2'd2;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h73: begin
						o_exec = z80_pkg_X_LD_MEM_NN_RR;
						o_rrpair_sel = z80_pkg_RRPAIR_SP;
						o_op_bytes = 2'd2;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h4b: begin
						o_exec = z80_pkg_X_LD_RR_MEM_NN;
						o_rrpair_sel = z80_pkg_RRPAIR_BC;
						o_op_bytes = 2'd2;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h5b: begin
						o_exec = z80_pkg_X_LD_RR_MEM_NN;
						o_rrpair_sel = z80_pkg_RRPAIR_DE;
						o_op_bytes = 2'd2;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h6b: begin
						o_exec = z80_pkg_X_LD_RR_MEM_NN;
						o_rrpair_sel = z80_pkg_RRPAIR_HL;
						o_op_bytes = 2'd2;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h7b: begin
						o_exec = z80_pkg_X_LD_RR_MEM_NN;
						o_rrpair_sel = z80_pkg_RRPAIR_SP;
						o_op_bytes = 2'd2;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'ha0: begin
						o_exec = z80_pkg_X_LDI;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'ha8: begin
						o_exec = z80_pkg_X_LDD;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'hb0: begin
						o_exec = z80_pkg_X_LDIR;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'hb8: begin
						o_exec = z80_pkg_X_LDDR;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h40: begin
						o_exec = z80_pkg_X_IN_R_C;
						o_dst_sel = z80_pkg_REG_B;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h48: begin
						o_exec = z80_pkg_X_IN_R_C;
						o_dst_sel = z80_pkg_REG_C;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h50: begin
						o_exec = z80_pkg_X_IN_R_C;
						o_dst_sel = z80_pkg_REG_D;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h58: begin
						o_exec = z80_pkg_X_IN_R_C;
						o_dst_sel = z80_pkg_REG_E;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h60: begin
						o_exec = z80_pkg_X_IN_R_C;
						o_dst_sel = z80_pkg_REG_H;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h68: begin
						o_exec = z80_pkg_X_IN_R_C;
						o_dst_sel = z80_pkg_REG_L;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h78: begin
						o_exec = z80_pkg_X_IN_R_C;
						o_dst_sel = z80_pkg_REG_A;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h41: begin
						o_exec = z80_pkg_X_OUT_C_R;
						o_src_sel = z80_pkg_REG_B;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h49: begin
						o_exec = z80_pkg_X_OUT_C_R;
						o_src_sel = z80_pkg_REG_C;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h51: begin
						o_exec = z80_pkg_X_OUT_C_R;
						o_src_sel = z80_pkg_REG_D;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h59: begin
						o_exec = z80_pkg_X_OUT_C_R;
						o_src_sel = z80_pkg_REG_E;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h61: begin
						o_exec = z80_pkg_X_OUT_C_R;
						o_src_sel = z80_pkg_REG_H;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h69: begin
						o_exec = z80_pkg_X_OUT_C_R;
						o_src_sel = z80_pkg_REG_L;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h79: begin
						o_exec = z80_pkg_X_OUT_C_R;
						o_src_sel = z80_pkg_REG_A;
						o_next_state = z80_pkg_S_EXEC;
					end
					default: begin
						o_exec = z80_pkg_X_NOP;
						o_next_state = z80_pkg_S_EXEC;
					end
				endcase
			else if (((i_prefix == 8'hdd) || (i_prefix == 8'hfd)) && !w_is_prefix_opcode)
				case (i_opcode)
					8'h21: begin
						o_exec = (i_prefix == 8'hdd ? z80_pkg_X_LD_IX_IMM16 : z80_pkg_X_LD_IY_IMM16);
						o_op_bytes = 2'd2;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h22: begin
						o_exec = (i_prefix == 8'hdd ? z80_pkg_X_LD_MEM_NN_IX : z80_pkg_X_LD_MEM_NN_IY);
						o_op_bytes = 2'd2;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h23: begin
						o_exec = (i_prefix == 8'hdd ? z80_pkg_X_INC_IX : z80_pkg_X_INC_IY);
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h2a: begin
						o_exec = (i_prefix == 8'hdd ? z80_pkg_X_LD_IX_MEM_NN : z80_pkg_X_LD_IY_MEM_NN);
						o_op_bytes = 2'd2;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h2b: begin
						o_exec = (i_prefix == 8'hdd ? z80_pkg_X_DEC_IX : z80_pkg_X_DEC_IY);
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h34: begin
						o_exec = z80_pkg_X_INC_IDX_D;
						o_op_bytes = 2'd1;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h35: begin
						o_exec = z80_pkg_X_DEC_IDX_D;
						o_op_bytes = 2'd1;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h36: begin
						o_exec = z80_pkg_X_LD_IDX_D_IMM8;
						o_op_bytes = 2'd2;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h09: begin
						o_exec = (i_prefix == 8'hdd ? z80_pkg_X_ADD_IX_RR : z80_pkg_X_ADD_IY_RR);
						o_rrpair_sel = z80_pkg_RRPAIR_BC;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h19: begin
						o_exec = (i_prefix == 8'hdd ? z80_pkg_X_ADD_IX_RR : z80_pkg_X_ADD_IY_RR);
						o_rrpair_sel = z80_pkg_RRPAIR_DE;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h29: begin
						o_exec = (i_prefix == 8'hdd ? z80_pkg_X_ADD_IX_RR : z80_pkg_X_ADD_IY_RR);
						o_rrpair_sel = z80_pkg_RRPAIR_HL;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h39: begin
						o_exec = (i_prefix == 8'hdd ? z80_pkg_X_ADD_IX_RR : z80_pkg_X_ADD_IY_RR);
						o_rrpair_sel = z80_pkg_RRPAIR_SP;
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h46, 8'h4e, 8'h56, 8'h5e, 8'h66, 8'h6e, 8'h7e: begin
						o_exec = z80_pkg_X_LD_R_IDX_D;
						o_dst_sel = i_opcode[5:3];
						o_op_bytes = 2'd1;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h70, 8'h71, 8'h72, 8'h73, 8'h74, 8'h75, 8'h77: begin
						o_exec = z80_pkg_X_LD_IDX_D_R;
						o_src_sel = i_opcode[2:0];
						o_op_bytes = 2'd1;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'he5: begin
						o_exec = (i_prefix == 8'hdd ? z80_pkg_X_PUSH_IX : z80_pkg_X_PUSH_IY);
						o_next_state = z80_pkg_S_EXEC;
					end
					8'he1: begin
						o_exec = (i_prefix == 8'hdd ? z80_pkg_X_POP_IX : z80_pkg_X_POP_IY);
						o_next_state = z80_pkg_S_EXEC;
					end
					8'he9: begin
						o_exec = (i_prefix == 8'hdd ? z80_pkg_X_JP_IX : z80_pkg_X_JP_IY);
						o_next_state = z80_pkg_S_EXEC;
					end
					8'hf9: begin
						o_exec = (i_prefix == 8'hdd ? z80_pkg_X_LD_SP_IX : z80_pkg_X_LD_SP_IY);
						o_next_state = z80_pkg_S_EXEC;
					end
					8'h86: begin
						o_exec = z80_pkg_X_ADD_A_IDX_D;
						o_op_bytes = 2'd1;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h8e: begin
						o_exec = z80_pkg_X_ADC_A_IDX_D;
						o_op_bytes = 2'd1;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h96: begin
						o_exec = z80_pkg_X_SUB_IDX_D;
						o_op_bytes = 2'd1;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'h9e: begin
						o_exec = z80_pkg_X_SBC_A_IDX_D;
						o_op_bytes = 2'd1;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'ha6: begin
						o_exec = z80_pkg_X_AND_IDX_D;
						o_op_bytes = 2'd1;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'hae: begin
						o_exec = z80_pkg_X_XOR_IDX_D;
						o_op_bytes = 2'd1;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'hb6: begin
						o_exec = z80_pkg_X_OR_IDX_D;
						o_op_bytes = 2'd1;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					8'hbe: begin
						o_exec = z80_pkg_X_CP_IDX_D;
						o_op_bytes = 2'd1;
						o_next_state = z80_pkg_S_OP_FETCH1;
					end
					default: begin
						o_exec = z80_pkg_X_NOP;
						o_next_state = z80_pkg_S_EXEC;
					end
				endcase
			else if (((!w_is_prefix_opcode && (o_exec == z80_pkg_X_NOP)) && (i_opcode != 8'h00)) && (i_opcode != 8'h76)) begin
				o_exec = z80_pkg_X_NOP;
				o_next_state = z80_pkg_S_EXEC;
			end
		end
	end
endmodule
`default_nettype wire
`default_nettype none
module z80_pc_control (
	i_exec,
	i_ir,
	i_hl,
	i_ix,
	i_iy,
	i_b,
	i_f,
	i_pc,
	i_op_lo,
	i_op_hi,
	o_pc_we,
	o_pc_next
);
	input wire [6:0] i_exec;
	input wire [7:0] i_ir;
	input wire [15:0] i_hl;
	input wire [15:0] i_ix;
	input wire [15:0] i_iy;
	input wire [7:0] i_b;
	input wire [7:0] i_f;
	input wire [15:0] i_pc;
	input wire [7:0] i_op_lo;
	input wire [7:0] i_op_hi;
	output reg o_pc_we;
	output reg [15:0] o_pc_next;
	reg w_cond_true;
	always @(*) begin
		w_cond_true = 1'b0;
		case (i_ir)
			8'h20: w_cond_true = ~i_f[6];
			8'h28: w_cond_true = i_f[6];
			8'h30: w_cond_true = ~i_f[0];
			8'h38: w_cond_true = i_f[0];
			8'hc2: w_cond_true = ~i_f[6];
			8'hca: w_cond_true = i_f[6];
			8'hd2: w_cond_true = ~i_f[0];
			8'hda: w_cond_true = i_f[0];
			8'he2: w_cond_true = ~i_f[2];
			8'hea: w_cond_true = i_f[2];
			8'hf2: w_cond_true = ~i_f[7];
			8'hfa: w_cond_true = i_f[7];
			default:
				;
		endcase
	end
	localparam [6:0] z80_pkg_X_DJNZ = 6'd31;
	localparam [6:0] z80_pkg_X_JP = 6'd12;
	localparam [6:0] z80_pkg_X_JP_CC = 6'd23;
	localparam [6:0] z80_pkg_X_JP_HL = 6'd30;
	localparam [6:0] z80_pkg_X_JP_IX = 7'd99;
	localparam [6:0] z80_pkg_X_JP_IY = 7'd100;
	localparam [6:0] z80_pkg_X_JR = 6'd13;
	localparam [6:0] z80_pkg_X_JR_CC = 6'd24;
	localparam [6:0] z80_pkg_X_RST = 6'd53;
	always @(*) begin
		o_pc_we = 1'b0;
		o_pc_next = i_pc;
		case (i_exec)
			z80_pkg_X_JP: begin
				o_pc_we = 1'b1;
				o_pc_next = {i_op_hi, i_op_lo};
			end
			z80_pkg_X_JR: begin
				o_pc_we = 1'b1;
				o_pc_next = i_pc + {{8 {i_op_lo[7]}}, i_op_lo};
			end
			z80_pkg_X_DJNZ:
				if (i_b != 8'h01) begin
					o_pc_we = 1'b1;
					o_pc_next = i_pc + {{8 {i_op_lo[7]}}, i_op_lo};
				end
			z80_pkg_X_JP_HL: begin
				o_pc_we = 1'b1;
				o_pc_next = i_hl;
			end
			z80_pkg_X_JP_IX: begin
				o_pc_we = 1'b1;
				o_pc_next = i_ix;
			end
			z80_pkg_X_JP_IY: begin
				o_pc_we = 1'b1;
				o_pc_next = i_iy;
			end
			z80_pkg_X_JP_CC:
				if (w_cond_true) begin
					o_pc_we = 1'b1;
					o_pc_next = {i_op_hi, i_op_lo};
				end
			z80_pkg_X_JR_CC:
				if (w_cond_true) begin
					o_pc_we = 1'b1;
					o_pc_next = i_pc + {{8 {i_op_lo[7]}}, i_op_lo};
				end
			z80_pkg_X_RST: begin
				o_pc_we = 1'b1;
				o_pc_next = {10'b0000000000, i_ir[5:3], 3'b000};
			end
			default:
				;
		endcase
	end
endmodule
`default_nettype wire
`default_nettype none
`default_nettype wire
`default_nettype none
module z80_register_file (
	i_clk,
	i_rstn,
	i_read_sel_a,
	i_read_sel_b,
	o_read_a,
	o_read_b,
	i_we_reg,
	i_we_sel,
	i_we_data,
	i_we_a,
	i_a_data,
	i_we_f,
	i_f_data,
	i_we_i,
	i_i_data,
	i_we_r,
	i_r_data,
	i_we_sp,
	i_sp_data,
	i_we_iff1,
	i_iff1_data,
	i_we_iff2,
	i_iff2_data,
	i_we_im,
	i_im_data,
	i_we_reg2,
	i_we_sel2,
	i_we_data2,
	i_we_ix,
	i_ix_data,
	i_we_iy,
	i_iy_data,
	i_we_hl,
	i_hl_data,
	o_a,
	o_f,
	o_b,
	o_c,
	o_d,
	o_e,
	o_h,
	o_l,
	o_i,
	o_r,
	o_sp,
	o_iff1,
	o_iff2,
	o_im,
	o_ix,
	o_iy
);
	input wire i_clk;
	input wire i_rstn;
	input wire [2:0] i_read_sel_a;
	input wire [2:0] i_read_sel_b;
	output reg [7:0] o_read_a;
	output reg [7:0] o_read_b;
	input wire i_we_reg;
	input wire [2:0] i_we_sel;
	input wire [7:0] i_we_data;
	input wire i_we_a;
	input wire [7:0] i_a_data;
	input wire i_we_f;
	input wire [7:0] i_f_data;
	input wire i_we_i;
	input wire [7:0] i_i_data;
	input wire i_we_r;
	input wire [7:0] i_r_data;
	input wire i_we_sp;
	input wire [15:0] i_sp_data;
	input wire i_we_iff1;
	input wire i_iff1_data;
	input wire i_we_iff2;
	input wire i_iff2_data;
	input wire i_we_im;
	input wire [1:0] i_im_data;
	input wire i_we_reg2;
	input wire [2:0] i_we_sel2;
	input wire [7:0] i_we_data2;
	input wire i_we_ix;
	input wire [15:0] i_ix_data;
	input wire i_we_iy;
	input wire [15:0] i_iy_data;
	input wire i_we_hl;
	input wire [15:0] i_hl_data;
	output wire [7:0] o_a;
	output wire [7:0] o_f;
	output wire [7:0] o_b;
	output wire [7:0] o_c;
	output wire [7:0] o_d;
	output wire [7:0] o_e;
	output wire [7:0] o_h;
	output wire [7:0] o_l;
	output wire [7:0] o_i;
	output wire [7:0] o_r;
	output wire [15:0] o_sp;
	output wire o_iff1;
	output wire o_iff2;
	output wire [1:0] o_im;
	output wire [15:0] o_ix;
	output wire [15:0] o_iy;
	reg [7:0] r_a_q;
	reg [7:0] r_f_q;
	reg [7:0] r_b_q;
	reg [7:0] r_c_q;
	reg [7:0] r_d_q;
	reg [7:0] r_e_q;
	reg [7:0] r_h_q;
	reg [7:0] r_l_q;
	reg [7:0] r_i_q;
	reg [7:0] r_r_q;
	reg [15:0] r_sp_q;
	reg r_iff1_q;
	reg r_iff2_q;
	reg [1:0] r_im_q;
	reg [15:0] r_ix_q;
	reg [15:0] r_iy_q;
	always @(*) begin
		case (i_read_sel_a)
			3'd0: o_read_a = r_b_q;
			3'd1: o_read_a = r_c_q;
			3'd2: o_read_a = r_d_q;
			3'd3: o_read_a = r_e_q;
			3'd4: o_read_a = r_h_q;
			3'd5: o_read_a = r_l_q;
			3'd7: o_read_a = r_a_q;
			default: o_read_a = 8'h00;
		endcase
		case (i_read_sel_b)
			3'd0: o_read_b = r_b_q;
			3'd1: o_read_b = r_c_q;
			3'd2: o_read_b = r_d_q;
			3'd3: o_read_b = r_e_q;
			3'd4: o_read_b = r_h_q;
			3'd5: o_read_b = r_l_q;
			3'd7: o_read_b = r_a_q;
			default: o_read_b = 8'h00;
		endcase
	end
	always @(posedge i_clk or negedge i_rstn)
		if (!i_rstn) begin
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
			r_sp_q <= 16'hffff;
			r_iff1_q <= 1'b0;
			r_iff2_q <= 1'b0;
			r_im_q <= 2'b00;
			r_ix_q <= 16'h0000;
			r_iy_q <= 16'h0000;
		end
		else begin
			if (i_we_reg)
				case (i_we_sel)
					3'd0: r_b_q <= i_we_data;
					3'd1: r_c_q <= i_we_data;
					3'd2: r_d_q <= i_we_data;
					3'd3: r_e_q <= i_we_data;
					3'd4: r_h_q <= i_we_data;
					3'd5: r_l_q <= i_we_data;
					3'd7: r_a_q <= i_we_data;
					default:
						;
				endcase
			if (i_we_reg2)
				case (i_we_sel2)
					3'd0: r_b_q <= i_we_data2;
					3'd1: r_c_q <= i_we_data2;
					3'd2: r_d_q <= i_we_data2;
					3'd3: r_e_q <= i_we_data2;
					3'd4: r_h_q <= i_we_data2;
					3'd5: r_l_q <= i_we_data2;
					3'd7: r_a_q <= i_we_data2;
					default:
						;
				endcase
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
endmodule
`default_nettype wire
`default_nettype none
module z80_writeback_unit (
	i_state,
	i_exec,
	i_dst_sel,
	i_src_sel,
	i_rrpair_sel,
	i_src_val,
	i_op_lo,
	i_op_hi,
	i_ld_lo,
	i_mem_lo,
	i_alu_result,
	i_alu_result_16,
	i_alu_flags,
	i_alu_write_a,
	i_alu_write_flags,
	i_alu_write_16,
	i_wait_stall,
	i_dat,
	i_a_q,
	i_f_q,
	i_i_q,
	i_r_q,
	i_sp_q,
	i_hl_q,
	i_de_q,
	i_bc_q,
	i_ix_q,
	i_iy_q,
	i_iff1_q,
	i_iff2_q,
	i_im_q,
	o_rf_we_reg,
	o_rf_we_sel,
	o_rf_we_data,
	o_rf_we_a,
	o_rf_a_data,
	o_rf_we_f,
	o_rf_f_data,
	o_rf_we_i,
	o_rf_i_data,
	o_rf_we_r,
	o_rf_r_data,
	o_rf_we_sp,
	o_rf_sp_data,
	o_rf_we_iff1,
	o_rf_iff1_data,
	o_rf_we_iff2,
	o_rf_iff2_data,
	o_rf_we_im,
	o_rf_im_data,
	o_rf_we_ix,
	o_rf_ix_data,
	o_rf_we_iy,
	o_rf_iy_data,
	o_rf_we_hl,
	o_rf_hl_data,
	o_rf_we_reg2,
	o_rf_we_sel2,
	o_rf_we_data2
);
	input wire [3:0] i_state;
	input wire [6:0] i_exec;
	input wire [2:0] i_dst_sel;
	input wire [2:0] i_src_sel;
	input wire [1:0] i_rrpair_sel;
	input wire [7:0] i_src_val;
	input wire [7:0] i_op_lo;
	input wire [7:0] i_op_hi;
	input wire [7:0] i_ld_lo;
	input wire [7:0] i_mem_lo;
	input wire [7:0] i_alu_result;
	input wire [15:0] i_alu_result_16;
	input wire [7:0] i_alu_flags;
	input wire i_alu_write_a;
	input wire i_alu_write_flags;
	input wire i_alu_write_16;
	input wire i_wait_stall;
	input wire [7:0] i_dat;
	input wire [7:0] i_a_q;
	input wire [7:0] i_f_q;
	input wire [7:0] i_i_q;
	input wire [7:0] i_r_q;
	input wire [15:0] i_sp_q;
	input wire [15:0] i_hl_q;
	input wire [15:0] i_de_q;
	input wire [15:0] i_bc_q;
	input wire [15:0] i_ix_q;
	input wire [15:0] i_iy_q;
	input wire i_iff1_q;
	input wire i_iff2_q;
	input wire [1:0] i_im_q;
	output reg o_rf_we_reg;
	output reg [2:0] o_rf_we_sel;
	output reg [7:0] o_rf_we_data;
	output reg o_rf_we_a;
	output reg [7:0] o_rf_a_data;
	output reg o_rf_we_f;
	output reg [7:0] o_rf_f_data;
	output reg o_rf_we_i;
	output reg [7:0] o_rf_i_data;
	output reg o_rf_we_r;
	output reg [7:0] o_rf_r_data;
	output reg o_rf_we_sp;
	output reg [15:0] o_rf_sp_data;
	output reg o_rf_we_iff1;
	output reg o_rf_iff1_data;
	output reg o_rf_we_iff2;
	output reg o_rf_iff2_data;
	output reg o_rf_we_im;
	output reg [1:0] o_rf_im_data;
	output reg o_rf_we_ix;
	output reg [15:0] o_rf_ix_data;
	output reg o_rf_we_iy;
	output reg [15:0] o_rf_iy_data;
	output reg o_rf_we_hl;
	output reg [15:0] o_rf_hl_data;
	output reg o_rf_we_reg2;
	output reg [2:0] o_rf_we_sel2;
	output reg [7:0] o_rf_we_data2;
	wire [15:0] v_hl_inc;
	wire [15:0] v_hl_dec;
	wire [15:0] v_de_inc;
	wire [15:0] v_de_dec;
	wire [15:0] v_bc_dec;
	assign v_hl_inc = i_hl_q + 16'd1;
	assign v_hl_dec = i_hl_q - 16'd1;
	assign v_de_inc = i_de_q + 16'd1;
	assign v_de_dec = i_de_q - 16'd1;
	assign v_bc_dec = i_bc_q - 16'd1;
	localparam [2:0] z80_pkg_REG_B = 3'd0;
	localparam [2:0] z80_pkg_REG_C = 3'd1;
	localparam [2:0] z80_pkg_REG_D = 3'd2;
	localparam [2:0] z80_pkg_REG_E = 3'd3;
	localparam [2:0] z80_pkg_REG_H = 3'd4;
	localparam [2:0] z80_pkg_REG_HL = 3'd6;
	localparam [2:0] z80_pkg_REG_L = 3'd5;
	localparam [1:0] z80_pkg_RRPAIR_BC = 2'd0;
	localparam [1:0] z80_pkg_RRPAIR_DE = 2'd1;
	localparam [1:0] z80_pkg_RRPAIR_HL = 2'd2;
	localparam [1:0] z80_pkg_RRPAIR_SP = 2'd3;
	localparam [3:0] z80_pkg_S_EXEC = 4'd3;
	localparam [3:0] z80_pkg_S_FETCH = 4'd0;
	localparam [3:0] z80_pkg_S_IO_RD = 4'd6;
	localparam [3:0] z80_pkg_S_LDI_WB = 4'd15;
	localparam [3:0] z80_pkg_S_MEM_RD = 4'd4;
	localparam [3:0] z80_pkg_S_MEM_WR = 4'd5;
	localparam [3:0] z80_pkg_S_PREFIX = 4'd1;
	localparam [3:0] z80_pkg_S_STACK_RD2 = 4'd14;
	localparam [3:0] z80_pkg_S_STACK_WR2 = 4'd12;
	localparam [6:0] z80_pkg_X_ADC_A_IDX_D = 7'd107;
	localparam [6:0] z80_pkg_X_ADC_HL_RR = 7'd70;
	localparam [6:0] z80_pkg_X_ADD_A_IDX_D = 7'd106;
	localparam [6:0] z80_pkg_X_ADD_A_R = 6'd4;
	localparam [6:0] z80_pkg_X_ADD_HL_RR = 6'd36;
	localparam [6:0] z80_pkg_X_ADD_IX_RR = 7'd91;
	localparam [6:0] z80_pkg_X_ADD_IY_RR = 7'd92;
	localparam [6:0] z80_pkg_X_AND_IDX_D = 7'd110;
	localparam [6:0] z80_pkg_X_AND_R = 6'd6;
	localparam [6:0] z80_pkg_X_BIT = 6'd48;
	localparam [6:0] z80_pkg_X_CALL = 6'd39;
	localparam [6:0] z80_pkg_X_CP_IDX_D = 7'd113;
	localparam [6:0] z80_pkg_X_CP_R = 6'd9;
	localparam [6:0] z80_pkg_X_DEC_IX = 7'd89;
	localparam [6:0] z80_pkg_X_DEC_IY = 7'd90;
	localparam [6:0] z80_pkg_X_DEC_MEM_HL = 6'd27;
	localparam [6:0] z80_pkg_X_DEC_R = 6'd11;
	localparam [6:0] z80_pkg_X_DEC_RR = 6'd33;
	localparam [6:0] z80_pkg_X_DI = 7'd115;
	localparam [6:0] z80_pkg_X_DJNZ = 6'd31;
	localparam [6:0] z80_pkg_X_EI = 7'd114;
	localparam [6:0] z80_pkg_X_IM = 7'd80;
	localparam [6:0] z80_pkg_X_INC_IX = 7'd87;
	localparam [6:0] z80_pkg_X_INC_IY = 7'd88;
	localparam [6:0] z80_pkg_X_INC_MEM_HL = 6'd26;
	localparam [6:0] z80_pkg_X_INC_R = 6'd10;
	localparam [6:0] z80_pkg_X_INC_RR = 6'd32;
	localparam [6:0] z80_pkg_X_INT_IM1 = 7'd118;
	localparam [6:0] z80_pkg_X_INT_NMI = 7'd119;
	localparam [6:0] z80_pkg_X_IN_R_C = 7'd78;
	localparam [6:0] z80_pkg_X_LDD = 7'd75;
	localparam [6:0] z80_pkg_X_LDDR = 7'd77;
	localparam [6:0] z80_pkg_X_LDI = 7'd74;
	localparam [6:0] z80_pkg_X_LDIR = 7'd76;
	localparam [6:0] z80_pkg_X_LD_A_I = 7'd68;
	localparam [6:0] z80_pkg_X_LD_A_MEM_HL = 6'd14;
	localparam [6:0] z80_pkg_X_LD_A_MEM_NN = 6'd28;
	localparam [6:0] z80_pkg_X_LD_A_R = 7'd69;
	localparam [6:0] z80_pkg_X_LD_HL_MEM_NN = 7'd64;
	localparam [6:0] z80_pkg_X_LD_IX_IMM16 = 7'd81;
	localparam [6:0] z80_pkg_X_LD_IX_MEM_NN = 7'd83;
	localparam [6:0] z80_pkg_X_LD_IY_IMM16 = 7'd82;
	localparam [6:0] z80_pkg_X_LD_IY_MEM_NN = 7'd84;
	localparam [6:0] z80_pkg_X_LD_I_A = 7'd66;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_IX = 7'd85;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_IY = 7'd86;
	localparam [6:0] z80_pkg_X_LD_MEM_NN_RR = 7'd72;
	localparam [6:0] z80_pkg_X_LD_RR_IMM16 = 6'd34;
	localparam [6:0] z80_pkg_X_LD_RR_MEM_NN = 7'd73;
	localparam [6:0] z80_pkg_X_LD_R_A = 7'd67;
	localparam [6:0] z80_pkg_X_LD_R_IDX_D = 7'd101;
	localparam [6:0] z80_pkg_X_LD_R_IMM8 = 6'd3;
	localparam [6:0] z80_pkg_X_LD_R_MEM_HL = 6'd25;
	localparam [6:0] z80_pkg_X_LD_R_R = 6'd2;
	localparam [6:0] z80_pkg_X_LD_SP_HL = 6'd35;
	localparam [6:0] z80_pkg_X_LD_SP_IX = 7'd93;
	localparam [6:0] z80_pkg_X_LD_SP_IY = 7'd94;
	localparam [6:0] z80_pkg_X_NEG = 7'd65;
	localparam [6:0] z80_pkg_X_OR_IDX_D = 7'd112;
	localparam [6:0] z80_pkg_X_OR_R = 6'd8;
	localparam [6:0] z80_pkg_X_POP_IX = 7'd97;
	localparam [6:0] z80_pkg_X_POP_IY = 7'd98;
	localparam [6:0] z80_pkg_X_POP_RR = 6'd38;
	localparam [6:0] z80_pkg_X_PUSH_IX = 7'd95;
	localparam [6:0] z80_pkg_X_PUSH_IY = 7'd96;
	localparam [6:0] z80_pkg_X_PUSH_RR = 6'd37;
	localparam [6:0] z80_pkg_X_RES = 6'd50;
	localparam [6:0] z80_pkg_X_RET = 6'd40;
	localparam [6:0] z80_pkg_X_RETI = 7'd116;
	localparam [6:0] z80_pkg_X_RETN = 7'd117;
	localparam [6:0] z80_pkg_X_RLC_R = 6'd56;
	localparam [6:0] z80_pkg_X_RL_R = 6'd58;
	localparam [6:0] z80_pkg_X_RRC_R = 6'd57;
	localparam [6:0] z80_pkg_X_RR_R = 6'd59;
	localparam [6:0] z80_pkg_X_SBC_A_IDX_D = 7'd109;
	localparam [6:0] z80_pkg_X_SBC_HL_RR = 7'd71;
	localparam [6:0] z80_pkg_X_SET = 6'd49;
	localparam [6:0] z80_pkg_X_SLA = 6'd45;
	localparam [6:0] z80_pkg_X_SLA_R = 6'd60;
	localparam [6:0] z80_pkg_X_SRA = 6'd46;
	localparam [6:0] z80_pkg_X_SRA_R = 6'd61;
	localparam [6:0] z80_pkg_X_SRL = 6'd47;
	localparam [6:0] z80_pkg_X_SRL_R = 6'd62;
	localparam [6:0] z80_pkg_X_SUB_IDX_D = 7'd108;
	localparam [6:0] z80_pkg_X_SUB_R = 6'd5;
	localparam [6:0] z80_pkg_X_XOR_IDX_D = 7'd111;
	localparam [6:0] z80_pkg_X_XOR_R = 6'd7;
	always @(*) begin
		o_rf_we_reg = 1'b0;
		o_rf_we_sel = 3'd0;
		o_rf_we_data = 8'h00;
		o_rf_we_a = 1'b0;
		o_rf_a_data = i_a_q;
		o_rf_we_f = 1'b0;
		o_rf_f_data = i_f_q;
		o_rf_we_i = 1'b0;
		o_rf_i_data = i_i_q;
		o_rf_we_r = ((i_state == z80_pkg_S_FETCH) || (i_state == z80_pkg_S_PREFIX)) && !i_wait_stall;
		o_rf_r_data = i_r_q + 8'd1;
		o_rf_we_sp = 1'b0;
		o_rf_sp_data = i_sp_q;
		o_rf_we_iff1 = 1'b0;
		o_rf_iff1_data = i_iff1_q;
		o_rf_we_iff2 = 1'b0;
		o_rf_iff2_data = i_iff2_q;
		o_rf_we_im = 1'b0;
		o_rf_im_data = i_im_q;
		o_rf_we_ix = 1'b0;
		o_rf_ix_data = i_ix_q;
		o_rf_we_iy = 1'b0;
		o_rf_iy_data = i_iy_q;
		o_rf_we_hl = 1'b0;
		o_rf_hl_data = 16'h0000;
		o_rf_we_reg2 = 1'b0;
		o_rf_we_sel2 = 3'd0;
		o_rf_we_data2 = 8'h00;
		if (((i_state == z80_pkg_S_MEM_RD) && !i_wait_stall) && ((i_exec == z80_pkg_X_LD_A_MEM_HL) || (i_exec == z80_pkg_X_LD_A_MEM_NN))) begin
			o_rf_we_a = 1'b1;
			o_rf_a_data = i_dat;
		end
		if (((i_state == z80_pkg_S_MEM_RD) && !i_wait_stall) && (i_exec == z80_pkg_X_LD_R_MEM_HL)) begin
			o_rf_we_reg = 1'b1;
			o_rf_we_sel = i_dst_sel;
			o_rf_we_data = i_dat;
		end
		if (((i_state == z80_pkg_S_MEM_RD) && !i_wait_stall) && (i_exec == z80_pkg_X_LD_R_IDX_D)) begin
			o_rf_we_reg = 1'b1;
			o_rf_we_sel = i_dst_sel;
			o_rf_we_data = i_dat;
		end
		if (((i_state == z80_pkg_S_MEM_RD) && !i_wait_stall) && ((((((((i_exec == z80_pkg_X_ADD_A_IDX_D) || (i_exec == z80_pkg_X_ADC_A_IDX_D)) || (i_exec == z80_pkg_X_SUB_IDX_D)) || (i_exec == z80_pkg_X_SBC_A_IDX_D)) || (i_exec == z80_pkg_X_AND_IDX_D)) || (i_exec == z80_pkg_X_XOR_IDX_D)) || (i_exec == z80_pkg_X_OR_IDX_D)) || (i_exec == z80_pkg_X_CP_IDX_D))) begin
			if (i_alu_write_a) begin
				o_rf_we_a = 1'b1;
				o_rf_a_data = i_alu_result;
			end
			if (i_alu_write_flags) begin
				o_rf_we_f = 1'b1;
				o_rf_f_data = i_alu_flags;
			end
		end
		if (((i_state == z80_pkg_S_IO_RD) && !i_wait_stall) && (i_exec == z80_pkg_X_IN_R_C)) begin
			o_rf_we_reg = 1'b1;
			o_rf_we_sel = i_dst_sel;
			o_rf_we_data = i_dat;
			o_rf_we_f = 1'b1;
			o_rf_f_data[7] = i_dat[7];
			o_rf_f_data[6] = i_dat == 8'h00;
			o_rf_f_data[5] = i_dat[5];
			o_rf_f_data[4] = 1'b0;
			o_rf_f_data[3] = i_dat[3];
			o_rf_f_data[2] = ~^i_dat;
			o_rf_f_data[1] = 1'b0;
			o_rf_f_data[0] = i_f_q[0];
		end
		if (((i_state == z80_pkg_S_MEM_RD) && !i_wait_stall) && (i_src_sel == 3'd6))
			case (i_exec)
				z80_pkg_X_ADD_A_R, z80_pkg_X_SUB_R, z80_pkg_X_AND_R, z80_pkg_X_XOR_R, z80_pkg_X_OR_R: begin
					if (i_alu_write_a) begin
						o_rf_we_a = 1'b1;
						o_rf_a_data = i_alu_result;
					end
					if (i_alu_write_flags) begin
						o_rf_we_f = 1'b1;
						o_rf_f_data = i_alu_flags;
					end
				end
				z80_pkg_X_CP_R:
					if (i_alu_write_flags) begin
						o_rf_we_f = 1'b1;
						o_rf_f_data = i_alu_flags;
					end
				z80_pkg_X_INC_MEM_HL, z80_pkg_X_DEC_MEM_HL:
					if (i_alu_write_flags) begin
						o_rf_we_f = 1'b1;
						o_rf_f_data = i_alu_flags;
					end
				default:
					;
			endcase
		if (i_state == z80_pkg_S_EXEC)
			case (i_exec)
				z80_pkg_X_LD_R_R: begin
					o_rf_we_reg = 1'b1;
					o_rf_we_sel = i_dst_sel;
					o_rf_we_data = i_src_val;
				end
				z80_pkg_X_LD_R_IMM8: begin
					o_rf_we_reg = 1'b1;
					o_rf_we_sel = i_dst_sel;
					o_rf_we_data = i_op_lo;
				end
				z80_pkg_X_LD_RR_IMM16:
					case (i_rrpair_sel)
						2'b00: begin
							o_rf_we_reg = 1'b1;
							o_rf_we_sel = z80_pkg_REG_B;
							o_rf_we_data = i_op_hi;
							o_rf_we_reg2 = 1'b1;
							o_rf_we_sel2 = z80_pkg_REG_C;
							o_rf_we_data2 = i_op_lo;
						end
						2'b01: begin
							o_rf_we_reg = 1'b1;
							o_rf_we_sel = z80_pkg_REG_D;
							o_rf_we_data = i_op_hi;
							o_rf_we_reg2 = 1'b1;
							o_rf_we_sel2 = z80_pkg_REG_E;
							o_rf_we_data2 = i_op_lo;
						end
						2'b10: begin
							o_rf_we_reg = 1'b1;
							o_rf_we_sel = z80_pkg_REG_H;
							o_rf_we_data = i_op_hi;
							o_rf_we_reg2 = 1'b1;
							o_rf_we_sel2 = z80_pkg_REG_L;
							o_rf_we_data2 = i_op_lo;
						end
						2'b11: begin
							o_rf_we_sp = 1'b1;
							o_rf_sp_data = {i_op_hi, i_op_lo};
						end
					endcase
				z80_pkg_X_INC_RR:
					if (i_alu_write_16)
						case (i_rrpair_sel)
							z80_pkg_RRPAIR_BC: begin
								o_rf_we_reg = 1'b1;
								o_rf_we_sel = z80_pkg_REG_B;
								o_rf_we_data = i_alu_result_16[15:8];
								o_rf_we_reg2 = 1'b1;
								o_rf_we_sel2 = z80_pkg_REG_C;
								o_rf_we_data2 = i_alu_result_16[7:0];
							end
							z80_pkg_RRPAIR_DE: begin
								o_rf_we_reg = 1'b1;
								o_rf_we_sel = z80_pkg_REG_D;
								o_rf_we_data = i_alu_result_16[15:8];
								o_rf_we_reg2 = 1'b1;
								o_rf_we_sel2 = z80_pkg_REG_E;
								o_rf_we_data2 = i_alu_result_16[7:0];
							end
							z80_pkg_RRPAIR_HL: begin
								o_rf_we_reg = 1'b1;
								o_rf_we_sel = z80_pkg_REG_H;
								o_rf_we_data = i_alu_result_16[15:8];
								o_rf_we_reg2 = 1'b1;
								o_rf_we_sel2 = z80_pkg_REG_L;
								o_rf_we_data2 = i_alu_result_16[7:0];
							end
							z80_pkg_RRPAIR_SP: begin
								o_rf_we_sp = 1'b1;
								o_rf_sp_data = i_alu_result_16;
							end
						endcase
				z80_pkg_X_DEC_RR:
					if (i_alu_write_16)
						case (i_rrpair_sel)
							z80_pkg_RRPAIR_BC: begin
								o_rf_we_reg = 1'b1;
								o_rf_we_sel = z80_pkg_REG_B;
								o_rf_we_data = i_alu_result_16[15:8];
								o_rf_we_reg2 = 1'b1;
								o_rf_we_sel2 = z80_pkg_REG_C;
								o_rf_we_data2 = i_alu_result_16[7:0];
							end
							z80_pkg_RRPAIR_DE: begin
								o_rf_we_reg = 1'b1;
								o_rf_we_sel = z80_pkg_REG_D;
								o_rf_we_data = i_alu_result_16[15:8];
								o_rf_we_reg2 = 1'b1;
								o_rf_we_sel2 = z80_pkg_REG_E;
								o_rf_we_data2 = i_alu_result_16[7:0];
							end
							z80_pkg_RRPAIR_HL: begin
								o_rf_we_reg = 1'b1;
								o_rf_we_sel = z80_pkg_REG_H;
								o_rf_we_data = i_alu_result_16[15:8];
								o_rf_we_reg2 = 1'b1;
								o_rf_we_sel2 = z80_pkg_REG_L;
								o_rf_we_data2 = i_alu_result_16[7:0];
							end
							z80_pkg_RRPAIR_SP: begin
								o_rf_we_sp = 1'b1;
								o_rf_sp_data = i_alu_result_16;
							end
						endcase
				z80_pkg_X_ADD_HL_RR:
					if (i_alu_write_16) begin
						o_rf_we_reg = 1'b1;
						o_rf_we_sel = z80_pkg_REG_H;
						o_rf_we_data = i_alu_result_16[15:8];
						o_rf_we_reg2 = 1'b1;
						o_rf_we_sel2 = z80_pkg_REG_L;
						o_rf_we_data2 = i_alu_result_16[7:0];
						if (i_alu_write_flags) begin
							o_rf_we_f = 1'b1;
							o_rf_f_data = i_alu_flags;
						end
					end
				z80_pkg_X_LD_SP_HL:
					if (i_alu_write_16) begin
						o_rf_we_sp = 1'b1;
						o_rf_sp_data = i_alu_result_16;
					end
				z80_pkg_X_LD_SP_IX:
					if (i_alu_write_16) begin
						o_rf_we_sp = 1'b1;
						o_rf_sp_data = i_alu_result_16;
					end
				z80_pkg_X_LD_SP_IY:
					if (i_alu_write_16) begin
						o_rf_we_sp = 1'b1;
						o_rf_sp_data = i_alu_result_16;
					end
				z80_pkg_X_DJNZ: begin
					o_rf_we_reg = 1'b1;
					o_rf_we_sel = z80_pkg_REG_B;
					o_rf_we_data = i_src_val - 8'd1;
				end
				z80_pkg_X_INC_R, z80_pkg_X_DEC_R: begin
					o_rf_we_reg = 1'b1;
					o_rf_we_sel = i_dst_sel;
					o_rf_we_data = i_alu_result;
					if (i_alu_write_flags) begin
						o_rf_we_f = 1'b1;
						o_rf_f_data = i_alu_flags;
					end
				end
				z80_pkg_X_RLC_R, z80_pkg_X_RRC_R, z80_pkg_X_RL_R, z80_pkg_X_RR_R, z80_pkg_X_SLA_R, z80_pkg_X_SRA_R, z80_pkg_X_SRL_R, z80_pkg_X_SLA, z80_pkg_X_SRA, z80_pkg_X_SRL: begin
					if (i_dst_sel != z80_pkg_REG_HL) begin
						o_rf_we_reg = 1'b1;
						o_rf_we_sel = i_dst_sel;
						o_rf_we_data = i_alu_result;
					end
					if (i_alu_write_flags) begin
						o_rf_we_f = 1'b1;
						o_rf_f_data = i_alu_flags;
					end
				end
				z80_pkg_X_BIT:
					if (i_alu_write_flags) begin
						o_rf_we_f = 1'b1;
						o_rf_f_data = i_alu_flags;
					end
				z80_pkg_X_SET:
					if (i_dst_sel != z80_pkg_REG_HL) begin
						o_rf_we_reg = 1'b1;
						o_rf_we_sel = i_dst_sel;
						o_rf_we_data = i_alu_result;
					end
				z80_pkg_X_RES:
					if (i_dst_sel != z80_pkg_REG_HL) begin
						o_rf_we_reg = 1'b1;
						o_rf_we_sel = i_dst_sel;
						o_rf_we_data = i_alu_result;
					end
				z80_pkg_X_PUSH_RR, z80_pkg_X_POP_RR, z80_pkg_X_CALL, z80_pkg_X_RET, z80_pkg_X_PUSH_IX, z80_pkg_X_PUSH_IY, z80_pkg_X_POP_IX, z80_pkg_X_POP_IY:
					;
				z80_pkg_X_LD_HL_MEM_NN, z80_pkg_X_LD_RR_MEM_NN, z80_pkg_X_LD_IX_MEM_NN, z80_pkg_X_LD_IY_MEM_NN:
					;
				z80_pkg_X_LD_IX_IMM16: begin
					o_rf_we_ix = 1'b1;
					o_rf_ix_data = {i_op_hi, i_op_lo};
				end
				z80_pkg_X_LD_IY_IMM16: begin
					o_rf_we_iy = 1'b1;
					o_rf_iy_data = {i_op_hi, i_op_lo};
				end
				z80_pkg_X_INC_IX:
					if (i_alu_write_16) begin
						o_rf_we_ix = 1'b1;
						o_rf_ix_data = i_alu_result_16;
					end
				z80_pkg_X_DEC_IX:
					if (i_alu_write_16) begin
						o_rf_we_ix = 1'b1;
						o_rf_ix_data = i_alu_result_16;
					end
				z80_pkg_X_INC_IY:
					if (i_alu_write_16) begin
						o_rf_we_iy = 1'b1;
						o_rf_iy_data = i_alu_result_16;
					end
				z80_pkg_X_DEC_IY:
					if (i_alu_write_16) begin
						o_rf_we_iy = 1'b1;
						o_rf_iy_data = i_alu_result_16;
					end
				z80_pkg_X_ADD_IX_RR: begin
					if (i_alu_write_16) begin
						o_rf_we_ix = 1'b1;
						o_rf_ix_data = i_alu_result_16;
					end
					if (i_alu_write_flags) begin
						o_rf_we_f = 1'b1;
						o_rf_f_data = i_alu_flags;
					end
				end
				z80_pkg_X_ADD_IY_RR: begin
					if (i_alu_write_16) begin
						o_rf_we_iy = 1'b1;
						o_rf_iy_data = i_alu_result_16;
					end
					if (i_alu_write_flags) begin
						o_rf_we_f = 1'b1;
						o_rf_f_data = i_alu_flags;
					end
				end
				z80_pkg_X_NEG: begin
					if (i_alu_write_a) begin
						o_rf_we_a = 1'b1;
						o_rf_a_data = i_alu_result;
					end
					if (i_alu_write_flags) begin
						o_rf_we_f = 1'b1;
						o_rf_f_data = i_alu_flags;
					end
				end
				z80_pkg_X_LD_I_A: begin
					o_rf_we_i = 1'b1;
					o_rf_i_data = i_a_q;
				end
				z80_pkg_X_LD_R_A: begin
					o_rf_we_r = 1'b0;
					o_rf_r_data = i_a_q;
				end
				z80_pkg_X_LD_A_I: begin
					if (i_alu_write_a) begin
						o_rf_we_a = 1'b1;
						o_rf_a_data = i_alu_result;
					end
					if (i_alu_write_flags) begin
						o_rf_we_f = 1'b1;
						o_rf_f_data = i_alu_flags;
					end
				end
				z80_pkg_X_LD_A_R: begin
					if (i_alu_write_a) begin
						o_rf_we_a = 1'b1;
						o_rf_a_data = i_alu_result;
					end
					if (i_alu_write_flags) begin
						o_rf_we_f = 1'b1;
						o_rf_f_data = i_alu_flags;
					end
				end
				z80_pkg_X_ADC_HL_RR: begin
					if (i_alu_write_16) begin
						o_rf_we_reg = 1'b1;
						o_rf_we_sel = z80_pkg_REG_H;
						o_rf_we_data = i_alu_result_16[15:8];
						o_rf_we_reg2 = 1'b1;
						o_rf_we_sel2 = z80_pkg_REG_L;
						o_rf_we_data2 = i_alu_result_16[7:0];
					end
					if (i_alu_write_flags) begin
						o_rf_we_f = 1'b1;
						o_rf_f_data = i_alu_flags;
					end
				end
				z80_pkg_X_SBC_HL_RR: begin
					if (i_alu_write_16) begin
						o_rf_we_reg = 1'b1;
						o_rf_we_sel = z80_pkg_REG_H;
						o_rf_we_data = i_alu_result_16[15:8];
						o_rf_we_reg2 = 1'b1;
						o_rf_we_sel2 = z80_pkg_REG_L;
						o_rf_we_data2 = i_alu_result_16[7:0];
					end
					if (i_alu_write_flags) begin
						o_rf_we_f = 1'b1;
						o_rf_f_data = i_alu_flags;
					end
				end
				z80_pkg_X_IM: begin
					o_rf_we_im = 1'b1;
					o_rf_im_data = i_src_sel[1:0];
				end
				z80_pkg_X_EI: begin
					o_rf_we_iff1 = 1'b1;
					o_rf_iff1_data = 1'b1;
					o_rf_we_iff2 = 1'b1;
					o_rf_iff2_data = 1'b1;
				end
				z80_pkg_X_DI: begin
					o_rf_we_iff1 = 1'b1;
					o_rf_iff1_data = 1'b0;
					o_rf_we_iff2 = 1'b1;
					o_rf_iff2_data = 1'b0;
				end
				z80_pkg_X_RETI, z80_pkg_X_RETN:
					;
				z80_pkg_X_LD_MEM_NN_RR, z80_pkg_X_LD_MEM_NN_IX, z80_pkg_X_LD_MEM_NN_IY:
					;
				z80_pkg_X_LD_R_IDX_D:
					;
				z80_pkg_X_ADD_A_IDX_D, z80_pkg_X_ADC_A_IDX_D, z80_pkg_X_SUB_IDX_D, z80_pkg_X_SBC_A_IDX_D, z80_pkg_X_AND_IDX_D, z80_pkg_X_XOR_IDX_D, z80_pkg_X_OR_IDX_D:
					;
				z80_pkg_X_CP_IDX_D:
					;
				default: begin
					if (i_alu_write_a) begin
						o_rf_we_a = 1'b1;
						o_rf_a_data = i_alu_result;
					end
					if (i_alu_write_flags) begin
						o_rf_we_f = 1'b1;
						o_rf_f_data = i_alu_flags;
					end
				end
			endcase
		if ((i_state == z80_pkg_S_STACK_WR2) && !i_wait_stall) begin
			if ((((((i_exec == z80_pkg_X_PUSH_RR) || (i_exec == z80_pkg_X_CALL)) || (i_exec == z80_pkg_X_PUSH_IX)) || (i_exec == z80_pkg_X_PUSH_IY)) || (i_exec == z80_pkg_X_INT_IM1)) || (i_exec == z80_pkg_X_INT_NMI)) begin
				o_rf_we_sp = 1'b1;
				o_rf_sp_data = i_sp_q - 16'd2;
			end
			if (i_exec == z80_pkg_X_INT_IM1) begin
				o_rf_we_iff1 = 1'b1;
				o_rf_iff1_data = 1'b0;
				o_rf_we_iff2 = 1'b1;
				o_rf_iff2_data = 1'b0;
			end
			if (i_exec == z80_pkg_X_INT_NMI) begin
				o_rf_we_iff1 = 1'b1;
				o_rf_iff1_data = 1'b0;
				o_rf_we_iff2 = 1'b1;
				o_rf_iff2_data = i_iff1_q;
			end
		end
		if ((i_state == z80_pkg_S_MEM_WR) && !i_wait_stall) begin
			if ((i_exec == z80_pkg_X_LDI) || (i_exec == z80_pkg_X_LDIR)) begin
				o_rf_we_reg = 1'b1;
				o_rf_we_sel = z80_pkg_REG_D;
				o_rf_we_data = v_de_inc[15:8];
				o_rf_we_reg2 = 1'b1;
				o_rf_we_sel2 = z80_pkg_REG_E;
				o_rf_we_data2 = v_de_inc[7:0];
				o_rf_we_f = 1'b1;
				o_rf_f_data = i_f_q;
				o_rf_f_data[2] = v_bc_dec != 16'd0;
				o_rf_f_data[4] = 1'b0;
				o_rf_f_data[1] = 1'b0;
			end
			else if ((i_exec == z80_pkg_X_LDD) || (i_exec == z80_pkg_X_LDDR)) begin
				o_rf_we_reg = 1'b1;
				o_rf_we_sel = z80_pkg_REG_D;
				o_rf_we_data = v_de_dec[15:8];
				o_rf_we_reg2 = 1'b1;
				o_rf_we_sel2 = z80_pkg_REG_E;
				o_rf_we_data2 = v_de_dec[7:0];
				o_rf_we_f = 1'b1;
				o_rf_f_data = i_f_q;
				o_rf_f_data[2] = v_bc_dec != 16'd0;
				o_rf_f_data[4] = 1'b0;
				o_rf_f_data[1] = 1'b0;
			end
		end
		if ((i_state == z80_pkg_S_LDI_WB) && !i_wait_stall) begin
			o_rf_we_hl = 1'b1;
			o_rf_hl_data = ((i_exec == z80_pkg_X_LDI) || (i_exec == z80_pkg_X_LDIR) ? v_hl_inc : v_hl_dec);
			o_rf_we_reg = 1'b1;
			o_rf_we_sel = z80_pkg_REG_B;
			o_rf_we_data = v_bc_dec[15:8];
			o_rf_we_reg2 = 1'b1;
			o_rf_we_sel2 = z80_pkg_REG_C;
			o_rf_we_data2 = v_bc_dec[7:0];
		end
		if ((i_state == z80_pkg_S_STACK_RD2) && !i_wait_stall) begin
			if ((((((i_exec == z80_pkg_X_POP_RR) || (i_exec == z80_pkg_X_RET)) || (i_exec == z80_pkg_X_RETI)) || (i_exec == z80_pkg_X_RETN)) || (i_exec == z80_pkg_X_POP_IX)) || (i_exec == z80_pkg_X_POP_IY)) begin
				o_rf_we_sp = 1'b1;
				o_rf_sp_data = i_sp_q + 16'd2;
			end
			if ((i_exec == z80_pkg_X_RETI) || (i_exec == z80_pkg_X_RETN)) begin
				o_rf_we_iff1 = 1'b1;
				o_rf_iff1_data = i_iff2_q;
			end
			if (i_exec == z80_pkg_X_LD_HL_MEM_NN) begin
				o_rf_we_reg = 1'b1;
				o_rf_we_sel = z80_pkg_REG_H;
				o_rf_we_data = i_dat;
				o_rf_we_reg2 = 1'b1;
				o_rf_we_sel2 = z80_pkg_REG_L;
				o_rf_we_data2 = i_mem_lo;
			end
			if (i_exec == z80_pkg_X_LD_RR_MEM_NN)
				case (i_rrpair_sel)
					2'd0: begin
						o_rf_we_reg = 1'b1;
						o_rf_we_sel = z80_pkg_REG_B;
						o_rf_we_data = i_dat;
						o_rf_we_reg2 = 1'b1;
						o_rf_we_sel2 = z80_pkg_REG_C;
						o_rf_we_data2 = i_ld_lo;
					end
					2'd1: begin
						o_rf_we_reg = 1'b1;
						o_rf_we_sel = z80_pkg_REG_D;
						o_rf_we_data = i_dat;
						o_rf_we_reg2 = 1'b1;
						o_rf_we_sel2 = z80_pkg_REG_E;
						o_rf_we_data2 = i_ld_lo;
					end
					2'd2: begin
						o_rf_we_reg = 1'b1;
						o_rf_we_sel = z80_pkg_REG_H;
						o_rf_we_data = i_dat;
						o_rf_we_reg2 = 1'b1;
						o_rf_we_sel2 = z80_pkg_REG_L;
						o_rf_we_data2 = i_ld_lo;
					end
					2'd3: begin
						o_rf_we_sp = 1'b1;
						o_rf_sp_data = {i_dat, i_ld_lo};
					end
				endcase
			if (i_exec == z80_pkg_X_LD_IX_MEM_NN) begin
				o_rf_we_ix = 1'b1;
				o_rf_ix_data = {i_dat, i_ld_lo};
			end
			if (i_exec == z80_pkg_X_LD_IY_MEM_NN) begin
				o_rf_we_iy = 1'b1;
				o_rf_iy_data = {i_dat, i_ld_lo};
			end
			if (i_exec == z80_pkg_X_POP_IX) begin
				o_rf_we_ix = 1'b1;
				o_rf_ix_data = {i_dat, i_mem_lo};
			end
			if (i_exec == z80_pkg_X_POP_IY) begin
				o_rf_we_iy = 1'b1;
				o_rf_iy_data = {i_dat, i_mem_lo};
			end
			if (i_exec == z80_pkg_X_POP_RR)
				case (i_rrpair_sel)
					2'd0: begin
						o_rf_we_reg = 1'b1;
						o_rf_we_sel = z80_pkg_REG_B;
						o_rf_we_data = i_dat;
						o_rf_we_reg2 = 1'b1;
						o_rf_we_sel2 = z80_pkg_REG_C;
						o_rf_we_data2 = i_op_lo;
					end
					2'd1: begin
						o_rf_we_reg = 1'b1;
						o_rf_we_sel = z80_pkg_REG_D;
						o_rf_we_data = i_dat;
						o_rf_we_reg2 = 1'b1;
						o_rf_we_sel2 = z80_pkg_REG_E;
						o_rf_we_data2 = i_op_lo;
					end
					2'd2: begin
						o_rf_we_reg = 1'b1;
						o_rf_we_sel = z80_pkg_REG_H;
						o_rf_we_data = i_dat;
						o_rf_we_reg2 = 1'b1;
						o_rf_we_sel2 = z80_pkg_REG_L;
						o_rf_we_data2 = i_op_lo;
					end
					2'd3: begin
						o_rf_we_a = 1'b1;
						o_rf_a_data = i_dat;
						o_rf_we_f = 1'b1;
						o_rf_f_data = i_op_lo;
					end
				endcase
		end
	end
endmodule
`default_nettype wire
`default_nettype none
`default_nettype wire
`default_nettype none
module vga_syn_counters (
	i_clk,
	i_rstn,
	o_h_count,
	o_v_count,
	o_h_sync,
	o_v_sync,
	o_h_blank,
	o_v_blank,
	o_active_video
);
	parameter signed [31:0] H_ACTIVE = 640;
	parameter signed [31:0] H_FP = 16;
	parameter signed [31:0] H_SYNC = 96;
	parameter signed [31:0] H_BP = 48;
	parameter signed [31:0] V_ACTIVE = 480;
	parameter signed [31:0] V_FP = 10;
	parameter signed [31:0] V_SYNC = 2;
	parameter signed [31:0] V_BP = 33;
	parameter [0:0] H_POL = 1'b0;
	parameter [0:0] V_POL = 1'b0;
	input wire i_clk;
	input wire i_rstn;
	output wire [10:0] o_h_count;
	output wire [10:0] o_v_count;
	output wire o_h_sync;
	output wire o_v_sync;
	output wire o_h_blank;
	output wire o_v_blank;
	output wire o_active_video;
	localparam signed [31:0] H_TOTAL = ((H_ACTIVE + H_FP) + H_SYNC) + H_BP;
	localparam signed [31:0] V_TOTAL = ((V_ACTIVE + V_FP) + V_SYNC) + V_BP;
	localparam signed [31:0] H_SYNC_START = H_ACTIVE + H_FP;
	localparam signed [31:0] H_SYNC_END = H_SYNC_START + H_SYNC;
	localparam signed [31:0] V_SYNC_START = V_ACTIVE + V_FP;
	localparam signed [31:0] V_SYNC_END = V_SYNC_START + V_SYNC;
	reg [10:0] r_h_count;
	reg [10:0] r_v_count;
	reg r_startup_hold;
	wire w_h_sync_raw;
	wire w_v_sync_raw;
	always @(posedge i_clk or negedge i_rstn) begin : STARTUP_HOLD
		if (!i_rstn)
			r_startup_hold <= 1'b1;
		else
			r_startup_hold <= 1'b0;
	end
	function automatic signed [10:0] sv2v_cast_11_signed;
		input reg signed [10:0] inp;
		sv2v_cast_11_signed = inp;
	endfunction
	always @(posedge i_clk or negedge i_rstn) begin : H_COUNT
		if (!i_rstn)
			r_h_count <= 1'sb0;
		else if (r_startup_hold)
			r_h_count <= 1'sb0;
		else if (r_h_count == sv2v_cast_11_signed(H_TOTAL - 1))
			r_h_count <= 1'sb0;
		else
			r_h_count <= r_h_count + 1'b1;
	end
	always @(posedge i_clk or negedge i_rstn) begin : V_COUNT
		if (!i_rstn)
			r_v_count <= 1'sb0;
		else if (r_startup_hold)
			r_v_count <= 1'sb0;
		else if (r_h_count == sv2v_cast_11_signed(H_TOTAL - 1)) begin
			if (r_v_count == sv2v_cast_11_signed(V_TOTAL - 1))
				r_v_count <= 1'sb0;
			else
				r_v_count <= r_v_count + 1'b1;
		end
	end
	assign w_h_sync_raw = (r_h_count >= sv2v_cast_11_signed(H_SYNC_START)) && (r_h_count < sv2v_cast_11_signed(H_SYNC_END));
	assign w_v_sync_raw = (r_v_count >= sv2v_cast_11_signed(V_SYNC_START)) && (r_v_count < sv2v_cast_11_signed(V_SYNC_END));
	assign o_h_sync = (H_POL ? w_h_sync_raw : ~w_h_sync_raw);
	assign o_v_sync = (V_POL ? w_v_sync_raw : ~w_v_sync_raw);
	assign o_h_blank = r_h_count >= sv2v_cast_11_signed(H_ACTIVE);
	assign o_v_blank = r_v_count >= sv2v_cast_11_signed(V_ACTIVE);
	assign o_active_video = ~o_h_blank & ~o_v_blank;
	assign o_h_count = r_h_count;
	assign o_v_count = r_v_count;
endmodule
`default_nettype wire
`default_nettype none
module basys2_top (
	clk_50mhz,
	btn,
	sw,
	led,
	vga_r,
	vga_g,
	vga_b,
	vga_hsync,
	vga_vsync
);
	input wire clk_50mhz;
	input wire [3:0] btn;
	input wire [7:0] sw;
	output wire [7:0] led;
	output wire [2:0] vga_r;
	output wire [2:0] vga_g;
	output wire [1:0] vga_b;
	output wire vga_hsync;
	output wire vga_vsync;
	wire [1:0] core_leds_n;
	wire [4:0] core_vga_r;
	wire [5:0] core_vga_g;
	wire [4:0] core_vga_b;
	assign led[1:0] = ~core_leds_n;
	assign led[7:2] = {1'b0, sw[4:0]};
	assign vga_r = core_vga_r[4:2];
	assign vga_g = core_vga_g[5:3];
	assign vga_b = core_vga_b[4:3];
	sms_fpga_top #(
		.ROM_DEPTH(1024),
		.ROM_ADDR_BITS(10)
	) core(
		.i_clk(clk_50mhz),
		.i_rstn(~btn[3]),
		.o_leds(core_leds_n),
		.i_ckey(~btn[1:0]),
		.o_dig(),
		.o_seg(),
		.o_beep(),
		.o_vga_hsync(vga_hsync),
		.o_vga_vsync(vga_vsync),
		.o_vga_r(core_vga_r),
		.o_vga_g(core_vga_g),
		.o_vga_b(core_vga_b),
		.o_sd_mosi(),
		.o_sd_cs_n(),
		.i_sd_miso(1'b1),
		.o_sd_clk()
	);
endmodule
`default_nettype wire
`default_nettype none
module sms_cpu_map (
	i_clk,
	i_rstn,
	i_cpu_addr,
	i_cpu_wdata,
	i_cpu_mreq_n,
	i_cpu_iorq_n,
	i_cpu_rd_n,
	i_cpu_wr_n,
	o_cpu_rdata,
	i_joypad1_state,
	i_joypad2_state,
	i_vdp_data_rdata,
	i_vdp_ctrl_rdata,
	i_vdp_int_n,
	o_vdp_data_wr,
	o_vdp_data_rd,
	o_vdp_ctrl_wr,
	o_vdp_ctrl_rd,
	o_vdp_wdata,
	o_psg_wr,
	o_psg_wdata,
	o_cpu_int_n
);
	reg _sv2v_0;
	parameter signed [31:0] ROM_DEPTH = 524288;
	parameter signed [31:0] ROM_ADDR_BITS = 19;
	input wire i_clk;
	input wire i_rstn;
	input wire [15:0] i_cpu_addr;
	input wire [7:0] i_cpu_wdata;
	input wire i_cpu_mreq_n;
	input wire i_cpu_iorq_n;
	input wire i_cpu_rd_n;
	input wire i_cpu_wr_n;
	output reg [7:0] o_cpu_rdata;
	input wire [7:0] i_joypad1_state;
	input wire [7:0] i_joypad2_state;
	input wire [7:0] i_vdp_data_rdata;
	input wire [7:0] i_vdp_ctrl_rdata;
	input wire i_vdp_int_n;
	output wire o_vdp_data_wr;
	output wire o_vdp_data_rd;
	output wire o_vdp_ctrl_wr;
	output wire o_vdp_ctrl_rd;
	output wire [7:0] o_vdp_wdata;
	output wire o_psg_wr;
	output wire [7:0] o_psg_wdata;
	output wire o_cpu_int_n;
	localparam signed [31:0] WRAM_DEPTH = 8192;
	reg [7:0] r_cart_rom [0:ROM_DEPTH - 1];
	wire [7:0] r_wram_rdata;
	reg [7:0] r_mapper_ram_ctrl;
	reg [7:0] r_mapper_slot0;
	reg [7:0] r_mapper_slot1;
	reg [7:0] r_mapper_slot2;
	reg r_vdp_data_wr;
	reg r_vdp_data_rd;
	reg r_vdp_ctrl_wr;
	reg r_vdp_ctrl_rd;
	reg [7:0] r_vdp_wdata;
	reg r_psg_wr;
	reg [7:0] r_psg_wdata;
	reg r_io_wr_prev;
	reg r_io_rd_prev;
	integer r_rom_idx;
	wire w_mem_rd;
	wire w_mem_wr;
	wire w_io_rd;
	wire w_io_wr;
	wire [7:0] w_io_port;
	wire w_wram_sel;
	wire [12:0] w_wram_addr;
	wire w_io_wr_pulse;
	wire w_io_rd_pulse;
	assign w_mem_rd = ~i_cpu_mreq_n & ~i_cpu_rd_n;
	assign w_mem_wr = ~i_cpu_mreq_n & ~i_cpu_wr_n;
	assign w_io_rd = ~i_cpu_iorq_n & ~i_cpu_rd_n;
	assign w_io_wr = ~i_cpu_iorq_n & ~i_cpu_wr_n;
	assign w_io_port = i_cpu_addr[7:0];
	assign w_wram_sel = (i_cpu_addr >= 16'hc000) && (i_cpu_addr <= 16'hfff7);
	assign w_wram_addr = i_cpu_addr[12:0];
	sms_wram u_wram(
		.i_clk(i_clk),
		.i_addr(w_wram_addr),
		.i_write(w_mem_wr && w_wram_sel),
		.i_wdata(i_cpu_wdata),
		.o_rdata(r_wram_rdata)
	);
	assign w_io_wr_pulse = w_io_wr & ~r_io_wr_prev;
	assign w_io_rd_pulse = w_io_rd & ~r_io_rd_prev;
	assign o_vdp_data_wr = r_vdp_data_wr;
	assign o_vdp_data_rd = r_vdp_data_rd;
	assign o_vdp_ctrl_wr = r_vdp_ctrl_wr;
	assign o_vdp_ctrl_rd = r_vdp_ctrl_rd;
	assign o_vdp_wdata = r_vdp_wdata;
	assign o_psg_wr = r_psg_wr;
	assign o_psg_wdata = r_psg_wdata;
	assign o_cpu_int_n = i_vdp_int_n;
	function automatic [7:0] f_cart_rom_byte;
		input [15:0] i_addr;
		reg [ROM_ADDR_BITS - 1:0] phys;
		reg [31:0] phys_u;
		begin
			if (i_addr < 16'h0400)
				phys = {9'b000000000, i_addr[9:0]};
			else if (i_addr < 16'h4000)
				phys = {r_mapper_slot0[4:0], i_addr[13:0]};
			else if (i_addr < 16'h8000)
				phys = {r_mapper_slot1[4:0], i_addr[13:0]};
			else
				phys = {r_mapper_slot2[4:0], i_addr[13:0]};
			phys_u = phys;
			f_cart_rom_byte = (phys_u < ROM_DEPTH ? r_cart_rom[phys] : 8'hff);
		end
	endfunction
	function automatic [ROM_ADDR_BITS - 1:0] sv2v_cast_97D57;
		input reg [ROM_ADDR_BITS - 1:0] inp;
		sv2v_cast_97D57 = inp;
	endfunction
	initial begin : CART_ROM_INIT
		r_cart_rom[sv2v_cast_97D57(16'h0000)] = 8'hc3;
		r_cart_rom[sv2v_cast_97D57(16'h0001)] = 8'h00;
		r_cart_rom[sv2v_cast_97D57(16'h0002)] = 8'h00;
	end
	always @(w_mem_rd or w_wram_sel or r_wram_rdata or i_cpu_addr or r_mapper_ram_ctrl or r_mapper_slot0 or r_mapper_slot1 or r_mapper_slot2 or w_io_rd or w_io_port or i_vdp_data_rdata or i_vdp_ctrl_rdata or i_joypad1_state or i_joypad2_state) begin : CPU_READ_MUX
		o_cpu_rdata = 8'hff;
		if (w_mem_rd) begin
			if (w_wram_sel)
				o_cpu_rdata = r_wram_rdata;
			else
				(* full_case, parallel_case *)
				case (i_cpu_addr)
					16'hfffc: o_cpu_rdata = r_mapper_ram_ctrl;
					16'hfffd: o_cpu_rdata = r_mapper_slot0;
					16'hfffe: o_cpu_rdata = r_mapper_slot1;
					16'hffff: o_cpu_rdata = r_mapper_slot2;
					default: o_cpu_rdata = f_cart_rom_byte(i_cpu_addr);
				endcase
		end
		else if (w_io_rd)
			(* full_case, parallel_case *)
			case (w_io_port)
				8'hbe: o_cpu_rdata = i_vdp_data_rdata;
				8'hbf: o_cpu_rdata = i_vdp_ctrl_rdata;
				8'hdc: o_cpu_rdata = i_joypad1_state;
				8'hdd: o_cpu_rdata = i_joypad2_state;
				default: o_cpu_rdata = 8'hff;
			endcase
	end
	always @(posedge i_clk or negedge i_rstn) begin : CPU_WRITE_PATH
		if (!i_rstn) begin
			r_mapper_ram_ctrl <= 8'h00;
			r_mapper_slot0 <= 8'h00;
			r_mapper_slot1 <= 8'h01;
			r_mapper_slot2 <= 8'h02;
			r_vdp_data_wr <= 1'b0;
			r_vdp_data_rd <= 1'b0;
			r_vdp_ctrl_wr <= 1'b0;
			r_vdp_ctrl_rd <= 1'b0;
			r_vdp_wdata <= 8'h00;
			r_psg_wr <= 1'b0;
			r_psg_wdata <= 8'h00;
			r_io_wr_prev <= 1'b0;
			r_io_rd_prev <= 1'b0;
		end
		else begin
			r_vdp_data_wr <= 1'b0;
			r_vdp_data_rd <= 1'b0;
			r_vdp_ctrl_wr <= 1'b0;
			r_vdp_ctrl_rd <= 1'b0;
			r_psg_wr <= 1'b0;
			r_io_wr_prev <= w_io_wr;
			r_io_rd_prev <= w_io_rd;
			if (w_io_rd_pulse)
				(* full_case, parallel_case *)
				case (w_io_port)
					8'hbe: r_vdp_data_rd <= 1'b1;
					8'hbf: r_vdp_ctrl_rd <= 1'b1;
					default:
						;
				endcase
			if (w_io_wr_pulse)
				(* full_case, parallel_case *)
				case (w_io_port)
					8'hbe: begin
						r_vdp_data_wr <= 1'b1;
						r_vdp_wdata <= i_cpu_wdata;
					end
					8'hbf: begin
						r_vdp_ctrl_wr <= 1'b1;
						r_vdp_wdata <= i_cpu_wdata;
					end
					8'h7f: begin
						r_psg_wr <= 1'b1;
						r_psg_wdata <= i_cpu_wdata;
					end
					default:
						;
				endcase
			if (w_mem_wr)
				(* full_case, parallel_case *)
				case (i_cpu_addr)
					16'hfffc: r_mapper_ram_ctrl <= i_cpu_wdata;
					16'hfffd: r_mapper_slot0 <= i_cpu_wdata;
					16'hfffe: r_mapper_slot1 <= i_cpu_wdata;
					16'hffff: r_mapper_slot2 <= i_cpu_wdata;
					default:
						;
				endcase
		end
	end
	initial _sv2v_0 = 0;
endmodule
`default_nettype wire
`default_nettype none
module sms_fpga_top (
	i_clk,
	i_rstn,
	o_leds,
	i_ckey,
	o_dig,
	o_seg,
	o_beep,
	o_vga_hsync,
	o_vga_vsync,
	o_vga_r,
	o_vga_g,
	o_vga_b,
	o_sd_mosi,
	o_sd_cs_n,
	i_sd_miso,
	o_sd_clk
);
	parameter signed [31:0] ROM_DEPTH = 524288;
	parameter signed [31:0] ROM_ADDR_BITS = 19;
	input wire i_clk;
	input wire i_rstn;
	output wire [1:0] o_leds;
	input wire [1:0] i_ckey;
	output wire [3:0] o_dig;
	output wire [7:0] o_seg;
	output wire o_beep;
	output wire o_vga_hsync;
	output wire o_vga_vsync;
	output wire [4:0] o_vga_r;
	output wire [5:0] o_vga_g;
	output wire [4:0] o_vga_b;
	output wire o_sd_mosi;
	output wire o_sd_cs_n;
	input wire i_sd_miso;
	output wire o_sd_clk;
	reg [2:0] r_div_cnt = 3'd0;
	reg r_cpu_clk = 1'b0;
	reg [1:0] r_rst_n_sync = 2'b00;
	reg [24:0] r_heartbeat = 25'd0;
	wire w_cpu_rstn;
	wire [7:0] w_cpu_dat_i;
	wire [7:0] w_cpu_dat_o;
	wire [15:0] w_cpu_adr;
	wire w_cpu_m1_n;
	wire w_cpu_mreq_n;
	wire w_cpu_iorq_n;
	wire w_cpu_rd_n;
	wire w_cpu_wr_n;
	wire w_cpu_rfsh_n;
	wire w_cpu_halt_n;
	wire w_cpu_busak_n;
	wire [7:0] w_joypad1_state;
	wire [7:0] w_joypad2_state;
	wire [10:0] w_h_count;
	wire [10:0] w_v_count;
	wire w_h_blank;
	wire w_v_blank;
	wire w_active_video;
	wire [7:0] w_pixel_r;
	wire [7:0] w_pixel_g;
	wire [7:0] w_pixel_b;
	wire w_vdp_data_wr;
	wire w_vdp_data_rd;
	wire w_vdp_ctrl_wr;
	wire w_vdp_ctrl_rd;
	wire [7:0] w_vdp_wdata;
	wire w_psg_wr;
	wire [7:0] w_psg_wdata;
	wire w_map_int_n;
	wire w_cpu_int_n;
	wire w_psg_audio;
	wire [7:0] w_vdp_data_rdata;
	wire [7:0] w_vdp_ctrl_rdata;
	wire w_vdp_int_n;
	wire [7:0] w_vdp_reg0;
	wire [7:0] w_vdp_reg1;
	wire [7:0] w_vdp_reg2;
	wire [7:0] w_vdp_reg3;
	wire [7:0] w_vdp_reg4;
	wire [7:0] w_vdp_reg5;
	wire [7:0] w_vdp_reg6;
	wire [7:0] w_vdp_reg7;
	wire [7:0] w_vdp_reg8;
	wire [7:0] w_vdp_reg9;
	wire [7:0] w_vdp_reg10;
	wire w_line_int_n;
	wire w_sprite_ovr;
	wire w_sprite_col;
	wire w_vram_wr;
	wire [13:0] w_vram_addr;
	wire [7:0] w_vram_wdata;
	wire w_cram_wr;
	wire [4:0] w_cram_addr;
	wire [7:0] w_cram_wdata;
	wire [13:0] w_vram_cpu_rd_addr;
	wire [7:0] w_vram_cpu_rdata;
	assign w_cpu_rstn = r_rst_n_sync[1];
	assign w_cpu_int_n = (w_map_int_n & w_vdp_int_n) & w_line_int_n;
	assign w_joypad1_state = {6'b111111, i_ckey[1], i_ckey[0]};
	assign w_joypad2_state = 8'hff;
	assign o_leds[0] = ~r_heartbeat[24];
	assign o_leds[1] = w_cpu_mreq_n;
	assign o_dig = 4'hf;
	assign o_seg = {4'hf, ~w_cpu_adr[3:0]};
	assign o_beep = w_psg_audio;
	assign o_vga_r = w_pixel_r[7:3];
	assign o_vga_g = w_pixel_g[7:2];
	assign o_vga_b = w_pixel_b[7:3];
	assign o_sd_mosi = 1'b1;
	assign o_sd_cs_n = 1'b1;
	assign o_sd_clk = 1'b0;
	always @(posedge i_clk or negedge i_rstn) begin : CLK_DIVIDER
		if (!i_rstn) begin
			r_div_cnt <= 3'd0;
			r_cpu_clk <= 1'b0;
		end
		else if (r_div_cnt == 3'd6) begin
			r_div_cnt <= 3'd0;
			r_cpu_clk <= ~r_cpu_clk;
		end
		else
			r_div_cnt <= r_div_cnt + 3'd1;
	end
	always @(posedge r_cpu_clk or negedge i_rstn) begin : RST_SYNC
		if (!i_rstn)
			r_rst_n_sync <= 2'b00;
		else
			r_rst_n_sync <= {r_rst_n_sync[0], 1'b1};
	end
	always @(posedge r_cpu_clk or negedge w_cpu_rstn) begin : HEARTBEAT_COUNTER
		if (!w_cpu_rstn)
			r_heartbeat <= 25'd0;
		else
			r_heartbeat <= r_heartbeat + 25'd1;
	end
	z80 #(
		.A(16),
		.D(8)
	) u_z80(
		.i_clk(r_cpu_clk),
		.i_rstn(w_cpu_rstn),
		.i_wait_n(1'b1),
		.i_int_n(w_cpu_int_n),
		.i_nmi_n(1'b1),
		.i_busrq_n(1'b1),
		.i_dat(w_cpu_dat_i),
		.o_dat(w_cpu_dat_o),
		.o_adr(w_cpu_adr),
		.o_m1_n(w_cpu_m1_n),
		.o_mreq_n(w_cpu_mreq_n),
		.o_iorq_n(w_cpu_iorq_n),
		.o_rd_n(w_cpu_rd_n),
		.o_wr_n(w_cpu_wr_n),
		.o_rfsh_n(w_cpu_rfsh_n),
		.o_halt_n(w_cpu_halt_n),
		.o_busak_n(w_cpu_busak_n)
	);
	sms_cpu_map #(
		.ROM_DEPTH(ROM_DEPTH),
		.ROM_ADDR_BITS(ROM_ADDR_BITS)
	) u_sms_cpu_map(
		.i_clk(r_cpu_clk),
		.i_rstn(w_cpu_rstn),
		.i_cpu_addr(w_cpu_adr),
		.i_cpu_wdata(w_cpu_dat_o),
		.i_cpu_mreq_n(w_cpu_mreq_n),
		.i_cpu_iorq_n(w_cpu_iorq_n),
		.i_cpu_rd_n(w_cpu_rd_n),
		.i_cpu_wr_n(w_cpu_wr_n),
		.o_cpu_rdata(w_cpu_dat_i),
		.i_joypad1_state(w_joypad1_state),
		.i_joypad2_state(w_joypad2_state),
		.i_vdp_data_rdata(w_vdp_data_rdata),
		.i_vdp_ctrl_rdata(w_vdp_ctrl_rdata),
		.i_vdp_int_n(w_vdp_int_n),
		.o_vdp_data_wr(w_vdp_data_wr),
		.o_vdp_data_rd(w_vdp_data_rd),
		.o_vdp_ctrl_wr(w_vdp_ctrl_wr),
		.o_vdp_ctrl_rd(w_vdp_ctrl_rd),
		.o_vdp_wdata(w_vdp_wdata),
		.o_psg_wr(w_psg_wr),
		.o_psg_wdata(w_psg_wdata),
		.o_cpu_int_n(w_map_int_n)
	);
	sms_psg u_sms_psg(
		.i_clk(r_cpu_clk),
		.i_rstn(w_cpu_rstn),
		.i_wr(w_psg_wr),
		.i_data(w_psg_wdata),
		.o_audio(w_psg_audio)
	);
	sms_vdp_regs u_sms_vdp_regs(
		.i_clk(r_cpu_clk),
		.i_rstn(w_cpu_rstn),
		.i_vdp_data_wr(w_vdp_data_wr),
		.i_vdp_data_rd(w_vdp_data_rd),
		.i_vdp_ctrl_wr(w_vdp_ctrl_wr),
		.i_vdp_ctrl_rd(w_vdp_ctrl_rd),
		.i_vdp_wdata(w_vdp_wdata),
		.o_vdp_data_rdata(w_vdp_data_rdata),
		.o_vdp_ctrl_rdata(w_vdp_ctrl_rdata),
		.o_vram_cpu_rd_addr(w_vram_cpu_rd_addr),
		.i_vram_cpu_rdata(w_vram_cpu_rdata),
		.o_vram_wr(w_vram_wr),
		.o_vram_addr(w_vram_addr),
		.o_vram_wdata(w_vram_wdata),
		.o_cram_wr(w_cram_wr),
		.o_cram_addr(w_cram_addr),
		.o_cram_wdata(w_cram_wdata),
		.i_vsync_n(o_vga_vsync),
		.i_sprite_ovr(w_sprite_ovr),
		.i_sprite_col(w_sprite_col),
		.o_vdp_int_n(w_vdp_int_n),
		.o_reg0(w_vdp_reg0),
		.o_reg1(w_vdp_reg1),
		.o_reg2(w_vdp_reg2),
		.o_reg3(w_vdp_reg3),
		.o_reg4(w_vdp_reg4),
		.o_reg5(w_vdp_reg5),
		.o_reg6(w_vdp_reg6),
		.o_reg7(w_vdp_reg7),
		.o_reg8(w_vdp_reg8),
		.o_reg9(w_vdp_reg9),
		.o_reg10(w_vdp_reg10)
	);
	sms_vdp_render_ise u_sms_vdp_render(
		.i_clk(i_clk),
		.i_rstn(i_rstn),
		.i_vram_wr(w_vram_wr),
		.i_vram_addr(w_vram_addr),
		.i_vram_wdata(w_vram_wdata),
		.i_cram_wr(w_cram_wr),
		.i_cram_addr(w_cram_addr),
		.i_cram_wdata(w_cram_wdata),
		.i_vram_cpu_rd_addr(w_vram_cpu_rd_addr),
		.o_vram_cpu_rdata(w_vram_cpu_rdata),
		.i_reg0(w_vdp_reg0),
		.i_reg1(w_vdp_reg1),
		.i_reg2(w_vdp_reg2),
		.i_reg5(w_vdp_reg5),
		.i_reg6(w_vdp_reg6),
		.i_reg7(w_vdp_reg7),
		.i_reg8(w_vdp_reg8),
		.i_reg9(w_vdp_reg9),
		.i_reg10(w_vdp_reg10),
		.i_status_clr(w_vdp_ctrl_rd),
		.i_h_count(w_h_count),
		.i_v_count(w_v_count),
		.i_active_video(w_active_video),
		.o_r(w_pixel_r),
		.o_g(w_pixel_g),
		.o_b(w_pixel_b),
		.o_line_int_n(w_line_int_n),
		.o_sprite_ovr(w_sprite_ovr),
		.o_sprite_col(w_sprite_col)
	);
	vga_syn_counters u_vga_syn_counters(
		.i_clk(i_clk),
		.i_rstn(i_rstn),
		.o_h_count(w_h_count),
		.o_v_count(w_v_count),
		.o_h_sync(o_vga_hsync),
		.o_v_sync(o_vga_vsync),
		.o_h_blank(w_h_blank),
		.o_v_blank(w_v_blank),
		.o_active_video(w_active_video)
	);
endmodule
`default_nettype wire
`default_nettype none
module sms_psg (
	i_clk,
	i_rstn,
	i_wr,
	i_data,
	o_audio
);
	input wire i_clk;
	input wire i_rstn;
	input wire i_wr;
	input wire [7:0] i_data;
	output wire o_audio;
	reg [9:0] r_freq [0:2];
	reg [3:0] r_att [0:2];
	reg [1:0] r_noise_rate;
	reg r_noise_type;
	reg [3:0] r_noise_att;
	reg [1:0] r_latch_ch;
	reg r_latch_type;
	reg [9:0] r_cnt [0:2];
	reg r_out [0:2];
	reg [6:0] r_noise_cnt;
	reg [15:0] r_noise_lfsr;
	reg r_noise_out;
	reg [5:0] r_pwm_cnt;
	always @(posedge i_clk or negedge i_rstn) begin : WRITE_DECODE
		if (!i_rstn) begin
			begin : sv2v_autoblock_1
				reg signed [31:0] ii;
				for (ii = 0; ii < 3; ii = ii + 1)
					begin
						r_freq[ii] <= 10'd0;
						r_att[ii] <= 4'hf;
					end
			end
			r_noise_rate <= 2'b00;
			r_noise_type <= 1'b0;
			r_noise_att <= 4'hf;
			r_latch_ch <= 2'b00;
			r_latch_type <= 1'b0;
		end
		else if (i_wr) begin
			if (i_data[7]) begin
				r_latch_ch <= i_data[6:5];
				r_latch_type <= i_data[4];
				if (i_data[6:5] == 2'b11) begin
					if (i_data[4])
						r_noise_att <= i_data[3:0];
					else begin
						r_noise_rate <= i_data[1:0];
						r_noise_type <= i_data[2];
					end
				end
				else if (i_data[4])
					r_att[i_data[6:5]] <= i_data[3:0];
				else
					r_freq[i_data[6:5]][3:0] <= i_data[3:0];
			end
			else if ((r_latch_ch != 2'b11) && !r_latch_type)
				r_freq[r_latch_ch][9:4] <= i_data[5:0];
		end
	end
	integer tone_idx;
	always @(posedge i_clk or negedge i_rstn) begin : TONE_GEN
		for (tone_idx = 0; tone_idx < 3; tone_idx = tone_idx + 1)
			if (!i_rstn) begin
				r_cnt[tone_idx] <= 10'd0;
				r_out[tone_idx] <= 1'b0;
			end
			else if (r_cnt[tone_idx] == 10'd0) begin
				r_cnt[tone_idx] <= r_freq[tone_idx];
				if (r_freq[tone_idx] != 10'd0)
					r_out[tone_idx] <= ~r_out[tone_idx];
			end
			else
				r_cnt[tone_idx] <= r_cnt[tone_idx] - 10'd1;
	end
	always @(posedge i_clk or negedge i_rstn) begin : NOISE_GEN
		if (!i_rstn) begin
			r_noise_cnt <= 7'd0;
			r_noise_lfsr <= 16'h8000;
			r_noise_out <= 1'b0;
		end
		else if (r_noise_cnt == 7'd0) begin
			case (r_noise_rate)
				2'b00: r_noise_cnt <= 7'd15;
				2'b01: r_noise_cnt <= 7'd31;
				2'b10: r_noise_cnt <= 7'd63;
				default: r_noise_cnt <= 7'd31;
			endcase
			r_noise_out <= r_noise_lfsr[0];
			if (r_noise_type)
				r_noise_lfsr <= {r_noise_lfsr[0] ^ r_noise_lfsr[3], r_noise_lfsr[15:1]};
			else
				r_noise_lfsr <= {r_noise_lfsr[0], r_noise_lfsr[15:1]};
		end
		else
			r_noise_cnt <= r_noise_cnt - 7'd1;
	end
	wire [3:0] w_v0 = (r_out[0] ? 4'hf - r_att[0] : 4'h0);
	wire [3:0] w_v1 = (r_out[1] ? 4'hf - r_att[1] : 4'h0);
	wire [3:0] w_v2 = (r_out[2] ? 4'hf - r_att[2] : 4'h0);
	wire [3:0] w_vn = (r_noise_out ? 4'hf - r_noise_att : 4'h0);
	wire [5:0] w_mix = (({2'b00, w_v0} + {2'b00, w_v1}) + {2'b00, w_v2}) + {2'b00, w_vn};
	always @(posedge i_clk or negedge i_rstn) begin : PWM_CTR
		if (!i_rstn)
			r_pwm_cnt <= 6'd0;
		else
			r_pwm_cnt <= r_pwm_cnt + 6'd1;
	end
	assign o_audio = r_pwm_cnt < w_mix;
endmodule
`default_nettype wire
`default_nettype none
`default_nettype wire
`default_nettype none
module sms_vdp_regs (
	i_clk,
	i_rstn,
	i_vdp_data_wr,
	i_vdp_data_rd,
	i_vdp_ctrl_wr,
	i_vdp_ctrl_rd,
	i_vdp_wdata,
	o_vdp_data_rdata,
	o_vdp_ctrl_rdata,
	o_vram_cpu_rd_addr,
	i_vram_cpu_rdata,
	o_vram_wr,
	o_vram_addr,
	o_vram_wdata,
	o_cram_wr,
	o_cram_addr,
	o_cram_wdata,
	i_vsync_n,
	i_sprite_ovr,
	i_sprite_col,
	o_vdp_int_n,
	o_reg0,
	o_reg1,
	o_reg2,
	o_reg3,
	o_reg4,
	o_reg5,
	o_reg6,
	o_reg7,
	o_reg8,
	o_reg9,
	o_reg10
);
	reg _sv2v_0;
	input wire i_clk;
	input wire i_rstn;
	input wire i_vdp_data_wr;
	input wire i_vdp_data_rd;
	input wire i_vdp_ctrl_wr;
	input wire i_vdp_ctrl_rd;
	input wire [7:0] i_vdp_wdata;
	output reg [7:0] o_vdp_data_rdata;
	output wire [7:0] o_vdp_ctrl_rdata;
	output wire [13:0] o_vram_cpu_rd_addr;
	input wire [7:0] i_vram_cpu_rdata;
	output reg o_vram_wr;
	output reg [13:0] o_vram_addr;
	output reg [7:0] o_vram_wdata;
	output reg o_cram_wr;
	output reg [4:0] o_cram_addr;
	output reg [7:0] o_cram_wdata;
	input wire i_vsync_n;
	input wire i_sprite_ovr;
	input wire i_sprite_col;
	output wire o_vdp_int_n;
	output wire [7:0] o_reg0;
	output wire [7:0] o_reg1;
	output wire [7:0] o_reg2;
	output wire [7:0] o_reg3;
	output wire [7:0] o_reg4;
	output wire [7:0] o_reg5;
	output wire [7:0] o_reg6;
	output wire [7:0] o_reg7;
	output wire [7:0] o_reg8;
	output wire [7:0] o_reg9;
	output wire [7:0] o_reg10;
	localparam signed [31:0] NUM_REGS = 11;
	localparam [1:0] MODE_VRAM_RD = 2'b00;
	localparam [1:0] MODE_VRAM_WR = 2'b01;
	localparam [1:0] MODE_REG_WR = 2'b10;
	localparam [1:0] MODE_CRAM_WR = 2'b11;
	reg [7:0] r_vdp_reg [0:10];
	reg [13:0] r_vdp_addr;
	reg [1:0] r_vdp_mode;
	reg r_cmd_first;
	reg [7:0] r_cmd_lo;
	reg r_status_vblank;
	reg r_status_ovr;
	reg r_status_col;
	reg [7:0] r_last_ctrl_status_read;
	reg r_int_pending;
	reg r_vsync_prev;
	reg r_ctrl_wr_prev;
	wire w_vsync_rise;
	wire w_ie;
	wire w_ctrl_wr_pulse;
	assign w_vsync_rise = ~i_vsync_n & ~r_vsync_prev;
	assign w_ie = r_vdp_reg[1][5];
	assign w_ctrl_wr_pulse = i_vdp_ctrl_wr & ~r_ctrl_wr_prev;
	assign o_vdp_int_n = ~(r_int_pending & w_ie);
	assign o_vdp_ctrl_rdata = {r_status_vblank, r_status_ovr, r_status_col, 5'b00000};
	assign o_vram_cpu_rd_addr = r_vdp_addr;
	always @(*) begin
		if (_sv2v_0)
			;
		if (r_vdp_mode == MODE_VRAM_RD)
			o_vdp_data_rdata = i_vram_cpu_rdata;
		else
			o_vdp_data_rdata = 8'hff;
	end
	assign o_reg0 = r_vdp_reg[0];
	assign o_reg1 = r_vdp_reg[1];
	assign o_reg2 = r_vdp_reg[2];
	assign o_reg3 = r_vdp_reg[3];
	assign o_reg4 = r_vdp_reg[4];
	assign o_reg5 = r_vdp_reg[5];
	assign o_reg6 = r_vdp_reg[6];
	assign o_reg7 = r_vdp_reg[7];
	assign o_reg8 = r_vdp_reg[8];
	assign o_reg9 = r_vdp_reg[9];
	assign o_reg10 = r_vdp_reg[10];
	function automatic signed [3:0] sv2v_cast_4_signed;
		input reg signed [3:0] inp;
		sv2v_cast_4_signed = inp;
	endfunction
	always @(posedge i_clk or negedge i_rstn) begin : VDP_REGS_FF
		if (!i_rstn) begin
			r_vdp_reg[0] <= 8'h36;
			r_vdp_reg[1] <= 8'h80;
			r_vdp_reg[2] <= 8'hff;
			r_vdp_reg[3] <= 8'hff;
			r_vdp_reg[4] <= 8'hff;
			r_vdp_reg[5] <= 8'hff;
			r_vdp_reg[6] <= 8'hfb;
			r_vdp_reg[7] <= 8'h00;
			r_vdp_reg[8] <= 8'h00;
			r_vdp_reg[9] <= 8'h00;
			r_vdp_reg[10] <= 8'hff;
			r_vdp_addr <= 14'd0;
			r_vdp_mode <= MODE_VRAM_RD;
			r_cmd_first <= 1'b1;
			r_cmd_lo <= 8'h00;
			o_vram_wr <= 1'b0;
			o_vram_addr <= 14'd0;
			o_vram_wdata <= 8'h00;
			o_cram_wr <= 1'b0;
			o_cram_addr <= 5'd0;
			o_cram_wdata <= 8'h00;
			r_status_vblank <= 1'b0;
			r_status_ovr <= 1'b0;
			r_status_col <= 1'b0;
			r_last_ctrl_status_read <= 8'h00;
			r_int_pending <= 1'b0;
			r_vsync_prev <= 1'b0;
			r_ctrl_wr_prev <= 1'b0;
		end
		else begin
			o_vram_wr <= 1'b0;
			o_cram_wr <= 1'b0;
			r_ctrl_wr_prev <= i_vdp_ctrl_wr;
			r_vsync_prev <= ~i_vsync_n;
			if (w_vsync_rise) begin
				r_status_vblank <= 1'b1;
				r_int_pending <= 1'b1;
			end
			if (i_sprite_ovr)
				r_status_ovr <= 1'b1;
			if (i_sprite_col)
				r_status_col <= 1'b1;
			if (i_vdp_ctrl_rd) begin
				r_last_ctrl_status_read <= {r_status_vblank, r_status_ovr, r_status_col, 5'b00000};
				r_status_vblank <= 1'b0;
				r_status_ovr <= 1'b0;
				r_status_col <= 1'b0;
				r_int_pending <= 1'b0;
			end
			if (i_vdp_data_wr) begin
				r_cmd_first <= 1'b1;
				case (r_vdp_mode)
					MODE_VRAM_WR: begin
						o_vram_wr <= 1'b1;
						o_vram_addr <= r_vdp_addr;
						o_vram_wdata <= i_vdp_wdata;
						r_vdp_addr <= r_vdp_addr + 14'd1;
					end
					MODE_CRAM_WR: begin
						o_cram_wr <= 1'b1;
						o_cram_addr <= r_vdp_addr[4:0];
						o_cram_wdata <= i_vdp_wdata;
						r_vdp_addr <= r_vdp_addr + 14'd1;
					end
					default: r_vdp_addr <= r_vdp_addr + 14'd1;
				endcase
			end
			else if (i_vdp_data_rd) begin
				r_cmd_first <= 1'b1;
				r_vdp_addr <= r_vdp_addr + 14'd1;
			end
			else if (w_ctrl_wr_pulse) begin
				if (r_cmd_first) begin
					r_cmd_lo <= i_vdp_wdata;
					r_cmd_first <= 1'b0;
				end
				else begin
					r_vdp_mode <= i_vdp_wdata[7:6];
					r_vdp_addr <= {i_vdp_wdata[5:0], r_cmd_lo};
					r_cmd_first <= 1'b1;
					if (i_vdp_wdata[7:6] == MODE_REG_WR)
						$display("INFO: VDP reg write r%0d <= 0x%02h", i_vdp_wdata[3:0], r_cmd_lo);
					else if (i_vdp_wdata[7:6] == MODE_VRAM_WR)
						$display("INFO: VDP VRAM write addr=0x%04h", {i_vdp_wdata[5:0], r_cmd_lo});
					else if (i_vdp_wdata[7:6] == MODE_CRAM_WR)
						$display("INFO: VDP CRAM write addr=0x%02h", r_cmd_lo[4:0]);
					if (i_vdp_wdata[7:6] == MODE_REG_WR) begin
						if (i_vdp_wdata[3:0] < sv2v_cast_4_signed(NUM_REGS))
							r_vdp_reg[i_vdp_wdata[3:0]] <= r_cmd_lo;
					end
				end
			end
		end
	end
	initial _sv2v_0 = 0;
endmodule
`default_nettype wire
`default_nettype none
`default_nettype wire
`default_nettype none
module sms_vdp_render_ise (
	i_clk,
	i_rstn,
	i_vram_wr,
	i_vram_addr,
	i_vram_wdata,
	i_cram_wr,
	i_cram_addr,
	i_cram_wdata,
	i_vram_cpu_rd_addr,
	o_vram_cpu_rdata,
	i_reg0,
	i_reg1,
	i_reg2,
	i_reg5,
	i_reg6,
	i_reg7,
	i_reg8,
	i_reg9,
	i_reg10,
	i_status_clr,
	i_h_count,
	i_v_count,
	i_active_video,
	o_r,
	o_g,
	o_b,
	o_line_int_n,
	o_sprite_ovr,
	o_sprite_col
);
	input wire i_clk;
	input wire i_rstn;
	input wire i_vram_wr;
	input wire [13:0] i_vram_addr;
	input wire [7:0] i_vram_wdata;
	input wire i_cram_wr;
	input wire [4:0] i_cram_addr;
	input wire [7:0] i_cram_wdata;
	input wire [13:0] i_vram_cpu_rd_addr;
	output wire [7:0] o_vram_cpu_rdata;
	input wire [7:0] i_reg0;
	input wire [7:0] i_reg1;
	input wire [7:0] i_reg2;
	input wire [7:0] i_reg5;
	input wire [7:0] i_reg6;
	input wire [7:0] i_reg7;
	input wire [7:0] i_reg8;
	input wire [7:0] i_reg9;
	input wire [7:0] i_reg10;
	input wire i_status_clr;
	input wire [10:0] i_h_count;
	input wire [10:0] i_v_count;
	input wire i_active_video;
	output wire [7:0] o_r;
	output wire [7:0] o_g;
	output wire [7:0] o_b;
	output wire o_line_int_n;
	output wire o_sprite_ovr;
	output wire o_sprite_col;
	wire w_sms_active;
	wire [8:0] w_sms_x;
	wire [8:0] w_sms_y;
	wire [7:0] w_vram_pixel_data;
	wire [13:0] w_vram_render_addr;
	wire [13:0] w_vram_cpu_addr;
	wire w_pixel_on;
	wire [7:0] w_color;
	reg [2:0] r_pixel_bit;
	reg r_sms_active;
	reg [7:0] r_color0;
	reg [7:0] r_color1;
	assign w_sms_active = (((i_active_video && (i_h_count >= 11'd64)) && (i_h_count < 11'd576)) && (i_v_count >= 11'd48)) && (i_v_count < 11'd432);
	assign w_sms_x = (i_h_count - 11'd64) >> 1;
	assign w_sms_y = (i_v_count - 11'd48) >> 1;
	assign w_vram_render_addr = {1'b0, w_sms_y[7:0], 5'b00000} + {9'd0, w_sms_x[7:3]};
	assign w_vram_cpu_addr = (i_vram_wr ? i_vram_addr : i_vram_cpu_rd_addr);
	assign w_pixel_on = w_vram_pixel_data[3'd7 - r_pixel_bit];
	assign w_color = (w_pixel_on ? r_color1 : r_color0);
	assign o_r = (r_sms_active ? {4 {w_color[1:0]}} : 8'h00);
	assign o_g = (r_sms_active ? {4 {w_color[3:2]}} : 8'h00);
	assign o_b = (r_sms_active ? {4 {w_color[5:4]}} : 8'h00);
	assign o_line_int_n = 1'b1;
	assign o_sprite_ovr = 1'b0;
	assign o_sprite_col = 1'b0;
	always @(posedge i_clk)
		if (!i_rstn) begin
			r_pixel_bit <= 3'd0;
			r_sms_active <= 1'b0;
			r_color0 <= 8'h00;
			r_color1 <= 8'h3f;
		end
		else begin
			r_pixel_bit <= w_sms_x[2:0];
			r_sms_active <= w_sms_active;
			if (i_cram_wr && (i_cram_addr == 5'd0))
				r_color0 <= i_cram_wdata;
			if (i_cram_wr && (i_cram_addr == 5'd1))
				r_color1 <= i_cram_wdata;
		end
	sms_vram vram(
		.i_clk(i_clk),
		.i_cpu_addr(w_vram_cpu_addr),
		.i_cpu_write(i_vram_wr),
		.i_cpu_wdata(i_vram_wdata),
		.o_cpu_rdata(o_vram_cpu_rdata),
		.i_render_addr(w_vram_render_addr),
		.o_render_rdata(w_vram_pixel_data)
	);
endmodule
`default_nettype wire
`default_nettype none
module sms_vram (
	i_clk,
	i_cpu_addr,
	i_cpu_write,
	i_cpu_wdata,
	o_cpu_rdata,
	i_render_addr,
	o_render_rdata
);
	input wire i_clk;
	input wire [13:0] i_cpu_addr;
	input wire i_cpu_write;
	input wire [7:0] i_cpu_wdata;
	output wire [7:0] o_cpu_rdata;
	input wire [13:0] i_render_addr;
	output wire [7:0] o_render_rdata;
	RAMB16_S1_S1 #(
		.WRITE_MODE_A("READ_FIRST"),
		.WRITE_MODE_B("READ_FIRST")
	) ram_bit_0(
		.CLKA(i_clk),
		.ENA(1'b1),
		.SSRA(1'b0),
		.WEA(i_cpu_write),
		.ADDRA(i_cpu_addr),
		.DIA(i_cpu_wdata[0]),
		.DOA(o_cpu_rdata[0]),
		.CLKB(i_clk),
		.ENB(1'b1),
		.SSRB(1'b0),
		.WEB(1'b0),
		.ADDRB(i_render_addr),
		.DIB(1'b0),
		.DOB(o_render_rdata[0])
	);
	RAMB16_S1_S1 #(
		.WRITE_MODE_A("READ_FIRST"),
		.WRITE_MODE_B("READ_FIRST")
	) ram_bit_1(
		.CLKA(i_clk),
		.ENA(1'b1),
		.SSRA(1'b0),
		.WEA(i_cpu_write),
		.ADDRA(i_cpu_addr),
		.DIA(i_cpu_wdata[1]),
		.DOA(o_cpu_rdata[1]),
		.CLKB(i_clk),
		.ENB(1'b1),
		.SSRB(1'b0),
		.WEB(1'b0),
		.ADDRB(i_render_addr),
		.DIB(1'b0),
		.DOB(o_render_rdata[1])
	);
	RAMB16_S1_S1 #(
		.WRITE_MODE_A("READ_FIRST"),
		.WRITE_MODE_B("READ_FIRST")
	) ram_bit_2(
		.CLKA(i_clk),
		.ENA(1'b1),
		.SSRA(1'b0),
		.WEA(i_cpu_write),
		.ADDRA(i_cpu_addr),
		.DIA(i_cpu_wdata[2]),
		.DOA(o_cpu_rdata[2]),
		.CLKB(i_clk),
		.ENB(1'b1),
		.SSRB(1'b0),
		.WEB(1'b0),
		.ADDRB(i_render_addr),
		.DIB(1'b0),
		.DOB(o_render_rdata[2])
	);
	RAMB16_S1_S1 #(
		.WRITE_MODE_A("READ_FIRST"),
		.WRITE_MODE_B("READ_FIRST")
	) ram_bit_3(
		.CLKA(i_clk),
		.ENA(1'b1),
		.SSRA(1'b0),
		.WEA(i_cpu_write),
		.ADDRA(i_cpu_addr),
		.DIA(i_cpu_wdata[3]),
		.DOA(o_cpu_rdata[3]),
		.CLKB(i_clk),
		.ENB(1'b1),
		.SSRB(1'b0),
		.WEB(1'b0),
		.ADDRB(i_render_addr),
		.DIB(1'b0),
		.DOB(o_render_rdata[3])
	);
	RAMB16_S1_S1 #(
		.WRITE_MODE_A("READ_FIRST"),
		.WRITE_MODE_B("READ_FIRST")
	) ram_bit_4(
		.CLKA(i_clk),
		.ENA(1'b1),
		.SSRA(1'b0),
		.WEA(i_cpu_write),
		.ADDRA(i_cpu_addr),
		.DIA(i_cpu_wdata[4]),
		.DOA(o_cpu_rdata[4]),
		.CLKB(i_clk),
		.ENB(1'b1),
		.SSRB(1'b0),
		.WEB(1'b0),
		.ADDRB(i_render_addr),
		.DIB(1'b0),
		.DOB(o_render_rdata[4])
	);
	RAMB16_S1_S1 #(
		.WRITE_MODE_A("READ_FIRST"),
		.WRITE_MODE_B("READ_FIRST")
	) ram_bit_5(
		.CLKA(i_clk),
		.ENA(1'b1),
		.SSRA(1'b0),
		.WEA(i_cpu_write),
		.ADDRA(i_cpu_addr),
		.DIA(i_cpu_wdata[5]),
		.DOA(o_cpu_rdata[5]),
		.CLKB(i_clk),
		.ENB(1'b1),
		.SSRB(1'b0),
		.WEB(1'b0),
		.ADDRB(i_render_addr),
		.DIB(1'b0),
		.DOB(o_render_rdata[5])
	);
	RAMB16_S1_S1 #(
		.WRITE_MODE_A("READ_FIRST"),
		.WRITE_MODE_B("READ_FIRST")
	) ram_bit_6(
		.CLKA(i_clk),
		.ENA(1'b1),
		.SSRA(1'b0),
		.WEA(i_cpu_write),
		.ADDRA(i_cpu_addr),
		.DIA(i_cpu_wdata[6]),
		.DOA(o_cpu_rdata[6]),
		.CLKB(i_clk),
		.ENB(1'b1),
		.SSRB(1'b0),
		.WEB(1'b0),
		.ADDRB(i_render_addr),
		.DIB(1'b0),
		.DOB(o_render_rdata[6])
	);
	RAMB16_S1_S1 #(
		.WRITE_MODE_A("READ_FIRST"),
		.WRITE_MODE_B("READ_FIRST")
	) ram_bit_7(
		.CLKA(i_clk),
		.ENA(1'b1),
		.SSRA(1'b0),
		.WEA(i_cpu_write),
		.ADDRA(i_cpu_addr),
		.DIA(i_cpu_wdata[7]),
		.DOA(o_cpu_rdata[7]),
		.CLKB(i_clk),
		.ENB(1'b1),
		.SSRB(1'b0),
		.WEB(1'b0),
		.ADDRB(i_render_addr),
		.DIB(1'b0),
		.DOB(o_render_rdata[7])
	);
endmodule
`default_nettype wire
`default_nettype none
module sms_wram (
	i_clk,
	i_addr,
	i_write,
	i_wdata,
	o_rdata
);
	input wire i_clk;
	input wire [12:0] i_addr;
	input wire i_write;
	input wire [7:0] i_wdata;
	output wire [7:0] o_rdata;
	RAMB16_S2 #(.WRITE_MODE("READ_FIRST")) ram_lane_0(
		.CLK(i_clk),
		.EN(1'b1),
		.SSR(1'b0),
		.WE(i_write),
		.ADDR(i_addr),
		.DI(i_wdata[1:0]),
		.DO(o_rdata[1:0])
	);
	RAMB16_S2 #(.WRITE_MODE("READ_FIRST")) ram_lane_1(
		.CLK(i_clk),
		.EN(1'b1),
		.SSR(1'b0),
		.WE(i_write),
		.ADDR(i_addr),
		.DI(i_wdata[3:2]),
		.DO(o_rdata[3:2])
	);
	RAMB16_S2 #(.WRITE_MODE("READ_FIRST")) ram_lane_2(
		.CLK(i_clk),
		.EN(1'b1),
		.SSR(1'b0),
		.WE(i_write),
		.ADDR(i_addr),
		.DI(i_wdata[5:4]),
		.DO(o_rdata[5:4])
	);
	RAMB16_S2 #(.WRITE_MODE("READ_FIRST")) ram_lane_3(
		.CLK(i_clk),
		.EN(1'b1),
		.SSR(1'b0),
		.WE(i_write),
		.ADDR(i_addr),
		.DI(i_wdata[7:6]),
		.DO(o_rdata[7:6])
	);
endmodule
`default_nettype wire