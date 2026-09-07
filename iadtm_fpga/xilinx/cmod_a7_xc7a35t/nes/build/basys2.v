`default_nettype none
module mos_6502 (
	i_clk,
	i_rst_n,
	i_phi1,
	i_m2_ext,
	i_irq_n,
	i_nmi_n,
	i_ready_n,
	i_so_n,
	i_dat,
	o_dat,
	o_adr,
	o_rd_wr_n,
	o_sync,
	o_phi2_stopped
);
	parameter integer A = 16;
	parameter integer D = 8;
	input wire i_clk;
	input wire i_rst_n;
	input wire i_phi1;
	input wire i_m2_ext;
	input wire i_irq_n;
	input wire i_nmi_n;
	input wire i_ready_n;
	input wire i_so_n;
	input wire [D - 1:0] i_dat;
	output wire [D - 1:0] o_dat;
	output wire [A - 1:0] o_adr;
	output wire o_rd_wr_n;
	output wire o_sync;
	output wire o_phi2_stopped;
	localparam [3:0] CLS_STA = 4'd3;
	localparam [3:0] CLS_STX = 4'd4;
	localparam [3:0] CLS_STY = 4'd5;
	wire [A - 1:0] w_pc_q;
	wire w_pc_inc;
	wire w_pc_load;
	wire [D - 1:0] w_ir_opcode;
	wire w_ir_valid;
	wire w_ir_load;
	wire [3:0] w_dec_alu_op;
	wire [2:0] w_dec_addr_mode;
	wire [3:0] w_dec_instr_class;
	wire [2:0] w_dec_reg_dest;
	wire w_dec_is_write;
	wire w_dec_is_rmw;
	wire w_dec_is_branch;
	wire w_dec_is_jump;
	wire w_dec_is_indirect_jump;
	wire w_dec_is_sta;
	wire w_dec_is_stx;
	wire w_dec_is_sty;
	wire w_ctrl_mem_read;
	wire w_ctrl_mem_write;
	wire w_ctrl_we_a;
	wire w_ctrl_we_x;
	wire w_ctrl_we_y;
	wire w_ctrl_we_sp;
	wire w_ctrl_we_p;
	wire w_ctrl_op_lo_load;
	wire w_ctrl_op_hi_load;
	wire w_ctrl_ind_lo_load;
	wire w_ctrl_ind_hi_load;
	wire [3:0] w_ctrl_alu_op;
	wire [2:0] w_ctrl_addr_mode;
	wire [4:0] w_ctrl_state;
	wire w_ctrl_reset_vector_active;
	wire [D - 1:0] w_reg_a_q;
	wire [D - 1:0] w_reg_x_q;
	wire [D - 1:0] w_reg_y_q;
	wire [D - 1:0] w_reg_sp_q;
	wire [D - 1:0] w_reg_p_q;
	wire [D - 1:0] w_alu_y;
	wire w_alu_n;
	wire w_alu_z;
	wire w_alu_c;
	wire w_alu_v;
	wire w_is_clc;
	wire w_is_sec;
	wire w_is_clv;
	wire w_is_cli;
	wire w_is_sei;
	wire w_is_cld;
	wire w_is_sed;
	wire w_is_status_ctl;
	wire [A - 1:0] w_eff_addr;
	wire [A - 1:0] w_eff_addr_final;
	wire [D - 1:0] w_bus_rdata;
	wire w_is_jsr;
	wire w_is_rts;
	wire w_is_brk;
	wire w_is_rti;
	wire w_irq_pending;
	wire w_nmi_pending;
	wire [D - 1:0] w_reg_a_d;
	wire [A - 1:0] w_pc_stack_base;
	wire [D - 1:0] w_p_next;
	wire w_we_p;
	wire [D - 1:0] w_op_lo;
	wire [D - 1:0] w_op_hi;
	wire [D - 1:0] w_ind_lo;
	wire [D - 1:0] w_ind_hi;
	wire [D - 1:0] w_rmw_q;
	wire w_unused_phi1;
	wire w_unused;
	wire w_is_pha;
	wire w_is_pla;
	wire w_is_php;
	wire w_is_plp;
	wire w_is_tax;
	wire w_is_txa;
	wire w_is_tay;
	wire w_is_tya;
	wire w_is_tsx;
	wire w_is_txs;
	wire w_is_inx;
	wire w_is_iny;
	wire w_is_dex;
	wire w_is_dey;
	wire [D - 1:0] w_flag_source;
	wire [D - 1:0] w_sp_next;
	wire [A - 1:0] w_branch_target;
	wire w_branch_taken;
	wire w_abs_x_mode;
	wire w_abs_y_mode;
	wire w_izx_mode;
	wire w_izy_mode;
	assign w_flag_source = (w_is_pla || w_is_plp ? w_bus_rdata : w_alu_y);
	assign w_reg_a_d = (w_is_pla || w_is_plp ? w_bus_rdata : w_alu_y);
	function automatic [A - 1:0] sv2v_cast_558F5;
		input reg [A - 1:0] inp;
		sv2v_cast_558F5 = inp;
	endfunction
	assign w_pc_stack_base = (w_is_jsr ? w_pc_q - sv2v_cast_558F5(16'd1) : (w_is_brk ? w_pc_q + sv2v_cast_558F5(16'd1) : w_pc_q));
	function automatic [D - 1:0] sv2v_cast_42340;
		input reg [D - 1:0] inp;
		sv2v_cast_42340 = inp;
	endfunction
	assign w_sp_next = (w_is_txs ? w_alu_y : ((((((((((((w_ctrl_state == 5'd5) && (((w_is_pha || w_is_pla) || w_is_php) || w_is_plp)) || (w_ctrl_state == 5'd7)) || (w_ctrl_state == 5'd8)) || (w_ctrl_state == 5'd13)) || (w_ctrl_state == 5'd14)) || (w_ctrl_state == 5'd15)) || (w_ctrl_state == 5'd10)) || (w_ctrl_state == 5'd11)) || (w_ctrl_state == 5'd19)) || (w_ctrl_state == 5'd20)) || (w_ctrl_state == 5'd21) ? (((((((w_ctrl_state == 5'd5) && (w_is_pla || w_is_plp)) || (w_ctrl_state == 5'd10)) || (w_ctrl_state == 5'd11)) || (w_ctrl_state == 5'd19)) || (w_ctrl_state == 5'd20)) || (w_ctrl_state == 5'd21) ? w_reg_sp_q + sv2v_cast_42340(8'd1) : w_reg_sp_q - sv2v_cast_42340(8'd1)) : w_reg_sp_q));
	assign o_sync = w_ir_load;
	assign o_phi2_stopped = ~i_ready_n;
	assign w_unused_phi1 = i_phi1;
	assign w_unused = &{1'b0, w_alu_n, w_eff_addr, w_is_jsr, w_is_brk, w_is_rti, w_flag_source, w_dec_is_sta};
	mos_6502_operand_latch #(.D(D)) u_operand_latch(
		.i_clk(i_clk),
		.i_rst_n(i_rst_n),
		.i_op_lo_load(w_ctrl_op_lo_load),
		.i_op_hi_load(w_ctrl_op_hi_load),
		.i_ind_lo_load(w_ctrl_ind_lo_load),
		.i_ind_hi_load(w_ctrl_ind_hi_load),
		.i_bus_rdata(w_bus_rdata),
		.i_alu_y(w_alu_y),
		.i_ctrl_state(w_ctrl_state),
		.o_op_lo(w_op_lo),
		.o_op_hi(w_op_hi),
		.o_ind_lo(w_ind_lo),
		.o_ind_hi(w_ind_hi),
		.o_rmw_q(w_rmw_q)
	);
	mos_6502_program_counter #(.A(A)) u_program_counter(
		.i_clk(i_clk),
		.i_rst_n(i_rst_n),
		.i_inc(w_pc_inc),
		.i_load(w_pc_load),
		.i_ctrl_state(w_ctrl_state),
		.i_is_jump(w_dec_is_jump),
		.i_is_branch(w_dec_is_branch),
		.i_is_rts(w_is_rts),
		.i_branch_taken(w_branch_taken),
		.i_branch_target(w_branch_target),
		.i_eff_addr_final(w_eff_addr_final),
		.i_pc_return({w_op_hi, w_op_lo}),
		.i_op_lo(w_op_lo),
		.i_op_hi(w_op_hi),
		.i_ind_lo(w_ind_lo),
		.i_ind_hi(w_ind_hi),
		.i_next_pc(sv2v_cast_558F5(16'd0)),
		.o_pc(w_pc_q)
	);
	mos_6502_instruction_register #(.D(D)) u_instruction_register(
		.i_clk(i_clk),
		.i_rst_n(i_rst_n),
		.i_load(w_ir_load),
		.i_data(w_bus_rdata),
		.o_opcode(w_ir_opcode),
		.o_ir_valid(w_ir_valid)
	);
	mos_6502_decoder #(.D(D)) u_decoder(
		.i_opcode(w_ir_opcode),
		.o_alu_op(w_dec_alu_op),
		.o_addr_mode(w_dec_addr_mode),
		.o_instr_class(w_dec_instr_class),
		.o_reg_dest(w_dec_reg_dest),
		.o_is_write(w_dec_is_write),
		.o_is_rmw(w_dec_is_rmw),
		.o_is_branch(w_dec_is_branch),
		.o_is_jump(w_dec_is_jump),
		.o_is_indirect_jump(w_dec_is_indirect_jump),
		.o_is_pha(w_is_pha),
		.o_is_pla(w_is_pla),
		.o_is_php(w_is_php),
		.o_is_plp(w_is_plp),
		.o_is_tax(w_is_tax),
		.o_is_txa(w_is_txa),
		.o_is_tay(w_is_tay),
		.o_is_tya(w_is_tya),
		.o_is_tsx(w_is_tsx),
		.o_is_txs(w_is_txs),
		.o_is_inx(w_is_inx),
		.o_is_iny(w_is_iny),
		.o_is_dex(w_is_dex),
		.o_is_dey(w_is_dey),
		.o_is_jsr(w_is_jsr),
		.o_is_rts(w_is_rts),
		.o_is_brk(w_is_brk),
		.o_is_rti(w_is_rti),
		.o_abs_x_mode(w_abs_x_mode),
		.o_abs_y_mode(w_abs_y_mode),
		.o_izx_mode(w_izx_mode),
		.o_izy_mode(w_izy_mode),
		.o_is_clc(w_is_clc),
		.o_is_sec(w_is_sec),
		.o_is_clv(w_is_clv),
		.o_is_cli(w_is_cli),
		.o_is_sei(w_is_sei),
		.o_is_cld(w_is_cld),
		.o_is_sed(w_is_sed),
		.o_is_status_ctl(w_is_status_ctl),
		.o_is_sta(w_dec_is_sta),
		.o_is_stx(w_dec_is_stx),
		.o_is_sty(w_dec_is_sty)
	);
	mos_6502_control_unit u_control_unit(
		.i_clk(i_clk),
		.i_rst_n(i_rst_n),
		.i_m2(i_m2_ext),
		.i_ready_n(i_ready_n),
		.i_ir_valid(w_ir_valid),
		.i_irq_pending(w_irq_pending),
		.i_nmi_pending(w_nmi_pending),
		.i_opcode(w_ir_opcode),
		.i_is_branch(w_dec_is_branch),
		.i_is_jump(w_dec_is_jump),
		.i_is_store(w_dec_is_write),
		.i_is_rmw(w_dec_is_rmw),
		.i_dec_alu_op(w_dec_alu_op),
		.i_addr_mode(w_dec_addr_mode),
		.i_reg_dest(w_dec_reg_dest),
		.o_pc_inc(w_pc_inc),
		.o_pc_load(w_pc_load),
		.o_ir_load(w_ir_load),
		.o_mem_read(w_ctrl_mem_read),
		.o_mem_write(w_ctrl_mem_write),
		.o_we_a(w_ctrl_we_a),
		.o_we_x(w_ctrl_we_x),
		.o_we_y(w_ctrl_we_y),
		.o_we_sp(w_ctrl_we_sp),
		.o_we_p(w_ctrl_we_p),
		.o_op_lo_load(w_ctrl_op_lo_load),
		.o_op_hi_load(w_ctrl_op_hi_load),
		.o_ind_lo_load(w_ctrl_ind_lo_load),
		.o_ind_hi_load(w_ctrl_ind_hi_load),
		.o_reset_vector_active(w_ctrl_reset_vector_active),
		.o_alu_op(w_ctrl_alu_op),
		.o_addr_mode(w_ctrl_addr_mode),
		.o_state(w_ctrl_state)
	);
	mos_6502_register_file #(.D(D)) u_register_file(
		.i_clk(i_clk),
		.i_rst_n(i_rst_n),
		.i_we_a(w_ctrl_we_a),
		.i_we_x(w_ctrl_we_x),
		.i_we_y(w_ctrl_we_y),
		.i_we_sp(w_ctrl_we_sp),
		.i_we_p(w_we_p),
		.i_a(w_reg_a_d),
		.i_x(w_alu_y),
		.i_y(w_alu_y),
		.i_sp(w_sp_next),
		.i_p(w_p_next),
		.o_a(w_reg_a_q),
		.o_x(w_reg_x_q),
		.o_y(w_reg_y_q),
		.o_sp(w_reg_sp_q),
		.o_p(w_reg_p_q)
	);
	mos_6502_alu #(.D(D)) u_alu(
		.i_ctrl_state(w_ctrl_state),
		.i_dec_is_branch(w_dec_is_branch),
		.i_dec_reg_dest(w_dec_reg_dest),
		.i_is_tax(w_is_tax),
		.i_is_tay(w_is_tay),
		.i_is_txa(w_is_txa),
		.i_is_tya(w_is_tya),
		.i_is_tsx(w_is_tsx),
		.i_is_txs(w_is_txs),
		.i_is_inx(w_is_inx),
		.i_is_iny(w_is_iny),
		.i_is_dex(w_is_dex),
		.i_is_dey(w_is_dey),
		.i_reg_a(w_reg_a_q),
		.i_reg_x(w_reg_x_q),
		.i_reg_y(w_reg_y_q),
		.i_reg_sp(w_reg_sp_q),
		.i_op_lo(w_op_lo),
		.i_bus_rdata(w_bus_rdata),
		.i_carry(w_reg_p_q[0]),
		.i_decimal(w_reg_p_q[3]),
		.i_op(w_ctrl_alu_op),
		.o_y(w_alu_y),
		.o_n(w_alu_n),
		.o_z(w_alu_z),
		.o_c(w_alu_c),
		.o_v(w_alu_v)
	);
	mos_6502_address_unit #(
		.A(A),
		.D(D)
	) u_address_unit(
		.i_pc(w_pc_q),
		.i_a(w_reg_a_q),
		.i_x(w_reg_x_q),
		.i_y(w_reg_y_q),
		.i_sp(w_reg_sp_q),
		.i_addr_mode(w_ctrl_addr_mode),
		.i_op_lo(w_op_lo),
		.i_op_hi(w_op_hi),
		.i_ctrl_state(w_ctrl_state),
		.i_dec_addr_mode(w_dec_addr_mode),
		.i_abs_x_mode(w_abs_x_mode),
		.i_abs_y_mode(w_abs_y_mode),
		.i_izx_mode(w_izx_mode),
		.i_izy_mode(w_izy_mode),
		.i_ind_lo(w_ind_lo),
		.i_ind_hi(w_ind_hi),
		.o_addr(w_eff_addr),
		.o_eff_addr_final(w_eff_addr_final)
	);
	mos_6502_branch_resolver #(
		.A(A),
		.D(D)
	) u_branch_resolver(
		.i_pc(w_pc_q),
		.i_opcode(w_ir_opcode),
		.i_op_lo(w_op_lo),
		.i_op_hi(w_op_hi),
		.i_ind_lo(w_ind_lo),
		.i_ind_hi(w_ind_hi),
		.i_instr_class(w_dec_instr_class),
		.i_addr_mode(w_dec_addr_mode),
		.i_p(w_reg_p_q),
		.i_is_jump(w_dec_is_jump),
		.i_is_indirect_jump(w_dec_is_indirect_jump),
		.i_is_branch(w_dec_is_branch),
		.o_target_pc(w_branch_target),
		.o_is_branch_taken(w_branch_taken),
		.o_is_jump()
	);
	mos_6502_interrupt_unit u_interrupt_unit(
		.i_clk(i_clk),
		.i_rst_n(i_rst_n),
		.i_irq_n(i_irq_n),
		.i_nmi_n(i_nmi_n),
		.i_irq_enable(~w_reg_p_q[2]),
		.o_irq_pending(w_irq_pending),
		.o_nmi_pending(w_nmi_pending)
	);
	mos_6502_bus_interface #(
		.A(A),
		.D(D)
	) u_bus_interface(
		.i_ctrl_state(w_ctrl_state),
		.i_reset_vector_active(w_ctrl_reset_vector_active),
		.i_is_pha(w_is_pha),
		.i_is_php(w_is_php),
		.i_is_pla(w_is_pla),
		.i_is_plp(w_is_plp),
		.i_dec_is_stx(w_dec_is_stx),
		.i_dec_is_sty(w_dec_is_sty),
		.i_izx_mode(w_izx_mode),
		.i_reg_a(w_reg_a_q),
		.i_reg_x(w_reg_x_q),
		.i_reg_y(w_reg_y_q),
		.i_reg_sp(w_reg_sp_q),
		.i_reg_p(w_reg_p_q),
		.i_op_lo(w_op_lo),
		.i_op_hi(w_op_hi),
		.i_eff_addr_final(w_eff_addr_final),
		.i_pc_stack_base(w_pc_stack_base),
		.i_rmw_q(w_rmw_q),
		.i_mem_read(w_ctrl_mem_read),
		.i_mem_write(w_ctrl_mem_write),
		.i_read_data(i_dat),
		.o_addr(o_adr),
		.o_write_data(o_dat),
		.o_rd_wr_n(o_rd_wr_n),
		.o_data_to_cpu(w_bus_rdata)
	);
	mos_6502_status_register #(.D(D)) u_status_register(
		.i_clk(i_clk),
		.i_rst_n(i_rst_n),
		.i_so_n(i_so_n),
		.i_reg_p(w_reg_p_q),
		.i_alu_y(w_alu_y),
		.i_alu_z(w_alu_z),
		.i_alu_c(w_alu_c),
		.i_alu_v(w_alu_v),
		.i_bus_rdata(w_bus_rdata),
		.i_instr_class(w_dec_instr_class),
		.i_is_pla(w_is_pla),
		.i_is_plp(w_is_plp),
		.i_is_clc(w_is_clc),
		.i_is_sec(w_is_sec),
		.i_is_clv(w_is_clv),
		.i_is_cli(w_is_cli),
		.i_is_sei(w_is_sei),
		.i_is_cld(w_is_cld),
		.i_is_sed(w_is_sed),
		.i_is_status_ctl(w_is_status_ctl),
		.i_ctrl_state(w_ctrl_state),
		.i_ctrl_we_p(w_ctrl_we_p),
		.o_p_next(w_p_next),
		.o_we_p(w_we_p)
	);
endmodule
`default_nettype wire
`default_nettype none
module mos_6502_address_unit (
	i_pc,
	i_a,
	i_x,
	i_y,
	i_sp,
	i_addr_mode,
	i_op_lo,
	i_op_hi,
	i_ctrl_state,
	i_dec_addr_mode,
	i_abs_x_mode,
	i_abs_y_mode,
	i_izx_mode,
	i_izy_mode,
	i_ind_lo,
	i_ind_hi,
	o_addr,
	o_eff_addr_final
);
	reg _sv2v_0;
	parameter integer A = 16;
	parameter integer D = 8;
	input wire [A - 1:0] i_pc;
	input wire [D - 1:0] i_a;
	input wire [D - 1:0] i_x;
	input wire [D - 1:0] i_y;
	input wire [D - 1:0] i_sp;
	input wire [2:0] i_addr_mode;
	input wire [D - 1:0] i_op_lo;
	input wire [D - 1:0] i_op_hi;
	input wire [4:0] i_ctrl_state;
	input wire [2:0] i_dec_addr_mode;
	input wire i_abs_x_mode;
	input wire i_abs_y_mode;
	input wire i_izx_mode;
	input wire i_izy_mode;
	input wire [D - 1:0] i_ind_lo;
	input wire [D - 1:0] i_ind_hi;
	output reg [A - 1:0] o_addr;
	output wire [A - 1:0] o_eff_addr_final;
	wire w_use_indexed_eff;
	wire w_unused;
	assign w_unused = &{1'b0, i_a, i_sp};
	always @(*) begin : ADDRESS_DECODE
		if (_sv2v_0)
			;
		o_addr = i_pc;
		case (i_addr_mode)
			3'd0: o_addr = i_pc;
			3'd1: o_addr = i_pc;
			3'd2: o_addr = {8'h00, i_op_lo};
			3'd3: o_addr = {8'h00, i_op_lo + i_x};
			3'd4: o_addr = {8'h00, i_op_lo + i_y};
			3'd5: o_addr = {8'h00, i_op_lo + i_x};
			3'd6: o_addr = {8'h00, i_op_lo};
			3'd7: o_addr = {i_op_hi, i_op_lo};
			default: o_addr = i_pc;
		endcase
	end
	assign w_use_indexed_eff = ((((i_ctrl_state == 5'd5) || (i_ctrl_state == 5'd6)) || (i_ctrl_state == 5'd23)) || (i_ctrl_state == 5'd24)) || (i_ctrl_state == 5'd30);
	function automatic [A - 1:0] sv2v_cast_558F5;
		input reg [A - 1:0] inp;
		sv2v_cast_558F5 = inp;
	endfunction
	assign o_eff_addr_final = (w_use_indexed_eff && (i_izx_mode || i_izy_mode) ? {i_ind_hi, i_ind_lo} + (i_izy_mode ? sv2v_cast_558F5(i_y) : sv2v_cast_558F5(16'd0)) : ((w_use_indexed_eff && (i_dec_addr_mode == 3'd7)) && i_abs_x_mode ? {i_op_hi, i_op_lo} + sv2v_cast_558F5(i_x) : ((w_use_indexed_eff && (i_dec_addr_mode == 3'd7)) && i_abs_y_mode ? {i_op_hi, i_op_lo} + sv2v_cast_558F5(i_y) : o_addr)));
	initial _sv2v_0 = 0;
endmodule
`default_nettype wire
`default_nettype none
module mos_6502_alu (
	i_ctrl_state,
	i_dec_is_branch,
	i_dec_reg_dest,
	i_is_tax,
	i_is_tay,
	i_is_txa,
	i_is_tya,
	i_is_tsx,
	i_is_txs,
	i_is_inx,
	i_is_iny,
	i_is_dex,
	i_is_dey,
	i_reg_a,
	i_reg_x,
	i_reg_y,
	i_reg_sp,
	i_op_lo,
	i_bus_rdata,
	i_carry,
	i_decimal,
	i_op,
	o_y,
	o_n,
	o_z,
	o_c,
	o_v
);
	reg _sv2v_0;
	parameter integer D = 8;
	input wire [4:0] i_ctrl_state;
	input wire i_dec_is_branch;
	input wire [2:0] i_dec_reg_dest;
	input wire i_is_tax;
	input wire i_is_tay;
	input wire i_is_txa;
	input wire i_is_tya;
	input wire i_is_tsx;
	input wire i_is_txs;
	input wire i_is_inx;
	input wire i_is_iny;
	input wire i_is_dex;
	input wire i_is_dey;
	input wire [D - 1:0] i_reg_a;
	input wire [D - 1:0] i_reg_x;
	input wire [D - 1:0] i_reg_y;
	input wire [D - 1:0] i_reg_sp;
	input wire [D - 1:0] i_op_lo;
	input wire [D - 1:0] i_bus_rdata;
	input wire i_carry;
	input wire i_decimal;
	input wire [3:0] i_op;
	output reg [D - 1:0] o_y;
	output wire o_n;
	output wire o_z;
	output reg o_c;
	output reg o_v;
	localparam [3:0] OP_PASS_A = 4'h0;
	localparam [3:0] OP_ADD = 4'h1;
	localparam [3:0] OP_SUB = 4'h2;
	localparam [3:0] OP_AND = 4'h3;
	localparam [3:0] OP_OR = 4'h4;
	localparam [3:0] OP_XOR = 4'h5;
	localparam [3:0] OP_PASS_B = 4'h6;
	localparam [3:0] OP_CMP = 4'h7;
	localparam [3:0] OP_ASL = 4'h8;
	localparam [3:0] OP_LSR = 4'h9;
	localparam [3:0] OP_ROL = 4'ha;
	localparam [3:0] OP_ROR = 4'hb;
	localparam [3:0] OP_INC = 4'hc;
	localparam [3:0] OP_DEC = 4'hd;
	localparam [3:0] OP_BIT = 4'he;
	localparam [3:0] OP_NOP = 4'hf;
	reg [D - 1:0] i_a;
	reg [D - 1:0] i_b;
	always @(*) begin : RHS_MUX
		if (_sv2v_0)
			;
		if ((i_ctrl_state == 5'd6) && !i_dec_is_branch)
			i_b = i_bus_rdata;
		else if (i_ctrl_state == 5'd23)
			i_b = i_bus_rdata;
		else if (i_is_tax || i_is_tay)
			i_b = i_reg_a;
		else if (((i_is_txa || i_is_txs) || i_is_inx) || i_is_dex)
			i_b = i_reg_x;
		else if ((i_is_tya || i_is_iny) || i_is_dey)
			i_b = i_reg_y;
		else if (i_is_tsx)
			i_b = i_reg_sp;
		else
			i_b = i_op_lo;
	end
	always @(*) begin : LHS_MUX
		if (_sv2v_0)
			;
		if (i_ctrl_state == 5'd23)
			i_a = i_bus_rdata;
		else if (((((((((i_is_tax || i_is_tay) || i_is_txa) || i_is_tya) || i_is_txs) || i_is_tsx) || i_is_inx) || i_is_iny) || i_is_dex) || i_is_dey)
			i_a = i_b;
		else if ((i_op == 4'h7) && (i_dec_reg_dest == 3'd1))
			i_a = i_reg_x;
		else if ((i_op == 4'h7) && (i_dec_reg_dest == 3'd2))
			i_a = i_reg_y;
		else
			i_a = i_reg_a;
	end
	wire [D - 1:0] w_add_result;
	wire w_add_co;
	wire [D - 1:0] w_sub_result;
	wire w_sub_co;
	wire [D - 1:0] w_cmp_result;
	wire w_cmp_co;
	wire [D - 1:0] w_inc_result;
	wire w_inc_co;
	wire [D - 1:0] w_dec_result;
	wire w_dec_co;
	wire [D - 1:0] w_asl_result;
	wire [D - 1:0] w_lsr_result;
	reg [D - 1:0] c_add_decimal_result;
	reg [D - 1:0] c_sub_decimal_result;
	reg c_add_decimal_co;
	reg c_sub_decimal_co;
	always @(*) begin : DECIMAL_COMB
		reg [4:0] l_add;
		reg [4:0] l_add_adj;
		reg [4:0] h_add;
		reg [4:0] h_add_adj;
		reg signed [5:0] l_sub;
		reg signed [5:0] h_sub;
		reg l_sub_borrow;
		reg h_sub_borrow;
		if (_sv2v_0)
			;
		l_add = ({1'b0, i_a[3:0]} + {1'b0, i_b[3:0]}) + {4'b0000, i_carry};
		l_add_adj = (l_add > 5'd9 ? l_add + 5'd6 : l_add);
		h_add = ({1'b0, i_a[7:4]} + {1'b0, i_b[7:4]}) + {4'b0000, l_add_adj[4]};
		h_add_adj = (h_add > 5'd9 ? h_add + 5'd6 : h_add);
		c_add_decimal_result = {h_add_adj[3:0], l_add_adj[3:0]};
		c_add_decimal_co = h_add_adj[4];
		l_sub = ($signed({1'b0, i_a[3:0]}) - $signed({1'b0, i_b[3:0]})) - $signed({5'd0, ~i_carry});
		if (l_sub < 0) begin
			l_sub = l_sub - 6'sd6;
			l_sub_borrow = 1'b1;
		end
		else
			l_sub_borrow = 1'b0;
		h_sub = ($signed({1'b0, i_a[7:4]}) - $signed({1'b0, i_b[7:4]})) - $signed({5'd0, l_sub_borrow});
		if (h_sub < 0) begin
			h_sub = h_sub - 6'sd6;
			h_sub_borrow = 1'b1;
		end
		else
			h_sub_borrow = 1'b0;
		c_sub_decimal_result = {h_sub[3:0], l_sub[3:0]};
		c_sub_decimal_co = ~h_sub_borrow;
	end
	always @(*) begin : ALU_COMB
		if (_sv2v_0)
			;
		o_y = i_a;
		o_c = 1'b0;
		o_v = 1'b0;
		case (i_op)
			OP_PASS_A: o_y = i_a;
			OP_ADD: begin
				o_y = (i_decimal ? c_add_decimal_result : w_add_result);
				o_c = (i_decimal ? c_add_decimal_co : w_add_co);
				o_v = ~(i_a[D - 1] ^ i_b[D - 1]) & (i_a[D - 1] ^ w_add_result[D - 1]);
			end
			OP_SUB: begin
				o_y = (i_decimal ? c_sub_decimal_result : w_sub_result);
				o_c = (i_decimal ? c_sub_decimal_co : w_sub_co);
				o_v = (i_a[D - 1] ^ i_b[D - 1]) & (i_a[D - 1] ^ w_sub_result[D - 1]);
			end
			OP_AND: o_y = i_a & i_b;
			OP_OR: o_y = i_a | i_b;
			OP_XOR: o_y = i_a ^ i_b;
			OP_PASS_B: o_y = i_b;
			OP_CMP: begin
				o_y = w_cmp_result;
				o_c = w_cmp_co;
			end
			OP_ASL: begin
				o_y = w_asl_result;
				o_c = i_a[D - 1];
			end
			OP_LSR: begin
				o_y = w_lsr_result;
				o_c = i_a[0];
			end
			OP_ROL: begin
				o_y = {i_a[D - 2:0], i_carry};
				o_c = i_a[D - 1];
			end
			OP_ROR: begin
				o_y = {i_carry, i_a[D - 1:1]};
				o_c = i_a[0];
			end
			OP_INC: o_y = w_inc_result;
			OP_DEC: o_y = w_dec_result;
			OP_BIT: o_y = i_a & i_b;
			OP_NOP: o_y = i_a;
			default: o_y = i_a;
		endcase
	end
	assign o_n = o_y[D - 1];
	assign o_z = o_y == {D {1'sb0}};
	wire w_unused = &{1'b0, w_inc_co, w_dec_co};
	fixed_point_add_subtract #(
		.D(D),
		.TOP("block_carry_look_ahead_add")
	) u_add(
		.subtract(1'b0),
		.a(i_a),
		.b(i_b),
		.ci(i_carry),
		.signed_unsigned(1'b0),
		.c(w_add_result),
		.co(w_add_co)
	);
	fixed_point_add_subtract #(
		.D(D),
		.TOP("block_carry_look_ahead_add")
	) u_sub(
		.subtract(1'b1),
		.a(i_a),
		.b(i_b),
		.ci(~i_carry),
		.signed_unsigned(1'b0),
		.c(w_sub_result),
		.co(w_sub_co)
	);
	fixed_point_add_subtract #(
		.D(D),
		.TOP("block_carry_look_ahead_add")
	) u_cmp(
		.subtract(1'b1),
		.a(i_a),
		.b(i_b),
		.ci(1'b0),
		.signed_unsigned(1'b0),
		.c(w_cmp_result),
		.co(w_cmp_co)
	);
	fixed_point_add_subtract #(
		.D(D),
		.TOP("block_carry_look_ahead_add")
	) u_inc(
		.subtract(1'b0),
		.a(i_a),
		.b({{D - 1 {1'b0}}, 1'b1}),
		.ci(1'b0),
		.signed_unsigned(1'b0),
		.c(w_inc_result),
		.co(w_inc_co)
	);
	fixed_point_add_subtract #(
		.D(D),
		.TOP("block_carry_look_ahead_add")
	) u_dec(
		.subtract(1'b1),
		.a(i_a),
		.b({{D - 1 {1'b0}}, 1'b1}),
		.ci(1'b0),
		.signed_unsigned(1'b0),
		.c(w_dec_result),
		.co(w_dec_co)
	);
	fixed_point_shift_rotate #(
		.D(D),
		.S(1)
	) u_asl(
		.a(i_a),
		.shift_direction(1'b0),
		.shift_amount(1'b1),
		.shift_type(2'b00),
		.c(w_asl_result)
	);
	fixed_point_shift_rotate #(
		.D(D),
		.S(1)
	) u_lsr(
		.a(i_a),
		.shift_direction(1'b1),
		.shift_amount(1'b1),
		.shift_type(2'b00),
		.c(w_lsr_result)
	);
	initial _sv2v_0 = 0;
endmodule
`default_nettype wire
`default_nettype none
module mos_6502_branch_resolver (
	i_pc,
	i_opcode,
	i_op_lo,
	i_op_hi,
	i_ind_lo,
	i_ind_hi,
	i_instr_class,
	i_addr_mode,
	i_p,
	i_is_jump,
	i_is_indirect_jump,
	i_is_branch,
	o_target_pc,
	o_is_branch_taken,
	o_is_jump
);
	reg _sv2v_0;
	parameter integer A = 16;
	parameter integer D = 8;
	input wire [A - 1:0] i_pc;
	input wire [D - 1:0] i_opcode;
	input wire [D - 1:0] i_op_lo;
	input wire [D - 1:0] i_op_hi;
	input wire [D - 1:0] i_ind_lo;
	input wire [D - 1:0] i_ind_hi;
	input wire [3:0] i_instr_class;
	input wire [2:0] i_addr_mode;
	input wire [D - 1:0] i_p;
	input wire i_is_jump;
	input wire i_is_indirect_jump;
	input wire i_is_branch;
	output reg [A - 1:0] o_target_pc;
	output wire o_is_branch_taken;
	output reg o_is_jump;
	localparam [3:0] CLS_LDA = 4'd0;
	localparam [3:0] CLS_LDX = 4'd1;
	localparam [3:0] CLS_LDY = 4'd2;
	localparam [3:0] CLS_STA = 4'd3;
	localparam [3:0] CLS_STX = 4'd4;
	localparam [3:0] CLS_STY = 4'd5;
	localparam [3:0] CLS_ADC = 4'd6;
	localparam [3:0] CLS_SBC = 4'd7;
	localparam [3:0] CLS_AND = 4'd8;
	localparam [3:0] CLS_ORA = 4'd9;
	localparam [3:0] CLS_EOR = 4'd10;
	localparam [3:0] CLS_CMP = 4'd11;
	localparam [3:0] CLS_BIT = 4'd12;
	localparam [3:0] CLS_INC = 4'd13;
	localparam [3:0] CLS_DEC = 4'd14;
	localparam [3:0] CLS_ASL = 4'd15;
	localparam [2:0] AM_IMP = 3'd0;
	localparam [2:0] AM_IMM = 3'd1;
	localparam [2:0] AM_ZP = 3'd2;
	localparam [2:0] AM_ZPX = 3'd3;
	localparam [2:0] AM_ZPY = 3'd4;
	localparam [2:0] AM_IZX = 3'd5;
	localparam [2:0] AM_IZY = 3'd6;
	localparam [2:0] AM_ABS = 3'd7;
	localparam [2:0] FLAG_C = 3'd0;
	localparam [2:0] FLAG_Z = 3'd1;
	localparam [2:0] FLAG_I = 3'd2;
	localparam [2:0] FLAG_D = 3'd3;
	localparam [2:0] FLAG_V = 3'd6;
	localparam [2:0] FLAG_N = 3'd7;
	wire c_is_branch;
	wire c_is_jump;
	wire [A - 1:0] c_branch_target;
	wire [A - 1:0] c_jump_target;
	wire c_branch_n;
	wire c_branch_v;
	wire c_branch_c;
	wire c_branch_z;
	wire w_unused;
	assign w_unused = &{1'b0, i_opcode[4:0], i_instr_class, i_addr_mode};
	assign c_is_branch = i_is_branch;
	assign c_is_jump = i_is_jump;
	assign c_branch_target = ({A {1'b0}} + i_pc) + {{A - D {i_op_lo[D - 1]}}, i_op_lo};
	assign c_jump_target = (i_is_indirect_jump ? {i_ind_hi, i_ind_lo} : {i_op_hi, i_op_lo});
	assign c_branch_n = (i_opcode[5] ? i_p[FLAG_N] : ~i_p[FLAG_N]);
	assign c_branch_v = (i_opcode[5] ? i_p[FLAG_V] : ~i_p[FLAG_V]);
	assign c_branch_c = (i_opcode[5] ? i_p[FLAG_C] : ~i_p[FLAG_C]);
	assign c_branch_z = (i_opcode[5] ? i_p[FLAG_Z] : ~i_p[FLAG_Z]);
	assign o_is_branch_taken = (i_opcode[7:6] == 2'b00 ? c_branch_n : (i_opcode[7:6] == 2'b01 ? c_branch_v : (i_opcode[7:6] == 2'b10 ? c_branch_c : c_branch_z)));
	always @(*) begin : OUTPUT_SELECTION
		if (_sv2v_0)
			;
		o_target_pc = c_jump_target;
		o_is_jump = c_is_jump;
		if (c_is_branch && o_is_branch_taken)
			o_target_pc = c_branch_target;
	end
	initial _sv2v_0 = 0;
endmodule
`default_nettype wire
`default_nettype none
`default_nettype wire
`default_nettype none
module mos_6502_bus_interface (
	i_ctrl_state,
	i_reset_vector_active,
	i_is_pha,
	i_is_php,
	i_is_pla,
	i_is_plp,
	i_dec_is_stx,
	i_dec_is_sty,
	i_izx_mode,
	i_reg_a,
	i_reg_x,
	i_reg_y,
	i_reg_sp,
	i_reg_p,
	i_op_lo,
	i_op_hi,
	i_eff_addr_final,
	i_pc_stack_base,
	i_rmw_q,
	i_mem_read,
	i_mem_write,
	i_read_data,
	o_addr,
	o_write_data,
	o_rd_wr_n,
	o_data_to_cpu
);
	reg _sv2v_0;
	parameter integer A = 16;
	parameter integer D = 8;
	input wire [4:0] i_ctrl_state;
	input wire i_reset_vector_active;
	input wire i_is_pha;
	input wire i_is_php;
	input wire i_is_pla;
	input wire i_is_plp;
	input wire i_dec_is_stx;
	input wire i_dec_is_sty;
	input wire i_izx_mode;
	input wire [D - 1:0] i_reg_a;
	input wire [D - 1:0] i_reg_x;
	input wire [D - 1:0] i_reg_y;
	input wire [D - 1:0] i_reg_sp;
	input wire [D - 1:0] i_reg_p;
	input wire [D - 1:0] i_op_lo;
	input wire [D - 1:0] i_op_hi;
	input wire [A - 1:0] i_eff_addr_final;
	input wire [A - 1:0] i_pc_stack_base;
	input wire [D - 1:0] i_rmw_q;
	input wire i_mem_read;
	input wire i_mem_write;
	input wire [D - 1:0] i_read_data;
	output reg [A - 1:0] o_addr;
	output reg [D - 1:0] o_write_data;
	output wire o_rd_wr_n;
	output wire [D - 1:0] o_data_to_cpu;
	wire w_mem_read_unused;
	function automatic [D - 1:0] sv2v_cast_42340;
		input reg [D - 1:0] inp;
		sv2v_cast_42340 = inp;
	endfunction
	function automatic [A - 1:0] sv2v_cast_558F5;
		input reg [A - 1:0] inp;
		sv2v_cast_558F5 = inp;
	endfunction
	always @(*) begin : BUS_ADDR_MUX
		if (_sv2v_0)
			;
		o_addr = i_eff_addr_final;
		if ((i_ctrl_state == 5'd5) && (i_is_pha || i_is_php))
			o_addr = {8'h01, i_reg_sp};
		else if ((i_ctrl_state == 5'd5) && (i_is_pla || i_is_plp))
			o_addr = {8'h01, i_reg_sp + sv2v_cast_42340(8'd1)};
		else if (((((i_ctrl_state == 5'd7) || (i_ctrl_state == 5'd8)) || (i_ctrl_state == 5'd13)) || (i_ctrl_state == 5'd14)) || (i_ctrl_state == 5'd15))
			o_addr = {8'h01, i_reg_sp};
		else if (((((i_ctrl_state == 5'd10) || (i_ctrl_state == 5'd11)) || (i_ctrl_state == 5'd19)) || (i_ctrl_state == 5'd20)) || (i_ctrl_state == 5'd21))
			o_addr = {8'h01, i_reg_sp + sv2v_cast_42340(8'd1)};
		else if (i_ctrl_state == 5'd16)
			o_addr = (i_reset_vector_active ? sv2v_cast_558F5(16'hfffc) : sv2v_cast_558F5(16'hfffe));
		else if (i_ctrl_state == 5'd17)
			o_addr = (i_reset_vector_active ? sv2v_cast_558F5(16'hfffd) : sv2v_cast_558F5(16'hffff));
		else if (i_ctrl_state == 5'd25)
			o_addr = {i_op_hi, i_op_lo};
		else if (i_ctrl_state == 5'd26)
			o_addr = {i_op_hi, i_op_lo + sv2v_cast_42340(8'd1)};
		else if (i_ctrl_state == 5'd28)
			o_addr = (i_izx_mode ? {8'h00, i_op_lo + i_reg_x} : {8'h00, i_op_lo});
		else if (i_ctrl_state == 5'd29)
			o_addr = (i_izx_mode ? {8'h00, (i_op_lo + i_reg_x) + sv2v_cast_42340(8'd1)} : {8'h00, i_op_lo + sv2v_cast_42340(8'd1)});
	end
	always @(*) begin : BUS_WDATA_MUX
		if (_sv2v_0)
			;
		o_write_data = i_reg_a;
		if ((i_ctrl_state == 5'd5) && i_is_php)
			o_write_data = i_reg_p | 8'h30;
		else if ((i_ctrl_state == 5'd5) && i_is_pha)
			o_write_data = i_reg_a;
		else if ((i_ctrl_state == 5'd5) && i_dec_is_stx)
			o_write_data = i_reg_x;
		else if ((i_ctrl_state == 5'd5) && i_dec_is_sty)
			o_write_data = i_reg_y;
		else if ((i_ctrl_state == 5'd7) || (i_ctrl_state == 5'd13))
			o_write_data = i_pc_stack_base[15:8];
		else if ((i_ctrl_state == 5'd8) || (i_ctrl_state == 5'd14))
			o_write_data = i_pc_stack_base[7:0];
		else if (i_ctrl_state == 5'd15)
			o_write_data = i_reg_p | 8'h30;
		else if (i_ctrl_state == 5'd24)
			o_write_data = i_rmw_q;
	end
	assign w_mem_read_unused = i_mem_read;
	assign o_rd_wr_n = ~i_mem_write;
	assign o_data_to_cpu = i_read_data;
	initial _sv2v_0 = 0;
endmodule
`default_nettype wire
`default_nettype none
module mos_6502_control_unit (
	i_clk,
	i_rst_n,
	i_m2,
	i_ready_n,
	i_ir_valid,
	i_irq_pending,
	i_nmi_pending,
	i_opcode,
	i_is_branch,
	i_is_jump,
	i_is_store,
	i_is_rmw,
	i_dec_alu_op,
	i_addr_mode,
	i_reg_dest,
	o_pc_inc,
	o_pc_load,
	o_ir_load,
	o_mem_read,
	o_mem_write,
	o_we_a,
	o_we_x,
	o_we_y,
	o_we_sp,
	o_we_p,
	o_op_lo_load,
	o_op_hi_load,
	o_alu_op,
	o_ind_lo_load,
	o_ind_hi_load,
	o_reset_vector_active,
	o_addr_mode,
	o_state
);
	reg _sv2v_0;
	input wire i_clk;
	input wire i_rst_n;
	input wire i_m2;
	input wire i_ready_n;
	input wire i_ir_valid;
	input wire i_irq_pending;
	input wire i_nmi_pending;
	input wire [7:0] i_opcode;
	input wire i_is_branch;
	input wire i_is_jump;
	input wire i_is_store;
	input wire i_is_rmw;
	input wire [3:0] i_dec_alu_op;
	input wire [2:0] i_addr_mode;
	input wire [2:0] i_reg_dest;
	output reg o_pc_inc;
	output reg o_pc_load;
	output reg o_ir_load;
	output reg o_mem_read;
	output reg o_mem_write;
	output reg o_we_a;
	output reg o_we_x;
	output reg o_we_y;
	output reg o_we_sp;
	output reg o_we_p;
	output reg o_op_lo_load;
	output reg o_op_hi_load;
	output reg [3:0] o_alu_op;
	output reg o_ind_lo_load;
	output reg o_ind_hi_load;
	output wire o_reset_vector_active;
	output reg [2:0] o_addr_mode;
	output wire [4:0] o_state;
	localparam [2:0] AM_IMPLIED = 3'd0;
	localparam [2:0] AM_IMMEDIATE = 3'd1;
	localparam [2:0] REG_A = 3'd0;
	localparam [2:0] REG_X = 3'd1;
	localparam [2:0] REG_Y = 3'd2;
	localparam [2:0] REG_SP = 3'd3;
	localparam [2:0] REG_NONE = 3'd7;
	localparam [2:0] AM_ZP = 3'd2;
	localparam [2:0] AM_ZPX = 3'd3;
	localparam [2:0] AM_ZPY = 3'd4;
	localparam [2:0] AM_IZX = 3'd5;
	localparam [2:0] AM_IZY = 3'd6;
	localparam [2:0] AM_ABSOLUTE = 3'd7;
	reg [4:0] r_state;
	reg [4:0] c_state_nxt;
	wire w_ready_stall;
	reg r_reset_vector_active;
	wire w_unused;
	assign o_state = r_state;
	assign w_ready_stall = ~i_ready_n;
	assign o_reset_vector_active = r_reset_vector_active;
	assign w_unused = &{1'b0, i_is_jump};
	always @(*) begin : NEXT_STATE_DECODE
		if (_sv2v_0)
			;
		c_state_nxt = r_state;
		if (w_ready_stall)
			c_state_nxt = r_state;
		else
			case (r_state)
				5'd0: c_state_nxt = 5'd16;
				5'd1:
					if (i_m2)
						c_state_nxt = 5'd2;
					else
						c_state_nxt = 5'd1;
				5'd2:
					case (i_addr_mode)
						AM_IMMEDIATE, AM_ZP, AM_ZPX, AM_ZPY, AM_IZX, AM_IZY, AM_ABSOLUTE: c_state_nxt = 5'd3;
						default: c_state_nxt = 5'd5;
					endcase
				5'd3:
					if (i_addr_mode == AM_ABSOLUTE)
						c_state_nxt = 5'd4;
					else
						c_state_nxt = 5'd5;
				5'd4: c_state_nxt = 5'd5;
				5'd5:
					if (i_opcode == 8'h4c)
						c_state_nxt = 5'd1;
					else if (i_opcode == 8'h20)
						c_state_nxt = 5'd7;
					else if (i_opcode == 8'h60)
						c_state_nxt = 5'd10;
					else if (i_opcode == 8'h00)
						c_state_nxt = 5'd13;
					else if (i_opcode == 8'h40)
						c_state_nxt = 5'd19;
					else if (i_opcode == 8'h6c)
						c_state_nxt = 5'd25;
					else if ((i_addr_mode == AM_IZX) || (i_addr_mode == AM_IZY))
						c_state_nxt = 5'd28;
					else if ((i_is_store || ((i_addr_mode == AM_IMMEDIATE) && !i_is_branch)) || (i_addr_mode == AM_IMPLIED))
						c_state_nxt = 5'd1;
					else if (i_is_rmw)
						c_state_nxt = 5'd23;
					else
						c_state_nxt = 5'd6;
				5'd6: c_state_nxt = 5'd1;
				5'd7: c_state_nxt = 5'd8;
				5'd8: c_state_nxt = 5'd9;
				5'd9: c_state_nxt = 5'd1;
				5'd10: c_state_nxt = 5'd11;
				5'd11: c_state_nxt = 5'd12;
				5'd12: c_state_nxt = 5'd1;
				5'd13: c_state_nxt = 5'd14;
				5'd14: c_state_nxt = 5'd15;
				5'd15: c_state_nxt = 5'd16;
				5'd16: c_state_nxt = 5'd17;
				5'd17: c_state_nxt = 5'd18;
				5'd18: c_state_nxt = 5'd1;
				5'd19: c_state_nxt = 5'd20;
				5'd20: c_state_nxt = 5'd21;
				5'd21: c_state_nxt = 5'd22;
				5'd22: c_state_nxt = 5'd1;
				5'd23: c_state_nxt = 5'd24;
				5'd24: c_state_nxt = 5'd1;
				5'd25: c_state_nxt = 5'd26;
				5'd26: c_state_nxt = 5'd27;
				5'd27: c_state_nxt = 5'd1;
				5'd28: c_state_nxt = 5'd29;
				5'd29: c_state_nxt = 5'd30;
				5'd30:
					if (i_is_store)
						c_state_nxt = 5'd1;
					else if (i_is_rmw)
						c_state_nxt = 5'd23;
					else
						c_state_nxt = 5'd6;
				default: c_state_nxt = 5'd1;
			endcase
	end
	always @(*) begin : OUTPUT_DECODE
		if (_sv2v_0)
			;
		o_pc_inc = 1'b0;
		o_pc_load = 1'b0;
		o_ir_load = 1'b0;
		o_mem_read = 1'b0;
		o_mem_write = 1'b0;
		o_we_a = 1'b0;
		o_we_x = 1'b0;
		o_we_y = 1'b0;
		o_we_sp = 1'b0;
		o_we_p = 1'b0;
		o_op_lo_load = 1'b0;
		o_op_hi_load = 1'b0;
		o_ind_lo_load = 1'b0;
		o_ind_hi_load = 1'b0;
		o_alu_op = i_dec_alu_op;
		o_addr_mode = i_addr_mode;
		case (r_state)
			5'd1: begin
				o_addr_mode = AM_IMPLIED;
				o_mem_read = i_m2;
				o_ir_load = i_m2;
				o_pc_inc = i_m2;
			end
			5'd3: begin
				o_addr_mode = AM_IMPLIED;
				o_mem_read = i_m2;
				o_pc_inc = i_m2;
				o_op_lo_load = i_m2;
			end
			5'd4: begin
				o_addr_mode = AM_IMPLIED;
				o_mem_read = i_m2;
				o_pc_inc = i_m2;
				o_op_hi_load = i_m2;
			end
			5'd5:
				if (i_opcode == 8'h4c)
					o_pc_load = 1'b1;
				else if (i_opcode == 8'h6c)
					;
				else if ((i_opcode == 8'h48) || (i_opcode == 8'h08)) begin
					o_mem_write = i_m2;
					o_we_sp = i_m2;
				end
				else if ((i_opcode == 8'h68) || (i_opcode == 8'h28)) begin
					o_mem_read = i_m2;
					o_we_a = i_m2 && (i_opcode == 8'h68);
					o_we_p = i_m2;
					o_we_sp = i_m2;
				end
				else if (i_is_store)
					o_mem_write = (i_m2 && (i_addr_mode != AM_IZX)) && (i_addr_mode != AM_IZY);
				else if (((((((i_opcode == 8'h18) || (i_opcode == 8'h38)) || (i_opcode == 8'h58)) || (i_opcode == 8'h78)) || (i_opcode == 8'hb8)) || (i_opcode == 8'hd8)) || (i_opcode == 8'hf8))
					o_we_p = 1'b1;
				else if ((i_opcode == 8'haa) || (i_opcode == 8'ha8)) begin
					o_we_x = i_opcode == 8'haa;
					o_we_y = i_opcode == 8'ha8;
					o_we_p = 1'b1;
				end
				else if ((i_opcode == 8'h8a) || (i_opcode == 8'h98)) begin
					o_we_a = 1'b1;
					o_we_p = 1'b1;
				end
				else if (i_opcode == 8'hba) begin
					o_we_x = 1'b1;
					o_we_p = 1'b1;
				end
				else if (i_opcode == 8'h9a)
					o_we_sp = 1'b1;
				else if ((((i_opcode == 8'he8) || (i_opcode == 8'hc8)) || (i_opcode == 8'hca)) || (i_opcode == 8'h88)) begin
					o_we_x = (i_opcode == 8'he8) || (i_opcode == 8'hca);
					o_we_y = (i_opcode == 8'hc8) || (i_opcode == 8'h88);
					o_we_p = 1'b1;
				end
				else if ((((i_opcode == 8'h0a) || (i_opcode == 8'h4a)) || (i_opcode == 8'h2a)) || (i_opcode == 8'h6a)) begin
					o_we_a = 1'b1;
					o_we_p = 1'b1;
				end
				else if ((i_addr_mode == AM_IMMEDIATE) && !i_is_branch) begin
					o_we_a = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_A);
					o_we_x = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_X);
					o_we_y = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_Y);
					o_we_p = 1'b1;
				end
				else
					o_mem_read = i_m2;
			5'd6:
				if (i_is_branch)
					o_pc_load = i_ir_valid;
				else if (((i_dec_alu_op == 4'h7) || (i_opcode == 8'h24)) || (i_opcode == 8'h2c))
					o_we_p = 1'b1;
				else begin
					o_we_a = i_reg_dest == REG_A;
					o_we_x = i_reg_dest == REG_X;
					o_we_y = i_reg_dest == REG_Y;
					o_we_p = 1'b1;
				end
			5'd7, 5'd8, 5'd13, 5'd14, 5'd15: begin
				o_mem_write = i_m2;
				o_we_sp = i_m2;
				o_we_p = (r_state == 5'd15 ? i_m2 : 1'b0);
			end
			5'd9, 5'd12, 5'd18, 5'd22, 5'd27: o_pc_load = 1'b1;
			5'd10, 5'd20: begin
				o_mem_read = i_m2;
				o_we_sp = i_m2;
				o_op_lo_load = i_m2;
			end
			5'd11, 5'd21: begin
				o_mem_read = i_m2;
				o_we_sp = i_m2;
				o_op_hi_load = i_m2;
			end
			5'd19: begin
				o_mem_read = i_m2;
				o_we_sp = i_m2;
				o_we_p = i_m2;
			end
			5'd16: begin
				o_mem_read = i_m2;
				o_op_lo_load = i_m2;
			end
			5'd17: begin
				o_mem_read = i_m2;
				o_op_hi_load = i_m2;
			end
			5'd23: begin
				o_mem_read = i_m2;
				o_we_p = 1'b1;
			end
			5'd24: o_mem_write = i_m2;
			5'd25: begin
				o_mem_read = i_m2;
				o_ind_lo_load = i_m2;
			end
			5'd26: begin
				o_mem_read = i_m2;
				o_ind_hi_load = i_m2;
			end
			5'd28: begin
				o_mem_read = i_m2;
				o_ind_lo_load = i_m2;
			end
			5'd29: begin
				o_mem_read = i_m2;
				o_ind_hi_load = i_m2;
			end
			5'd30:
				if (i_is_store)
					o_mem_write = i_m2;
				else
					o_mem_read = i_m2;
			default:
				;
		endcase
		if (i_irq_pending || i_nmi_pending) begin
			o_pc_inc = 1'b0;
			o_ir_load = 1'b0;
		end
		if (w_ready_stall) begin
			o_pc_inc = 1'b0;
			o_pc_load = 1'b0;
			o_ir_load = 1'b0;
			o_mem_read = 1'b0;
			o_mem_write = 1'b0;
			o_we_a = 1'b0;
			o_we_x = 1'b0;
			o_we_y = 1'b0;
			o_we_sp = 1'b0;
			o_we_p = 1'b0;
			o_op_lo_load = 1'b0;
			o_op_hi_load = 1'b0;
			o_ind_lo_load = 1'b0;
			o_ind_hi_load = 1'b0;
		end
	end
	always @(posedge i_clk or negedge i_rst_n) begin : STATE_REG
		if (!i_rst_n)
			r_state <= 5'd0;
		else
			r_state <= c_state_nxt;
	end
	always @(posedge i_clk or negedge i_rst_n) begin : RESET_VECTOR_MODE_REG
		if (!i_rst_n)
			r_reset_vector_active <= 1'b1;
		else if (r_reset_vector_active && (r_state == 5'd18))
			r_reset_vector_active <= 1'b0;
	end
	initial _sv2v_0 = 0;
endmodule
`default_nettype wire
`default_nettype none
module mos_6502_decoder (
	i_opcode,
	o_alu_op,
	o_addr_mode,
	o_instr_class,
	o_reg_dest,
	o_is_write,
	o_is_rmw,
	o_is_branch,
	o_is_jump,
	o_is_indirect_jump,
	o_is_pha,
	o_is_pla,
	o_is_php,
	o_is_plp,
	o_is_tax,
	o_is_txa,
	o_is_tay,
	o_is_tya,
	o_is_tsx,
	o_is_txs,
	o_is_inx,
	o_is_iny,
	o_is_dex,
	o_is_dey,
	o_is_jsr,
	o_is_rts,
	o_is_brk,
	o_is_rti,
	o_abs_x_mode,
	o_abs_y_mode,
	o_izx_mode,
	o_izy_mode,
	o_is_clc,
	o_is_sec,
	o_is_clv,
	o_is_cli,
	o_is_sei,
	o_is_cld,
	o_is_sed,
	o_is_status_ctl,
	o_is_sta,
	o_is_stx,
	o_is_sty
);
	reg _sv2v_0;
	parameter integer D = 8;
	input wire [D - 1:0] i_opcode;
	output reg [3:0] o_alu_op;
	output reg [2:0] o_addr_mode;
	output reg [3:0] o_instr_class;
	output reg [2:0] o_reg_dest;
	output reg o_is_write;
	output reg o_is_rmw;
	output reg o_is_branch;
	output reg o_is_jump;
	output reg o_is_indirect_jump;
	output wire o_is_pha;
	output wire o_is_pla;
	output wire o_is_php;
	output wire o_is_plp;
	output wire o_is_tax;
	output wire o_is_txa;
	output wire o_is_tay;
	output wire o_is_tya;
	output wire o_is_tsx;
	output wire o_is_txs;
	output wire o_is_inx;
	output wire o_is_iny;
	output wire o_is_dex;
	output wire o_is_dey;
	output wire o_is_jsr;
	output wire o_is_rts;
	output wire o_is_brk;
	output wire o_is_rti;
	output wire o_abs_x_mode;
	output wire o_abs_y_mode;
	output wire o_izx_mode;
	output wire o_izy_mode;
	output wire o_is_clc;
	output wire o_is_sec;
	output wire o_is_clv;
	output wire o_is_cli;
	output wire o_is_sei;
	output wire o_is_cld;
	output wire o_is_sed;
	output wire o_is_status_ctl;
	output wire o_is_sta;
	output wire o_is_stx;
	output wire o_is_sty;
	localparam [3:0] CLS_LDA = 4'd0;
	localparam [3:0] CLS_LDX = 4'd1;
	localparam [3:0] CLS_LDY = 4'd2;
	localparam [3:0] CLS_STA = 4'd3;
	localparam [3:0] CLS_STX = 4'd4;
	localparam [3:0] CLS_STY = 4'd5;
	localparam [3:0] CLS_ADC = 4'd6;
	localparam [3:0] CLS_SBC = 4'd7;
	localparam [3:0] CLS_AND = 4'd8;
	localparam [3:0] CLS_ORA = 4'd9;
	localparam [3:0] CLS_EOR = 4'd10;
	localparam [3:0] CLS_CMP = 4'd11;
	localparam [3:0] CLS_BIT = 4'd12;
	localparam [3:0] CLS_INC = 4'd13;
	localparam [3:0] CLS_DEC = 4'd14;
	localparam [3:0] CLS_ASL = 4'd15;
	localparam [2:0] AM_IMP = 3'd0;
	localparam [2:0] AM_IMM = 3'd1;
	localparam [2:0] AM_ZP = 3'd2;
	localparam [2:0] AM_ZPX = 3'd3;
	localparam [2:0] AM_ZPY = 3'd4;
	localparam [2:0] AM_IZX = 3'd5;
	localparam [2:0] AM_IZY = 3'd6;
	localparam [2:0] AM_ABS = 3'd7;
	localparam [2:0] REG_A = 3'd0;
	localparam [2:0] REG_X = 3'd1;
	localparam [2:0] REG_Y = 3'd2;
	localparam [2:0] REG_SP = 3'd3;
	localparam [2:0] REG_P = 3'd4;
	localparam [2:0] REG_PC = 3'd5;
	localparam [2:0] REG_NONE = 3'd7;
	localparam [3:0] ALU_A = 4'h0;
	localparam [3:0] ALU_ADD = 4'h1;
	localparam [3:0] ALU_SUB = 4'h2;
	localparam [3:0] ALU_AND = 4'h3;
	localparam [3:0] ALU_OR = 4'h4;
	localparam [3:0] ALU_XOR = 4'h5;
	localparam [3:0] ALU_B = 4'h6;
	localparam [3:0] ALU_CMP = 4'h7;
	localparam [3:0] ALU_ASL = 4'h8;
	localparam [3:0] ALU_LSR = 4'h9;
	localparam [3:0] ALU_ROL = 4'ha;
	localparam [3:0] ALU_ROR = 4'hb;
	localparam [3:0] ALU_INC = 4'hc;
	localparam [3:0] ALU_DEC = 4'hd;
	localparam [3:0] ALU_BIT = 4'he;
	localparam [3:0] ALU_NOP = 4'hf;
	always @(*) begin : OPCODE_DECODE
		if (_sv2v_0)
			;
		o_alu_op = ALU_NOP;
		o_addr_mode = AM_IMP;
		o_instr_class = 4'h0;
		o_reg_dest = REG_NONE;
		o_is_write = 1'b0;
		o_is_rmw = 1'b0;
		o_is_branch = 1'b0;
		o_is_jump = 1'b0;
		o_is_indirect_jump = 1'b0;
		case (i_opcode)
			8'ha9: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_IMM;
				o_instr_class = CLS_LDA;
				o_reg_dest = REG_A;
			end
			8'ha5: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_LDA;
				o_reg_dest = REG_A;
			end
			8'hb5: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_LDA;
				o_reg_dest = REG_A;
			end
			8'had: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_LDA;
				o_reg_dest = REG_A;
			end
			8'hbd: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_LDA;
				o_reg_dest = REG_A;
			end
			8'hb9: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_LDA;
				o_reg_dest = REG_A;
			end
			8'ha1: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_IZX;
				o_instr_class = CLS_LDA;
				o_reg_dest = REG_A;
			end
			8'hb1: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_IZY;
				o_instr_class = CLS_LDA;
				o_reg_dest = REG_A;
			end
			8'ha2: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_IMM;
				o_instr_class = CLS_LDX;
				o_reg_dest = REG_X;
			end
			8'ha6: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_LDX;
				o_reg_dest = REG_X;
			end
			8'hb6: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_ZPY;
				o_instr_class = CLS_LDX;
				o_reg_dest = REG_X;
			end
			8'hae: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_LDX;
				o_reg_dest = REG_X;
			end
			8'hbe: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_LDX;
				o_reg_dest = REG_X;
			end
			8'ha0: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_IMM;
				o_instr_class = CLS_LDY;
				o_reg_dest = REG_Y;
			end
			8'ha4: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_LDY;
				o_reg_dest = REG_Y;
			end
			8'hb4: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_LDY;
				o_reg_dest = REG_Y;
			end
			8'hac: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_LDY;
				o_reg_dest = REG_Y;
			end
			8'hbc: begin
				o_alu_op = ALU_B;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_LDY;
				o_reg_dest = REG_Y;
			end
			8'h85: begin
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_STA;
				o_is_write = 1'b1;
			end
			8'h95: begin
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_STA;
				o_is_write = 1'b1;
			end
			8'h8d: begin
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_STA;
				o_is_write = 1'b1;
			end
			8'h9d: begin
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_STA;
				o_is_write = 1'b1;
			end
			8'h99: begin
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_STA;
				o_is_write = 1'b1;
			end
			8'h81: begin
				o_addr_mode = AM_IZX;
				o_instr_class = CLS_STA;
				o_is_write = 1'b1;
			end
			8'h91: begin
				o_addr_mode = AM_IZY;
				o_instr_class = CLS_STA;
				o_is_write = 1'b1;
			end
			8'h86: begin
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_STX;
				o_is_write = 1'b1;
			end
			8'h96: begin
				o_addr_mode = AM_ZPY;
				o_instr_class = CLS_STX;
				o_is_write = 1'b1;
			end
			8'h8e: begin
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_STX;
				o_is_write = 1'b1;
			end
			8'h84: begin
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_STY;
				o_is_write = 1'b1;
			end
			8'h94: begin
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_STY;
				o_is_write = 1'b1;
			end
			8'h8c: begin
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_STY;
				o_is_write = 1'b1;
			end
			8'h69: begin
				o_alu_op = ALU_ADD;
				o_addr_mode = AM_IMM;
				o_instr_class = CLS_ADC;
				o_reg_dest = REG_A;
			end
			8'h65: begin
				o_alu_op = ALU_ADD;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_ADC;
				o_reg_dest = REG_A;
			end
			8'h75: begin
				o_alu_op = ALU_ADD;
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_ADC;
				o_reg_dest = REG_A;
			end
			8'h6d: begin
				o_alu_op = ALU_ADD;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_ADC;
				o_reg_dest = REG_A;
			end
			8'h7d: begin
				o_alu_op = ALU_ADD;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_ADC;
				o_reg_dest = REG_A;
			end
			8'h79: begin
				o_alu_op = ALU_ADD;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_ADC;
				o_reg_dest = REG_A;
			end
			8'h61: begin
				o_alu_op = ALU_ADD;
				o_addr_mode = AM_IZX;
				o_instr_class = CLS_ADC;
				o_reg_dest = REG_A;
			end
			8'h71: begin
				o_alu_op = ALU_ADD;
				o_addr_mode = AM_IZY;
				o_instr_class = CLS_ADC;
				o_reg_dest = REG_A;
			end
			8'he9: begin
				o_alu_op = ALU_SUB;
				o_addr_mode = AM_IMM;
				o_instr_class = CLS_SBC;
				o_reg_dest = REG_A;
			end
			8'he5: begin
				o_alu_op = ALU_SUB;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_SBC;
				o_reg_dest = REG_A;
			end
			8'hf5: begin
				o_alu_op = ALU_SUB;
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_SBC;
				o_reg_dest = REG_A;
			end
			8'hed: begin
				o_alu_op = ALU_SUB;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_SBC;
				o_reg_dest = REG_A;
			end
			8'hfd: begin
				o_alu_op = ALU_SUB;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_SBC;
				o_reg_dest = REG_A;
			end
			8'hf9: begin
				o_alu_op = ALU_SUB;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_SBC;
				o_reg_dest = REG_A;
			end
			8'he1: begin
				o_alu_op = ALU_SUB;
				o_addr_mode = AM_IZX;
				o_instr_class = CLS_SBC;
				o_reg_dest = REG_A;
			end
			8'hf1: begin
				o_alu_op = ALU_SUB;
				o_addr_mode = AM_IZY;
				o_instr_class = CLS_SBC;
				o_reg_dest = REG_A;
			end
			8'h29: begin
				o_alu_op = ALU_AND;
				o_addr_mode = AM_IMM;
				o_instr_class = CLS_AND;
				o_reg_dest = REG_A;
			end
			8'h25: begin
				o_alu_op = ALU_AND;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_AND;
				o_reg_dest = REG_A;
			end
			8'h35: begin
				o_alu_op = ALU_AND;
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_AND;
				o_reg_dest = REG_A;
			end
			8'h2d: begin
				o_alu_op = ALU_AND;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_AND;
				o_reg_dest = REG_A;
			end
			8'h3d: begin
				o_alu_op = ALU_AND;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_AND;
				o_reg_dest = REG_A;
			end
			8'h39: begin
				o_alu_op = ALU_AND;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_AND;
				o_reg_dest = REG_A;
			end
			8'h21: begin
				o_alu_op = ALU_AND;
				o_addr_mode = AM_IZX;
				o_instr_class = CLS_AND;
				o_reg_dest = REG_A;
			end
			8'h31: begin
				o_alu_op = ALU_AND;
				o_addr_mode = AM_IZY;
				o_instr_class = CLS_AND;
				o_reg_dest = REG_A;
			end
			8'h09: begin
				o_alu_op = ALU_OR;
				o_addr_mode = AM_IMM;
				o_instr_class = CLS_ORA;
				o_reg_dest = REG_A;
			end
			8'h05: begin
				o_alu_op = ALU_OR;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_ORA;
				o_reg_dest = REG_A;
			end
			8'h15: begin
				o_alu_op = ALU_OR;
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_ORA;
				o_reg_dest = REG_A;
			end
			8'h0d: begin
				o_alu_op = ALU_OR;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_ORA;
				o_reg_dest = REG_A;
			end
			8'h1d: begin
				o_alu_op = ALU_OR;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_ORA;
				o_reg_dest = REG_A;
			end
			8'h19: begin
				o_alu_op = ALU_OR;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_ORA;
				o_reg_dest = REG_A;
			end
			8'h01: begin
				o_alu_op = ALU_OR;
				o_addr_mode = AM_IZX;
				o_instr_class = CLS_ORA;
				o_reg_dest = REG_A;
			end
			8'h11: begin
				o_alu_op = ALU_OR;
				o_addr_mode = AM_IZY;
				o_instr_class = CLS_ORA;
				o_reg_dest = REG_A;
			end
			8'h49: begin
				o_alu_op = ALU_XOR;
				o_addr_mode = AM_IMM;
				o_instr_class = CLS_EOR;
				o_reg_dest = REG_A;
			end
			8'h45: begin
				o_alu_op = ALU_XOR;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_EOR;
				o_reg_dest = REG_A;
			end
			8'h55: begin
				o_alu_op = ALU_XOR;
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_EOR;
				o_reg_dest = REG_A;
			end
			8'h4d: begin
				o_alu_op = ALU_XOR;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_EOR;
				o_reg_dest = REG_A;
			end
			8'h5d: begin
				o_alu_op = ALU_XOR;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_EOR;
				o_reg_dest = REG_A;
			end
			8'h59: begin
				o_alu_op = ALU_XOR;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_EOR;
				o_reg_dest = REG_A;
			end
			8'h41: begin
				o_alu_op = ALU_XOR;
				o_addr_mode = AM_IZX;
				o_instr_class = CLS_EOR;
				o_reg_dest = REG_A;
			end
			8'h51: begin
				o_alu_op = ALU_XOR;
				o_addr_mode = AM_IZY;
				o_instr_class = CLS_EOR;
				o_reg_dest = REG_A;
			end
			8'hc9: begin
				o_alu_op = ALU_CMP;
				o_addr_mode = AM_IMM;
				o_instr_class = CLS_CMP;
			end
			8'hc5: begin
				o_alu_op = ALU_CMP;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_CMP;
			end
			8'hd5: begin
				o_alu_op = ALU_CMP;
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_CMP;
			end
			8'hcd: begin
				o_alu_op = ALU_CMP;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_CMP;
			end
			8'hdd: begin
				o_alu_op = ALU_CMP;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_CMP;
			end
			8'hd9: begin
				o_alu_op = ALU_CMP;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_CMP;
			end
			8'hc1: begin
				o_alu_op = ALU_CMP;
				o_addr_mode = AM_IZX;
				o_instr_class = CLS_CMP;
			end
			8'hd1: begin
				o_alu_op = ALU_CMP;
				o_addr_mode = AM_IZY;
				o_instr_class = CLS_CMP;
			end
			8'he0: begin
				o_alu_op = ALU_CMP;
				o_addr_mode = AM_IMM;
				o_instr_class = CLS_CMP;
				o_reg_dest = REG_X;
			end
			8'he4: begin
				o_alu_op = ALU_CMP;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_CMP;
				o_reg_dest = REG_X;
			end
			8'hec: begin
				o_alu_op = ALU_CMP;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_CMP;
				o_reg_dest = REG_X;
			end
			8'hc0: begin
				o_alu_op = ALU_CMP;
				o_addr_mode = AM_IMM;
				o_instr_class = CLS_CMP;
				o_reg_dest = REG_Y;
			end
			8'hc4: begin
				o_alu_op = ALU_CMP;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_CMP;
				o_reg_dest = REG_Y;
			end
			8'hcc: begin
				o_alu_op = ALU_CMP;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_CMP;
				o_reg_dest = REG_Y;
			end
			8'h24: begin
				o_alu_op = ALU_BIT;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_BIT;
			end
			8'h2c: begin
				o_alu_op = ALU_BIT;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_BIT;
			end
			8'h0a: begin
				o_alu_op = ALU_ASL;
				o_addr_mode = AM_IMP;
				o_instr_class = CLS_ASL;
				o_reg_dest = REG_A;
			end
			8'h06: begin
				o_alu_op = ALU_ASL;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'h16: begin
				o_alu_op = ALU_ASL;
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'h0e: begin
				o_alu_op = ALU_ASL;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'h1e: begin
				o_alu_op = ALU_ASL;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'h4a: begin
				o_alu_op = ALU_LSR;
				o_addr_mode = AM_IMP;
				o_instr_class = CLS_ASL;
				o_reg_dest = REG_A;
			end
			8'h46: begin
				o_alu_op = ALU_LSR;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'h56: begin
				o_alu_op = ALU_LSR;
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'h4e: begin
				o_alu_op = ALU_LSR;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'h5e: begin
				o_alu_op = ALU_LSR;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'h2a: begin
				o_alu_op = ALU_ROL;
				o_addr_mode = AM_IMP;
				o_instr_class = CLS_ASL;
				o_reg_dest = REG_A;
			end
			8'h26: begin
				o_alu_op = ALU_ROL;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'h36: begin
				o_alu_op = ALU_ROL;
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'h2e: begin
				o_alu_op = ALU_ROL;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'h3e: begin
				o_alu_op = ALU_ROL;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'h6a: begin
				o_alu_op = ALU_ROR;
				o_addr_mode = AM_IMP;
				o_instr_class = CLS_ASL;
				o_reg_dest = REG_A;
			end
			8'h66: begin
				o_alu_op = ALU_ROR;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'h76: begin
				o_alu_op = ALU_ROR;
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'h6e: begin
				o_alu_op = ALU_ROR;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'h7e: begin
				o_alu_op = ALU_ROR;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_ASL;
				o_is_rmw = 1'b1;
			end
			8'he6: begin
				o_alu_op = ALU_INC;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_INC;
				o_is_rmw = 1'b1;
			end
			8'hf6: begin
				o_alu_op = ALU_INC;
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_INC;
				o_is_rmw = 1'b1;
			end
			8'hee: begin
				o_alu_op = ALU_INC;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_INC;
				o_is_rmw = 1'b1;
			end
			8'hfe: begin
				o_alu_op = ALU_INC;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_INC;
				o_is_rmw = 1'b1;
			end
			8'hc6: begin
				o_alu_op = ALU_DEC;
				o_addr_mode = AM_ZP;
				o_instr_class = CLS_DEC;
				o_is_rmw = 1'b1;
			end
			8'hd6: begin
				o_alu_op = ALU_DEC;
				o_addr_mode = AM_ZPX;
				o_instr_class = CLS_DEC;
				o_is_rmw = 1'b1;
			end
			8'hce: begin
				o_alu_op = ALU_DEC;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_DEC;
				o_is_rmw = 1'b1;
			end
			8'hde: begin
				o_alu_op = ALU_DEC;
				o_addr_mode = AM_ABS;
				o_instr_class = CLS_DEC;
				o_is_rmw = 1'b1;
			end
			8'hea: begin
				o_alu_op = ALU_NOP;
				o_addr_mode = AM_IMP;
			end
			8'h18: begin
				o_alu_op = ALU_NOP;
				o_addr_mode = AM_IMP;
			end
			8'h38: begin
				o_alu_op = ALU_NOP;
				o_addr_mode = AM_IMP;
			end
			8'h58: begin
				o_alu_op = ALU_NOP;
				o_addr_mode = AM_IMP;
			end
			8'h78: begin
				o_alu_op = ALU_NOP;
				o_addr_mode = AM_IMP;
			end
			8'hb8: begin
				o_alu_op = ALU_NOP;
				o_addr_mode = AM_IMP;
			end
			8'hd8: begin
				o_alu_op = ALU_NOP;
				o_addr_mode = AM_IMP;
			end
			8'hf8: begin
				o_alu_op = ALU_NOP;
				o_addr_mode = AM_IMP;
			end
			8'h08: begin
				o_alu_op = ALU_NOP;
				o_addr_mode = AM_IMP;
			end
			8'h28: begin
				o_alu_op = ALU_NOP;
				o_addr_mode = AM_IMP;
			end
			8'haa: begin
				o_alu_op = ALU_A;
				o_addr_mode = AM_IMP;
				o_reg_dest = REG_X;
			end
			8'h8a: begin
				o_alu_op = ALU_A;
				o_addr_mode = AM_IMP;
				o_reg_dest = REG_A;
			end
			8'ha8: begin
				o_alu_op = ALU_A;
				o_addr_mode = AM_IMP;
				o_reg_dest = REG_Y;
			end
			8'h98: begin
				o_alu_op = ALU_A;
				o_addr_mode = AM_IMP;
				o_reg_dest = REG_A;
			end
			8'hba: begin
				o_alu_op = ALU_A;
				o_addr_mode = AM_IMP;
				o_reg_dest = REG_X;
			end
			8'h9a: begin
				o_alu_op = ALU_A;
				o_addr_mode = AM_IMP;
				o_reg_dest = REG_SP;
			end
			8'he8: begin
				o_alu_op = ALU_INC;
				o_addr_mode = AM_IMP;
				o_reg_dest = REG_X;
			end
			8'hc8: begin
				o_alu_op = ALU_INC;
				o_addr_mode = AM_IMP;
				o_reg_dest = REG_Y;
			end
			8'hca: begin
				o_alu_op = ALU_DEC;
				o_addr_mode = AM_IMP;
				o_reg_dest = REG_X;
			end
			8'h88: begin
				o_alu_op = ALU_DEC;
				o_addr_mode = AM_IMP;
				o_reg_dest = REG_Y;
			end
			8'h10: begin
				o_is_branch = 1'b1;
				o_addr_mode = AM_IMM;
			end
			8'h30: begin
				o_is_branch = 1'b1;
				o_addr_mode = AM_IMM;
			end
			8'h50: begin
				o_is_branch = 1'b1;
				o_addr_mode = AM_IMM;
			end
			8'h70: begin
				o_is_branch = 1'b1;
				o_addr_mode = AM_IMM;
			end
			8'h90: begin
				o_is_branch = 1'b1;
				o_addr_mode = AM_IMM;
			end
			8'hb0: begin
				o_is_branch = 1'b1;
				o_addr_mode = AM_IMM;
			end
			8'hd0: begin
				o_is_branch = 1'b1;
				o_addr_mode = AM_IMM;
			end
			8'hf0: begin
				o_is_branch = 1'b1;
				o_addr_mode = AM_IMM;
			end
			8'h4c: begin
				o_is_jump = 1'b1;
				o_addr_mode = AM_ABS;
			end
			8'h6c: begin
				o_is_jump = 1'b1;
				o_is_indirect_jump = 1'b1;
				o_addr_mode = AM_ABS;
			end
			8'h20: begin
				o_is_jump = 1'b1;
				o_addr_mode = AM_ABS;
			end
			default: begin
				o_alu_op = ALU_NOP;
				o_addr_mode = AM_IMP;
			end
		endcase
	end
	assign o_is_pha = i_opcode == 8'h48;
	assign o_is_pla = i_opcode == 8'h68;
	assign o_is_php = i_opcode == 8'h08;
	assign o_is_plp = i_opcode == 8'h28;
	assign o_is_tax = i_opcode == 8'haa;
	assign o_is_txa = i_opcode == 8'h8a;
	assign o_is_tay = i_opcode == 8'ha8;
	assign o_is_tya = i_opcode == 8'h98;
	assign o_is_tsx = i_opcode == 8'hba;
	assign o_is_txs = i_opcode == 8'h9a;
	assign o_is_inx = i_opcode == 8'he8;
	assign o_is_iny = i_opcode == 8'hc8;
	assign o_is_dex = i_opcode == 8'hca;
	assign o_is_dey = i_opcode == 8'h88;
	assign o_is_jsr = i_opcode == 8'h20;
	assign o_is_rts = i_opcode == 8'h60;
	assign o_is_brk = i_opcode == 8'h00;
	assign o_is_rti = i_opcode == 8'h40;
	assign o_abs_x_mode = ((((((((((((((i_opcode == 8'h1d) || (i_opcode == 8'h1e)) || (i_opcode == 8'h3d)) || (i_opcode == 8'h3e)) || (i_opcode == 8'h5d)) || (i_opcode == 8'h5e)) || (i_opcode == 8'h7d)) || (i_opcode == 8'h7e)) || (i_opcode == 8'h9d)) || (i_opcode == 8'hbc)) || (i_opcode == 8'hbd)) || (i_opcode == 8'hdd)) || (i_opcode == 8'hde)) || (i_opcode == 8'hfd)) || (i_opcode == 8'hfe);
	assign o_abs_y_mode = ((((((((i_opcode == 8'h19) || (i_opcode == 8'h39)) || (i_opcode == 8'h59)) || (i_opcode == 8'h79)) || (i_opcode == 8'h99)) || (i_opcode == 8'hb9)) || (i_opcode == 8'hbe)) || (i_opcode == 8'hd9)) || (i_opcode == 8'hf9);
	assign o_izx_mode = (((((((i_opcode == 8'h01) || (i_opcode == 8'h21)) || (i_opcode == 8'h41)) || (i_opcode == 8'h61)) || (i_opcode == 8'h81)) || (i_opcode == 8'ha1)) || (i_opcode == 8'hc1)) || (i_opcode == 8'he1);
	assign o_izy_mode = (((((((i_opcode == 8'h11) || (i_opcode == 8'h31)) || (i_opcode == 8'h51)) || (i_opcode == 8'h71)) || (i_opcode == 8'h91)) || (i_opcode == 8'hb1)) || (i_opcode == 8'hd1)) || (i_opcode == 8'hf1);
	assign o_is_clc = i_opcode == 8'h18;
	assign o_is_sec = i_opcode == 8'h38;
	assign o_is_clv = i_opcode == 8'hb8;
	assign o_is_cli = i_opcode == 8'h58;
	assign o_is_sei = i_opcode == 8'h78;
	assign o_is_cld = i_opcode == 8'hd8;
	assign o_is_sed = i_opcode == 8'hf8;
	assign o_is_status_ctl = (((((o_is_clc || o_is_sec) || o_is_clv) || o_is_cli) || o_is_sei) || o_is_cld) || o_is_sed;
	assign o_is_sta = o_instr_class == CLS_STA;
	assign o_is_stx = o_instr_class == CLS_STX;
	assign o_is_sty = o_instr_class == CLS_STY;
	initial _sv2v_0 = 0;
endmodule
`default_nettype wire
`default_nettype none
module mos_6502_instruction_register (
	i_clk,
	i_rst_n,
	i_load,
	i_data,
	o_opcode,
	o_ir_valid
);
	parameter integer D = 8;
	input wire i_clk;
	input wire i_rst_n;
	input wire i_load;
	input wire [D - 1:0] i_data;
	output reg [D - 1:0] o_opcode;
	output reg o_ir_valid;
	always @(posedge i_clk or negedge i_rst_n) begin : IR_REG
		if (!i_rst_n) begin
			o_opcode <= 1'sb0;
			o_ir_valid <= 1'b0;
		end
		else if (i_load) begin
			o_opcode <= i_data;
			o_ir_valid <= 1'b1;
		end
	end
endmodule
`default_nettype wire
`default_nettype none
module mos_6502_interrupt_unit (
	i_clk,
	i_rst_n,
	i_irq_n,
	i_nmi_n,
	i_irq_enable,
	o_irq_pending,
	o_nmi_pending
);
	input wire i_clk;
	input wire i_rst_n;
	input wire i_irq_n;
	input wire i_nmi_n;
	input wire i_irq_enable;
	output reg o_irq_pending;
	output reg o_nmi_pending;
	reg r_nmi_q;
	always @(posedge i_clk or negedge i_rst_n) begin : IRQ_NMI_TRACK
		if (!i_rst_n) begin
			o_irq_pending <= 1'b0;
			o_nmi_pending <= 1'b0;
			r_nmi_q <= 1'b1;
		end
		else begin
			o_irq_pending <= ~i_irq_n && i_irq_enable;
			o_nmi_pending <= r_nmi_q && ~i_nmi_n;
			r_nmi_q <= i_nmi_n;
		end
	end
endmodule
`default_nettype wire
`default_nettype none
module mos_6502_operand_latch (
	i_clk,
	i_rst_n,
	i_op_lo_load,
	i_op_hi_load,
	i_ind_lo_load,
	i_ind_hi_load,
	i_bus_rdata,
	i_alu_y,
	i_ctrl_state,
	o_op_lo,
	o_op_hi,
	o_ind_lo,
	o_ind_hi,
	o_rmw_q
);
	parameter integer D = 8;
	input wire i_clk;
	input wire i_rst_n;
	input wire i_op_lo_load;
	input wire i_op_hi_load;
	input wire i_ind_lo_load;
	input wire i_ind_hi_load;
	input wire [D - 1:0] i_bus_rdata;
	input wire [D - 1:0] i_alu_y;
	input wire [4:0] i_ctrl_state;
	output reg [D - 1:0] o_op_lo;
	output reg [D - 1:0] o_op_hi;
	output reg [D - 1:0] o_ind_lo;
	output reg [D - 1:0] o_ind_hi;
	output reg [D - 1:0] o_rmw_q;
	always @(posedge i_clk or negedge i_rst_n) begin : OPERAND_LATCHES
		if (!i_rst_n) begin
			o_op_lo <= 1'sb0;
			o_op_hi <= 1'sb0;
			o_ind_lo <= 1'sb0;
			o_ind_hi <= 1'sb0;
			o_rmw_q <= 1'sb0;
		end
		else begin
			if (i_op_lo_load)
				o_op_lo <= i_bus_rdata;
			if (i_op_hi_load)
				o_op_hi <= i_bus_rdata;
			if (i_ind_lo_load)
				o_ind_lo <= i_bus_rdata;
			if (i_ind_hi_load)
				o_ind_hi <= i_bus_rdata;
			if (i_ctrl_state == 5'd23)
				o_rmw_q <= i_alu_y;
		end
	end
endmodule
`default_nettype wire
`default_nettype none
module mos_6502_program_counter (
	i_clk,
	i_rst_n,
	i_inc,
	i_load,
	i_ctrl_state,
	i_is_jump,
	i_is_branch,
	i_is_rts,
	i_branch_taken,
	i_branch_target,
	i_eff_addr_final,
	i_pc_return,
	i_op_lo,
	i_op_hi,
	i_ind_lo,
	i_ind_hi,
	i_next_pc,
	o_pc
);
	reg _sv2v_0;
	parameter integer A = 16;
	input wire i_clk;
	input wire i_rst_n;
	input wire i_inc;
	input wire i_load;
	input wire [4:0] i_ctrl_state;
	input wire i_is_jump;
	input wire i_is_branch;
	input wire i_is_rts;
	input wire i_branch_taken;
	input wire [A - 1:0] i_branch_target;
	input wire [A - 1:0] i_eff_addr_final;
	input wire [A - 1:0] i_pc_return;
	input wire [7:0] i_op_lo;
	input wire [7:0] i_op_hi;
	input wire [7:0] i_ind_lo;
	input wire [7:0] i_ind_hi;
	input wire [A - 1:0] i_next_pc;
	output reg [A - 1:0] o_pc;
	reg [A - 1:0] w_pc_next;
	localparam [A - 1:0] PC_ONE = 1;
	localparam [A - 1:0] RESET_VECTOR = 16'hfffc;
	wire w_unused;
	assign w_unused = &{1'b0, i_next_pc};
	always @(*) begin : PC_NEXT_COMPUTE
		if (_sv2v_0)
			;
		w_pc_next = o_pc + PC_ONE;
		case (i_ctrl_state)
			5'd5:
				if (i_is_jump)
					w_pc_next = i_eff_addr_final;
				else if (i_is_branch)
					w_pc_next = (i_branch_taken ? i_branch_target : o_pc);
			5'd6:
				if (i_is_branch)
					w_pc_next = (i_branch_taken ? i_branch_target : o_pc);
			5'd9: w_pc_next = i_eff_addr_final;
			5'd12: w_pc_next = (i_is_rts ? i_pc_return + PC_ONE : i_pc_return);
			5'd18, 5'd22: w_pc_next = {i_op_hi, i_op_lo};
			5'd27: w_pc_next = {i_ind_hi, i_ind_lo};
			default: w_pc_next = o_pc + PC_ONE;
		endcase
	end
	always @(posedge i_clk) begin : PC_REG
		if (!i_rst_n)
			o_pc <= RESET_VECTOR;
		else if (i_load)
			o_pc <= w_pc_next;
		else if (i_inc)
			o_pc <= o_pc + PC_ONE;
	end
	initial _sv2v_0 = 0;
endmodule
`default_nettype wire
`default_nettype none
module mos_6502_register_file (
	i_clk,
	i_rst_n,
	i_we_a,
	i_we_x,
	i_we_y,
	i_we_sp,
	i_we_p,
	i_a,
	i_x,
	i_y,
	i_sp,
	i_p,
	o_a,
	o_x,
	o_y,
	o_sp,
	o_p
);
	parameter integer D = 8;
	input wire i_clk;
	input wire i_rst_n;
	input wire i_we_a;
	input wire i_we_x;
	input wire i_we_y;
	input wire i_we_sp;
	input wire i_we_p;
	input wire [D - 1:0] i_a;
	input wire [D - 1:0] i_x;
	input wire [D - 1:0] i_y;
	input wire [D - 1:0] i_sp;
	input wire [D - 1:0] i_p;
	output reg [D - 1:0] o_a;
	output reg [D - 1:0] o_x;
	output reg [D - 1:0] o_y;
	output reg [D - 1:0] o_sp;
	output reg [D - 1:0] o_p;
	always @(posedge i_clk or negedge i_rst_n) begin : REG_FILE
		if (!i_rst_n) begin
			o_a <= 1'sb0;
			o_x <= 1'sb0;
			o_y <= 1'sb0;
			o_sp <= 8'hfd;
			o_p <= 8'h24;
		end
		else begin
			if (i_we_a)
				o_a <= i_a;
			if (i_we_x)
				o_x <= i_x;
			if (i_we_y)
				o_y <= i_y;
			if (i_we_sp)
				o_sp <= i_sp;
			if (i_we_p)
				o_p <= i_p;
		end
	end
endmodule
`default_nettype wire
`default_nettype none
module mos_6502_status_register (
	i_clk,
	i_rst_n,
	i_so_n,
	i_reg_p,
	i_alu_y,
	i_alu_z,
	i_alu_c,
	i_alu_v,
	i_bus_rdata,
	i_instr_class,
	i_is_pla,
	i_is_plp,
	i_is_clc,
	i_is_sec,
	i_is_clv,
	i_is_cli,
	i_is_sei,
	i_is_cld,
	i_is_sed,
	i_is_status_ctl,
	i_ctrl_state,
	i_ctrl_we_p,
	o_p_next,
	o_we_p
);
	reg _sv2v_0;
	parameter integer D = 8;
	input wire i_clk;
	input wire i_rst_n;
	input wire i_so_n;
	input wire [D - 1:0] i_reg_p;
	input wire [D - 1:0] i_alu_y;
	input wire i_alu_z;
	input wire i_alu_c;
	input wire i_alu_v;
	input wire [D - 1:0] i_bus_rdata;
	input wire [3:0] i_instr_class;
	input wire i_is_pla;
	input wire i_is_plp;
	input wire i_is_clc;
	input wire i_is_sec;
	input wire i_is_clv;
	input wire i_is_cli;
	input wire i_is_sei;
	input wire i_is_cld;
	input wire i_is_sed;
	input wire i_is_status_ctl;
	input wire [4:0] i_ctrl_state;
	input wire i_ctrl_we_p;
	output wire [D - 1:0] o_p_next;
	output wire o_we_p;
	reg r_so_n_q;
	wire w_so_fall;
	wire [D - 1:0] w_flag_source;
	reg [D - 1:0] c_p_next;
	wire w_unused;
	always @(posedge i_clk or negedge i_rst_n) begin : SO_EDGE
		if (!i_rst_n)
			r_so_n_q <= 1'b1;
		else
			r_so_n_q <= i_so_n;
	end
	assign w_so_fall = r_so_n_q && ~i_so_n;
	assign o_we_p = i_ctrl_we_p || w_so_fall;
	assign w_flag_source = (i_is_pla || i_is_plp ? i_bus_rdata : i_alu_y);
	assign w_unused = &{1'b0, w_flag_source[5:0]};
	always @(*) begin : P_NEXT_DECODE
		if (_sv2v_0)
			;
		c_p_next = i_reg_p;
		c_p_next[7] = w_flag_source[7];
		c_p_next[5] = 1'b1;
		c_p_next[1] = (i_is_pla || i_is_plp ? i_bus_rdata == {D {1'sb0}} : w_flag_source == {D {1'sb0}});
		c_p_next[6] = i_reg_p[6];
		case (i_instr_class)
			4'd6, 4'd7: c_p_next[6] = i_alu_v;
			4'd12: begin
				c_p_next[7] = i_bus_rdata[7];
				c_p_next[6] = i_bus_rdata[6];
			end
			default: c_p_next[6] = i_reg_p[6];
		endcase
		case (i_instr_class)
			4'd6, 4'd7, 4'd11, 4'd15: c_p_next[0] = i_alu_c;
			default: c_p_next[0] = i_reg_p[0];
		endcase
		if (i_is_clc)
			c_p_next[0] = 1'b0;
		else if (i_is_sec)
			c_p_next[0] = 1'b1;
		if (i_is_clv)
			c_p_next[6] = 1'b0;
		if (i_is_cli)
			c_p_next[2] = 1'b0;
		else if (i_is_sei)
			c_p_next[2] = 1'b1;
		if (i_is_cld)
			c_p_next[3] = 1'b0;
		else if (i_is_sed)
			c_p_next[3] = 1'b1;
		if (i_is_status_ctl) begin
			c_p_next[7] = i_reg_p[7];
			c_p_next[1] = i_reg_p[1];
		end
		if ((i_ctrl_state == 5'd19) || i_is_plp)
			c_p_next = i_bus_rdata;
		if (i_ctrl_state == 5'd15) begin
			c_p_next = i_reg_p;
			c_p_next[5] = 1'b1;
			c_p_next[2] = 1'b1;
		end
	end
	assign o_p_next = (w_so_fall ? {c_p_next[7], 1'b1, c_p_next[5:0]} : c_p_next);
	initial _sv2v_0 = 0;
endmodule
`default_nettype wire
`default_nettype none
`default_nettype wire
`default_nettype wire
module fixed_point_add_subtract (
	subtract,
	a,
	b,
	ci,
	signed_unsigned,
	c,
	co
);
	parameter signed [31:0] D = 32;
	parameter TOP = "brent_kung_add";
	input wire subtract;
	input wire [D - 1:0] a;
	input wire [D - 1:0] b;
	input wire ci;
	input wire signed_unsigned;
	output wire [D - 1:0] c;
	output wire co;
	wire [D - 1:0] b_add_sub;
	assign b_add_sub = (subtract ? ~b : b);
	wire [D:0] add_result;
	wire signed_overflow;
	assign add_result = ({1'b0, a} + {1'b0, b_add_sub}) + (subtract ^ ci);
	assign c = add_result[D - 1:0];
	assign signed_overflow = (a[D - 1] == b_add_sub[D - 1]) && (a[D - 1] != c[D - 1]);
	assign co = (signed_unsigned ? signed_overflow : add_result[D]);
endmodule
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype none
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
module fixed_point_shift_rotate (
	a,
	shift_direction,
	shift_amount,
	shift_type,
	c
);
	parameter signed [31:0] D = 32;
	parameter signed [31:0] S = 3;
	parameter TOP = "RTL";
	input wire [D - 1:0] a;
	input wire shift_direction;
	input wire [S - 1:0] shift_amount;
	input wire [1:0] shift_type;
	output wire [D - 1:0] c;
	wire [D - 1:0] shift_left;
	wire [D - 1:0] shift_right;
	wire [D - 1:0] arithmetic_right;
	wire [D - 1:0] rotate_left;
	wire [D - 1:0] rotate_right;
	assign shift_left = a << shift_amount;
	assign shift_right = a >> shift_amount;
	assign arithmetic_right = $signed(a) >>> shift_amount;
	assign rotate_left = (a << shift_amount) | (a >> (D - shift_amount));
	assign rotate_right = (a >> shift_amount) | (a << (D - shift_amount));
	assign c = (shift_type == 2'b10 ? (shift_direction ? rotate_right : rotate_left) : ((shift_type == 2'b01) && shift_direction ? arithmetic_right : (shift_direction ? shift_right : shift_left)));
endmodule
`default_nettype wire
`default_nettype none
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype wire
`default_nettype none
module nes (
	i_clk,
	i_rst_n,
	i_btn1_a_n,
	i_btn1_b_n,
	i_btn1_sel_n,
	i_btn1_start_n,
	i_btn1_up_n,
	i_btn1_down_n,
	i_btn1_left_n,
	i_btn1_right_n,
	i_btn2_a_n,
	i_btn2_b_n,
	i_btn2_sel_n,
	i_btn2_start_n,
	i_btn2_up_n,
	i_btn2_down_n,
	i_btn2_left_n,
	i_btn2_right_n,
	o_beep,
	o_vga_hsync,
	o_vga_vsync,
	o_vga_r,
	o_vga_g,
	o_vga_b
);
	input wire i_clk;
	input wire i_rst_n;
	input wire i_btn1_a_n;
	input wire i_btn1_b_n;
	input wire i_btn1_sel_n;
	input wire i_btn1_start_n;
	input wire i_btn1_up_n;
	input wire i_btn1_down_n;
	input wire i_btn1_left_n;
	input wire i_btn1_right_n;
	input wire i_btn2_a_n;
	input wire i_btn2_b_n;
	input wire i_btn2_sel_n;
	input wire i_btn2_start_n;
	input wire i_btn2_up_n;
	input wire i_btn2_down_n;
	input wire i_btn2_left_n;
	input wire i_btn2_right_n;
	output wire o_beep;
	output wire o_vga_hsync;
	output wire o_vga_vsync;
	output wire [7:0] o_vga_r;
	output wire [7:0] o_vga_g;
	output wire [7:0] o_vga_b;
	reg r_cpu_clk_div = 1'b0;
	reg [1:0] r_rst_n_sync = 2'b00;
	reg [24:0] r_heartbeat = 25'd0;
	wire w_cpu_clk;
	wire w_cpu_rst_n;
	wire [7:0] w_cpu_dat_i;
	wire [7:0] w_cpu_dat_o;
	wire [15:0] w_cpu_adr;
	wire w_cpu_rd_wr_n;
	wire w_cpu_sync;
	wire w_cpu_phi2_stopped;
	wire w_cpu_rdy_n;
	wire w_cpu_nmi_n;
	wire w_cpu_irq_n;
	wire [7:0] w_joypad1_buttons;
	wire w_btn1_a;
	wire w_btn1_b;
	wire w_btn1_select;
	wire w_btn1_start;
	wire w_btn1_up;
	wire w_btn1_down;
	wire w_btn1_left;
	wire w_btn1_right;
	wire [7:0] w_joypad2_buttons;
	wire w_btn2_a;
	wire w_btn2_b;
	wire w_btn2_select;
	wire w_btn2_start;
	wire w_btn2_up;
	wire w_btn2_down;
	wire w_btn2_left;
	wire w_btn2_right;
	wire w_ppu_vblank;
	wire [7:0] w_ppu_ctrl;
	wire [7:0] w_ppu_mask;
	wire [7:0] w_ppu_scroll_x;
	wire [7:0] w_ppu_scroll_y;
	wire [7:0] w_ppu_adr_hi;
	wire [7:0] w_ppu_adr_lo;
	wire [7:0] w_ppu_dat_out;
	wire w_ppu_dat_wr;
	wire w_ppu_oam_wr;
	wire [7:0] w_ppu_oam_adr;
	wire [7:0] w_ppu_oam_dat;
	wire [7:0] w_ppu_dat_in;
	wire [7:0] w_ppu_dat_underlay;
	wire w_apu_beep;
	wire [7:0] w_apu_level;
	wire w_sprite0_hit;
	wire w_sprite_overflow;
	assign o_beep = w_apu_beep;
	assign w_cpu_clk = r_cpu_clk_div;
	assign w_cpu_rst_n = r_rst_n_sync[1];
	assign w_btn1_a = ~i_btn1_a_n;
	assign w_btn1_b = ~i_btn1_b_n;
	assign w_btn1_select = ~i_btn1_sel_n;
	assign w_btn1_start = ~i_btn1_start_n;
	assign w_btn1_up = ~i_btn1_up_n;
	assign w_btn1_down = ~i_btn1_down_n;
	assign w_btn1_left = ~i_btn1_left_n;
	assign w_btn1_right = ~i_btn1_right_n;
	assign w_joypad1_buttons = {w_btn1_right, w_btn1_left, w_btn1_down, w_btn1_up, w_btn1_start, w_btn1_select, w_btn1_b, w_btn1_a};
	assign w_btn2_a = ~i_btn2_a_n;
	assign w_btn2_b = ~i_btn2_b_n;
	assign w_btn2_select = ~i_btn2_sel_n;
	assign w_btn2_start = ~i_btn2_start_n;
	assign w_btn2_up = ~i_btn2_up_n;
	assign w_btn2_down = ~i_btn2_down_n;
	assign w_btn2_left = ~i_btn2_left_n;
	assign w_btn2_right = ~i_btn2_right_n;
	assign w_joypad2_buttons = {w_btn2_right, w_btn2_left, w_btn2_down, w_btn2_up, w_btn2_start, w_btn2_select, w_btn2_b, w_btn2_a};
	always @(posedge i_clk)
		if (!i_rst_n)
			r_cpu_clk_div <= 1'b0;
		else
			r_cpu_clk_div <= ~r_cpu_clk_div;
	always @(posedge w_cpu_clk)
		if (!i_rst_n)
			r_rst_n_sync <= 2'b00;
		else
			r_rst_n_sync <= {r_rst_n_sync[0], 1'b1};
	always @(posedge w_cpu_clk)
		if (!w_cpu_rst_n)
			r_heartbeat <= 25'd0;
		else
			r_heartbeat <= r_heartbeat + 25'd1;
	mos_6502 #(
		.A(16),
		.D(8)
	) u_cpu(
		.i_clk(w_cpu_clk),
		.i_rst_n(w_cpu_rst_n),
		.i_phi1(1'b0),
		.i_m2_ext(1'b1),
		.i_irq_n(w_cpu_irq_n),
		.i_nmi_n(w_cpu_nmi_n),
		.i_ready_n(w_cpu_rdy_n),
		.i_so_n(1'b1),
		.i_dat(w_cpu_dat_i),
		.o_dat(w_cpu_dat_o),
		.o_adr(w_cpu_adr),
		.o_rd_wr_n(w_cpu_rd_wr_n),
		.o_sync(w_cpu_sync),
		.o_phi2_stopped(w_cpu_phi2_stopped)
	);
	nes_cpu_map u_nes_cpu_map(
		.i_clk(w_cpu_clk),
		.i_rst_n(w_cpu_rst_n),
		.i_cpu_adr(w_cpu_adr),
		.i_cpu_rd_wr_n(w_cpu_rd_wr_n),
		.i_cpu_wdat(w_cpu_dat_o),
		.o_cpu_rdat(w_cpu_dat_i),
		.o_cpu_rdy_n(w_cpu_rdy_n),
		.o_cpu_nmi_n(w_cpu_nmi_n),
		.o_cpu_irq_n(w_cpu_irq_n),
		.i_joypad1_buttons(w_joypad1_buttons),
		.i_joypad2_buttons(w_joypad2_buttons),
		.i_ppu_vblank(w_ppu_vblank),
		.i_ppu_dat_in(w_ppu_dat_in),
		.i_ppu_dat_underlay(w_ppu_dat_underlay),
		.o_ppu_ctrl(w_ppu_ctrl),
		.o_ppu_mask(w_ppu_mask),
		.o_ppu_scroll_x(w_ppu_scroll_x),
		.o_ppu_scroll_y(w_ppu_scroll_y),
		.o_ppu_adr_hi(w_ppu_adr_hi),
		.o_ppu_adr_lo(w_ppu_adr_lo),
		.o_ppu_dat_out(w_ppu_dat_out),
		.o_ppu_dat_wr(w_ppu_dat_wr),
		.o_ppu_oam_wr(w_ppu_oam_wr),
		.o_ppu_oam_adr(w_ppu_oam_adr),
		.o_ppu_oam_dat(w_ppu_oam_dat),
		.o_apu_beep(w_apu_beep),
		.o_apu_level(w_apu_level)
	);
	nes_vga_bg_test u_nes_vga_bg_test(
		.i_pix_clk(w_cpu_clk),
		.i_rst_n(w_cpu_rst_n),
		.i_ppu_ctrl(w_ppu_ctrl),
		.i_ppu_mask(w_ppu_mask),
		.i_ppu_scroll_x(w_ppu_scroll_x),
		.i_ppu_scroll_y(w_ppu_scroll_y),
		.i_ppu_adr_hi(w_ppu_adr_hi),
		.i_ppu_adr_lo(w_ppu_adr_lo),
		.i_ppu_dat_out(w_ppu_dat_out),
		.i_ppu_dat_wr(w_ppu_dat_wr),
		.i_oam_adr(w_ppu_oam_adr),
		.i_oam_dat(w_ppu_oam_dat),
		.i_oam_wr(w_ppu_oam_wr),
		.o_ppu_dat_in(w_ppu_dat_in),
		.o_ppu_dat_underlay(w_ppu_dat_underlay),
		.o_hsync(o_vga_hsync),
		.o_vsync(o_vga_vsync),
		.o_r(o_vga_r),
		.o_g(o_vga_g),
		.o_b(o_vga_b),
		.o_ppu_vblank(w_ppu_vblank),
		.o_sprite0_hit(w_sprite0_hit),
		.o_sprite_overflow(w_sprite_overflow)
	);
endmodule
`default_nettype wire
`default_nettype none
module nes_apu (
	i_clk,
	i_rst_n,
	i_cpu_rd,
	i_cpu_wr,
	i_cpu_reg_adr,
	i_cpu_wdat,
	o_cpu_rdat,
	o_dmc_dma_req,
	o_dmc_dma_adr,
	i_dmc_dma_val,
	i_dmc_dma_dat,
	o_irq_n,
	o_audio_beep,
	o_audio_level
);
	reg _sv2v_0;
	input wire i_clk;
	input wire i_rst_n;
	input wire i_cpu_rd;
	input wire i_cpu_wr;
	input wire [4:0] i_cpu_reg_adr;
	input wire [7:0] i_cpu_wdat;
	output reg [7:0] o_cpu_rdat;
	output wire o_dmc_dma_req;
	output wire [15:0] o_dmc_dma_adr;
	input wire i_dmc_dma_val;
	input wire [7:0] i_dmc_dma_dat;
	output wire o_irq_n;
	output reg o_audio_beep;
	output reg [7:0] o_audio_level;
	localparam [8:0] AUDIO_DIV = 9'd256;
	reg [8:0] r_audio_div;
	reg [7:0] r_pulse0_ctrl;
	reg [7:0] r_pulse0_sweep;
	reg [7:0] r_pulse0_timer_lo;
	reg [7:0] r_pulse0_timer_hi;
	reg [10:0] r_pulse0_per;
	reg [10:0] r_pulse0_cnt;
	reg r_pulse0_phase;
	reg [7:0] r_pulse0_len;
	reg r_pulse0_env_start;
	reg [3:0] r_pulse0_env_div;
	reg [3:0] r_pulse0_env_decay;
	reg r_pulse0_sweep_reload;
	reg [2:0] r_pulse0_sweep_div;
	reg [7:0] r_pulse1_ctrl;
	reg [7:0] r_pulse1_sweep;
	reg [7:0] r_pulse1_timer_lo;
	reg [7:0] r_pulse1_timer_hi;
	reg [10:0] r_pulse1_per;
	reg [10:0] r_pulse1_cnt;
	reg r_pulse1_phase;
	reg [7:0] r_pulse1_len;
	reg r_pulse1_env_start;
	reg [3:0] r_pulse1_env_div;
	reg [3:0] r_pulse1_env_decay;
	reg r_pulse1_sweep_reload;
	reg [2:0] r_pulse1_sweep_div;
	reg [7:0] r_triangle_ctrl;
	reg [7:0] r_triangle_timer_lo;
	reg [7:0] r_triangle_timer_hi;
	reg [10:0] r_triangle_per;
	reg [10:0] r_triangle_cnt;
	reg [3:0] r_triangle_step;
	reg r_triangle_up;
	reg [7:0] r_triangle_len;
	reg [6:0] r_triangle_linear;
	reg r_triangle_reload;
	reg [7:0] r_noise_ctrl;
	reg [11:0] r_noise_per;
	reg [11:0] r_noise_cnt;
	reg [14:0] r_noise_lfsr;
	reg [7:0] r_noise_len;
	reg r_noise_mode;
	reg r_noise_env_start;
	reg [3:0] r_noise_env_div;
	reg [3:0] r_noise_env_decay;
	reg [7:0] r_dmc_ctrl;
	reg [10:0] r_dmc_per;
	reg [10:0] r_dmc_cnt;
	reg [6:0] r_dmc_level;
	reg [11:0] r_dmc_len;
	reg [7:0] r_dmc_sample_adr;
	reg [7:0] r_dmc_sample_len;
	reg [15:0] r_dmc_cur_adr;
	reg [7:0] r_dmc_shift;
	reg [3:0] r_dmc_bits_remaining;
	reg [7:0] r_sts_ena;
	reg [7:0] r_frame_ctrl;
	reg [12:0] r_frame_cnt;
	reg [2:0] r_frame_step;
	reg r_frame_irq;
	reg r_dmc_irq;
	function [10:0] f_per_from_bytes;
		input reg [7:0] i_hi;
		input reg [7:0] i_lo;
		f_per_from_bytes = {i_hi[2:0], i_lo} + 11'd1;
	endfunction
	function [7:0] f_len_from_byte;
		input reg [7:0] i_value;
		case (i_value[7:3])
			5'd0: f_len_from_byte = 8'd10;
			5'd1: f_len_from_byte = 8'd254;
			5'd2: f_len_from_byte = 8'd20;
			5'd3: f_len_from_byte = 8'd2;
			5'd4: f_len_from_byte = 8'd40;
			5'd5: f_len_from_byte = 8'd4;
			5'd6: f_len_from_byte = 8'd80;
			5'd7: f_len_from_byte = 8'd6;
			5'd8: f_len_from_byte = 8'd160;
			5'd9: f_len_from_byte = 8'd8;
			5'd10: f_len_from_byte = 8'd60;
			5'd11: f_len_from_byte = 8'd10;
			5'd12: f_len_from_byte = 8'd14;
			5'd13: f_len_from_byte = 8'd12;
			5'd14: f_len_from_byte = 8'd26;
			5'd15: f_len_from_byte = 8'd14;
			5'd16: f_len_from_byte = 8'd12;
			5'd17: f_len_from_byte = 8'd16;
			5'd18: f_len_from_byte = 8'd24;
			5'd19: f_len_from_byte = 8'd18;
			5'd20: f_len_from_byte = 8'd48;
			5'd21: f_len_from_byte = 8'd20;
			5'd22: f_len_from_byte = 8'd96;
			5'd23: f_len_from_byte = 8'd22;
			5'd24: f_len_from_byte = 8'd192;
			5'd25: f_len_from_byte = 8'd24;
			5'd26: f_len_from_byte = 8'd72;
			5'd27: f_len_from_byte = 8'd26;
			5'd28: f_len_from_byte = 8'd16;
			5'd29: f_len_from_byte = 8'd28;
			5'd30: f_len_from_byte = 8'd32;
			default: f_len_from_byte = 8'd30;
		endcase
	endfunction
	function [11:0] f_noise_per;
		input reg [3:0] i_index;
		case (i_index)
			4'h0: f_noise_per = 12'd4;
			4'h1: f_noise_per = 12'd8;
			4'h2: f_noise_per = 12'd16;
			4'h3: f_noise_per = 12'd32;
			4'h4: f_noise_per = 12'd64;
			4'h5: f_noise_per = 12'd96;
			4'h6: f_noise_per = 12'd128;
			4'h7: f_noise_per = 12'd160;
			4'h8: f_noise_per = 12'd202;
			4'h9: f_noise_per = 12'd254;
			4'ha: f_noise_per = 12'd380;
			4'hb: f_noise_per = 12'd508;
			4'hc: f_noise_per = 12'd762;
			4'hd: f_noise_per = 12'd1016;
			4'he: f_noise_per = 12'd2034;
			default: f_noise_per = 12'd4068;
		endcase
	endfunction
	function [10:0] f_dmc_per;
		input reg [3:0] i_index;
		case (i_index)
			4'h0: f_dmc_per = 11'd428;
			4'h1: f_dmc_per = 11'd380;
			4'h2: f_dmc_per = 11'd340;
			4'h3: f_dmc_per = 11'd320;
			4'h4: f_dmc_per = 11'd286;
			4'h5: f_dmc_per = 11'd254;
			4'h6: f_dmc_per = 11'd226;
			4'h7: f_dmc_per = 11'd214;
			4'h8: f_dmc_per = 11'd190;
			4'h9: f_dmc_per = 11'd160;
			4'ha: f_dmc_per = 11'd142;
			4'hb: f_dmc_per = 11'd128;
			4'hc: f_dmc_per = 11'd106;
			4'hd: f_dmc_per = 11'd85;
			4'he: f_dmc_per = 11'd72;
			default: f_dmc_per = 11'd54;
		endcase
	endfunction
	assign o_dmc_dma_req = (r_sts_ena[4] && (r_dmc_len != 12'd0)) && (r_dmc_bits_remaining == 4'd0);
	assign o_dmc_dma_adr = r_dmc_cur_adr;
	assign o_irq_n = ~(r_frame_irq || r_dmc_irq);
	always @(*) begin
		if (_sv2v_0)
			;
		(* full_case, parallel_case *)
		case (i_cpu_reg_adr)
			5'h15: o_cpu_rdat = {r_dmc_irq, r_frame_irq, 1'b0, (r_dmc_len != 12'd0) && r_sts_ena[4], (r_noise_len != 8'd0) && r_sts_ena[3], (r_triangle_len != 8'd0) && r_sts_ena[2], (r_pulse1_len != 8'd0) && r_sts_ena[1], (r_pulse0_len != 8'd0) && r_sts_ena[0]};
			5'h17: o_cpu_rdat = r_frame_ctrl;
			default: o_cpu_rdat = 8'h00;
		endcase
	end
	always @(posedge i_clk)
		if (!i_rst_n) begin
			r_audio_div <= 9'd0;
			r_pulse0_ctrl <= 8'h00;
			r_pulse0_sweep <= 8'h00;
			r_pulse0_timer_lo <= 8'h00;
			r_pulse0_timer_hi <= 8'h00;
			r_pulse0_per <= 11'd1;
			r_pulse0_cnt <= 11'd1;
			r_pulse0_phase <= 1'b0;
			r_pulse0_len <= 8'd0;
			r_pulse0_env_start <= 1'b0;
			r_pulse0_env_div <= 4'd0;
			r_pulse0_env_decay <= 4'd0;
			r_pulse0_sweep_reload <= 1'b0;
			r_pulse0_sweep_div <= 3'd0;
			r_pulse1_ctrl <= 8'h00;
			r_pulse1_sweep <= 8'h00;
			r_pulse1_timer_lo <= 8'h00;
			r_pulse1_timer_hi <= 8'h00;
			r_pulse1_per <= 11'd1;
			r_pulse1_cnt <= 11'd1;
			r_pulse1_phase <= 1'b0;
			r_pulse1_len <= 8'd0;
			r_pulse1_env_start <= 1'b0;
			r_pulse1_env_div <= 4'd0;
			r_pulse1_env_decay <= 4'd0;
			r_pulse1_sweep_reload <= 1'b0;
			r_pulse1_sweep_div <= 3'd0;
			r_triangle_ctrl <= 8'h00;
			r_triangle_timer_lo <= 8'h00;
			r_triangle_timer_hi <= 8'h00;
			r_triangle_per <= 11'd1;
			r_triangle_cnt <= 11'd1;
			r_triangle_step <= 4'd0;
			r_triangle_up <= 1'b1;
			r_triangle_len <= 8'd0;
			r_triangle_linear <= 7'd0;
			r_triangle_reload <= 1'b0;
			r_noise_ctrl <= 8'h00;
			r_noise_per <= 12'd1;
			r_noise_cnt <= 12'd1;
			r_noise_lfsr <= 15'h4000;
			r_noise_len <= 8'd0;
			r_noise_mode <= 1'b0;
			r_noise_env_start <= 1'b0;
			r_noise_env_div <= 4'd0;
			r_noise_env_decay <= 4'd0;
			r_dmc_ctrl <= 8'h00;
			r_dmc_per <= 11'd1;
			r_dmc_cnt <= 11'd1;
			r_dmc_level <= 7'd0;
			r_dmc_len <= 12'd0;
			r_dmc_sample_adr <= 8'd0;
			r_dmc_sample_len <= 8'd0;
			r_dmc_cur_adr <= 16'hc000;
			r_dmc_shift <= 8'd0;
			r_dmc_bits_remaining <= 4'd0;
			r_sts_ena <= 8'h00;
			r_frame_ctrl <= 8'h00;
			r_frame_cnt <= 13'd0;
			r_frame_step <= 3'd0;
			r_frame_irq <= 1'b0;
			r_dmc_irq <= 1'b0;
			o_audio_beep <= 1'b0;
			o_audio_level <= 8'h00;
		end
		else begin
			if (i_cpu_wr)
				(* full_case, parallel_case *)
				case (i_cpu_reg_adr)
					5'h00: r_pulse0_ctrl <= i_cpu_wdat;
					5'h01: begin
						r_pulse0_sweep <= i_cpu_wdat;
						r_pulse0_sweep_reload <= 1'b1;
					end
					5'h02: begin
						r_pulse0_timer_lo <= i_cpu_wdat;
						r_pulse0_per <= f_per_from_bytes(r_pulse0_timer_hi, i_cpu_wdat);
					end
					5'h03: begin
						r_pulse0_timer_hi <= i_cpu_wdat;
						r_pulse0_per <= f_per_from_bytes(i_cpu_wdat, r_pulse0_timer_lo);
						r_pulse0_cnt <= f_per_from_bytes(i_cpu_wdat, r_pulse0_timer_lo);
						r_pulse0_len <= f_len_from_byte(i_cpu_wdat);
						r_pulse0_env_start <= 1'b1;
					end
					5'h04: r_pulse1_ctrl <= i_cpu_wdat;
					5'h05: begin
						r_pulse1_sweep <= i_cpu_wdat;
						r_pulse1_sweep_reload <= 1'b1;
					end
					5'h06: begin
						r_pulse1_timer_lo <= i_cpu_wdat;
						r_pulse1_per <= f_per_from_bytes(r_pulse1_timer_hi, i_cpu_wdat);
					end
					5'h07: begin
						r_pulse1_timer_hi <= i_cpu_wdat;
						r_pulse1_per <= f_per_from_bytes(i_cpu_wdat, r_pulse1_timer_lo);
						r_pulse1_cnt <= f_per_from_bytes(i_cpu_wdat, r_pulse1_timer_lo);
						r_pulse1_len <= f_len_from_byte(i_cpu_wdat);
						r_pulse1_env_start <= 1'b1;
					end
					5'h08: r_triangle_ctrl <= i_cpu_wdat;
					5'h0a: begin
						r_triangle_timer_lo <= i_cpu_wdat;
						r_triangle_per <= f_per_from_bytes(r_triangle_timer_hi, i_cpu_wdat);
					end
					5'h0b: begin
						r_triangle_timer_hi <= i_cpu_wdat;
						r_triangle_per <= f_per_from_bytes(i_cpu_wdat, r_triangle_timer_lo);
						r_triangle_cnt <= f_per_from_bytes(i_cpu_wdat, r_triangle_timer_lo);
						r_triangle_len <= f_len_from_byte(i_cpu_wdat);
						r_triangle_reload <= 1'b1;
					end
					5'h0c: r_noise_ctrl <= i_cpu_wdat;
					5'h0e: begin
						r_noise_mode <= i_cpu_wdat[7];
						r_noise_per <= f_noise_per(i_cpu_wdat[3:0]);
						r_noise_cnt <= f_noise_per(i_cpu_wdat[3:0]);
					end
					5'h0f: begin
						r_noise_len <= f_len_from_byte(i_cpu_wdat);
						r_noise_env_start <= 1'b1;
					end
					5'h10: begin
						r_dmc_ctrl <= i_cpu_wdat;
						r_dmc_per <= f_dmc_per(i_cpu_wdat[3:0]);
						r_dmc_cnt <= f_dmc_per(i_cpu_wdat[3:0]);
					end
					5'h11: r_dmc_level <= i_cpu_wdat[6:0];
					5'h12: r_dmc_sample_adr <= i_cpu_wdat;
					5'h13: r_dmc_sample_len <= i_cpu_wdat;
					5'h15: begin
						r_sts_ena <= i_cpu_wdat;
						if (!i_cpu_wdat[0])
							r_pulse0_len <= 8'd0;
						if (!i_cpu_wdat[1])
							r_pulse1_len <= 8'd0;
						if (!i_cpu_wdat[2])
							r_triangle_len <= 8'd0;
						if (!i_cpu_wdat[3])
							r_noise_len <= 8'd0;
						if (!i_cpu_wdat[4]) begin
							r_dmc_len <= 12'd0;
							r_dmc_bits_remaining <= 4'd0;
						end
						if (i_cpu_wdat[4] && (r_dmc_len == 12'd0)) begin
							r_dmc_len <= {r_dmc_sample_len, 4'b0000} + 12'd1;
							r_dmc_cur_adr <= {2'b11, r_dmc_sample_adr, 6'b000000};
							r_dmc_bits_remaining <= 4'd0;
						end
					end
					5'h17: begin
						r_frame_ctrl <= i_cpu_wdat;
						r_frame_cnt <= 13'd0;
						r_frame_step <= 3'd0;
					end
					default:
						;
				endcase
			if (i_dmc_dma_val) begin
				r_dmc_shift <= i_dmc_dma_dat;
				r_dmc_bits_remaining <= 4'd8;
				if (r_dmc_len > 12'd1) begin
					r_dmc_len <= r_dmc_len - 12'd1;
					r_dmc_cur_adr <= (r_dmc_cur_adr == 16'hffff ? 16'h8000 : r_dmc_cur_adr + 16'd1);
				end
				else if (r_dmc_ctrl[6]) begin
					r_dmc_len <= {r_dmc_sample_len, 4'b0000} + 12'd1;
					r_dmc_cur_adr <= {2'b11, r_dmc_sample_adr, 6'b000000};
				end
				else begin
					r_dmc_len <= 12'd0;
					if (r_dmc_ctrl[7])
						r_dmc_irq <= 1'b1;
				end
			end
			if (r_frame_cnt == 13'd7456) begin
				r_frame_cnt <= 13'd0;
				if (r_pulse0_env_start) begin
					r_pulse0_env_start <= 1'b0;
					r_pulse0_env_decay <= 4'd15;
					r_pulse0_env_div <= r_pulse0_ctrl[3:0];
				end
				else if (r_pulse0_env_div == 4'd0) begin
					r_pulse0_env_div <= r_pulse0_ctrl[3:0];
					if (r_pulse0_env_decay != 4'd0)
						r_pulse0_env_decay <= r_pulse0_env_decay - 4'd1;
					else if (r_pulse0_ctrl[5])
						r_pulse0_env_decay <= 4'd15;
				end
				else
					r_pulse0_env_div <= r_pulse0_env_div - 4'd1;
				if (r_pulse1_env_start) begin
					r_pulse1_env_start <= 1'b0;
					r_pulse1_env_decay <= 4'd15;
					r_pulse1_env_div <= r_pulse1_ctrl[3:0];
				end
				else if (r_pulse1_env_div == 4'd0) begin
					r_pulse1_env_div <= r_pulse1_ctrl[3:0];
					if (r_pulse1_env_decay != 4'd0)
						r_pulse1_env_decay <= r_pulse1_env_decay - 4'd1;
					else if (r_pulse1_ctrl[5])
						r_pulse1_env_decay <= 4'd15;
				end
				else
					r_pulse1_env_div <= r_pulse1_env_div - 4'd1;
				if (r_noise_env_start) begin
					r_noise_env_start <= 1'b0;
					r_noise_env_decay <= 4'd15;
					r_noise_env_div <= r_noise_ctrl[3:0];
				end
				else if (r_noise_env_div == 4'd0) begin
					r_noise_env_div <= r_noise_ctrl[3:0];
					if (r_noise_env_decay != 4'd0)
						r_noise_env_decay <= r_noise_env_decay - 4'd1;
					else if (r_noise_ctrl[5])
						r_noise_env_decay <= 4'd15;
				end
				else
					r_noise_env_div <= r_noise_env_div - 4'd1;
				if (r_triangle_reload)
					r_triangle_linear <= r_triangle_ctrl[6:0];
				else if (r_triangle_linear != 7'd0)
					r_triangle_linear <= r_triangle_linear - 7'd1;
				if (!r_triangle_ctrl[7])
					r_triangle_reload <= 1'b0;
				if ((!r_frame_ctrl[7] && ((r_frame_step == 3'd1) || (r_frame_step == 3'd3))) || (r_frame_ctrl[7] && ((r_frame_step == 3'd1) || (r_frame_step == 3'd4)))) begin
					if ((r_pulse0_len != 8'd0) && !r_pulse0_ctrl[5])
						r_pulse0_len <= r_pulse0_len - 8'd1;
					if ((r_pulse1_len != 8'd0) && !r_pulse1_ctrl[5])
						r_pulse1_len <= r_pulse1_len - 8'd1;
					if ((r_triangle_len != 8'd0) && !r_triangle_ctrl[7])
						r_triangle_len <= r_triangle_len - 8'd1;
					if ((r_noise_len != 8'd0) && !r_noise_ctrl[5])
						r_noise_len <= r_noise_len - 8'd1;
					if (r_pulse0_sweep_reload) begin
						r_pulse0_sweep_reload <= 1'b0;
						r_pulse0_sweep_div <= r_pulse0_sweep[6:4];
					end
					else if (r_pulse0_sweep_div != 3'd0)
						r_pulse0_sweep_div <= r_pulse0_sweep_div - 3'd1;
					else begin
						r_pulse0_sweep_div <= r_pulse0_sweep[6:4];
						if ((r_pulse0_sweep[7] && (r_pulse0_sweep[2:0] != 3'd0)) && (r_pulse0_per >= 11'd8)) begin
							if (r_pulse0_sweep[3])
								r_pulse0_per <= (r_pulse0_per - (r_pulse0_per >> r_pulse0_sweep[2:0])) - 11'd1;
							else if (({1'b0, r_pulse0_per} + ({1'b0, r_pulse0_per} >> r_pulse0_sweep[2:0])) <= 12'h7ff)
								r_pulse0_per <= r_pulse0_per + (r_pulse0_per >> r_pulse0_sweep[2:0]);
						end
					end
					if (r_pulse1_sweep_reload) begin
						r_pulse1_sweep_reload <= 1'b0;
						r_pulse1_sweep_div <= r_pulse1_sweep[6:4];
					end
					else if (r_pulse1_sweep_div != 3'd0)
						r_pulse1_sweep_div <= r_pulse1_sweep_div - 3'd1;
					else begin
						r_pulse1_sweep_div <= r_pulse1_sweep[6:4];
						if ((r_pulse1_sweep[7] && (r_pulse1_sweep[2:0] != 3'd0)) && (r_pulse1_per >= 11'd8)) begin
							if (r_pulse1_sweep[3])
								r_pulse1_per <= (r_pulse1_per - (r_pulse1_per >> r_pulse1_sweep[2:0])) - 11'd1;
							else if (({1'b0, r_pulse1_per} + ({1'b0, r_pulse1_per} >> r_pulse1_sweep[2:0])) <= 12'h7ff)
								r_pulse1_per <= r_pulse1_per + (r_pulse1_per >> r_pulse1_sweep[2:0]);
						end
					end
				end
				if ((!r_frame_ctrl[7] && (r_frame_step == 3'd3)) && !r_frame_ctrl[6])
					r_frame_irq <= 1'b1;
				if ((!r_frame_ctrl[7] && (r_frame_step == 3'd3)) || (r_frame_ctrl[7] && (r_frame_step == 3'd4)))
					r_frame_step <= 3'd0;
				else
					r_frame_step <= r_frame_step + 3'd1;
			end
			else
				r_frame_cnt <= r_frame_cnt + 13'd1;
			if (i_cpu_rd && (i_cpu_reg_adr == 5'h15))
				r_frame_irq <= 1'b0;
			if ((i_cpu_wr && (i_cpu_reg_adr == 5'h17)) && i_cpu_wdat[6])
				r_frame_irq <= 1'b0;
			if ((i_cpu_wr && (i_cpu_reg_adr == 5'h15)) || ((i_cpu_wr && (i_cpu_reg_adr == 5'h10)) && !i_cpu_wdat[7]))
				r_dmc_irq <= 1'b0;
			if (((!i_dmc_dma_val && !(i_cpu_wr && (((i_cpu_reg_adr == 5'h10) || (i_cpu_reg_adr == 5'h11)) || (i_cpu_reg_adr == 5'h15)))) && r_sts_ena[4]) && (r_dmc_bits_remaining != 4'd0)) begin
				if (r_dmc_cnt == 11'd0) begin
					r_dmc_cnt <= r_dmc_per;
					if (r_dmc_shift[0] && (r_dmc_level <= 7'd125))
						r_dmc_level <= r_dmc_level + 7'd2;
					else if (!r_dmc_shift[0] && (r_dmc_level >= 7'd2))
						r_dmc_level <= r_dmc_level - 7'd2;
					r_dmc_shift <= {1'b0, r_dmc_shift[7:1]};
					r_dmc_bits_remaining <= r_dmc_bits_remaining - 4'd1;
				end
				else
					r_dmc_cnt <= r_dmc_cnt - 11'd1;
			end
			if (r_audio_div == (AUDIO_DIV - 9'd1)) begin : sv2v_autoblock_1
				reg [8:0] pulse0_mix;
				reg [8:0] pulse1_mix;
				reg [8:0] triangle_mix;
				reg [8:0] noise_mix;
				reg [8:0] dmc_mix;
				reg [9:0] mix_sum;
				reg feedback;
				r_audio_div <= 9'd0;
				if (r_sts_ena[0] && (r_pulse0_len != 8'd0)) begin
					if (r_pulse0_cnt == 11'd0) begin
						r_pulse0_cnt <= (r_pulse0_per == 11'd0 ? 11'd1 : r_pulse0_per);
						r_pulse0_phase <= ~r_pulse0_phase;
					end
					else
						r_pulse0_cnt <= r_pulse0_cnt - 11'd1;
				end
				else
					r_pulse0_phase <= 1'b0;
				if (r_sts_ena[1] && (r_pulse1_len != 8'd0)) begin
					if (r_pulse1_cnt == 11'd0) begin
						r_pulse1_cnt <= (r_pulse1_per == 11'd0 ? 11'd1 : r_pulse1_per);
						r_pulse1_phase <= ~r_pulse1_phase;
					end
					else
						r_pulse1_cnt <= r_pulse1_cnt - 11'd1;
				end
				else
					r_pulse1_phase <= 1'b0;
				if ((r_sts_ena[2] && (r_triangle_len != 8'd0)) && (r_triangle_linear != 7'd0)) begin
					if (r_triangle_cnt == 11'd0) begin
						r_triangle_cnt <= (r_triangle_per == 11'd0 ? 11'd1 : r_triangle_per);
						if (r_triangle_up) begin
							if (r_triangle_step == 4'd15) begin
								r_triangle_up <= 1'b0;
								r_triangle_step <= 4'd14;
							end
							else
								r_triangle_step <= r_triangle_step + 4'd1;
						end
						else if (r_triangle_step == 4'd0) begin
							r_triangle_up <= 1'b1;
							r_triangle_step <= 4'd1;
						end
						else
							r_triangle_step <= r_triangle_step - 4'd1;
					end
					else
						r_triangle_cnt <= r_triangle_cnt - 11'd1;
				end
				else begin
					r_triangle_step <= 4'd0;
					r_triangle_up <= 1'b1;
				end
				if (r_sts_ena[3] && (r_noise_len != 8'd0)) begin
					if (r_noise_cnt == 12'd0) begin
						feedback = r_noise_lfsr[0] ^ (r_noise_mode ? r_noise_lfsr[6] : r_noise_lfsr[1]);
						r_noise_cnt <= (r_noise_per == 12'd0 ? 12'd1 : r_noise_per);
						r_noise_lfsr <= {feedback, r_noise_lfsr[14:1]};
					end
					else
						r_noise_cnt <= r_noise_cnt - 12'd1;
				end
				else
					r_noise_lfsr <= 15'h4000;
				pulse0_mix = ((r_sts_ena[0] && r_pulse0_phase) && (r_pulse0_len != 8'd0) ? {5'b00000, (r_pulse0_ctrl[4] ? r_pulse0_ctrl[3:0] : r_pulse0_env_decay)} << 2 : 9'd0);
				pulse1_mix = ((r_sts_ena[1] && r_pulse1_phase) && (r_pulse1_len != 8'd0) ? {5'b00000, (r_pulse1_ctrl[4] ? r_pulse1_ctrl[3:0] : r_pulse1_env_decay)} << 2 : 9'd0);
				triangle_mix = ((r_sts_ena[2] && (r_triangle_len != 8'd0)) && (r_triangle_linear != 7'd0) ? {5'b00000, r_triangle_step} << 1 : 9'd0);
				noise_mix = ((r_sts_ena[3] && (r_noise_len != 8'd0)) && !r_noise_lfsr[0] ? {5'b00000, (r_noise_ctrl[4] ? r_noise_ctrl[3:0] : r_noise_env_decay)} << 1 : 9'd0);
				dmc_mix = {2'b00, r_dmc_level};
				mix_sum = (((pulse0_mix + pulse1_mix) + triangle_mix) + noise_mix) + dmc_mix;
				o_audio_level <= (mix_sum[9:8] != 2'b00 ? 8'hff : mix_sum[7:0]);
				o_audio_beep <= ((((r_sts_ena[0] && r_pulse0_phase) ^ (r_sts_ena[1] && r_pulse1_phase)) ^ (r_sts_ena[2] && r_triangle_step[0])) ^ (r_sts_ena[3] && r_noise_lfsr[0])) ^ (r_sts_ena[4] && r_dmc_level[0]);
			end
			else
				r_audio_div <= r_audio_div + 9'd1;
		end
	initial _sv2v_0 = 0;
endmodule
`default_nettype none
module nes_cart (
	i_clk,
	i_rst_n,
	i_cpu_adr,
	i_cpu_wr,
	i_cpu_wdat,
	o_cpu_rdat,
	o_cpu_sel
);
	input wire i_clk;
	input wire i_rst_n;
	input wire [15:0] i_cpu_adr;
	input wire i_cpu_wr;
	input wire [7:0] i_cpu_wdat;
	output wire [7:0] o_cpu_rdat;
	output wire o_cpu_sel;
	localparam signed [31:0] MAPPER_NUM = 0;
	assign o_cpu_sel = i_cpu_adr >= 16'h8000;
	generate
		if (1) begin : g_mapper0
			nes_mapper0 u_mapper(
				.i_clk(i_clk),
				.i_rst_n(i_rst_n),
				.i_cpu_prg_adr(i_cpu_adr[13:0]),
				.i_cpu_wr(i_cpu_wr),
				.i_cpu_wdat(i_cpu_wdat),
				.o_cpu_prg_rdat(o_cpu_rdat)
			);
		end
	endgenerate
endmodule
`default_nettype wire
`default_nettype none
module nes_cpu_map (
	i_clk,
	i_rst_n,
	i_cpu_adr,
	i_cpu_rd_wr_n,
	i_cpu_wdat,
	o_cpu_rdat,
	o_cpu_rdy_n,
	i_joypad1_buttons,
	i_joypad2_buttons,
	i_ppu_vblank,
	i_ppu_dat_in,
	i_ppu_dat_underlay,
	o_cpu_nmi_n,
	o_cpu_irq_n,
	o_ppu_ctrl,
	o_ppu_mask,
	o_ppu_scroll_x,
	o_ppu_scroll_y,
	o_ppu_adr_hi,
	o_ppu_adr_lo,
	o_ppu_dat_out,
	o_ppu_dat_wr,
	o_ppu_oam_wr,
	o_ppu_oam_adr,
	o_ppu_oam_dat,
	o_apu_beep,
	o_apu_level
);
	reg _sv2v_0;
	input wire i_clk;
	input wire i_rst_n;
	input wire [15:0] i_cpu_adr;
	input wire i_cpu_rd_wr_n;
	input wire [7:0] i_cpu_wdat;
	output reg [7:0] o_cpu_rdat;
	output wire o_cpu_rdy_n;
	input wire [7:0] i_joypad1_buttons;
	input wire [7:0] i_joypad2_buttons;
	input wire i_ppu_vblank;
	input wire [7:0] i_ppu_dat_in;
	input wire [7:0] i_ppu_dat_underlay;
	output wire o_cpu_nmi_n;
	output wire o_cpu_irq_n;
	output wire [7:0] o_ppu_ctrl;
	output wire [7:0] o_ppu_mask;
	output wire [7:0] o_ppu_scroll_x;
	output wire [7:0] o_ppu_scroll_y;
	output wire [7:0] o_ppu_adr_hi;
	output wire [7:0] o_ppu_adr_lo;
	output wire [7:0] o_ppu_dat_out;
	output wire o_ppu_dat_wr;
	output wire o_ppu_oam_wr;
	output wire [7:0] o_ppu_oam_adr;
	output wire [7:0] o_ppu_oam_dat;
	output wire o_apu_beep;
	output wire [7:0] o_apu_level;
	wire [7:0] r_ram_rdat;
	reg [7:0] r_open_bus;
	wire [7:0] r_prg_rdat;
	reg [10:0] r_ram_adr_q;
	wire [15:0] w_bus_adr;
	reg [7:0] w_bus_rdat;
	wire w_cpu_raw_wr;
	wire w_cpu_rd;
	wire w_cpu_wr;
	wire w_ppu_sel;
	wire [2:0] w_ppu_reg;
	wire w_ppu_rd;
	wire w_ppu_wr;
	wire [7:0] w_ppu_rdat;
	wire w_apu_rd;
	wire w_apu_wr;
	wire [4:0] w_apu_reg;
	wire [7:0] w_apu_rdat;
	wire w_apu_irq_n;
	reg w_joy_strobe;
	wire w_joy1_rd_pulse;
	wire w_joy2_rd_pulse;
	wire w_joy1_dat;
	wire w_joy2_dat;
	reg r_dma_wr_held;
	wire w_dma_start;
	wire w_dma_act;
	wire [15:0] w_dma_src_adr;
	wire w_dma_oam_wr;
	wire [7:0] w_dma_oam_adr;
	wire [7:0] w_dma_oam_dat;
	wire w_dmc_dma_req;
	wire [15:0] w_dmc_dma_adr;
	wire w_dmc_dma_act;
	wire [15:0] w_dmc_dma_bus_adr;
	wire w_dmc_dma_valid;
	wire [7:0] w_dmc_dma_dat;
	wire w_ppu_oam_wr;
	wire [7:0] w_ppu_oam_adr;
	wire [7:0] w_ppu_oam_dat;
	assign w_cpu_raw_wr = ~i_cpu_rd_wr_n;
	assign w_cpu_rd = (i_cpu_rd_wr_n & ~w_dma_act) & ~w_dmc_dma_act;
	assign w_cpu_wr = (w_cpu_raw_wr & ~w_dma_act) & ~w_dmc_dma_act;
	assign w_bus_adr = (w_dma_act ? w_dma_src_adr : (w_dmc_dma_act ? w_dmc_dma_bus_adr : i_cpu_adr));
	assign w_dma_start = (((w_cpu_raw_wr && (i_cpu_adr == 16'h4014)) && !r_dma_wr_held) && !w_dma_act) && !w_dmc_dma_act;
	assign o_cpu_rdy_n = ~(w_dma_act || w_dmc_dma_act);
	assign o_cpu_irq_n = w_apu_irq_n;
	assign o_ppu_oam_wr = (w_dma_act ? w_dma_oam_wr : w_ppu_oam_wr);
	assign o_ppu_oam_adr = (w_dma_act ? w_dma_oam_adr : w_ppu_oam_adr);
	assign o_ppu_oam_dat = (w_dma_act ? w_dma_oam_dat : w_ppu_oam_dat);
	assign w_ppu_sel = (i_cpu_adr >= 16'h2000) && (i_cpu_adr <= 16'h3fff);
	assign w_ppu_reg = i_cpu_adr[2:0];
	assign w_ppu_rd = w_ppu_sel & w_cpu_rd;
	assign w_ppu_wr = w_ppu_sel & w_cpu_wr;
	assign w_apu_reg = i_cpu_adr[4:0];
	assign w_apu_rd = w_cpu_rd & (i_cpu_adr == 16'h4015);
	assign w_apu_wr = w_cpu_wr & ((((i_cpu_adr >= 16'h4000) && (i_cpu_adr <= 16'h4013)) || (i_cpu_adr == 16'h4015)) || (i_cpu_adr == 16'h4017));
	assign w_joy1_rd_pulse = w_cpu_rd & (i_cpu_adr == 16'h4016);
	assign w_joy2_rd_pulse = w_cpu_rd & (i_cpu_adr == 16'h4017);
	always @(*) begin
		if (_sv2v_0)
			;
		w_bus_rdat = r_open_bus;
		if (w_bus_adr <= 16'h1fff)
			w_bus_rdat = r_ram_rdat;
		else if ((w_bus_adr >= 16'h2000) && (w_bus_adr <= 16'h3fff))
			w_bus_rdat = w_ppu_rdat;
		else if (w_bus_adr == 16'h4015)
			w_bus_rdat = w_apu_rdat;
		else if (w_bus_adr == 16'h4016)
			w_bus_rdat = {7'b0000000, w_joy1_dat};
		else if (w_bus_adr == 16'h4017)
			w_bus_rdat = {7'b0000000, w_joy2_dat};
		else if (w_bus_adr >= 16'h8000)
			w_bus_rdat = r_prg_rdat;
		o_cpu_rdat = w_bus_rdat;
	end
	always @(posedge i_clk)
		if (!i_rst_n) begin
			w_joy_strobe <= 1'b0;
			r_dma_wr_held <= 1'b0;
			r_ram_adr_q <= 11'h000;
			r_open_bus <= 8'h00;
		end
		else begin
			r_dma_wr_held <= w_cpu_raw_wr && (i_cpu_adr == 16'h4014);
			r_ram_adr_q <= w_bus_adr[10:0];
			if (w_cpu_wr)
				r_open_bus <= i_cpu_wdat;
			else if (w_cpu_rd)
				r_open_bus <= w_bus_rdat;
			if (w_cpu_wr && (i_cpu_adr == 16'h4016))
				w_joy_strobe <= i_cpu_wdat[0];
		end
	nes_cart u_nes_cart(
		.i_clk(i_clk),
		.i_rst_n(i_rst_n),
		.i_cpu_adr(w_bus_adr),
		.i_cpu_wr(w_cpu_wr),
		.i_cpu_wdat(i_cpu_wdat),
		.o_cpu_rdat(r_prg_rdat),
		.o_cpu_sel()
	);
	nes_cpu_ram u_cpu_ram(
		.i_clk(i_clk),
		.i_rst_n(i_rst_n),
		.i_rd_adr(r_ram_adr_q),
		.i_wr_adr(i_cpu_adr[10:0]),
		.i_wr(w_cpu_wr && (i_cpu_adr <= 16'h1fff)),
		.i_wdat(i_cpu_wdat),
		.o_rdat(r_ram_rdat)
	);
	nes_ppu_regs u_nes_ppu_regs(
		.i_clk(i_clk),
		.i_rst_n(i_rst_n),
		.i_cpu_rd(w_ppu_rd),
		.i_cpu_wr(w_ppu_wr),
		.i_cpu_reg_adr(w_ppu_reg),
		.i_cpu_wdat(i_cpu_wdat),
		.i_ppu_vblank(i_ppu_vblank),
		.i_ppu_dat_in(i_ppu_dat_in),
		.i_ppu_dat_underlay(i_ppu_dat_underlay),
		.o_cpu_rdat(w_ppu_rdat),
		.o_nmi_n(o_cpu_nmi_n),
		.o_ppu_ctrl(o_ppu_ctrl),
		.o_ppu_mask(o_ppu_mask),
		.o_oam_adr(w_ppu_oam_adr),
		.o_oam_dat(w_ppu_oam_dat),
		.o_ppu_scroll_x(o_ppu_scroll_x),
		.o_ppu_scroll_y(o_ppu_scroll_y),
		.o_ppu_adr_hi(o_ppu_adr_hi),
		.o_ppu_adr_lo(o_ppu_adr_lo),
		.o_ppu_dat_out(o_ppu_dat_out),
		.o_ppu_dat_wr(o_ppu_dat_wr),
		.o_oam_wr(w_ppu_oam_wr)
	);
	nes_oam_dma u_nes_oam_dma(
		.i_clk(i_clk),
		.i_rst_n(i_rst_n),
		.i_start(w_dma_start),
		.i_page(i_cpu_wdat),
		.i_oam_start_adr(w_ppu_oam_adr),
		.i_src_dat(w_bus_rdat),
		.o_act(w_dma_act),
		.o_src_adr(w_dma_src_adr),
		.o_oam_wr(w_dma_oam_wr),
		.o_oam_adr(w_dma_oam_adr),
		.o_oam_dat(w_dma_oam_dat)
	);
	nes_dmc_dma u_nes_dmc_dma(
		.i_clk(i_clk),
		.i_rst_n(i_rst_n),
		.i_req((w_dmc_dma_req && !w_dma_act) && !w_dma_start),
		.i_src_adr(w_dmc_dma_adr),
		.i_src_dat(w_bus_rdat),
		.o_act(w_dmc_dma_act),
		.o_bus_adr(w_dmc_dma_bus_adr),
		.o_dat_val(w_dmc_dma_valid),
		.o_dat(w_dmc_dma_dat)
	);
	nes_joypad u_nes_joypad_p1(
		.i_clk(i_clk),
		.i_rst_n(i_rst_n),
		.i_strobe(w_joy_strobe),
		.i_rd_pulse(w_joy1_rd_pulse),
		.i_buttons(i_joypad1_buttons),
		.o_serial_dat(w_joy1_dat)
	);
	nes_joypad u_nes_joypad_p2(
		.i_clk(i_clk),
		.i_rst_n(i_rst_n),
		.i_strobe(w_joy_strobe),
		.i_rd_pulse(w_joy2_rd_pulse),
		.i_buttons(i_joypad2_buttons),
		.o_serial_dat(w_joy2_dat)
	);
	nes_apu u_nes_apu(
		.i_clk(i_clk),
		.i_rst_n(i_rst_n),
		.i_cpu_rd(w_apu_rd),
		.i_cpu_wr(w_apu_wr),
		.i_cpu_reg_adr(w_apu_reg),
		.i_cpu_wdat(i_cpu_wdat),
		.o_cpu_rdat(w_apu_rdat),
		.o_dmc_dma_req(w_dmc_dma_req),
		.o_dmc_dma_adr(w_dmc_dma_adr),
		.i_dmc_dma_val(w_dmc_dma_valid),
		.i_dmc_dma_dat(w_dmc_dma_dat),
		.o_irq_n(w_apu_irq_n),
		.o_audio_beep(o_apu_beep),
		.o_audio_level(o_apu_level)
	);
	initial _sv2v_0 = 0;
endmodule
`default_nettype wire
`default_nettype none
module nes_cpu_ram (
	i_clk,
	i_rst_n,
	i_wr_adr,
	i_wr,
	i_wdat,
	i_rd_adr,
	o_rdat
);
	input wire i_clk;
	input wire i_rst_n;
	input wire [10:0] i_wr_adr;
	input wire i_wr;
	input wire [7:0] i_wdat;
	input wire [10:0] i_rd_adr;
	output wire [7:0] o_rdat;
	wire unused_rd_parity;
	wire [7:0] unused_wr_dat;
	wire unused_wr_parity;
	RAMB16_S9_S9 #(
		.WRITE_MODE_A("READ_FIRST"),
		.WRITE_MODE_B("READ_FIRST")
	) ram_inst(
		.CLKA(i_clk),
		.ENA(1'b1),
		.SSRA(!i_rst_n),
		.WEA(1'b0),
		.ADDRA(i_rd_adr),
		.DIA(8'h00),
		.DIPA(1'b0),
		.DOA(o_rdat),
		.DOPA(unused_rd_parity),
		.CLKB(i_clk),
		.ENB(i_wr),
		.SSRB(1'b0),
		.WEB(i_wr),
		.ADDRB(i_wr_adr),
		.DIB(i_wdat),
		.DIPB(1'b0),
		.DOB(unused_wr_dat),
		.DOPB(unused_wr_parity)
	);
endmodule
`default_nettype wire
`default_nettype none
module nes_dmc_dma (
	i_clk,
	i_rst_n,
	i_req,
	i_src_adr,
	i_src_dat,
	o_act,
	o_bus_adr,
	o_dat_val,
	o_dat
);
	reg _sv2v_0;
	input wire i_clk;
	input wire i_rst_n;
	input wire i_req;
	input wire [15:0] i_src_adr;
	input wire [7:0] i_src_dat;
	output reg o_act;
	output reg [15:0] o_bus_adr;
	output reg o_dat_val;
	output reg [7:0] o_dat;
	reg [1:0] r_state;
	reg [15:0] r_src_adr;
	always @(*) begin
		if (_sv2v_0)
			;
		o_act = r_state != 2'd0;
		o_bus_adr = r_src_adr;
		o_dat_val = r_state == 2'd3;
		o_dat = i_src_dat;
	end
	always @(posedge i_clk)
		if (!i_rst_n) begin
			r_state <= 2'd0;
			r_src_adr <= 16'h0000;
		end
		else
			case (r_state)
				2'd0:
					if (i_req) begin
						r_state <= 2'd1;
						r_src_adr <= i_src_adr;
					end
				2'd1: r_state <= 2'd2;
				2'd2: r_state <= 2'd3;
				2'd3: r_state <= 2'd0;
				default: r_state <= 2'd0;
			endcase
	initial _sv2v_0 = 0;
endmodule
`default_nettype wire
`default_nettype none
module nes_joypad (
	i_clk,
	i_rst_n,
	i_strobe,
	i_rd_pulse,
	i_buttons,
	o_serial_dat
);
	input wire i_clk;
	input wire i_rst_n;
	input wire i_strobe;
	input wire i_rd_pulse;
	input wire [7:0] i_buttons;
	output reg o_serial_dat;
	reg [7:0] r_shift;
	reg r_strobe_q;
	always @(posedge i_clk)
		if (!i_rst_n) begin
			r_shift <= 8'h00;
			r_strobe_q <= 1'b0;
			o_serial_dat <= 1'b0;
		end
		else begin
			r_strobe_q <= i_strobe;
			if (r_strobe_q && !i_strobe)
				r_shift <= i_buttons;
			if (i_strobe) begin
				o_serial_dat <= i_buttons[0];
				r_shift <= i_buttons;
			end
			else if (i_rd_pulse) begin
				o_serial_dat <= r_shift[0];
				r_shift <= {1'b1, r_shift[7:1]};
			end
		end
endmodule
`default_nettype wire
`default_nettype none
module nes_mapper0 (
	i_clk,
	i_rst_n,
	i_cpu_prg_adr,
	i_cpu_wr,
	i_cpu_wdat,
	o_cpu_prg_rdat
);
	input wire i_clk;
	input wire i_rst_n;
	input wire [13:0] i_cpu_prg_adr;
	input wire i_cpu_wr;
	input wire [7:0] i_cpu_wdat;
	output wire [7:0] o_cpu_prg_rdat;
	nes_prg_banks #(.TOTAL_BYTES(16384)) u_prg_banks(
		.i_clk(i_clk),
		.i_rd_adr(i_cpu_prg_adr),
		.o_rdat(o_cpu_prg_rdat)
	);
endmodule
`default_nettype wire
`default_nettype none
module nes_oam_dma (
	i_clk,
	i_rst_n,
	i_start,
	i_page,
	i_oam_start_adr,
	i_src_dat,
	o_act,
	o_src_adr,
	o_oam_wr,
	o_oam_adr,
	o_oam_dat
);
	reg _sv2v_0;
	input wire i_clk;
	input wire i_rst_n;
	input wire i_start;
	input wire [7:0] i_page;
	input wire [7:0] i_oam_start_adr;
	input wire [7:0] i_src_dat;
	output reg o_act;
	output reg [15:0] o_src_adr;
	output reg o_oam_wr;
	output reg [7:0] o_oam_adr;
	output reg [7:0] o_oam_dat;
	reg [1:0] r_state;
	reg [7:0] r_page;
	reg [7:0] r_offset;
	reg [7:0] r_oam_start_adr;
	always @(*) begin
		if (_sv2v_0)
			;
		o_act = r_state != 2'd0;
		o_src_adr = {r_page, r_offset};
		o_oam_wr = r_state == 2'd3;
		o_oam_adr = r_oam_start_adr + r_offset;
		o_oam_dat = i_src_dat;
	end
	always @(posedge i_clk)
		if (!i_rst_n) begin
			r_state <= 2'd0;
			r_page <= 8'h00;
			r_offset <= 8'h00;
			r_oam_start_adr <= 8'h00;
		end
		else
			case (r_state)
				2'd0:
					if (i_start) begin
						r_state <= 2'd1;
						r_page <= i_page;
						r_offset <= 8'h00;
						r_oam_start_adr <= i_oam_start_adr;
					end
				2'd1: r_state <= 2'd2;
				2'd2: r_state <= 2'd3;
				2'd3:
					if (r_offset == 8'hff)
						r_state <= 2'd0;
					else begin
						r_offset <= r_offset + 8'd1;
						r_state <= 2'd1;
					end
				default: r_state <= 2'd0;
			endcase
	initial _sv2v_0 = 0;
endmodule
`default_nettype wire
`default_nettype none
module nes_ppu_regs (
	i_clk,
	i_rst_n,
	i_cpu_rd,
	i_cpu_wr,
	i_cpu_reg_adr,
	i_cpu_wdat,
	o_cpu_rdat,
	o_nmi_n,
	i_ppu_vblank,
	i_ppu_dat_in,
	i_ppu_dat_underlay,
	o_ppu_ctrl,
	o_ppu_mask,
	o_ppu_scroll_x,
	o_ppu_scroll_y,
	o_ppu_adr_hi,
	o_ppu_adr_lo,
	o_ppu_dat_out,
	o_ppu_dat_wr,
	o_oam_adr,
	o_oam_dat,
	o_oam_wr
);
	reg _sv2v_0;
	input wire i_clk;
	input wire i_rst_n;
	input wire i_cpu_rd;
	input wire i_cpu_wr;
	input wire [2:0] i_cpu_reg_adr;
	input wire [7:0] i_cpu_wdat;
	output reg [7:0] o_cpu_rdat;
	output wire o_nmi_n;
	input wire i_ppu_vblank;
	input wire [7:0] i_ppu_dat_in;
	input wire [7:0] i_ppu_dat_underlay;
	output reg [7:0] o_ppu_ctrl;
	output reg [7:0] o_ppu_mask;
	output reg [7:0] o_ppu_scroll_x;
	output reg [7:0] o_ppu_scroll_y;
	output reg [7:0] o_ppu_adr_hi;
	output reg [7:0] o_ppu_adr_lo;
	output reg [7:0] o_ppu_dat_out;
	output reg o_ppu_dat_wr;
	output reg [7:0] o_oam_adr;
	output reg [7:0] o_oam_dat;
	output reg o_oam_wr;
	reg r_sts_vblank;
	reg r_scroll_latch;
	reg r_adr_latch;
	reg [13:0] r_ppu_adr;
	reg r_ppu_inc_pending;
	reg [7:0] r_ppu_dat_rd_buf;
	reg [7:0] r_ppu_rd_dat;
	reg r_prev_ppu_vblank;
	reg r_sts7_clear_pend;
	wire [13:0] w_ppu_adr_next;
	function automatic [13:0] f_ppu_adr_next;
		input [13:0] i_adr;
		input i_inc32;
		f_ppu_adr_next = (i_inc32 ? i_adr + 14'd32 : i_adr + 14'd1);
	endfunction
	assign w_ppu_adr_next = f_ppu_adr_next(r_ppu_adr, o_ppu_ctrl[2]);
	assign o_nmi_n = ~(o_ppu_ctrl[7] & r_sts_vblank);
	always @(*) begin
		if (_sv2v_0)
			;
		o_cpu_rdat = 8'h00;
		(* full_case, parallel_case *)
		case (i_cpu_reg_adr)
			3'd2: o_cpu_rdat = {r_sts_vblank, 7'h00};
			3'd4: o_cpu_rdat = o_oam_dat;
			3'd7: o_cpu_rdat = r_ppu_rd_dat;
			default: o_cpu_rdat = 8'h00;
		endcase
	end
	always @(posedge i_clk)
		if (!i_rst_n) begin
			o_ppu_ctrl <= 8'h00;
			o_ppu_mask <= 8'h00;
			o_ppu_scroll_x <= 8'h00;
			o_ppu_scroll_y <= 8'h00;
			o_ppu_adr_hi <= 8'h00;
			o_ppu_adr_lo <= 8'h00;
			o_ppu_dat_out <= 8'h00;
			o_ppu_dat_wr <= 1'b0;
			r_ppu_adr <= 14'h0000;
			r_ppu_inc_pending <= 1'b0;
			r_ppu_dat_rd_buf <= 8'h00;
			r_ppu_rd_dat <= 8'h00;
			r_prev_ppu_vblank <= 1'b0;
			o_oam_adr <= 8'h00;
			o_oam_dat <= 8'h00;
			o_oam_wr <= 1'b0;
			r_sts_vblank <= 1'b0;
			r_scroll_latch <= 1'b0;
			r_adr_latch <= 1'b0;
			r_sts7_clear_pend <= 1'b0;
		end
		else begin
			o_ppu_dat_wr <= 1'b0;
			o_oam_wr <= 1'b0;
			if (r_ppu_inc_pending) begin
				r_ppu_adr <= w_ppu_adr_next;
				o_ppu_adr_hi <= {2'b00, w_ppu_adr_next[13:8]};
				o_ppu_adr_lo <= w_ppu_adr_next[7:0];
				r_ppu_inc_pending <= 1'b0;
			end
			r_prev_ppu_vblank <= i_ppu_vblank;
			r_sts7_clear_pend <= 1'b0;
			if (!r_prev_ppu_vblank && i_ppu_vblank)
				r_sts_vblank <= 1'b1;
			else if (r_sts7_clear_pend)
				r_sts_vblank <= 1'b0;
			if (i_cpu_wr)
				(* full_case, parallel_case *)
				case (i_cpu_reg_adr)
					3'd0: o_ppu_ctrl <= i_cpu_wdat;
					3'd1: o_ppu_mask <= i_cpu_wdat;
					3'd3: o_oam_adr <= i_cpu_wdat;
					3'd4: begin
						o_oam_dat <= i_cpu_wdat;
						o_oam_adr <= o_oam_adr + 8'd1;
						o_oam_wr <= 1'b1;
					end
					3'd5: begin
						if (!r_scroll_latch)
							o_ppu_scroll_x <= i_cpu_wdat;
						else
							o_ppu_scroll_y <= i_cpu_wdat;
						r_scroll_latch <= ~r_scroll_latch;
					end
					3'd6: begin
						if (!r_adr_latch) begin
							o_ppu_adr_hi <= i_cpu_wdat;
							r_ppu_adr[13:8] <= i_cpu_wdat[5:0];
						end
						else begin
							o_ppu_adr_lo <= i_cpu_wdat;
							r_ppu_adr[7:0] <= i_cpu_wdat;
						end
						r_adr_latch <= ~r_adr_latch;
					end
					3'd7: begin
						o_ppu_dat_out <= i_cpu_wdat;
						o_ppu_dat_wr <= 1'b1;
						r_ppu_inc_pending <= 1'b1;
					end
					default:
						;
				endcase
			if (i_cpu_rd && (i_cpu_reg_adr == 3'd2)) begin
				r_sts7_clear_pend <= 1'b1;
				r_scroll_latch <= 1'b0;
				r_adr_latch <= 1'b0;
			end
			if (i_cpu_rd && (i_cpu_reg_adr == 3'd4))
				o_oam_adr <= o_oam_adr + 8'd1;
			if (i_cpu_rd && (i_cpu_reg_adr == 3'd7)) begin
				if ((r_ppu_adr >= 14'h3f00) && (r_ppu_adr <= 14'h3fff)) begin
					r_ppu_rd_dat <= i_ppu_dat_in;
					r_ppu_dat_rd_buf <= i_ppu_dat_underlay;
				end
				else begin
					r_ppu_rd_dat <= r_ppu_dat_rd_buf;
					r_ppu_dat_rd_buf <= i_ppu_dat_in;
				end
				r_ppu_inc_pending <= 1'b1;
			end
		end
	initial _sv2v_0 = 0;
endmodule
`default_nettype wire
`default_nettype none
module nes_prg_banks (
	i_clk,
	i_rd_adr,
	o_rdat
);
	parameter signed [31:0] TOTAL_BYTES = 16384;
	parameter signed [31:0] ADDR_WIDTH = 14;
	input wire i_clk;
	input wire [ADDR_WIDTH - 1:0] i_rd_adr;
	output wire [7:0] o_rdat;
	reg [7:0] r_mem [0:TOTAL_BYTES - 1];
	initial $readmemh("/NAS/users/kgilsdorf/IADTM/iadtm_ip/units/consoles/nes/hdl/nes_prg_data.hex", r_mem);
	assign o_rdat = r_mem[i_rd_adr];
endmodule
`default_nettype wire
`default_nettype none
module nes_vga_bg_test (
	i_pix_clk,
	i_rst_n,
	i_ppu_ctrl,
	i_ppu_mask,
	i_oam_adr,
	i_oam_dat,
	i_ppu_scroll_x,
	i_ppu_scroll_y,
	i_ppu_adr_hi,
	i_ppu_adr_lo,
	i_ppu_dat_out,
	i_ppu_dat_wr,
	i_ppu_dat_rd,
	i_oam_wr,
	o_ppu_dat_in,
	o_ppu_dat_underlay,
	o_ppu_vblank,
	o_hsync,
	o_vsync,
	o_r,
	o_g,
	o_b,
	o_sprite0_hit,
	o_sprite_overflow
);
	reg _sv2v_0;
	input wire i_pix_clk;
	input wire i_rst_n;
	input wire [7:0] i_ppu_ctrl;
	input wire [7:0] i_ppu_mask;
	input wire [7:0] i_oam_adr;
	input wire [7:0] i_oam_dat;
	input wire [7:0] i_ppu_scroll_x;
	input wire [7:0] i_ppu_scroll_y;
	input wire [7:0] i_ppu_adr_hi;
	input wire [7:0] i_ppu_adr_lo;
	input wire [7:0] i_ppu_dat_out;
	input wire i_ppu_dat_wr;
	input wire i_ppu_dat_rd;
	input wire i_oam_wr;
	output wire [7:0] o_ppu_dat_in;
	output wire [7:0] o_ppu_dat_underlay;
	output wire o_ppu_vblank;
	output wire o_hsync;
	output wire o_vsync;
	output wire [7:0] o_r;
	output wire [7:0] o_g;
	output wire [7:0] o_b;
	output wire o_sprite0_hit;
	output wire o_sprite_overflow;
	localparam integer H_VISIBLE = 640;
	localparam integer H_FRONT = 16;
	localparam integer H_SYNC = 96;
	localparam integer H_BACK = 48;
	localparam integer H_TOTAL = ((H_VISIBLE + H_FRONT) + H_SYNC) + H_BACK;
	localparam integer V_VISIBLE = 480;
	localparam integer V_FRONT = 10;
	localparam integer V_SYNC = 2;
	localparam integer V_BACK = 33;
	localparam integer V_TOTAL = ((V_VISIBLE + V_FRONT) + V_SYNC) + V_BACK;
	localparam integer NES_W = 256;
	localparam integer NES_H = 240;
	localparam integer NES_SCALE = 2;
	localparam integer NES_WIN_W = NES_W * NES_SCALE;
	localparam integer NES_WIN_H = NES_H * NES_SCALE;
	localparam integer NES_X_OFF = (H_VISIBLE - NES_WIN_W) / 2;
	localparam integer NES_X_END = NES_X_OFF + NES_WIN_W;
	localparam integer SPR_EVAL_START = NES_X_END + 1;
	localparam integer SPR_FETCH_START = SPR_EVAL_START + 64;
	reg [9:0] r_h = 10'd0;
	reg [9:0] r_v = 10'd0;
	reg [14:0] r_v_frame = 15'd0;
	reg [14:0] r_v_scanline = 15'd0;
	reg [2:0] r_fine_x = 3'd0;
	reg [7:0] r_pal [0:31];
	reg [7:0] r_nametable [0:2047];
	reg [7:0] r_chr [0:8191];
	reg [7:0] r_oam [0:255];
	wire w_visible;
	wire w_vblank;
	wire w_sync_h;
	wire w_sync_v;
	wire w_in_nes_view;
	wire [13:0] w_ppu_adr;
	wire [9:0] w_src_x;
	wire [9:0] w_src_y;
	wire [7:0] w_nes_x;
	wire [7:0] w_nes_y;
	wire [5:0] w_v_cx_sum;
	wire [4:0] w_v_coarse_x;
	wire [1:0] w_v_nt_raw;
	wire [2:0] w_v_fine_y;
	wire [4:0] w_v_coarse_y;
	wire [5:0] w_v_cx_nxt_sum;
	wire [4:0] w_v_coarse_x_nxt;
	wire [1:0] w_v_nt_raw_nxt;
	wire w_v_nt_page_nxt;
	wire [10:0] w_v_nt_idx_nxt;
	wire [7:0] w_nt_tile_nxt;
	wire [13:0] w_pat_adr0_nxt;
	wire [13:0] w_pat_adr1_nxt;
	wire [7:0] w_pat_lo_nxt;
	wire [7:0] w_pat_hi_nxt;
	wire [3:0] w_fine_x_sel;
	wire w_use_nxt_tile;
	wire [2:0] w_bit_sel;
	wire [7:0] w_sel_lo;
	wire [7:0] w_sel_hi;
	wire [14:0] w_t_reg;
	wire [4:0] w_tile_col;
	wire [5:0] w_tile_row_raw;
	wire [5:0] w_tile_row;
	wire [10:0] w_nt_idx;
	wire [10:0] w_ppu_nt_adr;
	wire [7:0] w_nt_tile;
	wire [4:0] w_pal_adr;
	wire [7:0] w_pal_dat;
	wire [23:0] w_rgb24;
	wire [7:0] w_r8;
	wire [7:0] w_g8;
	wire [7:0] w_b8;
	wire [8:0] w_nes_x9;
	wire [8:0] w_nes_y9;
	wire [2:0] w_bg_fine_y;
	wire [10:0] w_bg_nt_idx;
	wire [10:0] w_bg_attr_idx;
	wire w_bg_nt_page;
	wire [7:0] w_bg_attr_byte;
	reg [1:0] w_bg_attr_bits;
	wire [13:0] w_bg_pattern_base;
	wire [13:0] w_bg_pattern_adr0;
	wire [13:0] w_bg_pattern_adr1;
	wire [7:0] w_bg_pattern_low;
	wire [7:0] w_bg_pattern_high;
	wire [1:0] w_bg_pixel_bits;
	wire [3:0] w_bg_palette_idx;
	wire [4:0] w_bg_palette_adr;
	wire [7:0] w_bg_palette_byte;
	wire [23:0] w_bg_rgb24;
	wire [7:0] w_bg_r8;
	wire [7:0] w_bg_g8;
	wire [7:0] w_bg_b8;
	wire w_bg_opaque;
	wire w_sprite_visible;
	wire w_sprite_behind_bg;
	wire [23:0] w_sprite_rgb;
	wire [1:0] w_sprite_pixel_bits;
	wire w_sprite_is_spr0;
	wire [2:0] w_sprite_idx;
	reg [7:0] r_sec_tile [0:7];
	reg [7:0] r_sec_attr [0:7];
	reg [7:0] r_sec_x [0:7];
	reg [3:0] r_sec_row [0:7];
	reg r_sec_spr0 [0:7];
	reg [7:0] r_sec_pat_lo [0:7];
	reg [7:0] r_sec_pat_hi [0:7];
	reg [3:0] r_sec_cnt;
	reg r_sec_overflow;
	wire [9:0] w_spr_eval_step;
	wire [9:0] w_spr_fetch_step;
	wire w_spr_eval_act;
	wire w_spr_fetch_act;
	wire [5:0] w_spr_eval_idx;
	wire [2:0] w_spr_fetch_slot;
	wire [4:0] w_spr_height;
	wire [9:0] w_eval_v;
	wire [8:0] w_eval_y9;
	wire w_eval_in_view;
	function automatic [4:0] f_pal_adr;
		input [4:0] i_raw;
		case (i_raw)
			5'h10: f_pal_adr = 5'h00;
			5'h14: f_pal_adr = 5'h04;
			5'h18: f_pal_adr = 5'h08;
			5'h1c: f_pal_adr = 5'h0c;
			default: f_pal_adr = i_raw;
		endcase
	endfunction
	function automatic f_nt_page;
		input [1:0] i_raw;
		input i_mirror_vertical;
		f_nt_page = (i_mirror_vertical ? i_raw[0] : i_raw[1]);
	endfunction
	function automatic [23:0] f_nes_rgb;
		input [5:0] i_idx;
		case (i_idx)
			6'h00: f_nes_rgb = 24'h757575;
			6'h01: f_nes_rgb = 24'h271b8f;
			6'h02: f_nes_rgb = 24'h0000ab;
			6'h03: f_nes_rgb = 24'h47009f;
			6'h04: f_nes_rgb = 24'h8f0077;
			6'h05: f_nes_rgb = 24'hab0013;
			6'h06: f_nes_rgb = 24'ha70000;
			6'h07: f_nes_rgb = 24'h7f0b00;
			6'h08: f_nes_rgb = 24'h432f00;
			6'h09: f_nes_rgb = 24'h004700;
			6'h0a: f_nes_rgb = 24'h005100;
			6'h0b: f_nes_rgb = 24'h003f17;
			6'h0c: f_nes_rgb = 24'h1b3f5f;
			6'h0d: f_nes_rgb = 24'h000000;
			6'h0e: f_nes_rgb = 24'h000000;
			6'h0f: f_nes_rgb = 24'h000000;
			6'h10: f_nes_rgb = 24'hbcbcbc;
			6'h11: f_nes_rgb = 24'h0073ef;
			6'h12: f_nes_rgb = 24'h233bef;
			6'h13: f_nes_rgb = 24'h8300f3;
			6'h14: f_nes_rgb = 24'hbf00bf;
			6'h15: f_nes_rgb = 24'he7005b;
			6'h16: f_nes_rgb = 24'hdb2b00;
			6'h17: f_nes_rgb = 24'hcb4f0f;
			6'h18: f_nes_rgb = 24'h8b7300;
			6'h19: f_nes_rgb = 24'h009700;
			6'h1a: f_nes_rgb = 24'h00ab00;
			6'h1b: f_nes_rgb = 24'h00933b;
			6'h1c: f_nes_rgb = 24'h00838b;
			6'h1d: f_nes_rgb = 24'h000000;
			6'h1e: f_nes_rgb = 24'h000000;
			6'h1f: f_nes_rgb = 24'h000000;
			6'h20: f_nes_rgb = 24'hffffff;
			6'h21: f_nes_rgb = 24'h3fbfff;
			6'h22: f_nes_rgb = 24'h5f97ff;
			6'h23: f_nes_rgb = 24'ha78bfd;
			6'h24: f_nes_rgb = 24'hf77bff;
			6'h25: f_nes_rgb = 24'hff77b7;
			6'h26: f_nes_rgb = 24'hff7763;
			6'h27: f_nes_rgb = 24'hff9b3b;
			6'h28: f_nes_rgb = 24'hf3bf3f;
			6'h29: f_nes_rgb = 24'h83d313;
			6'h2a: f_nes_rgb = 24'h4fdf4b;
			6'h2b: f_nes_rgb = 24'h58f898;
			6'h2c: f_nes_rgb = 24'h00ebdb;
			6'h2d: f_nes_rgb = 24'h000000;
			6'h2e: f_nes_rgb = 24'h000000;
			6'h2f: f_nes_rgb = 24'h000000;
			6'h30: f_nes_rgb = 24'hffffff;
			6'h31: f_nes_rgb = 24'habe7ff;
			6'h32: f_nes_rgb = 24'hc7d7ff;
			6'h33: f_nes_rgb = 24'hd7cbff;
			6'h34: f_nes_rgb = 24'hffc7ff;
			6'h35: f_nes_rgb = 24'hffc7db;
			6'h36: f_nes_rgb = 24'hffbfb3;
			6'h37: f_nes_rgb = 24'hffdbab;
			6'h38: f_nes_rgb = 24'hffe7a3;
			6'h39: f_nes_rgb = 24'he3ffa3;
			6'h3a: f_nes_rgb = 24'habf3bf;
			6'h3b: f_nes_rgb = 24'hb3ffcf;
			6'h3c: f_nes_rgb = 24'h9ffff3;
			6'h3d: f_nes_rgb = 24'h000000;
			6'h3e: f_nes_rgb = 24'h000000;
			default: f_nes_rgb = 24'h000000;
		endcase
	endfunction
	assign w_visible = (r_h < H_VISIBLE) && (r_v < V_VISIBLE);
	assign w_vblank = r_v >= V_VISIBLE;
	assign w_ppu_adr = {i_ppu_adr_hi[5:0], i_ppu_adr_lo};
	assign o_hsync = w_sync_h;
	assign o_vsync = w_sync_v;
	assign w_sync_h = ~((r_h >= (H_VISIBLE + H_FRONT)) && (r_h < ((H_VISIBLE + H_FRONT) + H_SYNC)));
	assign w_sync_v = ~((r_v >= (V_VISIBLE + V_FRONT)) && (r_v < ((V_VISIBLE + V_FRONT) + V_SYNC)));
	assign w_in_nes_view = ((r_h >= NES_X_OFF) && (r_h < NES_X_END)) && (r_v < NES_WIN_H);
	assign w_src_x = r_h - NES_X_OFF;
	assign w_src_y = r_v;
	assign w_nes_x = w_src_x[8:1];
	assign w_nes_y = w_src_y[8:1];
	assign w_ppu_nt_adr = {f_nt_page(w_ppu_adr[11:10], 0), w_ppu_adr[9:0]};
	assign w_t_reg = {i_ppu_scroll_y[2:0], i_ppu_ctrl[1:0], i_ppu_scroll_y[7:3], i_ppu_scroll_x[7:3]};
	assign w_v_fine_y = r_v_scanline[14:12];
	assign w_v_coarse_y = r_v_scanline[9:5];
	assign w_v_cx_sum = {1'b0, r_v_scanline[4:0]} + {1'b0, w_nes_x[7:3]};
	assign w_v_coarse_x = w_v_cx_sum[4:0];
	assign w_v_nt_raw = {r_v_scanline[11], r_v_scanline[10] ^ w_v_cx_sum[5]};
	assign w_bg_fine_y = w_v_fine_y;
	assign w_bg_nt_page = f_nt_page(w_v_nt_raw, 0);
	assign w_bg_nt_idx = {w_bg_nt_page, w_v_coarse_y, w_v_coarse_x};
	assign w_bg_attr_idx = {w_bg_nt_page, 4'b1111, w_v_coarse_y[4:2], w_v_coarse_x[4:2]};
	assign w_bg_attr_byte = r_nametable[w_bg_attr_idx];
	assign w_v_cx_nxt_sum = w_v_cx_sum + 6'd1;
	assign w_v_coarse_x_nxt = w_v_cx_nxt_sum[4:0];
	assign w_v_nt_raw_nxt = {r_v_scanline[11], r_v_scanline[10] ^ w_v_cx_nxt_sum[5]};
	assign w_v_nt_page_nxt = f_nt_page(w_v_nt_raw_nxt, 0);
	assign w_v_nt_idx_nxt = {w_v_nt_page_nxt, w_v_coarse_y, w_v_coarse_x_nxt};
	assign w_nt_tile_nxt = r_nametable[w_v_nt_idx_nxt];
	assign w_pat_adr0_nxt = (w_bg_pattern_base + {w_nt_tile_nxt, 4'b0000}) + {11'b00000000000, w_v_fine_y};
	assign w_pat_adr1_nxt = w_pat_adr0_nxt + 14'd8;
	assign w_pat_lo_nxt = r_chr[w_pat_adr0_nxt[12:0]];
	assign w_pat_hi_nxt = r_chr[w_pat_adr1_nxt[12:0]];
	assign w_fine_x_sel = {1'b0, w_nes_x[2:0]} + {1'b0, r_fine_x};
	assign w_use_nxt_tile = w_fine_x_sel[3];
	assign w_bit_sel = w_fine_x_sel[2:0];
	assign w_sel_lo = (w_use_nxt_tile ? w_pat_lo_nxt : w_bg_pattern_low);
	assign w_sel_hi = (w_use_nxt_tile ? w_pat_hi_nxt : w_bg_pattern_high);
	assign w_bg_pattern_base = (i_ppu_ctrl[4] ? 14'h1000 : 14'h0000);
	assign w_bg_pattern_adr0 = (w_bg_pattern_base + {w_nt_tile, 4'b0000}) + {11'b00000000000, w_bg_fine_y};
	assign w_bg_pattern_adr1 = w_bg_pattern_adr0 + 14'd8;
	assign w_bg_pattern_low = r_chr[w_bg_pattern_adr0[12:0]];
	assign w_bg_pattern_high = r_chr[w_bg_pattern_adr1[12:0]];
	assign w_bg_pixel_bits = {w_sel_hi[7 - w_bit_sel], w_sel_lo[7 - w_bit_sel]};
	assign w_bg_opaque = w_bg_pixel_bits != 2'b00;
	assign w_bg_palette_idx = (w_bg_pixel_bits == 2'b00 ? 4'h0 : {w_bg_attr_bits, w_bg_pixel_bits});
	assign w_bg_palette_adr = f_pal_adr({1'b0, w_bg_palette_idx});
	assign w_bg_palette_byte = r_pal[w_bg_palette_adr];
	assign w_bg_rgb24 = f_nes_rgb(w_bg_palette_byte[5:0]);
	assign w_bg_r8 = w_bg_rgb24[23:16];
	assign w_bg_g8 = w_bg_rgb24[15:8];
	assign w_bg_b8 = w_bg_rgb24[7:0];
	assign w_nt_idx = w_bg_nt_idx;
	assign w_nt_tile = r_nametable[w_bg_nt_idx];
	assign w_pal_adr = w_bg_palette_adr;
	assign w_pal_dat = w_bg_palette_byte;
	assign w_rgb24 = w_bg_rgb24;
	assign w_r8 = w_bg_r8;
	assign w_g8 = w_bg_g8;
	assign w_b8 = w_bg_b8;
	function automatic [9:0] sv2v_cast_10;
		input reg [9:0] inp;
		sv2v_cast_10 = inp;
	endfunction
	assign w_spr_eval_step = sv2v_cast_10(r_h - SPR_EVAL_START);
	assign w_spr_fetch_step = sv2v_cast_10(r_h - SPR_FETCH_START);
	assign w_spr_eval_act = (r_h >= SPR_EVAL_START) && (r_h < (SPR_EVAL_START + 64));
	assign w_spr_fetch_act = (r_h >= SPR_FETCH_START) && (r_h < (SPR_FETCH_START + 8));
	assign w_spr_eval_idx = w_spr_eval_step[5:0];
	assign w_spr_fetch_slot = w_spr_fetch_step[2:0];
	assign w_spr_height = (i_ppu_ctrl[5] ? 5'd16 : 5'd8);
	assign w_eval_v = (r_v == (V_TOTAL - 1) ? 10'd0 : r_v + 10'd1);
	assign w_eval_y9 = {1'b0, w_eval_v[8:1]};
	assign w_eval_in_view = w_eval_v < NES_WIN_H;
	assign w_nes_x9 = {1'b0, w_nes_x};
	assign w_nes_y9 = {1'b0, w_nes_y};
	assign o_hsync = w_sync_h;
	assign o_vsync = w_sync_v;
	assign o_r = ((w_visible && w_in_nes_view) && (i_ppu_mask[3] | i_ppu_mask[4]) ? (w_sprite_visible && (!w_sprite_behind_bg || !w_bg_opaque) ? w_sprite_rgb[23:16] : w_bg_r8) : 8'h00);
	assign o_g = ((w_visible && w_in_nes_view) && (i_ppu_mask[3] | i_ppu_mask[4]) ? (w_sprite_visible && (!w_sprite_behind_bg || !w_bg_opaque) ? w_sprite_rgb[15:8] : w_bg_g8) : 8'h00);
	assign o_b = ((w_visible && w_in_nes_view) && (i_ppu_mask[3] | i_ppu_mask[4]) ? (w_sprite_visible && (!w_sprite_behind_bg || !w_bg_opaque) ? w_sprite_rgb[7:0] : w_bg_b8) : 8'h00);
	assign o_ppu_vblank = w_vblank;
	always @(*) begin
		if (_sv2v_0)
			;
		(* full_case, parallel_case *)
		case ({w_v_coarse_y[1], w_v_coarse_x[1]})
			2'b00: w_bg_attr_bits = w_bg_attr_byte[1:0];
			2'b01: w_bg_attr_bits = w_bg_attr_byte[3:2];
			2'b10: w_bg_attr_bits = w_bg_attr_byte[5:4];
			default: w_bg_attr_bits = w_bg_attr_byte[7:6];
		endcase
	end
	wire [8:0] w_spr_col [0:7];
	wire w_spr_in_range [0:7];
	wire [2:0] w_spr_bit [0:7];
	wire [1:0] w_spr_pix [0:7];
	wire w_spr_opaque [0:7];
	wire [4:0] w_spr_pal_adr [0:7];
	wire [7:0] w_spr_pal_byte [0:7];
	assign w_spr_col[0] = w_nes_x9 - {1'b0, r_sec_x[0]};
	function automatic signed [31:0] sv2v_cast_32_signed;
		input reg signed [31:0] inp;
		sv2v_cast_32_signed = inp;
	endfunction
	assign w_spr_in_range[0] = ((0 < sv2v_cast_32_signed(r_sec_cnt)) && (w_nes_x9 >= {1'b0, r_sec_x[0]})) && (w_spr_col[0] < 9'd8);
	assign w_spr_bit[0] = (r_sec_attr[0][6] ? w_spr_col[0][2:0] : 3'd7 - w_spr_col[0][2:0]);
	assign w_spr_pix[0] = {r_sec_pat_hi[0][w_spr_bit[0]], r_sec_pat_lo[0][w_spr_bit[0]]};
	assign w_spr_opaque[0] = ((w_spr_in_range[0] && (w_spr_pix[0] != 2'b00)) && i_ppu_mask[4]) && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
	assign w_spr_pal_adr[0] = 5'h10 + {r_sec_attr[0][1:0], w_spr_pix[0]};
	assign w_spr_pal_byte[0] = r_pal[f_pal_adr(w_spr_pal_adr[0])];
	assign w_spr_col[1] = w_nes_x9 - {1'b0, r_sec_x[1]};
	assign w_spr_in_range[1] = ((1 < sv2v_cast_32_signed(r_sec_cnt)) && (w_nes_x9 >= {1'b0, r_sec_x[1]})) && (w_spr_col[1] < 9'd8);
	assign w_spr_bit[1] = (r_sec_attr[1][6] ? w_spr_col[1][2:0] : 3'd7 - w_spr_col[1][2:0]);
	assign w_spr_pix[1] = {r_sec_pat_hi[1][w_spr_bit[1]], r_sec_pat_lo[1][w_spr_bit[1]]};
	assign w_spr_opaque[1] = ((w_spr_in_range[1] && (w_spr_pix[1] != 2'b00)) && i_ppu_mask[4]) && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
	assign w_spr_pal_adr[1] = 5'h10 + {r_sec_attr[1][1:0], w_spr_pix[1]};
	assign w_spr_pal_byte[1] = r_pal[f_pal_adr(w_spr_pal_adr[1])];
	assign w_spr_col[2] = w_nes_x9 - {1'b0, r_sec_x[2]};
	assign w_spr_in_range[2] = ((2 < sv2v_cast_32_signed(r_sec_cnt)) && (w_nes_x9 >= {1'b0, r_sec_x[2]})) && (w_spr_col[2] < 9'd8);
	assign w_spr_bit[2] = (r_sec_attr[2][6] ? w_spr_col[2][2:0] : 3'd7 - w_spr_col[2][2:0]);
	assign w_spr_pix[2] = {r_sec_pat_hi[2][w_spr_bit[2]], r_sec_pat_lo[2][w_spr_bit[2]]};
	assign w_spr_opaque[2] = ((w_spr_in_range[2] && (w_spr_pix[2] != 2'b00)) && i_ppu_mask[4]) && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
	assign w_spr_pal_adr[2] = 5'h10 + {r_sec_attr[2][1:0], w_spr_pix[2]};
	assign w_spr_pal_byte[2] = r_pal[f_pal_adr(w_spr_pal_adr[2])];
	assign w_spr_col[3] = w_nes_x9 - {1'b0, r_sec_x[3]};
	assign w_spr_in_range[3] = ((3 < sv2v_cast_32_signed(r_sec_cnt)) && (w_nes_x9 >= {1'b0, r_sec_x[3]})) && (w_spr_col[3] < 9'd8);
	assign w_spr_bit[3] = (r_sec_attr[3][6] ? w_spr_col[3][2:0] : 3'd7 - w_spr_col[3][2:0]);
	assign w_spr_pix[3] = {r_sec_pat_hi[3][w_spr_bit[3]], r_sec_pat_lo[3][w_spr_bit[3]]};
	assign w_spr_opaque[3] = ((w_spr_in_range[3] && (w_spr_pix[3] != 2'b00)) && i_ppu_mask[4]) && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
	assign w_spr_pal_adr[3] = 5'h10 + {r_sec_attr[3][1:0], w_spr_pix[3]};
	assign w_spr_pal_byte[3] = r_pal[f_pal_adr(w_spr_pal_adr[3])];
	assign w_spr_col[4] = w_nes_x9 - {1'b0, r_sec_x[4]};
	assign w_spr_in_range[4] = ((4 < sv2v_cast_32_signed(r_sec_cnt)) && (w_nes_x9 >= {1'b0, r_sec_x[4]})) && (w_spr_col[4] < 9'd8);
	assign w_spr_bit[4] = (r_sec_attr[4][6] ? w_spr_col[4][2:0] : 3'd7 - w_spr_col[4][2:0]);
	assign w_spr_pix[4] = {r_sec_pat_hi[4][w_spr_bit[4]], r_sec_pat_lo[4][w_spr_bit[4]]};
	assign w_spr_opaque[4] = ((w_spr_in_range[4] && (w_spr_pix[4] != 2'b00)) && i_ppu_mask[4]) && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
	assign w_spr_pal_adr[4] = 5'h10 + {r_sec_attr[4][1:0], w_spr_pix[4]};
	assign w_spr_pal_byte[4] = r_pal[f_pal_adr(w_spr_pal_adr[4])];
	assign w_spr_col[5] = w_nes_x9 - {1'b0, r_sec_x[5]};
	assign w_spr_in_range[5] = ((5 < sv2v_cast_32_signed(r_sec_cnt)) && (w_nes_x9 >= {1'b0, r_sec_x[5]})) && (w_spr_col[5] < 9'd8);
	assign w_spr_bit[5] = (r_sec_attr[5][6] ? w_spr_col[5][2:0] : 3'd7 - w_spr_col[5][2:0]);
	assign w_spr_pix[5] = {r_sec_pat_hi[5][w_spr_bit[5]], r_sec_pat_lo[5][w_spr_bit[5]]};
	assign w_spr_opaque[5] = ((w_spr_in_range[5] && (w_spr_pix[5] != 2'b00)) && i_ppu_mask[4]) && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
	assign w_spr_pal_adr[5] = 5'h10 + {r_sec_attr[5][1:0], w_spr_pix[5]};
	assign w_spr_pal_byte[5] = r_pal[f_pal_adr(w_spr_pal_adr[5])];
	assign w_spr_col[6] = w_nes_x9 - {1'b0, r_sec_x[6]};
	assign w_spr_in_range[6] = ((6 < sv2v_cast_32_signed(r_sec_cnt)) && (w_nes_x9 >= {1'b0, r_sec_x[6]})) && (w_spr_col[6] < 9'd8);
	assign w_spr_bit[6] = (r_sec_attr[6][6] ? w_spr_col[6][2:0] : 3'd7 - w_spr_col[6][2:0]);
	assign w_spr_pix[6] = {r_sec_pat_hi[6][w_spr_bit[6]], r_sec_pat_lo[6][w_spr_bit[6]]};
	assign w_spr_opaque[6] = ((w_spr_in_range[6] && (w_spr_pix[6] != 2'b00)) && i_ppu_mask[4]) && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
	assign w_spr_pal_adr[6] = 5'h10 + {r_sec_attr[6][1:0], w_spr_pix[6]};
	assign w_spr_pal_byte[6] = r_pal[f_pal_adr(w_spr_pal_adr[6])];
	assign w_spr_col[7] = w_nes_x9 - {1'b0, r_sec_x[7]};
	assign w_spr_in_range[7] = ((7 < sv2v_cast_32_signed(r_sec_cnt)) && (w_nes_x9 >= {1'b0, r_sec_x[7]})) && (w_spr_col[7] < 9'd8);
	assign w_spr_bit[7] = (r_sec_attr[7][6] ? w_spr_col[7][2:0] : 3'd7 - w_spr_col[7][2:0]);
	assign w_spr_pix[7] = {r_sec_pat_hi[7][w_spr_bit[7]], r_sec_pat_lo[7][w_spr_bit[7]]};
	assign w_spr_opaque[7] = ((w_spr_in_range[7] && (w_spr_pix[7] != 2'b00)) && i_ppu_mask[4]) && ((w_nes_x >= 8'd8) || i_ppu_mask[2]);
	assign w_spr_pal_adr[7] = 5'h10 + {r_sec_attr[7][1:0], w_spr_pix[7]};
	assign w_spr_pal_byte[7] = r_pal[f_pal_adr(w_spr_pal_adr[7])];
	wire w_sprite_visible_chain [0:8];
	wire w_sprite_behind_bg_chain [0:8];
	wire [1:0] w_sprite_pixel_bits_chain [0:8];
	wire w_sprite_is_spr0_chain [0:8];
	wire [2:0] w_sprite_idx_chain [0:8];
	wire [23:0] w_sprite_rgb_chain [0:8];
	assign w_sprite_visible_chain[8] = 1'b0;
	assign w_sprite_behind_bg_chain[8] = 1'b0;
	assign w_sprite_pixel_bits_chain[8] = 2'b00;
	assign w_sprite_is_spr0_chain[8] = 1'b0;
	assign w_sprite_idx_chain[8] = 3'd0;
	assign w_sprite_rgb_chain[8] = 24'h000000;
	assign w_sprite_visible_chain[7] = (w_spr_opaque[7] ? 1'b1 : w_sprite_visible_chain[8]);
	assign w_sprite_behind_bg_chain[7] = (w_spr_opaque[7] ? r_sec_attr[7][5] : w_sprite_behind_bg_chain[8]);
	assign w_sprite_pixel_bits_chain[7] = (w_spr_opaque[7] ? w_spr_pix[7] : w_sprite_pixel_bits_chain[8]);
	assign w_sprite_is_spr0_chain[7] = (w_spr_opaque[7] ? r_sec_spr0[7] : w_sprite_is_spr0_chain[8]);
	assign w_sprite_idx_chain[7] = (w_spr_opaque[7] ? 3'd7 : w_sprite_idx_chain[8]);
	assign w_sprite_rgb_chain[7] = (w_spr_opaque[7] ? f_nes_rgb(w_spr_pal_byte[7][5:0]) : w_sprite_rgb_chain[8]);
	assign w_sprite_visible_chain[6] = (w_spr_opaque[6] ? 1'b1 : w_sprite_visible_chain[7]);
	assign w_sprite_behind_bg_chain[6] = (w_spr_opaque[6] ? r_sec_attr[6][5] : w_sprite_behind_bg_chain[7]);
	assign w_sprite_pixel_bits_chain[6] = (w_spr_opaque[6] ? w_spr_pix[6] : w_sprite_pixel_bits_chain[7]);
	assign w_sprite_is_spr0_chain[6] = (w_spr_opaque[6] ? r_sec_spr0[6] : w_sprite_is_spr0_chain[7]);
	assign w_sprite_idx_chain[6] = (w_spr_opaque[6] ? 3'd6 : w_sprite_idx_chain[7]);
	assign w_sprite_rgb_chain[6] = (w_spr_opaque[6] ? f_nes_rgb(w_spr_pal_byte[6][5:0]) : w_sprite_rgb_chain[7]);
	assign w_sprite_visible_chain[5] = (w_spr_opaque[5] ? 1'b1 : w_sprite_visible_chain[6]);
	assign w_sprite_behind_bg_chain[5] = (w_spr_opaque[5] ? r_sec_attr[5][5] : w_sprite_behind_bg_chain[6]);
	assign w_sprite_pixel_bits_chain[5] = (w_spr_opaque[5] ? w_spr_pix[5] : w_sprite_pixel_bits_chain[6]);
	assign w_sprite_is_spr0_chain[5] = (w_spr_opaque[5] ? r_sec_spr0[5] : w_sprite_is_spr0_chain[6]);
	assign w_sprite_idx_chain[5] = (w_spr_opaque[5] ? 3'd5 : w_sprite_idx_chain[6]);
	assign w_sprite_rgb_chain[5] = (w_spr_opaque[5] ? f_nes_rgb(w_spr_pal_byte[5][5:0]) : w_sprite_rgb_chain[6]);
	assign w_sprite_visible_chain[4] = (w_spr_opaque[4] ? 1'b1 : w_sprite_visible_chain[5]);
	assign w_sprite_behind_bg_chain[4] = (w_spr_opaque[4] ? r_sec_attr[4][5] : w_sprite_behind_bg_chain[5]);
	assign w_sprite_pixel_bits_chain[4] = (w_spr_opaque[4] ? w_spr_pix[4] : w_sprite_pixel_bits_chain[5]);
	assign w_sprite_is_spr0_chain[4] = (w_spr_opaque[4] ? r_sec_spr0[4] : w_sprite_is_spr0_chain[5]);
	assign w_sprite_idx_chain[4] = (w_spr_opaque[4] ? 3'd4 : w_sprite_idx_chain[5]);
	assign w_sprite_rgb_chain[4] = (w_spr_opaque[4] ? f_nes_rgb(w_spr_pal_byte[4][5:0]) : w_sprite_rgb_chain[5]);
	assign w_sprite_visible_chain[3] = (w_spr_opaque[3] ? 1'b1 : w_sprite_visible_chain[4]);
	assign w_sprite_behind_bg_chain[3] = (w_spr_opaque[3] ? r_sec_attr[3][5] : w_sprite_behind_bg_chain[4]);
	assign w_sprite_pixel_bits_chain[3] = (w_spr_opaque[3] ? w_spr_pix[3] : w_sprite_pixel_bits_chain[4]);
	assign w_sprite_is_spr0_chain[3] = (w_spr_opaque[3] ? r_sec_spr0[3] : w_sprite_is_spr0_chain[4]);
	assign w_sprite_idx_chain[3] = (w_spr_opaque[3] ? 3'd3 : w_sprite_idx_chain[4]);
	assign w_sprite_rgb_chain[3] = (w_spr_opaque[3] ? f_nes_rgb(w_spr_pal_byte[3][5:0]) : w_sprite_rgb_chain[4]);
	assign w_sprite_visible_chain[2] = (w_spr_opaque[2] ? 1'b1 : w_sprite_visible_chain[3]);
	assign w_sprite_behind_bg_chain[2] = (w_spr_opaque[2] ? r_sec_attr[2][5] : w_sprite_behind_bg_chain[3]);
	assign w_sprite_pixel_bits_chain[2] = (w_spr_opaque[2] ? w_spr_pix[2] : w_sprite_pixel_bits_chain[3]);
	assign w_sprite_is_spr0_chain[2] = (w_spr_opaque[2] ? r_sec_spr0[2] : w_sprite_is_spr0_chain[3]);
	assign w_sprite_idx_chain[2] = (w_spr_opaque[2] ? 3'd2 : w_sprite_idx_chain[3]);
	assign w_sprite_rgb_chain[2] = (w_spr_opaque[2] ? f_nes_rgb(w_spr_pal_byte[2][5:0]) : w_sprite_rgb_chain[3]);
	assign w_sprite_visible_chain[1] = (w_spr_opaque[1] ? 1'b1 : w_sprite_visible_chain[2]);
	assign w_sprite_behind_bg_chain[1] = (w_spr_opaque[1] ? r_sec_attr[1][5] : w_sprite_behind_bg_chain[2]);
	assign w_sprite_pixel_bits_chain[1] = (w_spr_opaque[1] ? w_spr_pix[1] : w_sprite_pixel_bits_chain[2]);
	assign w_sprite_is_spr0_chain[1] = (w_spr_opaque[1] ? r_sec_spr0[1] : w_sprite_is_spr0_chain[2]);
	assign w_sprite_idx_chain[1] = (w_spr_opaque[1] ? 3'd1 : w_sprite_idx_chain[2]);
	assign w_sprite_rgb_chain[1] = (w_spr_opaque[1] ? f_nes_rgb(w_spr_pal_byte[1][5:0]) : w_sprite_rgb_chain[2]);
	assign w_sprite_visible_chain[0] = (w_spr_opaque[0] ? 1'b1 : w_sprite_visible_chain[1]);
	assign w_sprite_behind_bg_chain[0] = (w_spr_opaque[0] ? r_sec_attr[0][5] : w_sprite_behind_bg_chain[1]);
	assign w_sprite_pixel_bits_chain[0] = (w_spr_opaque[0] ? w_spr_pix[0] : w_sprite_pixel_bits_chain[1]);
	assign w_sprite_is_spr0_chain[0] = (w_spr_opaque[0] ? r_sec_spr0[0] : w_sprite_is_spr0_chain[1]);
	assign w_sprite_idx_chain[0] = (w_spr_opaque[0] ? 3'd0 : w_sprite_idx_chain[1]);
	assign w_sprite_rgb_chain[0] = (w_spr_opaque[0] ? f_nes_rgb(w_spr_pal_byte[0][5:0]) : w_sprite_rgb_chain[1]);
	assign w_sprite_visible = w_sprite_visible_chain[0];
	assign w_sprite_behind_bg = w_sprite_behind_bg_chain[0];
	assign w_sprite_pixel_bits = w_sprite_pixel_bits_chain[0];
	assign w_sprite_is_spr0 = w_sprite_is_spr0_chain[0];
	assign w_sprite_idx = w_sprite_idx_chain[0];
	assign w_sprite_rgb = w_sprite_rgb_chain[0];
	assign o_sprite_overflow = r_sec_overflow;
	assign o_sprite0_hit = ((((w_sprite_visible && w_sprite_is_spr0) && w_bg_opaque) && i_ppu_mask[3]) && ((w_nes_x >= 8'd8) || i_ppu_mask[1])) && (w_nes_x != 8'd255);
	always @(posedge i_pix_clk)
		if (!i_rst_n) begin
			r_sec_cnt <= 4'd0;
			r_sec_overflow <= 1'b0;
		end
		else if (r_h == NES_X_END) begin
			r_sec_cnt <= 4'd0;
			r_sec_overflow <= 1'b0;
		end
		else if (w_spr_eval_act && w_eval_in_view) begin : sv2v_autoblock_1
			reg [7:0] spr_y;
			reg [7:0] spr_tile;
			reg [7:0] spr_attr;
			reg [7:0] spr_x;
			reg [8:0] spr_top;
			reg [8:0] spr_row_raw;
			reg [3:0] spr_row;
			spr_y = r_oam[{w_spr_eval_idx, 2'b00}];
			spr_tile = r_oam[{w_spr_eval_idx, 2'b01}];
			spr_attr = r_oam[{w_spr_eval_idx, 2'b10}];
			spr_x = r_oam[{w_spr_eval_idx, 2'b11}];
			spr_top = {1'b0, spr_y} + 9'd1;
			spr_row_raw = w_eval_y9 - spr_top;
			if ((w_eval_y9 >= spr_top) && (w_eval_y9 < (spr_top + {4'd0, w_spr_height}))) begin
				spr_row = (spr_attr[7] ? (w_spr_height[3:0] - 4'd1) - spr_row_raw[3:0] : spr_row_raw[3:0]);
				if (r_sec_cnt < 4'd8) begin
					r_sec_tile[r_sec_cnt[2:0]] <= spr_tile;
					r_sec_attr[r_sec_cnt[2:0]] <= spr_attr;
					r_sec_x[r_sec_cnt[2:0]] <= spr_x;
					r_sec_row[r_sec_cnt[2:0]] <= spr_row;
					r_sec_spr0[r_sec_cnt[2:0]] <= w_spr_eval_idx == 6'd0;
					r_sec_cnt <= r_sec_cnt + 4'd1;
				end
				else
					r_sec_overflow <= 1'b1;
			end
		end
		else if (w_spr_fetch_act) begin : sv2v_autoblock_2
			reg [7:0] fet_tile;
			reg [3:0] fet_row;
			reg [13:0] fet_adr;
			fet_tile = r_sec_tile[w_spr_fetch_slot];
			fet_row = r_sec_row[w_spr_fetch_slot];
			if (i_ppu_ctrl[5])
				fet_adr = {1'b0, fet_tile[0], fet_tile[7:1], fet_row[3], 4'b0000} + {11'b00000000000, fet_row[2:0]};
			else
				fet_adr = {1'b0, i_ppu_ctrl[3], fet_tile, 4'b0000} + {11'b00000000000, fet_row[2:0]};
			if ({1'b0, w_spr_fetch_slot} < r_sec_cnt) begin
				r_sec_pat_lo[w_spr_fetch_slot] <= r_chr[fet_adr[12:0]];
				r_sec_pat_hi[w_spr_fetch_slot] <= r_chr[fet_adr[12:0] + 13'd8];
			end
			else begin
				r_sec_pat_lo[w_spr_fetch_slot] <= 8'h00;
				r_sec_pat_hi[w_spr_fetch_slot] <= 8'h00;
			end
		end
	assign o_ppu_dat_in = ((w_ppu_adr >= 14'h0000) && (w_ppu_adr <= 14'h1fff) ? r_chr[w_ppu_adr[12:0]] : ((w_ppu_adr >= 14'h3f00) && (w_ppu_adr <= 14'h3fff) ? r_pal[f_pal_adr(w_ppu_adr[4:0])] : ((w_ppu_adr >= 14'h2000) && (w_ppu_adr <= 14'h2fff) ? r_nametable[w_ppu_nt_adr] : 8'h00)));
	assign o_ppu_dat_underlay = o_ppu_dat_in;
	initial begin
		begin : sv2v_autoblock_3
			reg signed [31:0] idx;
			for (idx = 0; idx < 32; idx = idx + 1)
				r_pal[idx] = idx[7:0];
		end
		begin : sv2v_autoblock_4
			reg signed [31:0] idx;
			for (idx = 0; idx < 2048; idx = idx + 1)
				r_nametable[idx] = 8'h00;
		end
		begin : sv2v_autoblock_5
			reg signed [31:0] idx;
			for (idx = 0; idx < 4096; idx = idx + 1)
				r_chr[idx] = 8'h00;
		end
		begin : sv2v_autoblock_6
			reg signed [31:0] idx;
			for (idx = 4096; idx < 8192; idx = idx + 1)
				r_chr[idx] = 8'h00;
		end
		r_chr[13'h0000] = 8'h00;
		r_chr[13'h0001] = 8'h00;
		r_chr[13'h0002] = 8'h00;
		r_chr[13'h0003] = 8'h00;
		r_chr[13'h0004] = 8'h00;
		r_chr[13'h0005] = 8'h00;
		r_chr[13'h0006] = 8'h00;
		r_chr[13'h0007] = 8'h00;
		r_chr[13'h0008] = 8'h00;
		r_chr[13'h0009] = 8'h00;
		r_chr[13'h000a] = 8'h00;
		r_chr[13'h000b] = 8'h00;
		r_chr[13'h000c] = 8'h00;
		r_chr[13'h000d] = 8'h00;
		r_chr[13'h000e] = 8'h00;
		r_chr[13'h000f] = 8'h00;
		r_chr[13'h0010] = 8'h00;
		r_chr[13'h0011] = 8'h00;
		r_chr[13'h0012] = 8'h00;
		r_chr[13'h0013] = 8'h00;
		r_chr[13'h0014] = 8'h00;
		r_chr[13'h0015] = 8'h00;
		r_chr[13'h0016] = 8'h00;
		r_chr[13'h0017] = 8'h00;
		r_chr[13'h0018] = 8'h00;
		r_chr[13'h0019] = 8'h00;
		r_chr[13'h001a] = 8'h00;
		r_chr[13'h001b] = 8'h00;
		r_chr[13'h001c] = 8'h00;
		r_chr[13'h001d] = 8'h00;
		r_chr[13'h001e] = 8'h00;
		r_chr[13'h001f] = 8'h00;
		r_chr[13'h0020] = 8'h00;
		r_chr[13'h0021] = 8'h00;
		r_chr[13'h0022] = 8'h00;
		r_chr[13'h0023] = 8'h00;
		r_chr[13'h0024] = 8'h00;
		r_chr[13'h0025] = 8'h00;
		r_chr[13'h0026] = 8'h00;
		r_chr[13'h0027] = 8'h00;
		r_chr[13'h0028] = 8'h00;
		r_chr[13'h0029] = 8'h00;
		r_chr[13'h002a] = 8'h00;
		r_chr[13'h002b] = 8'h00;
		r_chr[13'h002c] = 8'h00;
		r_chr[13'h002d] = 8'h00;
		r_chr[13'h002e] = 8'h00;
		r_chr[13'h002f] = 8'h00;
		r_chr[13'h0030] = 8'h00;
		r_chr[13'h0031] = 8'h00;
		r_chr[13'h0032] = 8'h00;
		r_chr[13'h0033] = 8'h00;
		r_chr[13'h0034] = 8'h00;
		r_chr[13'h0035] = 8'h00;
		r_chr[13'h0036] = 8'h00;
		r_chr[13'h0037] = 8'h00;
		r_chr[13'h0038] = 8'h00;
		r_chr[13'h0039] = 8'h00;
		r_chr[13'h003a] = 8'h00;
		r_chr[13'h003b] = 8'h00;
		r_chr[13'h003c] = 8'h00;
		r_chr[13'h003d] = 8'h00;
		r_chr[13'h003e] = 8'h00;
		r_chr[13'h003f] = 8'h00;
		r_chr[13'h0040] = 8'h00;
		r_chr[13'h0041] = 8'h00;
		r_chr[13'h0042] = 8'h00;
		r_chr[13'h0043] = 8'h00;
		r_chr[13'h0044] = 8'h00;
		r_chr[13'h0045] = 8'h00;
		r_chr[13'h0046] = 8'h00;
		r_chr[13'h0047] = 8'h00;
		r_chr[13'h0048] = 8'h00;
		r_chr[13'h0049] = 8'h00;
		r_chr[13'h004a] = 8'h00;
		r_chr[13'h004b] = 8'h00;
		r_chr[13'h004c] = 8'h00;
		r_chr[13'h004d] = 8'h00;
		r_chr[13'h004e] = 8'h00;
		r_chr[13'h004f] = 8'h00;
		r_chr[13'h0050] = 8'h00;
		r_chr[13'h0051] = 8'h00;
		r_chr[13'h0052] = 8'h00;
		r_chr[13'h0053] = 8'h00;
		r_chr[13'h0054] = 8'h00;
		r_chr[13'h0055] = 8'h00;
		r_chr[13'h0056] = 8'h00;
		r_chr[13'h0057] = 8'h00;
		r_chr[13'h0058] = 8'h00;
		r_chr[13'h0059] = 8'h00;
		r_chr[13'h005a] = 8'h00;
		r_chr[13'h005b] = 8'h00;
		r_chr[13'h005c] = 8'h00;
		r_chr[13'h005d] = 8'h00;
		r_chr[13'h005e] = 8'h00;
		r_chr[13'h005f] = 8'h00;
		r_chr[13'h0060] = 8'h00;
		r_chr[13'h0061] = 8'h00;
		r_chr[13'h0062] = 8'h00;
		r_chr[13'h0063] = 8'h00;
		r_chr[13'h0064] = 8'h00;
		r_chr[13'h0065] = 8'h00;
		r_chr[13'h0066] = 8'h00;
		r_chr[13'h0067] = 8'h00;
		r_chr[13'h0068] = 8'h00;
		r_chr[13'h0069] = 8'h00;
		r_chr[13'h006a] = 8'h00;
		r_chr[13'h006b] = 8'h00;
		r_chr[13'h006c] = 8'h00;
		r_chr[13'h006d] = 8'h00;
		r_chr[13'h006e] = 8'h00;
		r_chr[13'h006f] = 8'h00;
		r_chr[13'h0070] = 8'h00;
		r_chr[13'h0071] = 8'h00;
		r_chr[13'h0072] = 8'h00;
		r_chr[13'h0073] = 8'h00;
		r_chr[13'h0074] = 8'h00;
		r_chr[13'h0075] = 8'h00;
		r_chr[13'h0076] = 8'h00;
		r_chr[13'h0077] = 8'h00;
		r_chr[13'h0078] = 8'h00;
		r_chr[13'h0079] = 8'h00;
		r_chr[13'h007a] = 8'h00;
		r_chr[13'h007b] = 8'h00;
		r_chr[13'h007c] = 8'h00;
		r_chr[13'h007d] = 8'h00;
		r_chr[13'h007e] = 8'h00;
		r_chr[13'h007f] = 8'h00;
		r_chr[13'h0080] = 8'h00;
		r_chr[13'h0081] = 8'h00;
		r_chr[13'h0082] = 8'h00;
		r_chr[13'h0083] = 8'h00;
		r_chr[13'h0084] = 8'h00;
		r_chr[13'h0085] = 8'h00;
		r_chr[13'h0086] = 8'h00;
		r_chr[13'h0087] = 8'h00;
		r_chr[13'h0088] = 8'h00;
		r_chr[13'h0089] = 8'h00;
		r_chr[13'h008a] = 8'h00;
		r_chr[13'h008b] = 8'h00;
		r_chr[13'h008c] = 8'h00;
		r_chr[13'h008d] = 8'h00;
		r_chr[13'h008e] = 8'h00;
		r_chr[13'h008f] = 8'h00;
		r_chr[13'h0090] = 8'h00;
		r_chr[13'h0091] = 8'h00;
		r_chr[13'h0092] = 8'h00;
		r_chr[13'h0093] = 8'h00;
		r_chr[13'h0094] = 8'h00;
		r_chr[13'h0095] = 8'h00;
		r_chr[13'h0096] = 8'h00;
		r_chr[13'h0097] = 8'h00;
		r_chr[13'h0098] = 8'h00;
		r_chr[13'h0099] = 8'h00;
		r_chr[13'h009a] = 8'h00;
		r_chr[13'h009b] = 8'h00;
		r_chr[13'h009c] = 8'h00;
		r_chr[13'h009d] = 8'h00;
		r_chr[13'h009e] = 8'h00;
		r_chr[13'h009f] = 8'h00;
		r_chr[13'h00a0] = 8'h00;
		r_chr[13'h00a1] = 8'h00;
		r_chr[13'h00a2] = 8'h00;
		r_chr[13'h00a3] = 8'h00;
		r_chr[13'h00a4] = 8'h00;
		r_chr[13'h00a5] = 8'h00;
		r_chr[13'h00a6] = 8'h00;
		r_chr[13'h00a7] = 8'h00;
		r_chr[13'h00a8] = 8'h00;
		r_chr[13'h00a9] = 8'h00;
		r_chr[13'h00aa] = 8'h00;
		r_chr[13'h00ab] = 8'h00;
		r_chr[13'h00ac] = 8'h00;
		r_chr[13'h00ad] = 8'h00;
		r_chr[13'h00ae] = 8'h00;
		r_chr[13'h00af] = 8'h00;
		r_chr[13'h00b0] = 8'h00;
		r_chr[13'h00b1] = 8'h00;
		r_chr[13'h00b2] = 8'h00;
		r_chr[13'h00b3] = 8'h00;
		r_chr[13'h00b4] = 8'h00;
		r_chr[13'h00b5] = 8'h00;
		r_chr[13'h00b6] = 8'h00;
		r_chr[13'h00b7] = 8'h00;
		r_chr[13'h00b8] = 8'h00;
		r_chr[13'h00b9] = 8'h00;
		r_chr[13'h00ba] = 8'h00;
		r_chr[13'h00bb] = 8'h00;
		r_chr[13'h00bc] = 8'h00;
		r_chr[13'h00bd] = 8'h00;
		r_chr[13'h00be] = 8'h00;
		r_chr[13'h00bf] = 8'h00;
		r_chr[13'h00c0] = 8'h00;
		r_chr[13'h00c1] = 8'h00;
		r_chr[13'h00c2] = 8'h00;
		r_chr[13'h00c3] = 8'h00;
		r_chr[13'h00c4] = 8'h00;
		r_chr[13'h00c5] = 8'h00;
		r_chr[13'h00c6] = 8'h00;
		r_chr[13'h00c7] = 8'h00;
		r_chr[13'h00c8] = 8'h00;
		r_chr[13'h00c9] = 8'h00;
		r_chr[13'h00ca] = 8'h00;
		r_chr[13'h00cb] = 8'h00;
		r_chr[13'h00cc] = 8'h00;
		r_chr[13'h00cd] = 8'h00;
		r_chr[13'h00ce] = 8'h00;
		r_chr[13'h00cf] = 8'h00;
		r_chr[13'h00d0] = 8'h00;
		r_chr[13'h00d1] = 8'h00;
		r_chr[13'h00d2] = 8'h00;
		r_chr[13'h00d3] = 8'h00;
		r_chr[13'h00d4] = 8'h00;
		r_chr[13'h00d5] = 8'h00;
		r_chr[13'h00d6] = 8'h00;
		r_chr[13'h00d7] = 8'h00;
		r_chr[13'h00d8] = 8'h00;
		r_chr[13'h00d9] = 8'h00;
		r_chr[13'h00da] = 8'h00;
		r_chr[13'h00db] = 8'h00;
		r_chr[13'h00dc] = 8'h00;
		r_chr[13'h00dd] = 8'h00;
		r_chr[13'h00de] = 8'h00;
		r_chr[13'h00df] = 8'h00;
		r_chr[13'h00e0] = 8'h00;
		r_chr[13'h00e1] = 8'h00;
		r_chr[13'h00e2] = 8'h00;
		r_chr[13'h00e3] = 8'h00;
		r_chr[13'h00e4] = 8'h00;
		r_chr[13'h00e5] = 8'h00;
		r_chr[13'h00e6] = 8'h00;
		r_chr[13'h00e7] = 8'h00;
		r_chr[13'h00e8] = 8'h00;
		r_chr[13'h00e9] = 8'h00;
		r_chr[13'h00ea] = 8'h00;
		r_chr[13'h00eb] = 8'h00;
		r_chr[13'h00ec] = 8'h00;
		r_chr[13'h00ed] = 8'h00;
		r_chr[13'h00ee] = 8'h00;
		r_chr[13'h00ef] = 8'h00;
		r_chr[13'h00f0] = 8'h00;
		r_chr[13'h00f1] = 8'h00;
		r_chr[13'h00f2] = 8'h00;
		r_chr[13'h00f3] = 8'h00;
		r_chr[13'h00f4] = 8'h00;
		r_chr[13'h00f5] = 8'h00;
		r_chr[13'h00f6] = 8'h00;
		r_chr[13'h00f7] = 8'h00;
		r_chr[13'h00f8] = 8'h00;
		r_chr[13'h00f9] = 8'h00;
		r_chr[13'h00fa] = 8'h00;
		r_chr[13'h00fb] = 8'h00;
		r_chr[13'h00fc] = 8'h00;
		r_chr[13'h00fd] = 8'h00;
		r_chr[13'h00fe] = 8'h00;
		r_chr[13'h00ff] = 8'h00;
		r_chr[13'h0100] = 8'h00;
		r_chr[13'h0101] = 8'h00;
		r_chr[13'h0102] = 8'h00;
		r_chr[13'h0103] = 8'h00;
		r_chr[13'h0104] = 8'h00;
		r_chr[13'h0105] = 8'h00;
		r_chr[13'h0106] = 8'h00;
		r_chr[13'h0107] = 8'h00;
		r_chr[13'h0108] = 8'h00;
		r_chr[13'h0109] = 8'h00;
		r_chr[13'h010a] = 8'h00;
		r_chr[13'h010b] = 8'h00;
		r_chr[13'h010c] = 8'h00;
		r_chr[13'h010d] = 8'h00;
		r_chr[13'h010e] = 8'h00;
		r_chr[13'h010f] = 8'h00;
		r_chr[13'h0110] = 8'h00;
		r_chr[13'h0111] = 8'h00;
		r_chr[13'h0112] = 8'h00;
		r_chr[13'h0113] = 8'h00;
		r_chr[13'h0114] = 8'h00;
		r_chr[13'h0115] = 8'h00;
		r_chr[13'h0116] = 8'h00;
		r_chr[13'h0117] = 8'h00;
		r_chr[13'h0118] = 8'h00;
		r_chr[13'h0119] = 8'h00;
		r_chr[13'h011a] = 8'h00;
		r_chr[13'h011b] = 8'h00;
		r_chr[13'h011c] = 8'h00;
		r_chr[13'h011d] = 8'h00;
		r_chr[13'h011e] = 8'h00;
		r_chr[13'h011f] = 8'h00;
		r_chr[13'h0120] = 8'h00;
		r_chr[13'h0121] = 8'h00;
		r_chr[13'h0122] = 8'h00;
		r_chr[13'h0123] = 8'h00;
		r_chr[13'h0124] = 8'h00;
		r_chr[13'h0125] = 8'h00;
		r_chr[13'h0126] = 8'h00;
		r_chr[13'h0127] = 8'h00;
		r_chr[13'h0128] = 8'h00;
		r_chr[13'h0129] = 8'h00;
		r_chr[13'h012a] = 8'h00;
		r_chr[13'h012b] = 8'h00;
		r_chr[13'h012c] = 8'h00;
		r_chr[13'h012d] = 8'h00;
		r_chr[13'h012e] = 8'h00;
		r_chr[13'h012f] = 8'h00;
		r_chr[13'h0130] = 8'h00;
		r_chr[13'h0131] = 8'h00;
		r_chr[13'h0132] = 8'h00;
		r_chr[13'h0133] = 8'h00;
		r_chr[13'h0134] = 8'h00;
		r_chr[13'h0135] = 8'h00;
		r_chr[13'h0136] = 8'h00;
		r_chr[13'h0137] = 8'h00;
		r_chr[13'h0138] = 8'h00;
		r_chr[13'h0139] = 8'h00;
		r_chr[13'h013a] = 8'h00;
		r_chr[13'h013b] = 8'h00;
		r_chr[13'h013c] = 8'h00;
		r_chr[13'h013d] = 8'h00;
		r_chr[13'h013e] = 8'h00;
		r_chr[13'h013f] = 8'h00;
		r_chr[13'h0140] = 8'h00;
		r_chr[13'h0141] = 8'h00;
		r_chr[13'h0142] = 8'h00;
		r_chr[13'h0143] = 8'h00;
		r_chr[13'h0144] = 8'h00;
		r_chr[13'h0145] = 8'h00;
		r_chr[13'h0146] = 8'h00;
		r_chr[13'h0147] = 8'h00;
		r_chr[13'h0148] = 8'h00;
		r_chr[13'h0149] = 8'h00;
		r_chr[13'h014a] = 8'h00;
		r_chr[13'h014b] = 8'h00;
		r_chr[13'h014c] = 8'h00;
		r_chr[13'h014d] = 8'h00;
		r_chr[13'h014e] = 8'h00;
		r_chr[13'h014f] = 8'h00;
		r_chr[13'h0150] = 8'h00;
		r_chr[13'h0151] = 8'h00;
		r_chr[13'h0152] = 8'h00;
		r_chr[13'h0153] = 8'h00;
		r_chr[13'h0154] = 8'h00;
		r_chr[13'h0155] = 8'h00;
		r_chr[13'h0156] = 8'h00;
		r_chr[13'h0157] = 8'h00;
		r_chr[13'h0158] = 8'h00;
		r_chr[13'h0159] = 8'h00;
		r_chr[13'h015a] = 8'h00;
		r_chr[13'h015b] = 8'h00;
		r_chr[13'h015c] = 8'h00;
		r_chr[13'h015d] = 8'h00;
		r_chr[13'h015e] = 8'h00;
		r_chr[13'h015f] = 8'h00;
		r_chr[13'h0160] = 8'h00;
		r_chr[13'h0161] = 8'h00;
		r_chr[13'h0162] = 8'h00;
		r_chr[13'h0163] = 8'h00;
		r_chr[13'h0164] = 8'h00;
		r_chr[13'h0165] = 8'h00;
		r_chr[13'h0166] = 8'h00;
		r_chr[13'h0167] = 8'h00;
		r_chr[13'h0168] = 8'h00;
		r_chr[13'h0169] = 8'h00;
		r_chr[13'h016a] = 8'h00;
		r_chr[13'h016b] = 8'h00;
		r_chr[13'h016c] = 8'h00;
		r_chr[13'h016d] = 8'h00;
		r_chr[13'h016e] = 8'h00;
		r_chr[13'h016f] = 8'h00;
		r_chr[13'h0170] = 8'h00;
		r_chr[13'h0171] = 8'h00;
		r_chr[13'h0172] = 8'h00;
		r_chr[13'h0173] = 8'h00;
		r_chr[13'h0174] = 8'h00;
		r_chr[13'h0175] = 8'h00;
		r_chr[13'h0176] = 8'h00;
		r_chr[13'h0177] = 8'h00;
		r_chr[13'h0178] = 8'h00;
		r_chr[13'h0179] = 8'h00;
		r_chr[13'h017a] = 8'h00;
		r_chr[13'h017b] = 8'h00;
		r_chr[13'h017c] = 8'h00;
		r_chr[13'h017d] = 8'h00;
		r_chr[13'h017e] = 8'h00;
		r_chr[13'h017f] = 8'h00;
		r_chr[13'h0180] = 8'h00;
		r_chr[13'h0181] = 8'h00;
		r_chr[13'h0182] = 8'h00;
		r_chr[13'h0183] = 8'h00;
		r_chr[13'h0184] = 8'h00;
		r_chr[13'h0185] = 8'h00;
		r_chr[13'h0186] = 8'h00;
		r_chr[13'h0187] = 8'h00;
		r_chr[13'h0188] = 8'h00;
		r_chr[13'h0189] = 8'h00;
		r_chr[13'h018a] = 8'h00;
		r_chr[13'h018b] = 8'h00;
		r_chr[13'h018c] = 8'h00;
		r_chr[13'h018d] = 8'h00;
		r_chr[13'h018e] = 8'h00;
		r_chr[13'h018f] = 8'h00;
		r_chr[13'h0190] = 8'h00;
		r_chr[13'h0191] = 8'h00;
		r_chr[13'h0192] = 8'h00;
		r_chr[13'h0193] = 8'h00;
		r_chr[13'h0194] = 8'h00;
		r_chr[13'h0195] = 8'h00;
		r_chr[13'h0196] = 8'h00;
		r_chr[13'h0197] = 8'h00;
		r_chr[13'h0198] = 8'h00;
		r_chr[13'h0199] = 8'h00;
		r_chr[13'h019a] = 8'h00;
		r_chr[13'h019b] = 8'h00;
		r_chr[13'h019c] = 8'h00;
		r_chr[13'h019d] = 8'h00;
		r_chr[13'h019e] = 8'h00;
		r_chr[13'h019f] = 8'h00;
		r_chr[13'h01a0] = 8'h00;
		r_chr[13'h01a1] = 8'h00;
		r_chr[13'h01a2] = 8'h00;
		r_chr[13'h01a3] = 8'h00;
		r_chr[13'h01a4] = 8'h00;
		r_chr[13'h01a5] = 8'h00;
		r_chr[13'h01a6] = 8'h00;
		r_chr[13'h01a7] = 8'h00;
		r_chr[13'h01a8] = 8'h00;
		r_chr[13'h01a9] = 8'h00;
		r_chr[13'h01aa] = 8'h00;
		r_chr[13'h01ab] = 8'h00;
		r_chr[13'h01ac] = 8'h00;
		r_chr[13'h01ad] = 8'h00;
		r_chr[13'h01ae] = 8'h00;
		r_chr[13'h01af] = 8'h00;
		r_chr[13'h01b0] = 8'h00;
		r_chr[13'h01b1] = 8'h00;
		r_chr[13'h01b2] = 8'h00;
		r_chr[13'h01b3] = 8'h00;
		r_chr[13'h01b4] = 8'h00;
		r_chr[13'h01b5] = 8'h00;
		r_chr[13'h01b6] = 8'h00;
		r_chr[13'h01b7] = 8'h00;
		r_chr[13'h01b8] = 8'h00;
		r_chr[13'h01b9] = 8'h00;
		r_chr[13'h01ba] = 8'h00;
		r_chr[13'h01bb] = 8'h00;
		r_chr[13'h01bc] = 8'h00;
		r_chr[13'h01bd] = 8'h00;
		r_chr[13'h01be] = 8'h00;
		r_chr[13'h01bf] = 8'h00;
		r_chr[13'h01c0] = 8'h00;
		r_chr[13'h01c1] = 8'h00;
		r_chr[13'h01c2] = 8'h00;
		r_chr[13'h01c3] = 8'h00;
		r_chr[13'h01c4] = 8'h00;
		r_chr[13'h01c5] = 8'h00;
		r_chr[13'h01c6] = 8'h00;
		r_chr[13'h01c7] = 8'h00;
		r_chr[13'h01c8] = 8'h00;
		r_chr[13'h01c9] = 8'h00;
		r_chr[13'h01ca] = 8'h00;
		r_chr[13'h01cb] = 8'h00;
		r_chr[13'h01cc] = 8'h00;
		r_chr[13'h01cd] = 8'h00;
		r_chr[13'h01ce] = 8'h00;
		r_chr[13'h01cf] = 8'h00;
		r_chr[13'h01d0] = 8'h00;
		r_chr[13'h01d1] = 8'h00;
		r_chr[13'h01d2] = 8'h00;
		r_chr[13'h01d3] = 8'h00;
		r_chr[13'h01d4] = 8'h00;
		r_chr[13'h01d5] = 8'h00;
		r_chr[13'h01d6] = 8'h00;
		r_chr[13'h01d7] = 8'h00;
		r_chr[13'h01d8] = 8'h00;
		r_chr[13'h01d9] = 8'h00;
		r_chr[13'h01da] = 8'h00;
		r_chr[13'h01db] = 8'h00;
		r_chr[13'h01dc] = 8'h00;
		r_chr[13'h01dd] = 8'h00;
		r_chr[13'h01de] = 8'h00;
		r_chr[13'h01df] = 8'h00;
		r_chr[13'h01e0] = 8'h00;
		r_chr[13'h01e1] = 8'h00;
		r_chr[13'h01e2] = 8'h00;
		r_chr[13'h01e3] = 8'h00;
		r_chr[13'h01e4] = 8'h00;
		r_chr[13'h01e5] = 8'h00;
		r_chr[13'h01e6] = 8'h00;
		r_chr[13'h01e7] = 8'h00;
		r_chr[13'h01e8] = 8'h00;
		r_chr[13'h01e9] = 8'h00;
		r_chr[13'h01ea] = 8'h00;
		r_chr[13'h01eb] = 8'h00;
		r_chr[13'h01ec] = 8'h00;
		r_chr[13'h01ed] = 8'h00;
		r_chr[13'h01ee] = 8'h00;
		r_chr[13'h01ef] = 8'h00;
		r_chr[13'h01f0] = 8'h00;
		r_chr[13'h01f1] = 8'h00;
		r_chr[13'h01f2] = 8'h00;
		r_chr[13'h01f3] = 8'h00;
		r_chr[13'h01f4] = 8'h00;
		r_chr[13'h01f5] = 8'h00;
		r_chr[13'h01f6] = 8'h00;
		r_chr[13'h01f7] = 8'h00;
		r_chr[13'h01f8] = 8'h00;
		r_chr[13'h01f9] = 8'h00;
		r_chr[13'h01fa] = 8'h00;
		r_chr[13'h01fb] = 8'h00;
		r_chr[13'h01fc] = 8'h00;
		r_chr[13'h01fd] = 8'h00;
		r_chr[13'h01fe] = 8'h00;
		r_chr[13'h01ff] = 8'h00;
		r_chr[13'h0200] = 8'h00;
		r_chr[13'h0201] = 8'h00;
		r_chr[13'h0202] = 8'h00;
		r_chr[13'h0203] = 8'h00;
		r_chr[13'h0204] = 8'h00;
		r_chr[13'h0205] = 8'h00;
		r_chr[13'h0206] = 8'h00;
		r_chr[13'h0207] = 8'h00;
		r_chr[13'h0208] = 8'h00;
		r_chr[13'h0209] = 8'h00;
		r_chr[13'h020a] = 8'h00;
		r_chr[13'h020b] = 8'h00;
		r_chr[13'h020c] = 8'h00;
		r_chr[13'h020d] = 8'h00;
		r_chr[13'h020e] = 8'h00;
		r_chr[13'h020f] = 8'h00;
		r_chr[13'h0210] = 8'h00;
		r_chr[13'h0211] = 8'h00;
		r_chr[13'h0212] = 8'h00;
		r_chr[13'h0213] = 8'h00;
		r_chr[13'h0214] = 8'h00;
		r_chr[13'h0215] = 8'h00;
		r_chr[13'h0216] = 8'h00;
		r_chr[13'h0217] = 8'h00;
		r_chr[13'h0218] = 8'h00;
		r_chr[13'h0219] = 8'h00;
		r_chr[13'h021a] = 8'h00;
		r_chr[13'h021b] = 8'h00;
		r_chr[13'h021c] = 8'h00;
		r_chr[13'h021d] = 8'h00;
		r_chr[13'h021e] = 8'h00;
		r_chr[13'h021f] = 8'h00;
		r_chr[13'h0220] = 8'h00;
		r_chr[13'h0221] = 8'h00;
		r_chr[13'h0222] = 8'h00;
		r_chr[13'h0223] = 8'h00;
		r_chr[13'h0224] = 8'h00;
		r_chr[13'h0225] = 8'h00;
		r_chr[13'h0226] = 8'h00;
		r_chr[13'h0227] = 8'h00;
		r_chr[13'h0228] = 8'h00;
		r_chr[13'h0229] = 8'h00;
		r_chr[13'h022a] = 8'h00;
		r_chr[13'h022b] = 8'h00;
		r_chr[13'h022c] = 8'h00;
		r_chr[13'h022d] = 8'h00;
		r_chr[13'h022e] = 8'h00;
		r_chr[13'h022f] = 8'h00;
		r_chr[13'h0230] = 8'h00;
		r_chr[13'h0231] = 8'h00;
		r_chr[13'h0232] = 8'h00;
		r_chr[13'h0233] = 8'h00;
		r_chr[13'h0234] = 8'h00;
		r_chr[13'h0235] = 8'h00;
		r_chr[13'h0236] = 8'h00;
		r_chr[13'h0237] = 8'h00;
		r_chr[13'h0238] = 8'h00;
		r_chr[13'h0239] = 8'h00;
		r_chr[13'h023a] = 8'h00;
		r_chr[13'h023b] = 8'h00;
		r_chr[13'h023c] = 8'h00;
		r_chr[13'h023d] = 8'h00;
		r_chr[13'h023e] = 8'h00;
		r_chr[13'h023f] = 8'h00;
		r_chr[13'h0240] = 8'h00;
		r_chr[13'h0241] = 8'h00;
		r_chr[13'h0242] = 8'h00;
		r_chr[13'h0243] = 8'h00;
		r_chr[13'h0244] = 8'h00;
		r_chr[13'h0245] = 8'h00;
		r_chr[13'h0246] = 8'h00;
		r_chr[13'h0247] = 8'h00;
		r_chr[13'h0248] = 8'h00;
		r_chr[13'h0249] = 8'h00;
		r_chr[13'h024a] = 8'h00;
		r_chr[13'h024b] = 8'h00;
		r_chr[13'h024c] = 8'h00;
		r_chr[13'h024d] = 8'h00;
		r_chr[13'h024e] = 8'h00;
		r_chr[13'h024f] = 8'h00;
		r_chr[13'h0250] = 8'h00;
		r_chr[13'h0251] = 8'h00;
		r_chr[13'h0252] = 8'h00;
		r_chr[13'h0253] = 8'h00;
		r_chr[13'h0254] = 8'h00;
		r_chr[13'h0255] = 8'h00;
		r_chr[13'h0256] = 8'h00;
		r_chr[13'h0257] = 8'h00;
		r_chr[13'h0258] = 8'h00;
		r_chr[13'h0259] = 8'h00;
		r_chr[13'h025a] = 8'h00;
		r_chr[13'h025b] = 8'h00;
		r_chr[13'h025c] = 8'h00;
		r_chr[13'h025d] = 8'h00;
		r_chr[13'h025e] = 8'h00;
		r_chr[13'h025f] = 8'h00;
		r_chr[13'h0260] = 8'h00;
		r_chr[13'h0261] = 8'h00;
		r_chr[13'h0262] = 8'h00;
		r_chr[13'h0263] = 8'h00;
		r_chr[13'h0264] = 8'h00;
		r_chr[13'h0265] = 8'h00;
		r_chr[13'h0266] = 8'h00;
		r_chr[13'h0267] = 8'h00;
		r_chr[13'h0268] = 8'h00;
		r_chr[13'h0269] = 8'h00;
		r_chr[13'h026a] = 8'h00;
		r_chr[13'h026b] = 8'h00;
		r_chr[13'h026c] = 8'h00;
		r_chr[13'h026d] = 8'h00;
		r_chr[13'h026e] = 8'h00;
		r_chr[13'h026f] = 8'h00;
		r_chr[13'h0270] = 8'h00;
		r_chr[13'h0271] = 8'h00;
		r_chr[13'h0272] = 8'h00;
		r_chr[13'h0273] = 8'h00;
		r_chr[13'h0274] = 8'h00;
		r_chr[13'h0275] = 8'h00;
		r_chr[13'h0276] = 8'h00;
		r_chr[13'h0277] = 8'h00;
		r_chr[13'h0278] = 8'h00;
		r_chr[13'h0279] = 8'h00;
		r_chr[13'h027a] = 8'h00;
		r_chr[13'h027b] = 8'h00;
		r_chr[13'h027c] = 8'h00;
		r_chr[13'h027d] = 8'h00;
		r_chr[13'h027e] = 8'h00;
		r_chr[13'h027f] = 8'h00;
		r_chr[13'h0280] = 8'h00;
		r_chr[13'h0281] = 8'h00;
		r_chr[13'h0282] = 8'h00;
		r_chr[13'h0283] = 8'h00;
		r_chr[13'h0284] = 8'h00;
		r_chr[13'h0285] = 8'h00;
		r_chr[13'h0286] = 8'h00;
		r_chr[13'h0287] = 8'h00;
		r_chr[13'h0288] = 8'h00;
		r_chr[13'h0289] = 8'h00;
		r_chr[13'h028a] = 8'h00;
		r_chr[13'h028b] = 8'h00;
		r_chr[13'h028c] = 8'h00;
		r_chr[13'h028d] = 8'h00;
		r_chr[13'h028e] = 8'h00;
		r_chr[13'h028f] = 8'h00;
		r_chr[13'h0290] = 8'h00;
		r_chr[13'h0291] = 8'h00;
		r_chr[13'h0292] = 8'h00;
		r_chr[13'h0293] = 8'h00;
		r_chr[13'h0294] = 8'h00;
		r_chr[13'h0295] = 8'h00;
		r_chr[13'h0296] = 8'h00;
		r_chr[13'h0297] = 8'h00;
		r_chr[13'h0298] = 8'h00;
		r_chr[13'h0299] = 8'h00;
		r_chr[13'h029a] = 8'h00;
		r_chr[13'h029b] = 8'h00;
		r_chr[13'h029c] = 8'h00;
		r_chr[13'h029d] = 8'h00;
		r_chr[13'h029e] = 8'h00;
		r_chr[13'h029f] = 8'h00;
		r_chr[13'h02a0] = 8'h00;
		r_chr[13'h02a1] = 8'h00;
		r_chr[13'h02a2] = 8'h00;
		r_chr[13'h02a3] = 8'h00;
		r_chr[13'h02a4] = 8'h00;
		r_chr[13'h02a5] = 8'h00;
		r_chr[13'h02a6] = 8'h00;
		r_chr[13'h02a7] = 8'h00;
		r_chr[13'h02a8] = 8'h00;
		r_chr[13'h02a9] = 8'h00;
		r_chr[13'h02aa] = 8'h00;
		r_chr[13'h02ab] = 8'h00;
		r_chr[13'h02ac] = 8'h00;
		r_chr[13'h02ad] = 8'h00;
		r_chr[13'h02ae] = 8'h00;
		r_chr[13'h02af] = 8'h00;
		r_chr[13'h02b0] = 8'h00;
		r_chr[13'h02b1] = 8'h00;
		r_chr[13'h02b2] = 8'h00;
		r_chr[13'h02b3] = 8'h00;
		r_chr[13'h02b4] = 8'h00;
		r_chr[13'h02b5] = 8'h00;
		r_chr[13'h02b6] = 8'h00;
		r_chr[13'h02b7] = 8'h00;
		r_chr[13'h02b8] = 8'h00;
		r_chr[13'h02b9] = 8'h00;
		r_chr[13'h02ba] = 8'h00;
		r_chr[13'h02bb] = 8'h00;
		r_chr[13'h02bc] = 8'h00;
		r_chr[13'h02bd] = 8'h00;
		r_chr[13'h02be] = 8'h00;
		r_chr[13'h02bf] = 8'h00;
		r_chr[13'h02c0] = 8'h00;
		r_chr[13'h02c1] = 8'h00;
		r_chr[13'h02c2] = 8'h00;
		r_chr[13'h02c3] = 8'h00;
		r_chr[13'h02c4] = 8'h00;
		r_chr[13'h02c5] = 8'h00;
		r_chr[13'h02c6] = 8'h00;
		r_chr[13'h02c7] = 8'h00;
		r_chr[13'h02c8] = 8'h00;
		r_chr[13'h02c9] = 8'h00;
		r_chr[13'h02ca] = 8'h00;
		r_chr[13'h02cb] = 8'h00;
		r_chr[13'h02cc] = 8'h00;
		r_chr[13'h02cd] = 8'h00;
		r_chr[13'h02ce] = 8'h00;
		r_chr[13'h02cf] = 8'h00;
		r_chr[13'h02d0] = 8'h00;
		r_chr[13'h02d1] = 8'h00;
		r_chr[13'h02d2] = 8'h00;
		r_chr[13'h02d3] = 8'h00;
		r_chr[13'h02d4] = 8'h00;
		r_chr[13'h02d5] = 8'h00;
		r_chr[13'h02d6] = 8'h00;
		r_chr[13'h02d7] = 8'h00;
		r_chr[13'h02d8] = 8'h00;
		r_chr[13'h02d9] = 8'h00;
		r_chr[13'h02da] = 8'h00;
		r_chr[13'h02db] = 8'h00;
		r_chr[13'h02dc] = 8'h00;
		r_chr[13'h02dd] = 8'h00;
		r_chr[13'h02de] = 8'h00;
		r_chr[13'h02df] = 8'h00;
		r_chr[13'h02e0] = 8'h00;
		r_chr[13'h02e1] = 8'h00;
		r_chr[13'h02e2] = 8'h00;
		r_chr[13'h02e3] = 8'h00;
		r_chr[13'h02e4] = 8'h00;
		r_chr[13'h02e5] = 8'h00;
		r_chr[13'h02e6] = 8'h00;
		r_chr[13'h02e7] = 8'h00;
		r_chr[13'h02e8] = 8'h00;
		r_chr[13'h02e9] = 8'h00;
		r_chr[13'h02ea] = 8'h00;
		r_chr[13'h02eb] = 8'h00;
		r_chr[13'h02ec] = 8'h00;
		r_chr[13'h02ed] = 8'h00;
		r_chr[13'h02ee] = 8'h00;
		r_chr[13'h02ef] = 8'h00;
		r_chr[13'h02f0] = 8'h00;
		r_chr[13'h02f1] = 8'h00;
		r_chr[13'h02f2] = 8'h00;
		r_chr[13'h02f3] = 8'h00;
		r_chr[13'h02f4] = 8'h00;
		r_chr[13'h02f5] = 8'h00;
		r_chr[13'h02f6] = 8'h00;
		r_chr[13'h02f7] = 8'h00;
		r_chr[13'h02f8] = 8'h00;
		r_chr[13'h02f9] = 8'h00;
		r_chr[13'h02fa] = 8'h00;
		r_chr[13'h02fb] = 8'h00;
		r_chr[13'h02fc] = 8'h00;
		r_chr[13'h02fd] = 8'h00;
		r_chr[13'h02fe] = 8'h00;
		r_chr[13'h02ff] = 8'h00;
		r_chr[13'h0300] = 8'h00;
		r_chr[13'h0301] = 8'h00;
		r_chr[13'h0302] = 8'h00;
		r_chr[13'h0303] = 8'h00;
		r_chr[13'h0304] = 8'h00;
		r_chr[13'h0305] = 8'h00;
		r_chr[13'h0306] = 8'h00;
		r_chr[13'h0307] = 8'h00;
		r_chr[13'h0308] = 8'h00;
		r_chr[13'h0309] = 8'h00;
		r_chr[13'h030a] = 8'h00;
		r_chr[13'h030b] = 8'h00;
		r_chr[13'h030c] = 8'h00;
		r_chr[13'h030d] = 8'h00;
		r_chr[13'h030e] = 8'h00;
		r_chr[13'h030f] = 8'h00;
		r_chr[13'h0310] = 8'h00;
		r_chr[13'h0311] = 8'h00;
		r_chr[13'h0312] = 8'h00;
		r_chr[13'h0313] = 8'h00;
		r_chr[13'h0314] = 8'h00;
		r_chr[13'h0315] = 8'h00;
		r_chr[13'h0316] = 8'h00;
		r_chr[13'h0317] = 8'h00;
		r_chr[13'h0318] = 8'h00;
		r_chr[13'h0319] = 8'h00;
		r_chr[13'h031a] = 8'h00;
		r_chr[13'h031b] = 8'h00;
		r_chr[13'h031c] = 8'h00;
		r_chr[13'h031d] = 8'h00;
		r_chr[13'h031e] = 8'h00;
		r_chr[13'h031f] = 8'h00;
		r_chr[13'h0320] = 8'h00;
		r_chr[13'h0321] = 8'h00;
		r_chr[13'h0322] = 8'h00;
		r_chr[13'h0323] = 8'h00;
		r_chr[13'h0324] = 8'h00;
		r_chr[13'h0325] = 8'h00;
		r_chr[13'h0326] = 8'h00;
		r_chr[13'h0327] = 8'h00;
		r_chr[13'h0328] = 8'h00;
		r_chr[13'h0329] = 8'h00;
		r_chr[13'h032a] = 8'h00;
		r_chr[13'h032b] = 8'h00;
		r_chr[13'h032c] = 8'h00;
		r_chr[13'h032d] = 8'h00;
		r_chr[13'h032e] = 8'h00;
		r_chr[13'h032f] = 8'h00;
		r_chr[13'h0330] = 8'h00;
		r_chr[13'h0331] = 8'h00;
		r_chr[13'h0332] = 8'h00;
		r_chr[13'h0333] = 8'h00;
		r_chr[13'h0334] = 8'h00;
		r_chr[13'h0335] = 8'h00;
		r_chr[13'h0336] = 8'h00;
		r_chr[13'h0337] = 8'h00;
		r_chr[13'h0338] = 8'h00;
		r_chr[13'h0339] = 8'h00;
		r_chr[13'h033a] = 8'h00;
		r_chr[13'h033b] = 8'h00;
		r_chr[13'h033c] = 8'h00;
		r_chr[13'h033d] = 8'h00;
		r_chr[13'h033e] = 8'h00;
		r_chr[13'h033f] = 8'h00;
		r_chr[13'h0340] = 8'h00;
		r_chr[13'h0341] = 8'h00;
		r_chr[13'h0342] = 8'h00;
		r_chr[13'h0343] = 8'h00;
		r_chr[13'h0344] = 8'h00;
		r_chr[13'h0345] = 8'h00;
		r_chr[13'h0346] = 8'h00;
		r_chr[13'h0347] = 8'h00;
		r_chr[13'h0348] = 8'h00;
		r_chr[13'h0349] = 8'h00;
		r_chr[13'h034a] = 8'h00;
		r_chr[13'h034b] = 8'h00;
		r_chr[13'h034c] = 8'h00;
		r_chr[13'h034d] = 8'h00;
		r_chr[13'h034e] = 8'h00;
		r_chr[13'h034f] = 8'h00;
		r_chr[13'h0350] = 8'h00;
		r_chr[13'h0351] = 8'h00;
		r_chr[13'h0352] = 8'h00;
		r_chr[13'h0353] = 8'h00;
		r_chr[13'h0354] = 8'h00;
		r_chr[13'h0355] = 8'h00;
		r_chr[13'h0356] = 8'h00;
		r_chr[13'h0357] = 8'h00;
		r_chr[13'h0358] = 8'h00;
		r_chr[13'h0359] = 8'h00;
		r_chr[13'h035a] = 8'h00;
		r_chr[13'h035b] = 8'h00;
		r_chr[13'h035c] = 8'h00;
		r_chr[13'h035d] = 8'h00;
		r_chr[13'h035e] = 8'h00;
		r_chr[13'h035f] = 8'h00;
		r_chr[13'h0360] = 8'h00;
		r_chr[13'h0361] = 8'h00;
		r_chr[13'h0362] = 8'h00;
		r_chr[13'h0363] = 8'h00;
		r_chr[13'h0364] = 8'h00;
		r_chr[13'h0365] = 8'h00;
		r_chr[13'h0366] = 8'h00;
		r_chr[13'h0367] = 8'h00;
		r_chr[13'h0368] = 8'h00;
		r_chr[13'h0369] = 8'h00;
		r_chr[13'h036a] = 8'h00;
		r_chr[13'h036b] = 8'h00;
		r_chr[13'h036c] = 8'h00;
		r_chr[13'h036d] = 8'h00;
		r_chr[13'h036e] = 8'h00;
		r_chr[13'h036f] = 8'h00;
		r_chr[13'h0370] = 8'h00;
		r_chr[13'h0371] = 8'h00;
		r_chr[13'h0372] = 8'h00;
		r_chr[13'h0373] = 8'h00;
		r_chr[13'h0374] = 8'h00;
		r_chr[13'h0375] = 8'h00;
		r_chr[13'h0376] = 8'h00;
		r_chr[13'h0377] = 8'h00;
		r_chr[13'h0378] = 8'h00;
		r_chr[13'h0379] = 8'h00;
		r_chr[13'h037a] = 8'h00;
		r_chr[13'h037b] = 8'h00;
		r_chr[13'h037c] = 8'h00;
		r_chr[13'h037d] = 8'h00;
		r_chr[13'h037e] = 8'h00;
		r_chr[13'h037f] = 8'h00;
		r_chr[13'h0380] = 8'h00;
		r_chr[13'h0381] = 8'h00;
		r_chr[13'h0382] = 8'h00;
		r_chr[13'h0383] = 8'h00;
		r_chr[13'h0384] = 8'h00;
		r_chr[13'h0385] = 8'h00;
		r_chr[13'h0386] = 8'h00;
		r_chr[13'h0387] = 8'h00;
		r_chr[13'h0388] = 8'h00;
		r_chr[13'h0389] = 8'h00;
		r_chr[13'h038a] = 8'h00;
		r_chr[13'h038b] = 8'h00;
		r_chr[13'h038c] = 8'h00;
		r_chr[13'h038d] = 8'h00;
		r_chr[13'h038e] = 8'h00;
		r_chr[13'h038f] = 8'h00;
		r_chr[13'h0390] = 8'h00;
		r_chr[13'h0391] = 8'h00;
		r_chr[13'h0392] = 8'h00;
		r_chr[13'h0393] = 8'h00;
		r_chr[13'h0394] = 8'h00;
		r_chr[13'h0395] = 8'h00;
		r_chr[13'h0396] = 8'h00;
		r_chr[13'h0397] = 8'h00;
		r_chr[13'h0398] = 8'h00;
		r_chr[13'h0399] = 8'h00;
		r_chr[13'h039a] = 8'h00;
		r_chr[13'h039b] = 8'h00;
		r_chr[13'h039c] = 8'h00;
		r_chr[13'h039d] = 8'h00;
		r_chr[13'h039e] = 8'h00;
		r_chr[13'h039f] = 8'h00;
		r_chr[13'h03a0] = 8'h00;
		r_chr[13'h03a1] = 8'h00;
		r_chr[13'h03a2] = 8'h00;
		r_chr[13'h03a3] = 8'h00;
		r_chr[13'h03a4] = 8'h00;
		r_chr[13'h03a5] = 8'h00;
		r_chr[13'h03a6] = 8'h00;
		r_chr[13'h03a7] = 8'h00;
		r_chr[13'h03a8] = 8'h00;
		r_chr[13'h03a9] = 8'h00;
		r_chr[13'h03aa] = 8'h00;
		r_chr[13'h03ab] = 8'h00;
		r_chr[13'h03ac] = 8'h00;
		r_chr[13'h03ad] = 8'h00;
		r_chr[13'h03ae] = 8'h00;
		r_chr[13'h03af] = 8'h00;
		r_chr[13'h03b0] = 8'h00;
		r_chr[13'h03b1] = 8'h00;
		r_chr[13'h03b2] = 8'h00;
		r_chr[13'h03b3] = 8'h00;
		r_chr[13'h03b4] = 8'h00;
		r_chr[13'h03b5] = 8'h00;
		r_chr[13'h03b6] = 8'h00;
		r_chr[13'h03b7] = 8'h00;
		r_chr[13'h03b8] = 8'h00;
		r_chr[13'h03b9] = 8'h00;
		r_chr[13'h03ba] = 8'h00;
		r_chr[13'h03bb] = 8'h00;
		r_chr[13'h03bc] = 8'h00;
		r_chr[13'h03bd] = 8'h00;
		r_chr[13'h03be] = 8'h00;
		r_chr[13'h03bf] = 8'h00;
		r_chr[13'h03c0] = 8'h00;
		r_chr[13'h03c1] = 8'h00;
		r_chr[13'h03c2] = 8'h00;
		r_chr[13'h03c3] = 8'h00;
		r_chr[13'h03c4] = 8'h00;
		r_chr[13'h03c5] = 8'h00;
		r_chr[13'h03c6] = 8'h00;
		r_chr[13'h03c7] = 8'h00;
		r_chr[13'h03c8] = 8'h00;
		r_chr[13'h03c9] = 8'h00;
		r_chr[13'h03ca] = 8'h00;
		r_chr[13'h03cb] = 8'h00;
		r_chr[13'h03cc] = 8'h00;
		r_chr[13'h03cd] = 8'h00;
		r_chr[13'h03ce] = 8'h00;
		r_chr[13'h03cf] = 8'h00;
		r_chr[13'h03d0] = 8'h00;
		r_chr[13'h03d1] = 8'h00;
		r_chr[13'h03d2] = 8'h00;
		r_chr[13'h03d3] = 8'h00;
		r_chr[13'h03d4] = 8'h00;
		r_chr[13'h03d5] = 8'h00;
		r_chr[13'h03d6] = 8'h00;
		r_chr[13'h03d7] = 8'h00;
		r_chr[13'h03d8] = 8'h00;
		r_chr[13'h03d9] = 8'h00;
		r_chr[13'h03da] = 8'h00;
		r_chr[13'h03db] = 8'h00;
		r_chr[13'h03dc] = 8'h00;
		r_chr[13'h03dd] = 8'h00;
		r_chr[13'h03de] = 8'h00;
		r_chr[13'h03df] = 8'h00;
		r_chr[13'h03e0] = 8'h00;
		r_chr[13'h03e1] = 8'h00;
		r_chr[13'h03e2] = 8'h00;
		r_chr[13'h03e3] = 8'h00;
		r_chr[13'h03e4] = 8'h00;
		r_chr[13'h03e5] = 8'h00;
		r_chr[13'h03e6] = 8'h00;
		r_chr[13'h03e7] = 8'h00;
		r_chr[13'h03e8] = 8'h00;
		r_chr[13'h03e9] = 8'h00;
		r_chr[13'h03ea] = 8'h00;
		r_chr[13'h03eb] = 8'h00;
		r_chr[13'h03ec] = 8'h00;
		r_chr[13'h03ed] = 8'h00;
		r_chr[13'h03ee] = 8'h00;
		r_chr[13'h03ef] = 8'h00;
		r_chr[13'h03f0] = 8'h00;
		r_chr[13'h03f1] = 8'h00;
		r_chr[13'h03f2] = 8'h00;
		r_chr[13'h03f3] = 8'h00;
		r_chr[13'h03f4] = 8'h00;
		r_chr[13'h03f5] = 8'h00;
		r_chr[13'h03f6] = 8'h00;
		r_chr[13'h03f7] = 8'h00;
		r_chr[13'h03f8] = 8'h00;
		r_chr[13'h03f9] = 8'h00;
		r_chr[13'h03fa] = 8'h00;
		r_chr[13'h03fb] = 8'h00;
		r_chr[13'h03fc] = 8'h00;
		r_chr[13'h03fd] = 8'h00;
		r_chr[13'h03fe] = 8'h00;
		r_chr[13'h03ff] = 8'h00;
		r_chr[13'h0400] = 8'h00;
		r_chr[13'h0401] = 8'h00;
		r_chr[13'h0402] = 8'h00;
		r_chr[13'h0403] = 8'h00;
		r_chr[13'h0404] = 8'h00;
		r_chr[13'h0405] = 8'h00;
		r_chr[13'h0406] = 8'h00;
		r_chr[13'h0407] = 8'h00;
		r_chr[13'h0408] = 8'h00;
		r_chr[13'h0409] = 8'h00;
		r_chr[13'h040a] = 8'h00;
		r_chr[13'h040b] = 8'h00;
		r_chr[13'h040c] = 8'h00;
		r_chr[13'h040d] = 8'h00;
		r_chr[13'h040e] = 8'h00;
		r_chr[13'h040f] = 8'h00;
		r_chr[13'h0410] = 8'h00;
		r_chr[13'h0411] = 8'h00;
		r_chr[13'h0412] = 8'h00;
		r_chr[13'h0413] = 8'h00;
		r_chr[13'h0414] = 8'h00;
		r_chr[13'h0415] = 8'h00;
		r_chr[13'h0416] = 8'h00;
		r_chr[13'h0417] = 8'h00;
		r_chr[13'h0418] = 8'h00;
		r_chr[13'h0419] = 8'h00;
		r_chr[13'h041a] = 8'h00;
		r_chr[13'h041b] = 8'h00;
		r_chr[13'h041c] = 8'h00;
		r_chr[13'h041d] = 8'h00;
		r_chr[13'h041e] = 8'h00;
		r_chr[13'h041f] = 8'h00;
		r_chr[13'h0420] = 8'h00;
		r_chr[13'h0421] = 8'h00;
		r_chr[13'h0422] = 8'h00;
		r_chr[13'h0423] = 8'h00;
		r_chr[13'h0424] = 8'h00;
		r_chr[13'h0425] = 8'h00;
		r_chr[13'h0426] = 8'h00;
		r_chr[13'h0427] = 8'h00;
		r_chr[13'h0428] = 8'h00;
		r_chr[13'h0429] = 8'h00;
		r_chr[13'h042a] = 8'h00;
		r_chr[13'h042b] = 8'h00;
		r_chr[13'h042c] = 8'h00;
		r_chr[13'h042d] = 8'h00;
		r_chr[13'h042e] = 8'h00;
		r_chr[13'h042f] = 8'h00;
		r_chr[13'h0430] = 8'h00;
		r_chr[13'h0431] = 8'h00;
		r_chr[13'h0432] = 8'h00;
		r_chr[13'h0433] = 8'h00;
		r_chr[13'h0434] = 8'h00;
		r_chr[13'h0435] = 8'h00;
		r_chr[13'h0436] = 8'h00;
		r_chr[13'h0437] = 8'h00;
		r_chr[13'h0438] = 8'h00;
		r_chr[13'h0439] = 8'h00;
		r_chr[13'h043a] = 8'h00;
		r_chr[13'h043b] = 8'h00;
		r_chr[13'h043c] = 8'h00;
		r_chr[13'h043d] = 8'h00;
		r_chr[13'h043e] = 8'h00;
		r_chr[13'h043f] = 8'h00;
		r_chr[13'h0440] = 8'h00;
		r_chr[13'h0441] = 8'h00;
		r_chr[13'h0442] = 8'h00;
		r_chr[13'h0443] = 8'h00;
		r_chr[13'h0444] = 8'h00;
		r_chr[13'h0445] = 8'h00;
		r_chr[13'h0446] = 8'h00;
		r_chr[13'h0447] = 8'h00;
		r_chr[13'h0448] = 8'h00;
		r_chr[13'h0449] = 8'h00;
		r_chr[13'h044a] = 8'h00;
		r_chr[13'h044b] = 8'h00;
		r_chr[13'h044c] = 8'h00;
		r_chr[13'h044d] = 8'h00;
		r_chr[13'h044e] = 8'h00;
		r_chr[13'h044f] = 8'h00;
		r_chr[13'h0450] = 8'h00;
		r_chr[13'h0451] = 8'h00;
		r_chr[13'h0452] = 8'h00;
		r_chr[13'h0453] = 8'h00;
		r_chr[13'h0454] = 8'h00;
		r_chr[13'h0455] = 8'h00;
		r_chr[13'h0456] = 8'h00;
		r_chr[13'h0457] = 8'h00;
		r_chr[13'h0458] = 8'h00;
		r_chr[13'h0459] = 8'h00;
		r_chr[13'h045a] = 8'h00;
		r_chr[13'h045b] = 8'h00;
		r_chr[13'h045c] = 8'h00;
		r_chr[13'h045d] = 8'h00;
		r_chr[13'h045e] = 8'h00;
		r_chr[13'h045f] = 8'h00;
		r_chr[13'h0460] = 8'h00;
		r_chr[13'h0461] = 8'h00;
		r_chr[13'h0462] = 8'h00;
		r_chr[13'h0463] = 8'h00;
		r_chr[13'h0464] = 8'h00;
		r_chr[13'h0465] = 8'h00;
		r_chr[13'h0466] = 8'h00;
		r_chr[13'h0467] = 8'h00;
		r_chr[13'h0468] = 8'h00;
		r_chr[13'h0469] = 8'h00;
		r_chr[13'h046a] = 8'h00;
		r_chr[13'h046b] = 8'h00;
		r_chr[13'h046c] = 8'h00;
		r_chr[13'h046d] = 8'h00;
		r_chr[13'h046e] = 8'h00;
		r_chr[13'h046f] = 8'h00;
		r_chr[13'h0470] = 8'h00;
		r_chr[13'h0471] = 8'h00;
		r_chr[13'h0472] = 8'h00;
		r_chr[13'h0473] = 8'h00;
		r_chr[13'h0474] = 8'h00;
		r_chr[13'h0475] = 8'h00;
		r_chr[13'h0476] = 8'h00;
		r_chr[13'h0477] = 8'h00;
		r_chr[13'h0478] = 8'h00;
		r_chr[13'h0479] = 8'h00;
		r_chr[13'h047a] = 8'h00;
		r_chr[13'h047b] = 8'h00;
		r_chr[13'h047c] = 8'h00;
		r_chr[13'h047d] = 8'h00;
		r_chr[13'h047e] = 8'h00;
		r_chr[13'h047f] = 8'h00;
		r_chr[13'h0480] = 8'h00;
		r_chr[13'h0481] = 8'h00;
		r_chr[13'h0482] = 8'h00;
		r_chr[13'h0483] = 8'h00;
		r_chr[13'h0484] = 8'h00;
		r_chr[13'h0485] = 8'h00;
		r_chr[13'h0486] = 8'h00;
		r_chr[13'h0487] = 8'h00;
		r_chr[13'h0488] = 8'h00;
		r_chr[13'h0489] = 8'h00;
		r_chr[13'h048a] = 8'h00;
		r_chr[13'h048b] = 8'h00;
		r_chr[13'h048c] = 8'h00;
		r_chr[13'h048d] = 8'h00;
		r_chr[13'h048e] = 8'h00;
		r_chr[13'h048f] = 8'h00;
		r_chr[13'h0490] = 8'h00;
		r_chr[13'h0491] = 8'h00;
		r_chr[13'h0492] = 8'h00;
		r_chr[13'h0493] = 8'h00;
		r_chr[13'h0494] = 8'h00;
		r_chr[13'h0495] = 8'h00;
		r_chr[13'h0496] = 8'h00;
		r_chr[13'h0497] = 8'h00;
		r_chr[13'h0498] = 8'h00;
		r_chr[13'h0499] = 8'h00;
		r_chr[13'h049a] = 8'h00;
		r_chr[13'h049b] = 8'h00;
		r_chr[13'h049c] = 8'h00;
		r_chr[13'h049d] = 8'h00;
		r_chr[13'h049e] = 8'h00;
		r_chr[13'h049f] = 8'h00;
		r_chr[13'h04a0] = 8'h00;
		r_chr[13'h04a1] = 8'h00;
		r_chr[13'h04a2] = 8'h00;
		r_chr[13'h04a3] = 8'h00;
		r_chr[13'h04a4] = 8'h00;
		r_chr[13'h04a5] = 8'h00;
		r_chr[13'h04a6] = 8'h00;
		r_chr[13'h04a7] = 8'h00;
		r_chr[13'h04a8] = 8'h00;
		r_chr[13'h04a9] = 8'h00;
		r_chr[13'h04aa] = 8'h00;
		r_chr[13'h04ab] = 8'h00;
		r_chr[13'h04ac] = 8'h00;
		r_chr[13'h04ad] = 8'h00;
		r_chr[13'h04ae] = 8'h00;
		r_chr[13'h04af] = 8'h00;
		r_chr[13'h04b0] = 8'h00;
		r_chr[13'h04b1] = 8'h00;
		r_chr[13'h04b2] = 8'h00;
		r_chr[13'h04b3] = 8'h00;
		r_chr[13'h04b4] = 8'h00;
		r_chr[13'h04b5] = 8'h00;
		r_chr[13'h04b6] = 8'h00;
		r_chr[13'h04b7] = 8'h00;
		r_chr[13'h04b8] = 8'h00;
		r_chr[13'h04b9] = 8'h00;
		r_chr[13'h04ba] = 8'h00;
		r_chr[13'h04bb] = 8'h00;
		r_chr[13'h04bc] = 8'h00;
		r_chr[13'h04bd] = 8'h00;
		r_chr[13'h04be] = 8'h00;
		r_chr[13'h04bf] = 8'h00;
		r_chr[13'h04c0] = 8'h00;
		r_chr[13'h04c1] = 8'h00;
		r_chr[13'h04c2] = 8'h00;
		r_chr[13'h04c3] = 8'h00;
		r_chr[13'h04c4] = 8'h00;
		r_chr[13'h04c5] = 8'h00;
		r_chr[13'h04c6] = 8'h00;
		r_chr[13'h04c7] = 8'h00;
		r_chr[13'h04c8] = 8'h00;
		r_chr[13'h04c9] = 8'h00;
		r_chr[13'h04ca] = 8'h00;
		r_chr[13'h04cb] = 8'h00;
		r_chr[13'h04cc] = 8'h00;
		r_chr[13'h04cd] = 8'h00;
		r_chr[13'h04ce] = 8'h00;
		r_chr[13'h04cf] = 8'h00;
		r_chr[13'h04d0] = 8'h00;
		r_chr[13'h04d1] = 8'h00;
		r_chr[13'h04d2] = 8'h00;
		r_chr[13'h04d3] = 8'h00;
		r_chr[13'h04d4] = 8'h00;
		r_chr[13'h04d5] = 8'h00;
		r_chr[13'h04d6] = 8'h00;
		r_chr[13'h04d7] = 8'h00;
		r_chr[13'h04d8] = 8'h00;
		r_chr[13'h04d9] = 8'h00;
		r_chr[13'h04da] = 8'h00;
		r_chr[13'h04db] = 8'h00;
		r_chr[13'h04dc] = 8'h00;
		r_chr[13'h04dd] = 8'h00;
		r_chr[13'h04de] = 8'h00;
		r_chr[13'h04df] = 8'h00;
		r_chr[13'h04e0] = 8'h00;
		r_chr[13'h04e1] = 8'h00;
		r_chr[13'h04e2] = 8'h00;
		r_chr[13'h04e3] = 8'h00;
		r_chr[13'h04e4] = 8'h00;
		r_chr[13'h04e5] = 8'h00;
		r_chr[13'h04e6] = 8'h00;
		r_chr[13'h04e7] = 8'h00;
		r_chr[13'h04e8] = 8'h00;
		r_chr[13'h04e9] = 8'h00;
		r_chr[13'h04ea] = 8'h00;
		r_chr[13'h04eb] = 8'h00;
		r_chr[13'h04ec] = 8'h00;
		r_chr[13'h04ed] = 8'h00;
		r_chr[13'h04ee] = 8'h00;
		r_chr[13'h04ef] = 8'h00;
		r_chr[13'h04f0] = 8'h00;
		r_chr[13'h04f1] = 8'h00;
		r_chr[13'h04f2] = 8'h00;
		r_chr[13'h04f3] = 8'h00;
		r_chr[13'h04f4] = 8'h00;
		r_chr[13'h04f5] = 8'h00;
		r_chr[13'h04f6] = 8'h00;
		r_chr[13'h04f7] = 8'h00;
		r_chr[13'h04f8] = 8'h00;
		r_chr[13'h04f9] = 8'h00;
		r_chr[13'h04fa] = 8'h00;
		r_chr[13'h04fb] = 8'h00;
		r_chr[13'h04fc] = 8'h00;
		r_chr[13'h04fd] = 8'h00;
		r_chr[13'h04fe] = 8'h00;
		r_chr[13'h04ff] = 8'h00;
		r_chr[13'h0500] = 8'h00;
		r_chr[13'h0501] = 8'h00;
		r_chr[13'h0502] = 8'h00;
		r_chr[13'h0503] = 8'h00;
		r_chr[13'h0504] = 8'h00;
		r_chr[13'h0505] = 8'h00;
		r_chr[13'h0506] = 8'h00;
		r_chr[13'h0507] = 8'h00;
		r_chr[13'h0508] = 8'h00;
		r_chr[13'h0509] = 8'h00;
		r_chr[13'h050a] = 8'h00;
		r_chr[13'h050b] = 8'h00;
		r_chr[13'h050c] = 8'h00;
		r_chr[13'h050d] = 8'h00;
		r_chr[13'h050e] = 8'h00;
		r_chr[13'h050f] = 8'h00;
		r_chr[13'h0510] = 8'h00;
		r_chr[13'h0511] = 8'h00;
		r_chr[13'h0512] = 8'h00;
		r_chr[13'h0513] = 8'h00;
		r_chr[13'h0514] = 8'h00;
		r_chr[13'h0515] = 8'h00;
		r_chr[13'h0516] = 8'h00;
		r_chr[13'h0517] = 8'h00;
		r_chr[13'h0518] = 8'h00;
		r_chr[13'h0519] = 8'h00;
		r_chr[13'h051a] = 8'h00;
		r_chr[13'h051b] = 8'h00;
		r_chr[13'h051c] = 8'h00;
		r_chr[13'h051d] = 8'h00;
		r_chr[13'h051e] = 8'h00;
		r_chr[13'h051f] = 8'h00;
		r_chr[13'h0520] = 8'h00;
		r_chr[13'h0521] = 8'h00;
		r_chr[13'h0522] = 8'h00;
		r_chr[13'h0523] = 8'h00;
		r_chr[13'h0524] = 8'h00;
		r_chr[13'h0525] = 8'h00;
		r_chr[13'h0526] = 8'h00;
		r_chr[13'h0527] = 8'h00;
		r_chr[13'h0528] = 8'h00;
		r_chr[13'h0529] = 8'h00;
		r_chr[13'h052a] = 8'h00;
		r_chr[13'h052b] = 8'h00;
		r_chr[13'h052c] = 8'h00;
		r_chr[13'h052d] = 8'h00;
		r_chr[13'h052e] = 8'h00;
		r_chr[13'h052f] = 8'h00;
		r_chr[13'h0530] = 8'h00;
		r_chr[13'h0531] = 8'h00;
		r_chr[13'h0532] = 8'h00;
		r_chr[13'h0533] = 8'h00;
		r_chr[13'h0534] = 8'h00;
		r_chr[13'h0535] = 8'h00;
		r_chr[13'h0536] = 8'h00;
		r_chr[13'h0537] = 8'h00;
		r_chr[13'h0538] = 8'h00;
		r_chr[13'h0539] = 8'h00;
		r_chr[13'h053a] = 8'h00;
		r_chr[13'h053b] = 8'h00;
		r_chr[13'h053c] = 8'h00;
		r_chr[13'h053d] = 8'h00;
		r_chr[13'h053e] = 8'h00;
		r_chr[13'h053f] = 8'h00;
		r_chr[13'h0540] = 8'h00;
		r_chr[13'h0541] = 8'h00;
		r_chr[13'h0542] = 8'h00;
		r_chr[13'h0543] = 8'h00;
		r_chr[13'h0544] = 8'h00;
		r_chr[13'h0545] = 8'h00;
		r_chr[13'h0546] = 8'h00;
		r_chr[13'h0547] = 8'h00;
		r_chr[13'h0548] = 8'h00;
		r_chr[13'h0549] = 8'h00;
		r_chr[13'h054a] = 8'h00;
		r_chr[13'h054b] = 8'h00;
		r_chr[13'h054c] = 8'h00;
		r_chr[13'h054d] = 8'h00;
		r_chr[13'h054e] = 8'h00;
		r_chr[13'h054f] = 8'h00;
		r_chr[13'h0550] = 8'h00;
		r_chr[13'h0551] = 8'h00;
		r_chr[13'h0552] = 8'h00;
		r_chr[13'h0553] = 8'h00;
		r_chr[13'h0554] = 8'h00;
		r_chr[13'h0555] = 8'h00;
		r_chr[13'h0556] = 8'h00;
		r_chr[13'h0557] = 8'h00;
		r_chr[13'h0558] = 8'h00;
		r_chr[13'h0559] = 8'h00;
		r_chr[13'h055a] = 8'h00;
		r_chr[13'h055b] = 8'h00;
		r_chr[13'h055c] = 8'h00;
		r_chr[13'h055d] = 8'h00;
		r_chr[13'h055e] = 8'h00;
		r_chr[13'h055f] = 8'h00;
		r_chr[13'h0560] = 8'h00;
		r_chr[13'h0561] = 8'h00;
		r_chr[13'h0562] = 8'h00;
		r_chr[13'h0563] = 8'h00;
		r_chr[13'h0564] = 8'h00;
		r_chr[13'h0565] = 8'h00;
		r_chr[13'h0566] = 8'h00;
		r_chr[13'h0567] = 8'h00;
		r_chr[13'h0568] = 8'h00;
		r_chr[13'h0569] = 8'h00;
		r_chr[13'h056a] = 8'h00;
		r_chr[13'h056b] = 8'h00;
		r_chr[13'h056c] = 8'h00;
		r_chr[13'h056d] = 8'h00;
		r_chr[13'h056e] = 8'h00;
		r_chr[13'h056f] = 8'h00;
		r_chr[13'h0570] = 8'h00;
		r_chr[13'h0571] = 8'h00;
		r_chr[13'h0572] = 8'h00;
		r_chr[13'h0573] = 8'h00;
		r_chr[13'h0574] = 8'h00;
		r_chr[13'h0575] = 8'h00;
		r_chr[13'h0576] = 8'h00;
		r_chr[13'h0577] = 8'h00;
		r_chr[13'h0578] = 8'h00;
		r_chr[13'h0579] = 8'h00;
		r_chr[13'h057a] = 8'h00;
		r_chr[13'h057b] = 8'h00;
		r_chr[13'h057c] = 8'h00;
		r_chr[13'h057d] = 8'h00;
		r_chr[13'h057e] = 8'h00;
		r_chr[13'h057f] = 8'h00;
		r_chr[13'h0580] = 8'h00;
		r_chr[13'h0581] = 8'h00;
		r_chr[13'h0582] = 8'h00;
		r_chr[13'h0583] = 8'h00;
		r_chr[13'h0584] = 8'h00;
		r_chr[13'h0585] = 8'h00;
		r_chr[13'h0586] = 8'h00;
		r_chr[13'h0587] = 8'h00;
		r_chr[13'h0588] = 8'h00;
		r_chr[13'h0589] = 8'h00;
		r_chr[13'h058a] = 8'h00;
		r_chr[13'h058b] = 8'h00;
		r_chr[13'h058c] = 8'h00;
		r_chr[13'h058d] = 8'h00;
		r_chr[13'h058e] = 8'h00;
		r_chr[13'h058f] = 8'h00;
		r_chr[13'h0590] = 8'h00;
		r_chr[13'h0591] = 8'h00;
		r_chr[13'h0592] = 8'h00;
		r_chr[13'h0593] = 8'h00;
		r_chr[13'h0594] = 8'h00;
		r_chr[13'h0595] = 8'h00;
		r_chr[13'h0596] = 8'h00;
		r_chr[13'h0597] = 8'h00;
		r_chr[13'h0598] = 8'h00;
		r_chr[13'h0599] = 8'h00;
		r_chr[13'h059a] = 8'h00;
		r_chr[13'h059b] = 8'h00;
		r_chr[13'h059c] = 8'h00;
		r_chr[13'h059d] = 8'h00;
		r_chr[13'h059e] = 8'h00;
		r_chr[13'h059f] = 8'h00;
		r_chr[13'h05a0] = 8'h00;
		r_chr[13'h05a1] = 8'h00;
		r_chr[13'h05a2] = 8'h00;
		r_chr[13'h05a3] = 8'h00;
		r_chr[13'h05a4] = 8'h00;
		r_chr[13'h05a5] = 8'h00;
		r_chr[13'h05a6] = 8'h00;
		r_chr[13'h05a7] = 8'h00;
		r_chr[13'h05a8] = 8'h00;
		r_chr[13'h05a9] = 8'h00;
		r_chr[13'h05aa] = 8'h00;
		r_chr[13'h05ab] = 8'h00;
		r_chr[13'h05ac] = 8'h00;
		r_chr[13'h05ad] = 8'h00;
		r_chr[13'h05ae] = 8'h00;
		r_chr[13'h05af] = 8'h00;
		r_chr[13'h05b0] = 8'h00;
		r_chr[13'h05b1] = 8'h00;
		r_chr[13'h05b2] = 8'h00;
		r_chr[13'h05b3] = 8'h00;
		r_chr[13'h05b4] = 8'h00;
		r_chr[13'h05b5] = 8'h00;
		r_chr[13'h05b6] = 8'h00;
		r_chr[13'h05b7] = 8'h00;
		r_chr[13'h05b8] = 8'h00;
		r_chr[13'h05b9] = 8'h00;
		r_chr[13'h05ba] = 8'h00;
		r_chr[13'h05bb] = 8'h00;
		r_chr[13'h05bc] = 8'h00;
		r_chr[13'h05bd] = 8'h00;
		r_chr[13'h05be] = 8'h00;
		r_chr[13'h05bf] = 8'h00;
		r_chr[13'h05c0] = 8'h00;
		r_chr[13'h05c1] = 8'h00;
		r_chr[13'h05c2] = 8'h00;
		r_chr[13'h05c3] = 8'h00;
		r_chr[13'h05c4] = 8'h00;
		r_chr[13'h05c5] = 8'h00;
		r_chr[13'h05c6] = 8'h00;
		r_chr[13'h05c7] = 8'h00;
		r_chr[13'h05c8] = 8'h00;
		r_chr[13'h05c9] = 8'h00;
		r_chr[13'h05ca] = 8'h00;
		r_chr[13'h05cb] = 8'h00;
		r_chr[13'h05cc] = 8'h00;
		r_chr[13'h05cd] = 8'h00;
		r_chr[13'h05ce] = 8'h00;
		r_chr[13'h05cf] = 8'h00;
		r_chr[13'h05d0] = 8'h00;
		r_chr[13'h05d1] = 8'h00;
		r_chr[13'h05d2] = 8'h00;
		r_chr[13'h05d3] = 8'h00;
		r_chr[13'h05d4] = 8'h00;
		r_chr[13'h05d5] = 8'h00;
		r_chr[13'h05d6] = 8'h00;
		r_chr[13'h05d7] = 8'h00;
		r_chr[13'h05d8] = 8'h00;
		r_chr[13'h05d9] = 8'h00;
		r_chr[13'h05da] = 8'h00;
		r_chr[13'h05db] = 8'h00;
		r_chr[13'h05dc] = 8'h00;
		r_chr[13'h05dd] = 8'h00;
		r_chr[13'h05de] = 8'h00;
		r_chr[13'h05df] = 8'h00;
		r_chr[13'h05e0] = 8'h00;
		r_chr[13'h05e1] = 8'h00;
		r_chr[13'h05e2] = 8'h00;
		r_chr[13'h05e3] = 8'h00;
		r_chr[13'h05e4] = 8'h00;
		r_chr[13'h05e5] = 8'h00;
		r_chr[13'h05e6] = 8'h00;
		r_chr[13'h05e7] = 8'h00;
		r_chr[13'h05e8] = 8'h00;
		r_chr[13'h05e9] = 8'h00;
		r_chr[13'h05ea] = 8'h00;
		r_chr[13'h05eb] = 8'h00;
		r_chr[13'h05ec] = 8'h00;
		r_chr[13'h05ed] = 8'h00;
		r_chr[13'h05ee] = 8'h00;
		r_chr[13'h05ef] = 8'h00;
		r_chr[13'h05f0] = 8'h00;
		r_chr[13'h05f1] = 8'h00;
		r_chr[13'h05f2] = 8'h00;
		r_chr[13'h05f3] = 8'h00;
		r_chr[13'h05f4] = 8'h00;
		r_chr[13'h05f5] = 8'h00;
		r_chr[13'h05f6] = 8'h00;
		r_chr[13'h05f7] = 8'h00;
		r_chr[13'h05f8] = 8'h00;
		r_chr[13'h05f9] = 8'h00;
		r_chr[13'h05fa] = 8'h00;
		r_chr[13'h05fb] = 8'h00;
		r_chr[13'h05fc] = 8'h00;
		r_chr[13'h05fd] = 8'h00;
		r_chr[13'h05fe] = 8'h00;
		r_chr[13'h05ff] = 8'h00;
		r_chr[13'h0600] = 8'h00;
		r_chr[13'h0601] = 8'h00;
		r_chr[13'h0602] = 8'h00;
		r_chr[13'h0603] = 8'h00;
		r_chr[13'h0604] = 8'h00;
		r_chr[13'h0605] = 8'h00;
		r_chr[13'h0606] = 8'h00;
		r_chr[13'h0607] = 8'h00;
		r_chr[13'h0608] = 8'h00;
		r_chr[13'h0609] = 8'h00;
		r_chr[13'h060a] = 8'h00;
		r_chr[13'h060b] = 8'h00;
		r_chr[13'h060c] = 8'h00;
		r_chr[13'h060d] = 8'h00;
		r_chr[13'h060e] = 8'h00;
		r_chr[13'h060f] = 8'h00;
		r_chr[13'h0610] = 8'h00;
		r_chr[13'h0611] = 8'h00;
		r_chr[13'h0612] = 8'h00;
		r_chr[13'h0613] = 8'h00;
		r_chr[13'h0614] = 8'h00;
		r_chr[13'h0615] = 8'h00;
		r_chr[13'h0616] = 8'h00;
		r_chr[13'h0617] = 8'h00;
		r_chr[13'h0618] = 8'h00;
		r_chr[13'h0619] = 8'h00;
		r_chr[13'h061a] = 8'h00;
		r_chr[13'h061b] = 8'h00;
		r_chr[13'h061c] = 8'h00;
		r_chr[13'h061d] = 8'h00;
		r_chr[13'h061e] = 8'h00;
		r_chr[13'h061f] = 8'h00;
		r_chr[13'h0620] = 8'h00;
		r_chr[13'h0621] = 8'h00;
		r_chr[13'h0622] = 8'h00;
		r_chr[13'h0623] = 8'h00;
		r_chr[13'h0624] = 8'h00;
		r_chr[13'h0625] = 8'h00;
		r_chr[13'h0626] = 8'h00;
		r_chr[13'h0627] = 8'h00;
		r_chr[13'h0628] = 8'h00;
		r_chr[13'h0629] = 8'h00;
		r_chr[13'h062a] = 8'h00;
		r_chr[13'h062b] = 8'h00;
		r_chr[13'h062c] = 8'h00;
		r_chr[13'h062d] = 8'h00;
		r_chr[13'h062e] = 8'h00;
		r_chr[13'h062f] = 8'h00;
		r_chr[13'h0630] = 8'h00;
		r_chr[13'h0631] = 8'h00;
		r_chr[13'h0632] = 8'h00;
		r_chr[13'h0633] = 8'h00;
		r_chr[13'h0634] = 8'h00;
		r_chr[13'h0635] = 8'h00;
		r_chr[13'h0636] = 8'h00;
		r_chr[13'h0637] = 8'h00;
		r_chr[13'h0638] = 8'h00;
		r_chr[13'h0639] = 8'h00;
		r_chr[13'h063a] = 8'h00;
		r_chr[13'h063b] = 8'h00;
		r_chr[13'h063c] = 8'h00;
		r_chr[13'h063d] = 8'h00;
		r_chr[13'h063e] = 8'h00;
		r_chr[13'h063f] = 8'h00;
		r_chr[13'h0640] = 8'h00;
		r_chr[13'h0641] = 8'h00;
		r_chr[13'h0642] = 8'h00;
		r_chr[13'h0643] = 8'h00;
		r_chr[13'h0644] = 8'h00;
		r_chr[13'h0645] = 8'h00;
		r_chr[13'h0646] = 8'h00;
		r_chr[13'h0647] = 8'h00;
		r_chr[13'h0648] = 8'h00;
		r_chr[13'h0649] = 8'h00;
		r_chr[13'h064a] = 8'h00;
		r_chr[13'h064b] = 8'h00;
		r_chr[13'h064c] = 8'h00;
		r_chr[13'h064d] = 8'h00;
		r_chr[13'h064e] = 8'h00;
		r_chr[13'h064f] = 8'h00;
		r_chr[13'h0650] = 8'h00;
		r_chr[13'h0651] = 8'h00;
		r_chr[13'h0652] = 8'h00;
		r_chr[13'h0653] = 8'h00;
		r_chr[13'h0654] = 8'h00;
		r_chr[13'h0655] = 8'h00;
		r_chr[13'h0656] = 8'h00;
		r_chr[13'h0657] = 8'h00;
		r_chr[13'h0658] = 8'h00;
		r_chr[13'h0659] = 8'h00;
		r_chr[13'h065a] = 8'h00;
		r_chr[13'h065b] = 8'h00;
		r_chr[13'h065c] = 8'h00;
		r_chr[13'h065d] = 8'h00;
		r_chr[13'h065e] = 8'h00;
		r_chr[13'h065f] = 8'h00;
		r_chr[13'h0660] = 8'h00;
		r_chr[13'h0661] = 8'h00;
		r_chr[13'h0662] = 8'h00;
		r_chr[13'h0663] = 8'h00;
		r_chr[13'h0664] = 8'h00;
		r_chr[13'h0665] = 8'h00;
		r_chr[13'h0666] = 8'h00;
		r_chr[13'h0667] = 8'h00;
		r_chr[13'h0668] = 8'h00;
		r_chr[13'h0669] = 8'h00;
		r_chr[13'h066a] = 8'h00;
		r_chr[13'h066b] = 8'h00;
		r_chr[13'h066c] = 8'h00;
		r_chr[13'h066d] = 8'h00;
		r_chr[13'h066e] = 8'h00;
		r_chr[13'h066f] = 8'h00;
		r_chr[13'h0670] = 8'h00;
		r_chr[13'h0671] = 8'h00;
		r_chr[13'h0672] = 8'h00;
		r_chr[13'h0673] = 8'h00;
		r_chr[13'h0674] = 8'h00;
		r_chr[13'h0675] = 8'h00;
		r_chr[13'h0676] = 8'h00;
		r_chr[13'h0677] = 8'h00;
		r_chr[13'h0678] = 8'h00;
		r_chr[13'h0679] = 8'h00;
		r_chr[13'h067a] = 8'h00;
		r_chr[13'h067b] = 8'h00;
		r_chr[13'h067c] = 8'h00;
		r_chr[13'h067d] = 8'h00;
		r_chr[13'h067e] = 8'h00;
		r_chr[13'h067f] = 8'h00;
		r_chr[13'h0680] = 8'h00;
		r_chr[13'h0681] = 8'h00;
		r_chr[13'h0682] = 8'h00;
		r_chr[13'h0683] = 8'h00;
		r_chr[13'h0684] = 8'h00;
		r_chr[13'h0685] = 8'h00;
		r_chr[13'h0686] = 8'h00;
		r_chr[13'h0687] = 8'h00;
		r_chr[13'h0688] = 8'h00;
		r_chr[13'h0689] = 8'h00;
		r_chr[13'h068a] = 8'h00;
		r_chr[13'h068b] = 8'h00;
		r_chr[13'h068c] = 8'h00;
		r_chr[13'h068d] = 8'h00;
		r_chr[13'h068e] = 8'h00;
		r_chr[13'h068f] = 8'h00;
		r_chr[13'h0690] = 8'h00;
		r_chr[13'h0691] = 8'h00;
		r_chr[13'h0692] = 8'h00;
		r_chr[13'h0693] = 8'h00;
		r_chr[13'h0694] = 8'h00;
		r_chr[13'h0695] = 8'h00;
		r_chr[13'h0696] = 8'h00;
		r_chr[13'h0697] = 8'h00;
		r_chr[13'h0698] = 8'h00;
		r_chr[13'h0699] = 8'h00;
		r_chr[13'h069a] = 8'h00;
		r_chr[13'h069b] = 8'h00;
		r_chr[13'h069c] = 8'h00;
		r_chr[13'h069d] = 8'h00;
		r_chr[13'h069e] = 8'h00;
		r_chr[13'h069f] = 8'h00;
		r_chr[13'h06a0] = 8'h00;
		r_chr[13'h06a1] = 8'h00;
		r_chr[13'h06a2] = 8'h00;
		r_chr[13'h06a3] = 8'h00;
		r_chr[13'h06a4] = 8'h00;
		r_chr[13'h06a5] = 8'h00;
		r_chr[13'h06a6] = 8'h00;
		r_chr[13'h06a7] = 8'h00;
		r_chr[13'h06a8] = 8'h00;
		r_chr[13'h06a9] = 8'h00;
		r_chr[13'h06aa] = 8'h00;
		r_chr[13'h06ab] = 8'h00;
		r_chr[13'h06ac] = 8'h00;
		r_chr[13'h06ad] = 8'h00;
		r_chr[13'h06ae] = 8'h00;
		r_chr[13'h06af] = 8'h00;
		r_chr[13'h06b0] = 8'h00;
		r_chr[13'h06b1] = 8'h00;
		r_chr[13'h06b2] = 8'h00;
		r_chr[13'h06b3] = 8'h00;
		r_chr[13'h06b4] = 8'h00;
		r_chr[13'h06b5] = 8'h00;
		r_chr[13'h06b6] = 8'h00;
		r_chr[13'h06b7] = 8'h00;
		r_chr[13'h06b8] = 8'h00;
		r_chr[13'h06b9] = 8'h00;
		r_chr[13'h06ba] = 8'h00;
		r_chr[13'h06bb] = 8'h00;
		r_chr[13'h06bc] = 8'h00;
		r_chr[13'h06bd] = 8'h00;
		r_chr[13'h06be] = 8'h00;
		r_chr[13'h06bf] = 8'h00;
		r_chr[13'h06c0] = 8'h00;
		r_chr[13'h06c1] = 8'h00;
		r_chr[13'h06c2] = 8'h00;
		r_chr[13'h06c3] = 8'h00;
		r_chr[13'h06c4] = 8'h00;
		r_chr[13'h06c5] = 8'h00;
		r_chr[13'h06c6] = 8'h00;
		r_chr[13'h06c7] = 8'h00;
		r_chr[13'h06c8] = 8'h00;
		r_chr[13'h06c9] = 8'h00;
		r_chr[13'h06ca] = 8'h00;
		r_chr[13'h06cb] = 8'h00;
		r_chr[13'h06cc] = 8'h00;
		r_chr[13'h06cd] = 8'h00;
		r_chr[13'h06ce] = 8'h00;
		r_chr[13'h06cf] = 8'h00;
		r_chr[13'h06d0] = 8'h00;
		r_chr[13'h06d1] = 8'h00;
		r_chr[13'h06d2] = 8'h00;
		r_chr[13'h06d3] = 8'h00;
		r_chr[13'h06d4] = 8'h00;
		r_chr[13'h06d5] = 8'h00;
		r_chr[13'h06d6] = 8'h00;
		r_chr[13'h06d7] = 8'h00;
		r_chr[13'h06d8] = 8'h00;
		r_chr[13'h06d9] = 8'h00;
		r_chr[13'h06da] = 8'h00;
		r_chr[13'h06db] = 8'h00;
		r_chr[13'h06dc] = 8'h00;
		r_chr[13'h06dd] = 8'h00;
		r_chr[13'h06de] = 8'h00;
		r_chr[13'h06df] = 8'h00;
		r_chr[13'h06e0] = 8'h00;
		r_chr[13'h06e1] = 8'h00;
		r_chr[13'h06e2] = 8'h00;
		r_chr[13'h06e3] = 8'h00;
		r_chr[13'h06e4] = 8'h00;
		r_chr[13'h06e5] = 8'h00;
		r_chr[13'h06e6] = 8'h00;
		r_chr[13'h06e7] = 8'h00;
		r_chr[13'h06e8] = 8'h00;
		r_chr[13'h06e9] = 8'h00;
		r_chr[13'h06ea] = 8'h00;
		r_chr[13'h06eb] = 8'h00;
		r_chr[13'h06ec] = 8'h00;
		r_chr[13'h06ed] = 8'h00;
		r_chr[13'h06ee] = 8'h00;
		r_chr[13'h06ef] = 8'h00;
		r_chr[13'h06f0] = 8'h00;
		r_chr[13'h06f1] = 8'h00;
		r_chr[13'h06f2] = 8'h00;
		r_chr[13'h06f3] = 8'h00;
		r_chr[13'h06f4] = 8'h00;
		r_chr[13'h06f5] = 8'h00;
		r_chr[13'h06f6] = 8'h00;
		r_chr[13'h06f7] = 8'h00;
		r_chr[13'h06f8] = 8'h00;
		r_chr[13'h06f9] = 8'h00;
		r_chr[13'h06fa] = 8'h00;
		r_chr[13'h06fb] = 8'h00;
		r_chr[13'h06fc] = 8'h00;
		r_chr[13'h06fd] = 8'h00;
		r_chr[13'h06fe] = 8'h00;
		r_chr[13'h06ff] = 8'h00;
		r_chr[13'h0700] = 8'h00;
		r_chr[13'h0701] = 8'h00;
		r_chr[13'h0702] = 8'h00;
		r_chr[13'h0703] = 8'h00;
		r_chr[13'h0704] = 8'h00;
		r_chr[13'h0705] = 8'h00;
		r_chr[13'h0706] = 8'h00;
		r_chr[13'h0707] = 8'h00;
		r_chr[13'h0708] = 8'h00;
		r_chr[13'h0709] = 8'h00;
		r_chr[13'h070a] = 8'h00;
		r_chr[13'h070b] = 8'h00;
		r_chr[13'h070c] = 8'h00;
		r_chr[13'h070d] = 8'h00;
		r_chr[13'h070e] = 8'h00;
		r_chr[13'h070f] = 8'h00;
		r_chr[13'h0710] = 8'h00;
		r_chr[13'h0711] = 8'h00;
		r_chr[13'h0712] = 8'h00;
		r_chr[13'h0713] = 8'h00;
		r_chr[13'h0714] = 8'h00;
		r_chr[13'h0715] = 8'h00;
		r_chr[13'h0716] = 8'h00;
		r_chr[13'h0717] = 8'h00;
		r_chr[13'h0718] = 8'h00;
		r_chr[13'h0719] = 8'h00;
		r_chr[13'h071a] = 8'h00;
		r_chr[13'h071b] = 8'h00;
		r_chr[13'h071c] = 8'h00;
		r_chr[13'h071d] = 8'h00;
		r_chr[13'h071e] = 8'h00;
		r_chr[13'h071f] = 8'h00;
		r_chr[13'h0720] = 8'h00;
		r_chr[13'h0721] = 8'h00;
		r_chr[13'h0722] = 8'h00;
		r_chr[13'h0723] = 8'h00;
		r_chr[13'h0724] = 8'h00;
		r_chr[13'h0725] = 8'h00;
		r_chr[13'h0726] = 8'h00;
		r_chr[13'h0727] = 8'h00;
		r_chr[13'h0728] = 8'h00;
		r_chr[13'h0729] = 8'h00;
		r_chr[13'h072a] = 8'h00;
		r_chr[13'h072b] = 8'h00;
		r_chr[13'h072c] = 8'h00;
		r_chr[13'h072d] = 8'h00;
		r_chr[13'h072e] = 8'h00;
		r_chr[13'h072f] = 8'h00;
		r_chr[13'h0730] = 8'h00;
		r_chr[13'h0731] = 8'h00;
		r_chr[13'h0732] = 8'h00;
		r_chr[13'h0733] = 8'h00;
		r_chr[13'h0734] = 8'h00;
		r_chr[13'h0735] = 8'h00;
		r_chr[13'h0736] = 8'h00;
		r_chr[13'h0737] = 8'h00;
		r_chr[13'h0738] = 8'h00;
		r_chr[13'h0739] = 8'h00;
		r_chr[13'h073a] = 8'h00;
		r_chr[13'h073b] = 8'h00;
		r_chr[13'h073c] = 8'h00;
		r_chr[13'h073d] = 8'h00;
		r_chr[13'h073e] = 8'h00;
		r_chr[13'h073f] = 8'h00;
		r_chr[13'h0740] = 8'h00;
		r_chr[13'h0741] = 8'h00;
		r_chr[13'h0742] = 8'h00;
		r_chr[13'h0743] = 8'h00;
		r_chr[13'h0744] = 8'h00;
		r_chr[13'h0745] = 8'h00;
		r_chr[13'h0746] = 8'h00;
		r_chr[13'h0747] = 8'h00;
		r_chr[13'h0748] = 8'h00;
		r_chr[13'h0749] = 8'h00;
		r_chr[13'h074a] = 8'h00;
		r_chr[13'h074b] = 8'h00;
		r_chr[13'h074c] = 8'h00;
		r_chr[13'h074d] = 8'h00;
		r_chr[13'h074e] = 8'h00;
		r_chr[13'h074f] = 8'h00;
		r_chr[13'h0750] = 8'h00;
		r_chr[13'h0751] = 8'h00;
		r_chr[13'h0752] = 8'h00;
		r_chr[13'h0753] = 8'h00;
		r_chr[13'h0754] = 8'h00;
		r_chr[13'h0755] = 8'h00;
		r_chr[13'h0756] = 8'h00;
		r_chr[13'h0757] = 8'h00;
		r_chr[13'h0758] = 8'h00;
		r_chr[13'h0759] = 8'h00;
		r_chr[13'h075a] = 8'h00;
		r_chr[13'h075b] = 8'h00;
		r_chr[13'h075c] = 8'h00;
		r_chr[13'h075d] = 8'h00;
		r_chr[13'h075e] = 8'h00;
		r_chr[13'h075f] = 8'h00;
		r_chr[13'h0760] = 8'h00;
		r_chr[13'h0761] = 8'h00;
		r_chr[13'h0762] = 8'h00;
		r_chr[13'h0763] = 8'h00;
		r_chr[13'h0764] = 8'h00;
		r_chr[13'h0765] = 8'h00;
		r_chr[13'h0766] = 8'h00;
		r_chr[13'h0767] = 8'h00;
		r_chr[13'h0768] = 8'h00;
		r_chr[13'h0769] = 8'h00;
		r_chr[13'h076a] = 8'h00;
		r_chr[13'h076b] = 8'h00;
		r_chr[13'h076c] = 8'h00;
		r_chr[13'h076d] = 8'h00;
		r_chr[13'h076e] = 8'h00;
		r_chr[13'h076f] = 8'h00;
		r_chr[13'h0770] = 8'h00;
		r_chr[13'h0771] = 8'h00;
		r_chr[13'h0772] = 8'h00;
		r_chr[13'h0773] = 8'h00;
		r_chr[13'h0774] = 8'h00;
		r_chr[13'h0775] = 8'h00;
		r_chr[13'h0776] = 8'h00;
		r_chr[13'h0777] = 8'h00;
		r_chr[13'h0778] = 8'h00;
		r_chr[13'h0779] = 8'h00;
		r_chr[13'h077a] = 8'h00;
		r_chr[13'h077b] = 8'h00;
		r_chr[13'h077c] = 8'h00;
		r_chr[13'h077d] = 8'h00;
		r_chr[13'h077e] = 8'h00;
		r_chr[13'h077f] = 8'h00;
		r_chr[13'h0780] = 8'h00;
		r_chr[13'h0781] = 8'h00;
		r_chr[13'h0782] = 8'h00;
		r_chr[13'h0783] = 8'h00;
		r_chr[13'h0784] = 8'h00;
		r_chr[13'h0785] = 8'h00;
		r_chr[13'h0786] = 8'h00;
		r_chr[13'h0787] = 8'h00;
		r_chr[13'h0788] = 8'h00;
		r_chr[13'h0789] = 8'h00;
		r_chr[13'h078a] = 8'h00;
		r_chr[13'h078b] = 8'h00;
		r_chr[13'h078c] = 8'h00;
		r_chr[13'h078d] = 8'h00;
		r_chr[13'h078e] = 8'h00;
		r_chr[13'h078f] = 8'h00;
		r_chr[13'h0790] = 8'h00;
		r_chr[13'h0791] = 8'h00;
		r_chr[13'h0792] = 8'h00;
		r_chr[13'h0793] = 8'h00;
		r_chr[13'h0794] = 8'h00;
		r_chr[13'h0795] = 8'h00;
		r_chr[13'h0796] = 8'h00;
		r_chr[13'h0797] = 8'h00;
		r_chr[13'h0798] = 8'h00;
		r_chr[13'h0799] = 8'h00;
		r_chr[13'h079a] = 8'h00;
		r_chr[13'h079b] = 8'h00;
		r_chr[13'h079c] = 8'h00;
		r_chr[13'h079d] = 8'h00;
		r_chr[13'h079e] = 8'h00;
		r_chr[13'h079f] = 8'h00;
		r_chr[13'h07a0] = 8'h00;
		r_chr[13'h07a1] = 8'h00;
		r_chr[13'h07a2] = 8'h00;
		r_chr[13'h07a3] = 8'h00;
		r_chr[13'h07a4] = 8'h00;
		r_chr[13'h07a5] = 8'h00;
		r_chr[13'h07a6] = 8'h00;
		r_chr[13'h07a7] = 8'h00;
		r_chr[13'h07a8] = 8'h00;
		r_chr[13'h07a9] = 8'h00;
		r_chr[13'h07aa] = 8'h00;
		r_chr[13'h07ab] = 8'h00;
		r_chr[13'h07ac] = 8'h00;
		r_chr[13'h07ad] = 8'h00;
		r_chr[13'h07ae] = 8'h00;
		r_chr[13'h07af] = 8'h00;
		r_chr[13'h07b0] = 8'h00;
		r_chr[13'h07b1] = 8'h00;
		r_chr[13'h07b2] = 8'h00;
		r_chr[13'h07b3] = 8'h00;
		r_chr[13'h07b4] = 8'h00;
		r_chr[13'h07b5] = 8'h00;
		r_chr[13'h07b6] = 8'h00;
		r_chr[13'h07b7] = 8'h00;
		r_chr[13'h07b8] = 8'h00;
		r_chr[13'h07b9] = 8'h00;
		r_chr[13'h07ba] = 8'h00;
		r_chr[13'h07bb] = 8'h00;
		r_chr[13'h07bc] = 8'h00;
		r_chr[13'h07bd] = 8'h00;
		r_chr[13'h07be] = 8'h00;
		r_chr[13'h07bf] = 8'h00;
		r_chr[13'h07c0] = 8'h00;
		r_chr[13'h07c1] = 8'h00;
		r_chr[13'h07c2] = 8'h00;
		r_chr[13'h07c3] = 8'h00;
		r_chr[13'h07c4] = 8'h00;
		r_chr[13'h07c5] = 8'h00;
		r_chr[13'h07c6] = 8'h00;
		r_chr[13'h07c7] = 8'h00;
		r_chr[13'h07c8] = 8'h00;
		r_chr[13'h07c9] = 8'h00;
		r_chr[13'h07ca] = 8'h00;
		r_chr[13'h07cb] = 8'h00;
		r_chr[13'h07cc] = 8'h00;
		r_chr[13'h07cd] = 8'h00;
		r_chr[13'h07ce] = 8'h00;
		r_chr[13'h07cf] = 8'h00;
		r_chr[13'h07d0] = 8'h00;
		r_chr[13'h07d1] = 8'h00;
		r_chr[13'h07d2] = 8'h00;
		r_chr[13'h07d3] = 8'h00;
		r_chr[13'h07d4] = 8'h00;
		r_chr[13'h07d5] = 8'h00;
		r_chr[13'h07d6] = 8'h00;
		r_chr[13'h07d7] = 8'h00;
		r_chr[13'h07d8] = 8'h00;
		r_chr[13'h07d9] = 8'h00;
		r_chr[13'h07da] = 8'h00;
		r_chr[13'h07db] = 8'h00;
		r_chr[13'h07dc] = 8'h00;
		r_chr[13'h07dd] = 8'h00;
		r_chr[13'h07de] = 8'h00;
		r_chr[13'h07df] = 8'h00;
		r_chr[13'h07e0] = 8'h00;
		r_chr[13'h07e1] = 8'h00;
		r_chr[13'h07e2] = 8'h00;
		r_chr[13'h07e3] = 8'h00;
		r_chr[13'h07e4] = 8'h00;
		r_chr[13'h07e5] = 8'h00;
		r_chr[13'h07e6] = 8'h00;
		r_chr[13'h07e7] = 8'h00;
		r_chr[13'h07e8] = 8'h00;
		r_chr[13'h07e9] = 8'h00;
		r_chr[13'h07ea] = 8'h00;
		r_chr[13'h07eb] = 8'h00;
		r_chr[13'h07ec] = 8'h00;
		r_chr[13'h07ed] = 8'h00;
		r_chr[13'h07ee] = 8'h00;
		r_chr[13'h07ef] = 8'h00;
		r_chr[13'h07f0] = 8'h00;
		r_chr[13'h07f1] = 8'h00;
		r_chr[13'h07f2] = 8'h00;
		r_chr[13'h07f3] = 8'h00;
		r_chr[13'h07f4] = 8'h00;
		r_chr[13'h07f5] = 8'h00;
		r_chr[13'h07f6] = 8'h00;
		r_chr[13'h07f7] = 8'h00;
		r_chr[13'h07f8] = 8'h00;
		r_chr[13'h07f9] = 8'h00;
		r_chr[13'h07fa] = 8'h00;
		r_chr[13'h07fb] = 8'h00;
		r_chr[13'h07fc] = 8'h00;
		r_chr[13'h07fd] = 8'h00;
		r_chr[13'h07fe] = 8'h00;
		r_chr[13'h07ff] = 8'h00;
		r_chr[13'h0800] = 8'h00;
		r_chr[13'h0801] = 8'h00;
		r_chr[13'h0802] = 8'h00;
		r_chr[13'h0803] = 8'h00;
		r_chr[13'h0804] = 8'h00;
		r_chr[13'h0805] = 8'h00;
		r_chr[13'h0806] = 8'h00;
		r_chr[13'h0807] = 8'h00;
		r_chr[13'h0808] = 8'h00;
		r_chr[13'h0809] = 8'h00;
		r_chr[13'h080a] = 8'h00;
		r_chr[13'h080b] = 8'h00;
		r_chr[13'h080c] = 8'h00;
		r_chr[13'h080d] = 8'h00;
		r_chr[13'h080e] = 8'h00;
		r_chr[13'h080f] = 8'h00;
		r_chr[13'h0810] = 8'h00;
		r_chr[13'h0811] = 8'h00;
		r_chr[13'h0812] = 8'h00;
		r_chr[13'h0813] = 8'h00;
		r_chr[13'h0814] = 8'h00;
		r_chr[13'h0815] = 8'h00;
		r_chr[13'h0816] = 8'h00;
		r_chr[13'h0817] = 8'h00;
		r_chr[13'h0818] = 8'h00;
		r_chr[13'h0819] = 8'h00;
		r_chr[13'h081a] = 8'h00;
		r_chr[13'h081b] = 8'h00;
		r_chr[13'h081c] = 8'h00;
		r_chr[13'h081d] = 8'h00;
		r_chr[13'h081e] = 8'h00;
		r_chr[13'h081f] = 8'h00;
		r_chr[13'h0820] = 8'h00;
		r_chr[13'h0821] = 8'h00;
		r_chr[13'h0822] = 8'h00;
		r_chr[13'h0823] = 8'h00;
		r_chr[13'h0824] = 8'h00;
		r_chr[13'h0825] = 8'h00;
		r_chr[13'h0826] = 8'h00;
		r_chr[13'h0827] = 8'h00;
		r_chr[13'h0828] = 8'h00;
		r_chr[13'h0829] = 8'h00;
		r_chr[13'h082a] = 8'h00;
		r_chr[13'h082b] = 8'h00;
		r_chr[13'h082c] = 8'h00;
		r_chr[13'h082d] = 8'h00;
		r_chr[13'h082e] = 8'h00;
		r_chr[13'h082f] = 8'h00;
		r_chr[13'h0830] = 8'h00;
		r_chr[13'h0831] = 8'h00;
		r_chr[13'h0832] = 8'h00;
		r_chr[13'h0833] = 8'h00;
		r_chr[13'h0834] = 8'h00;
		r_chr[13'h0835] = 8'h00;
		r_chr[13'h0836] = 8'h00;
		r_chr[13'h0837] = 8'h00;
		r_chr[13'h0838] = 8'h00;
		r_chr[13'h0839] = 8'h00;
		r_chr[13'h083a] = 8'h00;
		r_chr[13'h083b] = 8'h00;
		r_chr[13'h083c] = 8'h00;
		r_chr[13'h083d] = 8'h00;
		r_chr[13'h083e] = 8'h00;
		r_chr[13'h083f] = 8'h00;
		r_chr[13'h0840] = 8'h00;
		r_chr[13'h0841] = 8'h00;
		r_chr[13'h0842] = 8'h00;
		r_chr[13'h0843] = 8'h00;
		r_chr[13'h0844] = 8'h00;
		r_chr[13'h0845] = 8'h00;
		r_chr[13'h0846] = 8'h00;
		r_chr[13'h0847] = 8'h00;
		r_chr[13'h0848] = 8'h00;
		r_chr[13'h0849] = 8'h00;
		r_chr[13'h084a] = 8'h00;
		r_chr[13'h084b] = 8'h00;
		r_chr[13'h084c] = 8'h00;
		r_chr[13'h084d] = 8'h00;
		r_chr[13'h084e] = 8'h00;
		r_chr[13'h084f] = 8'h00;
		r_chr[13'h0850] = 8'h00;
		r_chr[13'h0851] = 8'h00;
		r_chr[13'h0852] = 8'h00;
		r_chr[13'h0853] = 8'h00;
		r_chr[13'h0854] = 8'h00;
		r_chr[13'h0855] = 8'h00;
		r_chr[13'h0856] = 8'h00;
		r_chr[13'h0857] = 8'h00;
		r_chr[13'h0858] = 8'h00;
		r_chr[13'h0859] = 8'h00;
		r_chr[13'h085a] = 8'h00;
		r_chr[13'h085b] = 8'h00;
		r_chr[13'h085c] = 8'h00;
		r_chr[13'h085d] = 8'h00;
		r_chr[13'h085e] = 8'h00;
		r_chr[13'h085f] = 8'h00;
		r_chr[13'h0860] = 8'h00;
		r_chr[13'h0861] = 8'h00;
		r_chr[13'h0862] = 8'h00;
		r_chr[13'h0863] = 8'h00;
		r_chr[13'h0864] = 8'h00;
		r_chr[13'h0865] = 8'h00;
		r_chr[13'h0866] = 8'h00;
		r_chr[13'h0867] = 8'h00;
		r_chr[13'h0868] = 8'h00;
		r_chr[13'h0869] = 8'h00;
		r_chr[13'h086a] = 8'h00;
		r_chr[13'h086b] = 8'h00;
		r_chr[13'h086c] = 8'h00;
		r_chr[13'h086d] = 8'h00;
		r_chr[13'h086e] = 8'h00;
		r_chr[13'h086f] = 8'h00;
		r_chr[13'h0870] = 8'h00;
		r_chr[13'h0871] = 8'h00;
		r_chr[13'h0872] = 8'h00;
		r_chr[13'h0873] = 8'h00;
		r_chr[13'h0874] = 8'h00;
		r_chr[13'h0875] = 8'h00;
		r_chr[13'h0876] = 8'h00;
		r_chr[13'h0877] = 8'h00;
		r_chr[13'h0878] = 8'h00;
		r_chr[13'h0879] = 8'h00;
		r_chr[13'h087a] = 8'h00;
		r_chr[13'h087b] = 8'h00;
		r_chr[13'h087c] = 8'h00;
		r_chr[13'h087d] = 8'h00;
		r_chr[13'h087e] = 8'h00;
		r_chr[13'h087f] = 8'h00;
		r_chr[13'h0880] = 8'h00;
		r_chr[13'h0881] = 8'h00;
		r_chr[13'h0882] = 8'h00;
		r_chr[13'h0883] = 8'h00;
		r_chr[13'h0884] = 8'h00;
		r_chr[13'h0885] = 8'h00;
		r_chr[13'h0886] = 8'h00;
		r_chr[13'h0887] = 8'h00;
		r_chr[13'h0888] = 8'h00;
		r_chr[13'h0889] = 8'h00;
		r_chr[13'h088a] = 8'h00;
		r_chr[13'h088b] = 8'h00;
		r_chr[13'h088c] = 8'h00;
		r_chr[13'h088d] = 8'h00;
		r_chr[13'h088e] = 8'h00;
		r_chr[13'h088f] = 8'h00;
		r_chr[13'h0890] = 8'h00;
		r_chr[13'h0891] = 8'h00;
		r_chr[13'h0892] = 8'h00;
		r_chr[13'h0893] = 8'h00;
		r_chr[13'h0894] = 8'h00;
		r_chr[13'h0895] = 8'h00;
		r_chr[13'h0896] = 8'h00;
		r_chr[13'h0897] = 8'h00;
		r_chr[13'h0898] = 8'h00;
		r_chr[13'h0899] = 8'h00;
		r_chr[13'h089a] = 8'h00;
		r_chr[13'h089b] = 8'h00;
		r_chr[13'h089c] = 8'h00;
		r_chr[13'h089d] = 8'h00;
		r_chr[13'h089e] = 8'h00;
		r_chr[13'h089f] = 8'h00;
		r_chr[13'h08a0] = 8'h00;
		r_chr[13'h08a1] = 8'h00;
		r_chr[13'h08a2] = 8'h00;
		r_chr[13'h08a3] = 8'h00;
		r_chr[13'h08a4] = 8'h00;
		r_chr[13'h08a5] = 8'h00;
		r_chr[13'h08a6] = 8'h00;
		r_chr[13'h08a7] = 8'h00;
		r_chr[13'h08a8] = 8'h00;
		r_chr[13'h08a9] = 8'h00;
		r_chr[13'h08aa] = 8'h00;
		r_chr[13'h08ab] = 8'h00;
		r_chr[13'h08ac] = 8'h00;
		r_chr[13'h08ad] = 8'h00;
		r_chr[13'h08ae] = 8'h00;
		r_chr[13'h08af] = 8'h00;
		r_chr[13'h08b0] = 8'h00;
		r_chr[13'h08b1] = 8'h00;
		r_chr[13'h08b2] = 8'h00;
		r_chr[13'h08b3] = 8'h00;
		r_chr[13'h08b4] = 8'h00;
		r_chr[13'h08b5] = 8'h00;
		r_chr[13'h08b6] = 8'h00;
		r_chr[13'h08b7] = 8'h00;
		r_chr[13'h08b8] = 8'h00;
		r_chr[13'h08b9] = 8'h00;
		r_chr[13'h08ba] = 8'h00;
		r_chr[13'h08bb] = 8'h00;
		r_chr[13'h08bc] = 8'h00;
		r_chr[13'h08bd] = 8'h00;
		r_chr[13'h08be] = 8'h00;
		r_chr[13'h08bf] = 8'h00;
		r_chr[13'h08c0] = 8'h00;
		r_chr[13'h08c1] = 8'h00;
		r_chr[13'h08c2] = 8'h00;
		r_chr[13'h08c3] = 8'h00;
		r_chr[13'h08c4] = 8'h00;
		r_chr[13'h08c5] = 8'h00;
		r_chr[13'h08c6] = 8'h00;
		r_chr[13'h08c7] = 8'h00;
		r_chr[13'h08c8] = 8'h00;
		r_chr[13'h08c9] = 8'h00;
		r_chr[13'h08ca] = 8'h00;
		r_chr[13'h08cb] = 8'h00;
		r_chr[13'h08cc] = 8'h00;
		r_chr[13'h08cd] = 8'h00;
		r_chr[13'h08ce] = 8'h00;
		r_chr[13'h08cf] = 8'h00;
		r_chr[13'h08d0] = 8'h00;
		r_chr[13'h08d1] = 8'h00;
		r_chr[13'h08d2] = 8'h00;
		r_chr[13'h08d3] = 8'h00;
		r_chr[13'h08d4] = 8'h00;
		r_chr[13'h08d5] = 8'h00;
		r_chr[13'h08d6] = 8'h00;
		r_chr[13'h08d7] = 8'h00;
		r_chr[13'h08d8] = 8'h00;
		r_chr[13'h08d9] = 8'h00;
		r_chr[13'h08da] = 8'h00;
		r_chr[13'h08db] = 8'h00;
		r_chr[13'h08dc] = 8'h00;
		r_chr[13'h08dd] = 8'h00;
		r_chr[13'h08de] = 8'h00;
		r_chr[13'h08df] = 8'h00;
		r_chr[13'h08e0] = 8'h00;
		r_chr[13'h08e1] = 8'h00;
		r_chr[13'h08e2] = 8'h00;
		r_chr[13'h08e3] = 8'h00;
		r_chr[13'h08e4] = 8'h00;
		r_chr[13'h08e5] = 8'h00;
		r_chr[13'h08e6] = 8'h00;
		r_chr[13'h08e7] = 8'h00;
		r_chr[13'h08e8] = 8'h00;
		r_chr[13'h08e9] = 8'h00;
		r_chr[13'h08ea] = 8'h00;
		r_chr[13'h08eb] = 8'h00;
		r_chr[13'h08ec] = 8'h00;
		r_chr[13'h08ed] = 8'h00;
		r_chr[13'h08ee] = 8'h00;
		r_chr[13'h08ef] = 8'h00;
		r_chr[13'h08f0] = 8'h00;
		r_chr[13'h08f1] = 8'h00;
		r_chr[13'h08f2] = 8'h00;
		r_chr[13'h08f3] = 8'h00;
		r_chr[13'h08f4] = 8'h00;
		r_chr[13'h08f5] = 8'h00;
		r_chr[13'h08f6] = 8'h00;
		r_chr[13'h08f7] = 8'h00;
		r_chr[13'h08f8] = 8'h00;
		r_chr[13'h08f9] = 8'h00;
		r_chr[13'h08fa] = 8'h00;
		r_chr[13'h08fb] = 8'h00;
		r_chr[13'h08fc] = 8'h00;
		r_chr[13'h08fd] = 8'h00;
		r_chr[13'h08fe] = 8'h00;
		r_chr[13'h08ff] = 8'h00;
		r_chr[13'h0900] = 8'h00;
		r_chr[13'h0901] = 8'h00;
		r_chr[13'h0902] = 8'h00;
		r_chr[13'h0903] = 8'h00;
		r_chr[13'h0904] = 8'h00;
		r_chr[13'h0905] = 8'h00;
		r_chr[13'h0906] = 8'h00;
		r_chr[13'h0907] = 8'h00;
		r_chr[13'h0908] = 8'h00;
		r_chr[13'h0909] = 8'h00;
		r_chr[13'h090a] = 8'h00;
		r_chr[13'h090b] = 8'h00;
		r_chr[13'h090c] = 8'h00;
		r_chr[13'h090d] = 8'h00;
		r_chr[13'h090e] = 8'h00;
		r_chr[13'h090f] = 8'h00;
		r_chr[13'h0910] = 8'h00;
		r_chr[13'h0911] = 8'h00;
		r_chr[13'h0912] = 8'h00;
		r_chr[13'h0913] = 8'h00;
		r_chr[13'h0914] = 8'h00;
		r_chr[13'h0915] = 8'h00;
		r_chr[13'h0916] = 8'h00;
		r_chr[13'h0917] = 8'h00;
		r_chr[13'h0918] = 8'h00;
		r_chr[13'h0919] = 8'h00;
		r_chr[13'h091a] = 8'h00;
		r_chr[13'h091b] = 8'h00;
		r_chr[13'h091c] = 8'h00;
		r_chr[13'h091d] = 8'h00;
		r_chr[13'h091e] = 8'h00;
		r_chr[13'h091f] = 8'h00;
		r_chr[13'h0920] = 8'h00;
		r_chr[13'h0921] = 8'h00;
		r_chr[13'h0922] = 8'h00;
		r_chr[13'h0923] = 8'h00;
		r_chr[13'h0924] = 8'h00;
		r_chr[13'h0925] = 8'h00;
		r_chr[13'h0926] = 8'h00;
		r_chr[13'h0927] = 8'h00;
		r_chr[13'h0928] = 8'h00;
		r_chr[13'h0929] = 8'h00;
		r_chr[13'h092a] = 8'h00;
		r_chr[13'h092b] = 8'h00;
		r_chr[13'h092c] = 8'h00;
		r_chr[13'h092d] = 8'h00;
		r_chr[13'h092e] = 8'h00;
		r_chr[13'h092f] = 8'h00;
		r_chr[13'h0930] = 8'h00;
		r_chr[13'h0931] = 8'h00;
		r_chr[13'h0932] = 8'h00;
		r_chr[13'h0933] = 8'h00;
		r_chr[13'h0934] = 8'h00;
		r_chr[13'h0935] = 8'h00;
		r_chr[13'h0936] = 8'h00;
		r_chr[13'h0937] = 8'h00;
		r_chr[13'h0938] = 8'h00;
		r_chr[13'h0939] = 8'h00;
		r_chr[13'h093a] = 8'h00;
		r_chr[13'h093b] = 8'h00;
		r_chr[13'h093c] = 8'h00;
		r_chr[13'h093d] = 8'h00;
		r_chr[13'h093e] = 8'h00;
		r_chr[13'h093f] = 8'h00;
		r_chr[13'h0940] = 8'h00;
		r_chr[13'h0941] = 8'h00;
		r_chr[13'h0942] = 8'h00;
		r_chr[13'h0943] = 8'h00;
		r_chr[13'h0944] = 8'h00;
		r_chr[13'h0945] = 8'h00;
		r_chr[13'h0946] = 8'h00;
		r_chr[13'h0947] = 8'h00;
		r_chr[13'h0948] = 8'h00;
		r_chr[13'h0949] = 8'h00;
		r_chr[13'h094a] = 8'h00;
		r_chr[13'h094b] = 8'h00;
		r_chr[13'h094c] = 8'h00;
		r_chr[13'h094d] = 8'h00;
		r_chr[13'h094e] = 8'h00;
		r_chr[13'h094f] = 8'h00;
		r_chr[13'h0950] = 8'h00;
		r_chr[13'h0951] = 8'h00;
		r_chr[13'h0952] = 8'h00;
		r_chr[13'h0953] = 8'h00;
		r_chr[13'h0954] = 8'h00;
		r_chr[13'h0955] = 8'h00;
		r_chr[13'h0956] = 8'h00;
		r_chr[13'h0957] = 8'h00;
		r_chr[13'h0958] = 8'h00;
		r_chr[13'h0959] = 8'h00;
		r_chr[13'h095a] = 8'h00;
		r_chr[13'h095b] = 8'h00;
		r_chr[13'h095c] = 8'h00;
		r_chr[13'h095d] = 8'h00;
		r_chr[13'h095e] = 8'h00;
		r_chr[13'h095f] = 8'h00;
		r_chr[13'h0960] = 8'h00;
		r_chr[13'h0961] = 8'h00;
		r_chr[13'h0962] = 8'h00;
		r_chr[13'h0963] = 8'h00;
		r_chr[13'h0964] = 8'h00;
		r_chr[13'h0965] = 8'h00;
		r_chr[13'h0966] = 8'h00;
		r_chr[13'h0967] = 8'h00;
		r_chr[13'h0968] = 8'h00;
		r_chr[13'h0969] = 8'h00;
		r_chr[13'h096a] = 8'h00;
		r_chr[13'h096b] = 8'h00;
		r_chr[13'h096c] = 8'h00;
		r_chr[13'h096d] = 8'h00;
		r_chr[13'h096e] = 8'h00;
		r_chr[13'h096f] = 8'h00;
		r_chr[13'h0970] = 8'h00;
		r_chr[13'h0971] = 8'h00;
		r_chr[13'h0972] = 8'h00;
		r_chr[13'h0973] = 8'h00;
		r_chr[13'h0974] = 8'h00;
		r_chr[13'h0975] = 8'h00;
		r_chr[13'h0976] = 8'h00;
		r_chr[13'h0977] = 8'h00;
		r_chr[13'h0978] = 8'h00;
		r_chr[13'h0979] = 8'h00;
		r_chr[13'h097a] = 8'h00;
		r_chr[13'h097b] = 8'h00;
		r_chr[13'h097c] = 8'h00;
		r_chr[13'h097d] = 8'h00;
		r_chr[13'h097e] = 8'h00;
		r_chr[13'h097f] = 8'h00;
		r_chr[13'h0980] = 8'h00;
		r_chr[13'h0981] = 8'h00;
		r_chr[13'h0982] = 8'h00;
		r_chr[13'h0983] = 8'h00;
		r_chr[13'h0984] = 8'h00;
		r_chr[13'h0985] = 8'h00;
		r_chr[13'h0986] = 8'h00;
		r_chr[13'h0987] = 8'h00;
		r_chr[13'h0988] = 8'h00;
		r_chr[13'h0989] = 8'h00;
		r_chr[13'h098a] = 8'h00;
		r_chr[13'h098b] = 8'h00;
		r_chr[13'h098c] = 8'h00;
		r_chr[13'h098d] = 8'h00;
		r_chr[13'h098e] = 8'h00;
		r_chr[13'h098f] = 8'h00;
		r_chr[13'h0990] = 8'h00;
		r_chr[13'h0991] = 8'h00;
		r_chr[13'h0992] = 8'h00;
		r_chr[13'h0993] = 8'h00;
		r_chr[13'h0994] = 8'h00;
		r_chr[13'h0995] = 8'h00;
		r_chr[13'h0996] = 8'h00;
		r_chr[13'h0997] = 8'h00;
		r_chr[13'h0998] = 8'h00;
		r_chr[13'h0999] = 8'h00;
		r_chr[13'h099a] = 8'h00;
		r_chr[13'h099b] = 8'h00;
		r_chr[13'h099c] = 8'h00;
		r_chr[13'h099d] = 8'h00;
		r_chr[13'h099e] = 8'h00;
		r_chr[13'h099f] = 8'h00;
		r_chr[13'h09a0] = 8'h00;
		r_chr[13'h09a1] = 8'h00;
		r_chr[13'h09a2] = 8'h00;
		r_chr[13'h09a3] = 8'h00;
		r_chr[13'h09a4] = 8'h00;
		r_chr[13'h09a5] = 8'h00;
		r_chr[13'h09a6] = 8'h00;
		r_chr[13'h09a7] = 8'h00;
		r_chr[13'h09a8] = 8'h00;
		r_chr[13'h09a9] = 8'h00;
		r_chr[13'h09aa] = 8'h00;
		r_chr[13'h09ab] = 8'h00;
		r_chr[13'h09ac] = 8'h00;
		r_chr[13'h09ad] = 8'h00;
		r_chr[13'h09ae] = 8'h00;
		r_chr[13'h09af] = 8'h00;
		r_chr[13'h09b0] = 8'h00;
		r_chr[13'h09b1] = 8'h00;
		r_chr[13'h09b2] = 8'h00;
		r_chr[13'h09b3] = 8'h00;
		r_chr[13'h09b4] = 8'h00;
		r_chr[13'h09b5] = 8'h00;
		r_chr[13'h09b6] = 8'h00;
		r_chr[13'h09b7] = 8'h00;
		r_chr[13'h09b8] = 8'h00;
		r_chr[13'h09b9] = 8'h00;
		r_chr[13'h09ba] = 8'h00;
		r_chr[13'h09bb] = 8'h00;
		r_chr[13'h09bc] = 8'h00;
		r_chr[13'h09bd] = 8'h00;
		r_chr[13'h09be] = 8'h00;
		r_chr[13'h09bf] = 8'h00;
		r_chr[13'h09c0] = 8'h00;
		r_chr[13'h09c1] = 8'h00;
		r_chr[13'h09c2] = 8'h00;
		r_chr[13'h09c3] = 8'h00;
		r_chr[13'h09c4] = 8'h00;
		r_chr[13'h09c5] = 8'h00;
		r_chr[13'h09c6] = 8'h00;
		r_chr[13'h09c7] = 8'h00;
		r_chr[13'h09c8] = 8'h00;
		r_chr[13'h09c9] = 8'h00;
		r_chr[13'h09ca] = 8'h00;
		r_chr[13'h09cb] = 8'h00;
		r_chr[13'h09cc] = 8'h00;
		r_chr[13'h09cd] = 8'h00;
		r_chr[13'h09ce] = 8'h00;
		r_chr[13'h09cf] = 8'h00;
		r_chr[13'h09d0] = 8'h00;
		r_chr[13'h09d1] = 8'h00;
		r_chr[13'h09d2] = 8'h00;
		r_chr[13'h09d3] = 8'h00;
		r_chr[13'h09d4] = 8'h00;
		r_chr[13'h09d5] = 8'h00;
		r_chr[13'h09d6] = 8'h00;
		r_chr[13'h09d7] = 8'h00;
		r_chr[13'h09d8] = 8'h00;
		r_chr[13'h09d9] = 8'h00;
		r_chr[13'h09da] = 8'h00;
		r_chr[13'h09db] = 8'h00;
		r_chr[13'h09dc] = 8'h00;
		r_chr[13'h09dd] = 8'h00;
		r_chr[13'h09de] = 8'h00;
		r_chr[13'h09df] = 8'h00;
		r_chr[13'h09e0] = 8'h00;
		r_chr[13'h09e1] = 8'h00;
		r_chr[13'h09e2] = 8'h00;
		r_chr[13'h09e3] = 8'h00;
		r_chr[13'h09e4] = 8'h00;
		r_chr[13'h09e5] = 8'h00;
		r_chr[13'h09e6] = 8'h00;
		r_chr[13'h09e7] = 8'h00;
		r_chr[13'h09e8] = 8'h00;
		r_chr[13'h09e9] = 8'h00;
		r_chr[13'h09ea] = 8'h00;
		r_chr[13'h09eb] = 8'h00;
		r_chr[13'h09ec] = 8'h00;
		r_chr[13'h09ed] = 8'h00;
		r_chr[13'h09ee] = 8'h00;
		r_chr[13'h09ef] = 8'h00;
		r_chr[13'h09f0] = 8'h00;
		r_chr[13'h09f1] = 8'h00;
		r_chr[13'h09f2] = 8'h00;
		r_chr[13'h09f3] = 8'h00;
		r_chr[13'h09f4] = 8'h00;
		r_chr[13'h09f5] = 8'h00;
		r_chr[13'h09f6] = 8'h00;
		r_chr[13'h09f7] = 8'h00;
		r_chr[13'h09f8] = 8'h00;
		r_chr[13'h09f9] = 8'h00;
		r_chr[13'h09fa] = 8'h00;
		r_chr[13'h09fb] = 8'h00;
		r_chr[13'h09fc] = 8'h00;
		r_chr[13'h09fd] = 8'h00;
		r_chr[13'h09fe] = 8'h00;
		r_chr[13'h09ff] = 8'h00;
		r_chr[13'h0a00] = 8'h00;
		r_chr[13'h0a01] = 8'h00;
		r_chr[13'h0a02] = 8'h00;
		r_chr[13'h0a03] = 8'h00;
		r_chr[13'h0a04] = 8'h00;
		r_chr[13'h0a05] = 8'h00;
		r_chr[13'h0a06] = 8'h00;
		r_chr[13'h0a07] = 8'h00;
		r_chr[13'h0a08] = 8'h00;
		r_chr[13'h0a09] = 8'h00;
		r_chr[13'h0a0a] = 8'h00;
		r_chr[13'h0a0b] = 8'h00;
		r_chr[13'h0a0c] = 8'h00;
		r_chr[13'h0a0d] = 8'h00;
		r_chr[13'h0a0e] = 8'h00;
		r_chr[13'h0a0f] = 8'h00;
		r_chr[13'h0a10] = 8'h00;
		r_chr[13'h0a11] = 8'h00;
		r_chr[13'h0a12] = 8'h00;
		r_chr[13'h0a13] = 8'h00;
		r_chr[13'h0a14] = 8'h00;
		r_chr[13'h0a15] = 8'h00;
		r_chr[13'h0a16] = 8'h00;
		r_chr[13'h0a17] = 8'h00;
		r_chr[13'h0a18] = 8'h00;
		r_chr[13'h0a19] = 8'h00;
		r_chr[13'h0a1a] = 8'h00;
		r_chr[13'h0a1b] = 8'h00;
		r_chr[13'h0a1c] = 8'h00;
		r_chr[13'h0a1d] = 8'h00;
		r_chr[13'h0a1e] = 8'h00;
		r_chr[13'h0a1f] = 8'h00;
		r_chr[13'h0a20] = 8'h00;
		r_chr[13'h0a21] = 8'h00;
		r_chr[13'h0a22] = 8'h00;
		r_chr[13'h0a23] = 8'h00;
		r_chr[13'h0a24] = 8'h00;
		r_chr[13'h0a25] = 8'h00;
		r_chr[13'h0a26] = 8'h00;
		r_chr[13'h0a27] = 8'h00;
		r_chr[13'h0a28] = 8'h00;
		r_chr[13'h0a29] = 8'h00;
		r_chr[13'h0a2a] = 8'h00;
		r_chr[13'h0a2b] = 8'h00;
		r_chr[13'h0a2c] = 8'h00;
		r_chr[13'h0a2d] = 8'h00;
		r_chr[13'h0a2e] = 8'h00;
		r_chr[13'h0a2f] = 8'h00;
		r_chr[13'h0a30] = 8'h00;
		r_chr[13'h0a31] = 8'h00;
		r_chr[13'h0a32] = 8'h00;
		r_chr[13'h0a33] = 8'h00;
		r_chr[13'h0a34] = 8'h00;
		r_chr[13'h0a35] = 8'h00;
		r_chr[13'h0a36] = 8'h00;
		r_chr[13'h0a37] = 8'h00;
		r_chr[13'h0a38] = 8'h00;
		r_chr[13'h0a39] = 8'h00;
		r_chr[13'h0a3a] = 8'h00;
		r_chr[13'h0a3b] = 8'h00;
		r_chr[13'h0a3c] = 8'h00;
		r_chr[13'h0a3d] = 8'h00;
		r_chr[13'h0a3e] = 8'h00;
		r_chr[13'h0a3f] = 8'h00;
		r_chr[13'h0a40] = 8'h00;
		r_chr[13'h0a41] = 8'h00;
		r_chr[13'h0a42] = 8'h00;
		r_chr[13'h0a43] = 8'h00;
		r_chr[13'h0a44] = 8'h00;
		r_chr[13'h0a45] = 8'h00;
		r_chr[13'h0a46] = 8'h00;
		r_chr[13'h0a47] = 8'h00;
		r_chr[13'h0a48] = 8'h00;
		r_chr[13'h0a49] = 8'h00;
		r_chr[13'h0a4a] = 8'h00;
		r_chr[13'h0a4b] = 8'h00;
		r_chr[13'h0a4c] = 8'h00;
		r_chr[13'h0a4d] = 8'h00;
		r_chr[13'h0a4e] = 8'h00;
		r_chr[13'h0a4f] = 8'h00;
		r_chr[13'h0a50] = 8'h00;
		r_chr[13'h0a51] = 8'h00;
		r_chr[13'h0a52] = 8'h00;
		r_chr[13'h0a53] = 8'h00;
		r_chr[13'h0a54] = 8'h00;
		r_chr[13'h0a55] = 8'h00;
		r_chr[13'h0a56] = 8'h00;
		r_chr[13'h0a57] = 8'h00;
		r_chr[13'h0a58] = 8'h00;
		r_chr[13'h0a59] = 8'h00;
		r_chr[13'h0a5a] = 8'h00;
		r_chr[13'h0a5b] = 8'h00;
		r_chr[13'h0a5c] = 8'h00;
		r_chr[13'h0a5d] = 8'h00;
		r_chr[13'h0a5e] = 8'h00;
		r_chr[13'h0a5f] = 8'h00;
		r_chr[13'h0a60] = 8'h00;
		r_chr[13'h0a61] = 8'h00;
		r_chr[13'h0a62] = 8'h00;
		r_chr[13'h0a63] = 8'h00;
		r_chr[13'h0a64] = 8'h00;
		r_chr[13'h0a65] = 8'h00;
		r_chr[13'h0a66] = 8'h00;
		r_chr[13'h0a67] = 8'h00;
		r_chr[13'h0a68] = 8'h00;
		r_chr[13'h0a69] = 8'h00;
		r_chr[13'h0a6a] = 8'h00;
		r_chr[13'h0a6b] = 8'h00;
		r_chr[13'h0a6c] = 8'h00;
		r_chr[13'h0a6d] = 8'h00;
		r_chr[13'h0a6e] = 8'h00;
		r_chr[13'h0a6f] = 8'h00;
		r_chr[13'h0a70] = 8'h00;
		r_chr[13'h0a71] = 8'h00;
		r_chr[13'h0a72] = 8'h00;
		r_chr[13'h0a73] = 8'h00;
		r_chr[13'h0a74] = 8'h00;
		r_chr[13'h0a75] = 8'h00;
		r_chr[13'h0a76] = 8'h00;
		r_chr[13'h0a77] = 8'h00;
		r_chr[13'h0a78] = 8'h00;
		r_chr[13'h0a79] = 8'h00;
		r_chr[13'h0a7a] = 8'h00;
		r_chr[13'h0a7b] = 8'h00;
		r_chr[13'h0a7c] = 8'h00;
		r_chr[13'h0a7d] = 8'h00;
		r_chr[13'h0a7e] = 8'h00;
		r_chr[13'h0a7f] = 8'h00;
		r_chr[13'h0a80] = 8'h00;
		r_chr[13'h0a81] = 8'h00;
		r_chr[13'h0a82] = 8'h00;
		r_chr[13'h0a83] = 8'h00;
		r_chr[13'h0a84] = 8'h00;
		r_chr[13'h0a85] = 8'h00;
		r_chr[13'h0a86] = 8'h00;
		r_chr[13'h0a87] = 8'h00;
		r_chr[13'h0a88] = 8'h00;
		r_chr[13'h0a89] = 8'h00;
		r_chr[13'h0a8a] = 8'h00;
		r_chr[13'h0a8b] = 8'h00;
		r_chr[13'h0a8c] = 8'h00;
		r_chr[13'h0a8d] = 8'h00;
		r_chr[13'h0a8e] = 8'h00;
		r_chr[13'h0a8f] = 8'h00;
		r_chr[13'h0a90] = 8'h00;
		r_chr[13'h0a91] = 8'h00;
		r_chr[13'h0a92] = 8'h00;
		r_chr[13'h0a93] = 8'h00;
		r_chr[13'h0a94] = 8'h00;
		r_chr[13'h0a95] = 8'h00;
		r_chr[13'h0a96] = 8'h00;
		r_chr[13'h0a97] = 8'h00;
		r_chr[13'h0a98] = 8'h00;
		r_chr[13'h0a99] = 8'h00;
		r_chr[13'h0a9a] = 8'h00;
		r_chr[13'h0a9b] = 8'h00;
		r_chr[13'h0a9c] = 8'h00;
		r_chr[13'h0a9d] = 8'h00;
		r_chr[13'h0a9e] = 8'h00;
		r_chr[13'h0a9f] = 8'h00;
		r_chr[13'h0aa0] = 8'h00;
		r_chr[13'h0aa1] = 8'h00;
		r_chr[13'h0aa2] = 8'h00;
		r_chr[13'h0aa3] = 8'h00;
		r_chr[13'h0aa4] = 8'h00;
		r_chr[13'h0aa5] = 8'h00;
		r_chr[13'h0aa6] = 8'h00;
		r_chr[13'h0aa7] = 8'h00;
		r_chr[13'h0aa8] = 8'h00;
		r_chr[13'h0aa9] = 8'h00;
		r_chr[13'h0aaa] = 8'h00;
		r_chr[13'h0aab] = 8'h00;
		r_chr[13'h0aac] = 8'h00;
		r_chr[13'h0aad] = 8'h00;
		r_chr[13'h0aae] = 8'h00;
		r_chr[13'h0aaf] = 8'h00;
		r_chr[13'h0ab0] = 8'h00;
		r_chr[13'h0ab1] = 8'h00;
		r_chr[13'h0ab2] = 8'h00;
		r_chr[13'h0ab3] = 8'h00;
		r_chr[13'h0ab4] = 8'h00;
		r_chr[13'h0ab5] = 8'h00;
		r_chr[13'h0ab6] = 8'h00;
		r_chr[13'h0ab7] = 8'h00;
		r_chr[13'h0ab8] = 8'h00;
		r_chr[13'h0ab9] = 8'h00;
		r_chr[13'h0aba] = 8'h00;
		r_chr[13'h0abb] = 8'h00;
		r_chr[13'h0abc] = 8'h00;
		r_chr[13'h0abd] = 8'h00;
		r_chr[13'h0abe] = 8'h00;
		r_chr[13'h0abf] = 8'h00;
		r_chr[13'h0ac0] = 8'h00;
		r_chr[13'h0ac1] = 8'h00;
		r_chr[13'h0ac2] = 8'h00;
		r_chr[13'h0ac3] = 8'h00;
		r_chr[13'h0ac4] = 8'h00;
		r_chr[13'h0ac5] = 8'h00;
		r_chr[13'h0ac6] = 8'h00;
		r_chr[13'h0ac7] = 8'h00;
		r_chr[13'h0ac8] = 8'h00;
		r_chr[13'h0ac9] = 8'h00;
		r_chr[13'h0aca] = 8'h00;
		r_chr[13'h0acb] = 8'h00;
		r_chr[13'h0acc] = 8'h00;
		r_chr[13'h0acd] = 8'h00;
		r_chr[13'h0ace] = 8'h00;
		r_chr[13'h0acf] = 8'h00;
		r_chr[13'h0ad0] = 8'h00;
		r_chr[13'h0ad1] = 8'h00;
		r_chr[13'h0ad2] = 8'h00;
		r_chr[13'h0ad3] = 8'h00;
		r_chr[13'h0ad4] = 8'h00;
		r_chr[13'h0ad5] = 8'h00;
		r_chr[13'h0ad6] = 8'h00;
		r_chr[13'h0ad7] = 8'h00;
		r_chr[13'h0ad8] = 8'h00;
		r_chr[13'h0ad9] = 8'h00;
		r_chr[13'h0ada] = 8'h00;
		r_chr[13'h0adb] = 8'h00;
		r_chr[13'h0adc] = 8'h00;
		r_chr[13'h0add] = 8'h00;
		r_chr[13'h0ade] = 8'h00;
		r_chr[13'h0adf] = 8'h00;
		r_chr[13'h0ae0] = 8'h00;
		r_chr[13'h0ae1] = 8'h00;
		r_chr[13'h0ae2] = 8'h00;
		r_chr[13'h0ae3] = 8'h00;
		r_chr[13'h0ae4] = 8'h00;
		r_chr[13'h0ae5] = 8'h00;
		r_chr[13'h0ae6] = 8'h00;
		r_chr[13'h0ae7] = 8'h00;
		r_chr[13'h0ae8] = 8'h00;
		r_chr[13'h0ae9] = 8'h00;
		r_chr[13'h0aea] = 8'h00;
		r_chr[13'h0aeb] = 8'h00;
		r_chr[13'h0aec] = 8'h00;
		r_chr[13'h0aed] = 8'h00;
		r_chr[13'h0aee] = 8'h00;
		r_chr[13'h0aef] = 8'h00;
		r_chr[13'h0af0] = 8'h00;
		r_chr[13'h0af1] = 8'h00;
		r_chr[13'h0af2] = 8'h00;
		r_chr[13'h0af3] = 8'h00;
		r_chr[13'h0af4] = 8'h00;
		r_chr[13'h0af5] = 8'h00;
		r_chr[13'h0af6] = 8'h00;
		r_chr[13'h0af7] = 8'h00;
		r_chr[13'h0af8] = 8'h00;
		r_chr[13'h0af9] = 8'h00;
		r_chr[13'h0afa] = 8'h00;
		r_chr[13'h0afb] = 8'h00;
		r_chr[13'h0afc] = 8'h00;
		r_chr[13'h0afd] = 8'h00;
		r_chr[13'h0afe] = 8'h00;
		r_chr[13'h0aff] = 8'h00;
		r_chr[13'h0b00] = 8'h00;
		r_chr[13'h0b01] = 8'h00;
		r_chr[13'h0b02] = 8'h00;
		r_chr[13'h0b03] = 8'h00;
		r_chr[13'h0b04] = 8'h00;
		r_chr[13'h0b05] = 8'h00;
		r_chr[13'h0b06] = 8'h00;
		r_chr[13'h0b07] = 8'h00;
		r_chr[13'h0b08] = 8'h00;
		r_chr[13'h0b09] = 8'h00;
		r_chr[13'h0b0a] = 8'h00;
		r_chr[13'h0b0b] = 8'h00;
		r_chr[13'h0b0c] = 8'h00;
		r_chr[13'h0b0d] = 8'h00;
		r_chr[13'h0b0e] = 8'h00;
		r_chr[13'h0b0f] = 8'h00;
		r_chr[13'h0b10] = 8'h00;
		r_chr[13'h0b11] = 8'h00;
		r_chr[13'h0b12] = 8'h00;
		r_chr[13'h0b13] = 8'h00;
		r_chr[13'h0b14] = 8'h00;
		r_chr[13'h0b15] = 8'h00;
		r_chr[13'h0b16] = 8'h00;
		r_chr[13'h0b17] = 8'h00;
		r_chr[13'h0b18] = 8'h00;
		r_chr[13'h0b19] = 8'h00;
		r_chr[13'h0b1a] = 8'h00;
		r_chr[13'h0b1b] = 8'h00;
		r_chr[13'h0b1c] = 8'h00;
		r_chr[13'h0b1d] = 8'h00;
		r_chr[13'h0b1e] = 8'h00;
		r_chr[13'h0b1f] = 8'h00;
		r_chr[13'h0b20] = 8'h00;
		r_chr[13'h0b21] = 8'h00;
		r_chr[13'h0b22] = 8'h00;
		r_chr[13'h0b23] = 8'h00;
		r_chr[13'h0b24] = 8'h00;
		r_chr[13'h0b25] = 8'h00;
		r_chr[13'h0b26] = 8'h00;
		r_chr[13'h0b27] = 8'h00;
		r_chr[13'h0b28] = 8'h00;
		r_chr[13'h0b29] = 8'h00;
		r_chr[13'h0b2a] = 8'h00;
		r_chr[13'h0b2b] = 8'h00;
		r_chr[13'h0b2c] = 8'h00;
		r_chr[13'h0b2d] = 8'h00;
		r_chr[13'h0b2e] = 8'h00;
		r_chr[13'h0b2f] = 8'h00;
		r_chr[13'h0b30] = 8'h00;
		r_chr[13'h0b31] = 8'h00;
		r_chr[13'h0b32] = 8'h00;
		r_chr[13'h0b33] = 8'h00;
		r_chr[13'h0b34] = 8'h00;
		r_chr[13'h0b35] = 8'h00;
		r_chr[13'h0b36] = 8'h00;
		r_chr[13'h0b37] = 8'h00;
		r_chr[13'h0b38] = 8'h00;
		r_chr[13'h0b39] = 8'h00;
		r_chr[13'h0b3a] = 8'h00;
		r_chr[13'h0b3b] = 8'h00;
		r_chr[13'h0b3c] = 8'h00;
		r_chr[13'h0b3d] = 8'h00;
		r_chr[13'h0b3e] = 8'h00;
		r_chr[13'h0b3f] = 8'h00;
		r_chr[13'h0b40] = 8'h00;
		r_chr[13'h0b41] = 8'h00;
		r_chr[13'h0b42] = 8'h00;
		r_chr[13'h0b43] = 8'h00;
		r_chr[13'h0b44] = 8'h00;
		r_chr[13'h0b45] = 8'h00;
		r_chr[13'h0b46] = 8'h00;
		r_chr[13'h0b47] = 8'h00;
		r_chr[13'h0b48] = 8'h00;
		r_chr[13'h0b49] = 8'h00;
		r_chr[13'h0b4a] = 8'h00;
		r_chr[13'h0b4b] = 8'h00;
		r_chr[13'h0b4c] = 8'h00;
		r_chr[13'h0b4d] = 8'h00;
		r_chr[13'h0b4e] = 8'h00;
		r_chr[13'h0b4f] = 8'h00;
		r_chr[13'h0b50] = 8'h00;
		r_chr[13'h0b51] = 8'h00;
		r_chr[13'h0b52] = 8'h00;
		r_chr[13'h0b53] = 8'h00;
		r_chr[13'h0b54] = 8'h00;
		r_chr[13'h0b55] = 8'h00;
		r_chr[13'h0b56] = 8'h00;
		r_chr[13'h0b57] = 8'h00;
		r_chr[13'h0b58] = 8'h00;
		r_chr[13'h0b59] = 8'h00;
		r_chr[13'h0b5a] = 8'h00;
		r_chr[13'h0b5b] = 8'h00;
		r_chr[13'h0b5c] = 8'h00;
		r_chr[13'h0b5d] = 8'h00;
		r_chr[13'h0b5e] = 8'h00;
		r_chr[13'h0b5f] = 8'h00;
		r_chr[13'h0b60] = 8'h00;
		r_chr[13'h0b61] = 8'h00;
		r_chr[13'h0b62] = 8'h00;
		r_chr[13'h0b63] = 8'h00;
		r_chr[13'h0b64] = 8'h00;
		r_chr[13'h0b65] = 8'h00;
		r_chr[13'h0b66] = 8'h00;
		r_chr[13'h0b67] = 8'h00;
		r_chr[13'h0b68] = 8'h00;
		r_chr[13'h0b69] = 8'h00;
		r_chr[13'h0b6a] = 8'h00;
		r_chr[13'h0b6b] = 8'h00;
		r_chr[13'h0b6c] = 8'h00;
		r_chr[13'h0b6d] = 8'h00;
		r_chr[13'h0b6e] = 8'h00;
		r_chr[13'h0b6f] = 8'h00;
		r_chr[13'h0b70] = 8'h00;
		r_chr[13'h0b71] = 8'h00;
		r_chr[13'h0b72] = 8'h00;
		r_chr[13'h0b73] = 8'h00;
		r_chr[13'h0b74] = 8'h00;
		r_chr[13'h0b75] = 8'h00;
		r_chr[13'h0b76] = 8'h00;
		r_chr[13'h0b77] = 8'h00;
		r_chr[13'h0b78] = 8'h00;
		r_chr[13'h0b79] = 8'h00;
		r_chr[13'h0b7a] = 8'h00;
		r_chr[13'h0b7b] = 8'h00;
		r_chr[13'h0b7c] = 8'h00;
		r_chr[13'h0b7d] = 8'h00;
		r_chr[13'h0b7e] = 8'h00;
		r_chr[13'h0b7f] = 8'h00;
		r_chr[13'h0b80] = 8'h00;
		r_chr[13'h0b81] = 8'h00;
		r_chr[13'h0b82] = 8'h00;
		r_chr[13'h0b83] = 8'h00;
		r_chr[13'h0b84] = 8'h00;
		r_chr[13'h0b85] = 8'h00;
		r_chr[13'h0b86] = 8'h00;
		r_chr[13'h0b87] = 8'h00;
		r_chr[13'h0b88] = 8'h00;
		r_chr[13'h0b89] = 8'h00;
		r_chr[13'h0b8a] = 8'h00;
		r_chr[13'h0b8b] = 8'h00;
		r_chr[13'h0b8c] = 8'h00;
		r_chr[13'h0b8d] = 8'h00;
		r_chr[13'h0b8e] = 8'h00;
		r_chr[13'h0b8f] = 8'h00;
		r_chr[13'h0b90] = 8'h00;
		r_chr[13'h0b91] = 8'h00;
		r_chr[13'h0b92] = 8'h00;
		r_chr[13'h0b93] = 8'h00;
		r_chr[13'h0b94] = 8'h00;
		r_chr[13'h0b95] = 8'h00;
		r_chr[13'h0b96] = 8'h00;
		r_chr[13'h0b97] = 8'h00;
		r_chr[13'h0b98] = 8'h00;
		r_chr[13'h0b99] = 8'h00;
		r_chr[13'h0b9a] = 8'h00;
		r_chr[13'h0b9b] = 8'h00;
		r_chr[13'h0b9c] = 8'h00;
		r_chr[13'h0b9d] = 8'h00;
		r_chr[13'h0b9e] = 8'h00;
		r_chr[13'h0b9f] = 8'h00;
		r_chr[13'h0ba0] = 8'h00;
		r_chr[13'h0ba1] = 8'h00;
		r_chr[13'h0ba2] = 8'h00;
		r_chr[13'h0ba3] = 8'h00;
		r_chr[13'h0ba4] = 8'h00;
		r_chr[13'h0ba5] = 8'h00;
		r_chr[13'h0ba6] = 8'h00;
		r_chr[13'h0ba7] = 8'h00;
		r_chr[13'h0ba8] = 8'h00;
		r_chr[13'h0ba9] = 8'h00;
		r_chr[13'h0baa] = 8'h00;
		r_chr[13'h0bab] = 8'h00;
		r_chr[13'h0bac] = 8'h00;
		r_chr[13'h0bad] = 8'h00;
		r_chr[13'h0bae] = 8'h00;
		r_chr[13'h0baf] = 8'h00;
		r_chr[13'h0bb0] = 8'h00;
		r_chr[13'h0bb1] = 8'h00;
		r_chr[13'h0bb2] = 8'h00;
		r_chr[13'h0bb3] = 8'h00;
		r_chr[13'h0bb4] = 8'h00;
		r_chr[13'h0bb5] = 8'h00;
		r_chr[13'h0bb6] = 8'h00;
		r_chr[13'h0bb7] = 8'h00;
		r_chr[13'h0bb8] = 8'h00;
		r_chr[13'h0bb9] = 8'h00;
		r_chr[13'h0bba] = 8'h00;
		r_chr[13'h0bbb] = 8'h00;
		r_chr[13'h0bbc] = 8'h00;
		r_chr[13'h0bbd] = 8'h00;
		r_chr[13'h0bbe] = 8'h00;
		r_chr[13'h0bbf] = 8'h00;
		r_chr[13'h0bc0] = 8'h00;
		r_chr[13'h0bc1] = 8'h00;
		r_chr[13'h0bc2] = 8'h00;
		r_chr[13'h0bc3] = 8'h00;
		r_chr[13'h0bc4] = 8'h00;
		r_chr[13'h0bc5] = 8'h00;
		r_chr[13'h0bc6] = 8'h00;
		r_chr[13'h0bc7] = 8'h00;
		r_chr[13'h0bc8] = 8'h00;
		r_chr[13'h0bc9] = 8'h00;
		r_chr[13'h0bca] = 8'h00;
		r_chr[13'h0bcb] = 8'h00;
		r_chr[13'h0bcc] = 8'h00;
		r_chr[13'h0bcd] = 8'h00;
		r_chr[13'h0bce] = 8'h00;
		r_chr[13'h0bcf] = 8'h00;
		r_chr[13'h0bd0] = 8'h00;
		r_chr[13'h0bd1] = 8'h00;
		r_chr[13'h0bd2] = 8'h00;
		r_chr[13'h0bd3] = 8'h00;
		r_chr[13'h0bd4] = 8'h00;
		r_chr[13'h0bd5] = 8'h00;
		r_chr[13'h0bd6] = 8'h00;
		r_chr[13'h0bd7] = 8'h00;
		r_chr[13'h0bd8] = 8'h00;
		r_chr[13'h0bd9] = 8'h00;
		r_chr[13'h0bda] = 8'h00;
		r_chr[13'h0bdb] = 8'h00;
		r_chr[13'h0bdc] = 8'h00;
		r_chr[13'h0bdd] = 8'h00;
		r_chr[13'h0bde] = 8'h00;
		r_chr[13'h0bdf] = 8'h00;
		r_chr[13'h0be0] = 8'h00;
		r_chr[13'h0be1] = 8'h00;
		r_chr[13'h0be2] = 8'h00;
		r_chr[13'h0be3] = 8'h00;
		r_chr[13'h0be4] = 8'h00;
		r_chr[13'h0be5] = 8'h00;
		r_chr[13'h0be6] = 8'h00;
		r_chr[13'h0be7] = 8'h00;
		r_chr[13'h0be8] = 8'h00;
		r_chr[13'h0be9] = 8'h00;
		r_chr[13'h0bea] = 8'h00;
		r_chr[13'h0beb] = 8'h00;
		r_chr[13'h0bec] = 8'h00;
		r_chr[13'h0bed] = 8'h00;
		r_chr[13'h0bee] = 8'h00;
		r_chr[13'h0bef] = 8'h00;
		r_chr[13'h0bf0] = 8'h00;
		r_chr[13'h0bf1] = 8'h00;
		r_chr[13'h0bf2] = 8'h00;
		r_chr[13'h0bf3] = 8'h00;
		r_chr[13'h0bf4] = 8'h00;
		r_chr[13'h0bf5] = 8'h00;
		r_chr[13'h0bf6] = 8'h00;
		r_chr[13'h0bf7] = 8'h00;
		r_chr[13'h0bf8] = 8'h00;
		r_chr[13'h0bf9] = 8'h00;
		r_chr[13'h0bfa] = 8'h00;
		r_chr[13'h0bfb] = 8'h00;
		r_chr[13'h0bfc] = 8'h00;
		r_chr[13'h0bfd] = 8'h00;
		r_chr[13'h0bfe] = 8'h00;
		r_chr[13'h0bff] = 8'h00;
		r_chr[13'h0c00] = 8'h00;
		r_chr[13'h0c01] = 8'h00;
		r_chr[13'h0c02] = 8'h00;
		r_chr[13'h0c03] = 8'h00;
		r_chr[13'h0c04] = 8'h00;
		r_chr[13'h0c05] = 8'h00;
		r_chr[13'h0c06] = 8'h00;
		r_chr[13'h0c07] = 8'h00;
		r_chr[13'h0c08] = 8'h00;
		r_chr[13'h0c09] = 8'h00;
		r_chr[13'h0c0a] = 8'h00;
		r_chr[13'h0c0b] = 8'h00;
		r_chr[13'h0c0c] = 8'h00;
		r_chr[13'h0c0d] = 8'h00;
		r_chr[13'h0c0e] = 8'h00;
		r_chr[13'h0c0f] = 8'h00;
		r_chr[13'h0c10] = 8'h00;
		r_chr[13'h0c11] = 8'h00;
		r_chr[13'h0c12] = 8'h00;
		r_chr[13'h0c13] = 8'h00;
		r_chr[13'h0c14] = 8'h00;
		r_chr[13'h0c15] = 8'h00;
		r_chr[13'h0c16] = 8'h00;
		r_chr[13'h0c17] = 8'h00;
		r_chr[13'h0c18] = 8'h00;
		r_chr[13'h0c19] = 8'h00;
		r_chr[13'h0c1a] = 8'h00;
		r_chr[13'h0c1b] = 8'h00;
		r_chr[13'h0c1c] = 8'h00;
		r_chr[13'h0c1d] = 8'h00;
		r_chr[13'h0c1e] = 8'h00;
		r_chr[13'h0c1f] = 8'h00;
		r_chr[13'h0c20] = 8'h00;
		r_chr[13'h0c21] = 8'h00;
		r_chr[13'h0c22] = 8'h00;
		r_chr[13'h0c23] = 8'h00;
		r_chr[13'h0c24] = 8'h00;
		r_chr[13'h0c25] = 8'h00;
		r_chr[13'h0c26] = 8'h00;
		r_chr[13'h0c27] = 8'h00;
		r_chr[13'h0c28] = 8'h00;
		r_chr[13'h0c29] = 8'h00;
		r_chr[13'h0c2a] = 8'h00;
		r_chr[13'h0c2b] = 8'h00;
		r_chr[13'h0c2c] = 8'h00;
		r_chr[13'h0c2d] = 8'h00;
		r_chr[13'h0c2e] = 8'h00;
		r_chr[13'h0c2f] = 8'h00;
		r_chr[13'h0c30] = 8'h00;
		r_chr[13'h0c31] = 8'h00;
		r_chr[13'h0c32] = 8'h00;
		r_chr[13'h0c33] = 8'h00;
		r_chr[13'h0c34] = 8'h00;
		r_chr[13'h0c35] = 8'h00;
		r_chr[13'h0c36] = 8'h00;
		r_chr[13'h0c37] = 8'h00;
		r_chr[13'h0c38] = 8'h00;
		r_chr[13'h0c39] = 8'h00;
		r_chr[13'h0c3a] = 8'h00;
		r_chr[13'h0c3b] = 8'h00;
		r_chr[13'h0c3c] = 8'h00;
		r_chr[13'h0c3d] = 8'h00;
		r_chr[13'h0c3e] = 8'h00;
		r_chr[13'h0c3f] = 8'h00;
		r_chr[13'h0c40] = 8'h00;
		r_chr[13'h0c41] = 8'h00;
		r_chr[13'h0c42] = 8'h00;
		r_chr[13'h0c43] = 8'h00;
		r_chr[13'h0c44] = 8'h00;
		r_chr[13'h0c45] = 8'h00;
		r_chr[13'h0c46] = 8'h00;
		r_chr[13'h0c47] = 8'h00;
		r_chr[13'h0c48] = 8'h00;
		r_chr[13'h0c49] = 8'h00;
		r_chr[13'h0c4a] = 8'h00;
		r_chr[13'h0c4b] = 8'h00;
		r_chr[13'h0c4c] = 8'h00;
		r_chr[13'h0c4d] = 8'h00;
		r_chr[13'h0c4e] = 8'h00;
		r_chr[13'h0c4f] = 8'h00;
		r_chr[13'h0c50] = 8'h00;
		r_chr[13'h0c51] = 8'h00;
		r_chr[13'h0c52] = 8'h00;
		r_chr[13'h0c53] = 8'h00;
		r_chr[13'h0c54] = 8'h00;
		r_chr[13'h0c55] = 8'h00;
		r_chr[13'h0c56] = 8'h00;
		r_chr[13'h0c57] = 8'h00;
		r_chr[13'h0c58] = 8'h00;
		r_chr[13'h0c59] = 8'h00;
		r_chr[13'h0c5a] = 8'h00;
		r_chr[13'h0c5b] = 8'h00;
		r_chr[13'h0c5c] = 8'h00;
		r_chr[13'h0c5d] = 8'h00;
		r_chr[13'h0c5e] = 8'h00;
		r_chr[13'h0c5f] = 8'h00;
		r_chr[13'h0c60] = 8'h00;
		r_chr[13'h0c61] = 8'h00;
		r_chr[13'h0c62] = 8'h00;
		r_chr[13'h0c63] = 8'h00;
		r_chr[13'h0c64] = 8'h00;
		r_chr[13'h0c65] = 8'h00;
		r_chr[13'h0c66] = 8'h00;
		r_chr[13'h0c67] = 8'h00;
		r_chr[13'h0c68] = 8'h00;
		r_chr[13'h0c69] = 8'h00;
		r_chr[13'h0c6a] = 8'h00;
		r_chr[13'h0c6b] = 8'h00;
		r_chr[13'h0c6c] = 8'h00;
		r_chr[13'h0c6d] = 8'h00;
		r_chr[13'h0c6e] = 8'h00;
		r_chr[13'h0c6f] = 8'h00;
		r_chr[13'h0c70] = 8'h00;
		r_chr[13'h0c71] = 8'h00;
		r_chr[13'h0c72] = 8'h00;
		r_chr[13'h0c73] = 8'h00;
		r_chr[13'h0c74] = 8'h00;
		r_chr[13'h0c75] = 8'h00;
		r_chr[13'h0c76] = 8'h00;
		r_chr[13'h0c77] = 8'h00;
		r_chr[13'h0c78] = 8'h00;
		r_chr[13'h0c79] = 8'h00;
		r_chr[13'h0c7a] = 8'h00;
		r_chr[13'h0c7b] = 8'h00;
		r_chr[13'h0c7c] = 8'h00;
		r_chr[13'h0c7d] = 8'h00;
		r_chr[13'h0c7e] = 8'h00;
		r_chr[13'h0c7f] = 8'h00;
		r_chr[13'h0c80] = 8'h00;
		r_chr[13'h0c81] = 8'h00;
		r_chr[13'h0c82] = 8'h00;
		r_chr[13'h0c83] = 8'h00;
		r_chr[13'h0c84] = 8'h00;
		r_chr[13'h0c85] = 8'h00;
		r_chr[13'h0c86] = 8'h00;
		r_chr[13'h0c87] = 8'h00;
		r_chr[13'h0c88] = 8'h00;
		r_chr[13'h0c89] = 8'h00;
		r_chr[13'h0c8a] = 8'h00;
		r_chr[13'h0c8b] = 8'h00;
		r_chr[13'h0c8c] = 8'h00;
		r_chr[13'h0c8d] = 8'h00;
		r_chr[13'h0c8e] = 8'h00;
		r_chr[13'h0c8f] = 8'h00;
		r_chr[13'h0c90] = 8'h00;
		r_chr[13'h0c91] = 8'h00;
		r_chr[13'h0c92] = 8'h00;
		r_chr[13'h0c93] = 8'h00;
		r_chr[13'h0c94] = 8'h00;
		r_chr[13'h0c95] = 8'h00;
		r_chr[13'h0c96] = 8'h00;
		r_chr[13'h0c97] = 8'h00;
		r_chr[13'h0c98] = 8'h00;
		r_chr[13'h0c99] = 8'h00;
		r_chr[13'h0c9a] = 8'h00;
		r_chr[13'h0c9b] = 8'h00;
		r_chr[13'h0c9c] = 8'h00;
		r_chr[13'h0c9d] = 8'h00;
		r_chr[13'h0c9e] = 8'h00;
		r_chr[13'h0c9f] = 8'h00;
		r_chr[13'h0ca0] = 8'h00;
		r_chr[13'h0ca1] = 8'h00;
		r_chr[13'h0ca2] = 8'h00;
		r_chr[13'h0ca3] = 8'h00;
		r_chr[13'h0ca4] = 8'h00;
		r_chr[13'h0ca5] = 8'h00;
		r_chr[13'h0ca6] = 8'h00;
		r_chr[13'h0ca7] = 8'h00;
		r_chr[13'h0ca8] = 8'h00;
		r_chr[13'h0ca9] = 8'h00;
		r_chr[13'h0caa] = 8'h00;
		r_chr[13'h0cab] = 8'h00;
		r_chr[13'h0cac] = 8'h00;
		r_chr[13'h0cad] = 8'h00;
		r_chr[13'h0cae] = 8'h00;
		r_chr[13'h0caf] = 8'h00;
		r_chr[13'h0cb0] = 8'h00;
		r_chr[13'h0cb1] = 8'h00;
		r_chr[13'h0cb2] = 8'h00;
		r_chr[13'h0cb3] = 8'h00;
		r_chr[13'h0cb4] = 8'h00;
		r_chr[13'h0cb5] = 8'h00;
		r_chr[13'h0cb6] = 8'h00;
		r_chr[13'h0cb7] = 8'h00;
		r_chr[13'h0cb8] = 8'h00;
		r_chr[13'h0cb9] = 8'h00;
		r_chr[13'h0cba] = 8'h00;
		r_chr[13'h0cbb] = 8'h00;
		r_chr[13'h0cbc] = 8'h00;
		r_chr[13'h0cbd] = 8'h00;
		r_chr[13'h0cbe] = 8'h00;
		r_chr[13'h0cbf] = 8'h00;
		r_chr[13'h0cc0] = 8'h00;
		r_chr[13'h0cc1] = 8'h00;
		r_chr[13'h0cc2] = 8'h00;
		r_chr[13'h0cc3] = 8'h00;
		r_chr[13'h0cc4] = 8'h00;
		r_chr[13'h0cc5] = 8'h00;
		r_chr[13'h0cc6] = 8'h00;
		r_chr[13'h0cc7] = 8'h00;
		r_chr[13'h0cc8] = 8'h00;
		r_chr[13'h0cc9] = 8'h00;
		r_chr[13'h0cca] = 8'h00;
		r_chr[13'h0ccb] = 8'h00;
		r_chr[13'h0ccc] = 8'h00;
		r_chr[13'h0ccd] = 8'h00;
		r_chr[13'h0cce] = 8'h00;
		r_chr[13'h0ccf] = 8'h00;
		r_chr[13'h0cd0] = 8'h00;
		r_chr[13'h0cd1] = 8'h00;
		r_chr[13'h0cd2] = 8'h00;
		r_chr[13'h0cd3] = 8'h00;
		r_chr[13'h0cd4] = 8'h00;
		r_chr[13'h0cd5] = 8'h00;
		r_chr[13'h0cd6] = 8'h00;
		r_chr[13'h0cd7] = 8'h00;
		r_chr[13'h0cd8] = 8'h00;
		r_chr[13'h0cd9] = 8'h00;
		r_chr[13'h0cda] = 8'h00;
		r_chr[13'h0cdb] = 8'h00;
		r_chr[13'h0cdc] = 8'h00;
		r_chr[13'h0cdd] = 8'h00;
		r_chr[13'h0cde] = 8'h00;
		r_chr[13'h0cdf] = 8'h00;
		r_chr[13'h0ce0] = 8'h00;
		r_chr[13'h0ce1] = 8'h00;
		r_chr[13'h0ce2] = 8'h00;
		r_chr[13'h0ce3] = 8'h00;
		r_chr[13'h0ce4] = 8'h00;
		r_chr[13'h0ce5] = 8'h00;
		r_chr[13'h0ce6] = 8'h00;
		r_chr[13'h0ce7] = 8'h00;
		r_chr[13'h0ce8] = 8'h00;
		r_chr[13'h0ce9] = 8'h00;
		r_chr[13'h0cea] = 8'h00;
		r_chr[13'h0ceb] = 8'h00;
		r_chr[13'h0cec] = 8'h00;
		r_chr[13'h0ced] = 8'h00;
		r_chr[13'h0cee] = 8'h00;
		r_chr[13'h0cef] = 8'h00;
		r_chr[13'h0cf0] = 8'h00;
		r_chr[13'h0cf1] = 8'h00;
		r_chr[13'h0cf2] = 8'h00;
		r_chr[13'h0cf3] = 8'h00;
		r_chr[13'h0cf4] = 8'h00;
		r_chr[13'h0cf5] = 8'h00;
		r_chr[13'h0cf6] = 8'h00;
		r_chr[13'h0cf7] = 8'h00;
		r_chr[13'h0cf8] = 8'h00;
		r_chr[13'h0cf9] = 8'h00;
		r_chr[13'h0cfa] = 8'h00;
		r_chr[13'h0cfb] = 8'h00;
		r_chr[13'h0cfc] = 8'h00;
		r_chr[13'h0cfd] = 8'h00;
		r_chr[13'h0cfe] = 8'h00;
		r_chr[13'h0cff] = 8'h00;
		r_chr[13'h0d00] = 8'h00;
		r_chr[13'h0d01] = 8'h00;
		r_chr[13'h0d02] = 8'h00;
		r_chr[13'h0d03] = 8'h00;
		r_chr[13'h0d04] = 8'h00;
		r_chr[13'h0d05] = 8'h00;
		r_chr[13'h0d06] = 8'h00;
		r_chr[13'h0d07] = 8'h00;
		r_chr[13'h0d08] = 8'h00;
		r_chr[13'h0d09] = 8'h00;
		r_chr[13'h0d0a] = 8'h00;
		r_chr[13'h0d0b] = 8'h00;
		r_chr[13'h0d0c] = 8'h00;
		r_chr[13'h0d0d] = 8'h00;
		r_chr[13'h0d0e] = 8'h00;
		r_chr[13'h0d0f] = 8'h00;
		r_chr[13'h0d10] = 8'h00;
		r_chr[13'h0d11] = 8'h00;
		r_chr[13'h0d12] = 8'h00;
		r_chr[13'h0d13] = 8'h00;
		r_chr[13'h0d14] = 8'h00;
		r_chr[13'h0d15] = 8'h00;
		r_chr[13'h0d16] = 8'h00;
		r_chr[13'h0d17] = 8'h00;
		r_chr[13'h0d18] = 8'h00;
		r_chr[13'h0d19] = 8'h00;
		r_chr[13'h0d1a] = 8'h00;
		r_chr[13'h0d1b] = 8'h00;
		r_chr[13'h0d1c] = 8'h00;
		r_chr[13'h0d1d] = 8'h00;
		r_chr[13'h0d1e] = 8'h00;
		r_chr[13'h0d1f] = 8'h00;
		r_chr[13'h0d20] = 8'h00;
		r_chr[13'h0d21] = 8'h00;
		r_chr[13'h0d22] = 8'h00;
		r_chr[13'h0d23] = 8'h00;
		r_chr[13'h0d24] = 8'h00;
		r_chr[13'h0d25] = 8'h00;
		r_chr[13'h0d26] = 8'h00;
		r_chr[13'h0d27] = 8'h00;
		r_chr[13'h0d28] = 8'h00;
		r_chr[13'h0d29] = 8'h00;
		r_chr[13'h0d2a] = 8'h00;
		r_chr[13'h0d2b] = 8'h00;
		r_chr[13'h0d2c] = 8'h00;
		r_chr[13'h0d2d] = 8'h00;
		r_chr[13'h0d2e] = 8'h00;
		r_chr[13'h0d2f] = 8'h00;
		r_chr[13'h0d30] = 8'h00;
		r_chr[13'h0d31] = 8'h00;
		r_chr[13'h0d32] = 8'h00;
		r_chr[13'h0d33] = 8'h00;
		r_chr[13'h0d34] = 8'h00;
		r_chr[13'h0d35] = 8'h00;
		r_chr[13'h0d36] = 8'h00;
		r_chr[13'h0d37] = 8'h00;
		r_chr[13'h0d38] = 8'h00;
		r_chr[13'h0d39] = 8'h00;
		r_chr[13'h0d3a] = 8'h00;
		r_chr[13'h0d3b] = 8'h00;
		r_chr[13'h0d3c] = 8'h00;
		r_chr[13'h0d3d] = 8'h00;
		r_chr[13'h0d3e] = 8'h00;
		r_chr[13'h0d3f] = 8'h00;
		r_chr[13'h0d40] = 8'h00;
		r_chr[13'h0d41] = 8'h00;
		r_chr[13'h0d42] = 8'h00;
		r_chr[13'h0d43] = 8'h00;
		r_chr[13'h0d44] = 8'h00;
		r_chr[13'h0d45] = 8'h00;
		r_chr[13'h0d46] = 8'h00;
		r_chr[13'h0d47] = 8'h00;
		r_chr[13'h0d48] = 8'h00;
		r_chr[13'h0d49] = 8'h00;
		r_chr[13'h0d4a] = 8'h00;
		r_chr[13'h0d4b] = 8'h00;
		r_chr[13'h0d4c] = 8'h00;
		r_chr[13'h0d4d] = 8'h00;
		r_chr[13'h0d4e] = 8'h00;
		r_chr[13'h0d4f] = 8'h00;
		r_chr[13'h0d50] = 8'h00;
		r_chr[13'h0d51] = 8'h00;
		r_chr[13'h0d52] = 8'h00;
		r_chr[13'h0d53] = 8'h00;
		r_chr[13'h0d54] = 8'h00;
		r_chr[13'h0d55] = 8'h00;
		r_chr[13'h0d56] = 8'h00;
		r_chr[13'h0d57] = 8'h00;
		r_chr[13'h0d58] = 8'h00;
		r_chr[13'h0d59] = 8'h00;
		r_chr[13'h0d5a] = 8'h00;
		r_chr[13'h0d5b] = 8'h00;
		r_chr[13'h0d5c] = 8'h00;
		r_chr[13'h0d5d] = 8'h00;
		r_chr[13'h0d5e] = 8'h00;
		r_chr[13'h0d5f] = 8'h00;
		r_chr[13'h0d60] = 8'h00;
		r_chr[13'h0d61] = 8'h00;
		r_chr[13'h0d62] = 8'h00;
		r_chr[13'h0d63] = 8'h00;
		r_chr[13'h0d64] = 8'h00;
		r_chr[13'h0d65] = 8'h00;
		r_chr[13'h0d66] = 8'h00;
		r_chr[13'h0d67] = 8'h00;
		r_chr[13'h0d68] = 8'h00;
		r_chr[13'h0d69] = 8'h00;
		r_chr[13'h0d6a] = 8'h00;
		r_chr[13'h0d6b] = 8'h00;
		r_chr[13'h0d6c] = 8'h00;
		r_chr[13'h0d6d] = 8'h00;
		r_chr[13'h0d6e] = 8'h00;
		r_chr[13'h0d6f] = 8'h00;
		r_chr[13'h0d70] = 8'h00;
		r_chr[13'h0d71] = 8'h00;
		r_chr[13'h0d72] = 8'h00;
		r_chr[13'h0d73] = 8'h00;
		r_chr[13'h0d74] = 8'h00;
		r_chr[13'h0d75] = 8'h00;
		r_chr[13'h0d76] = 8'h00;
		r_chr[13'h0d77] = 8'h00;
		r_chr[13'h0d78] = 8'h00;
		r_chr[13'h0d79] = 8'h00;
		r_chr[13'h0d7a] = 8'h00;
		r_chr[13'h0d7b] = 8'h00;
		r_chr[13'h0d7c] = 8'h00;
		r_chr[13'h0d7d] = 8'h00;
		r_chr[13'h0d7e] = 8'h00;
		r_chr[13'h0d7f] = 8'h00;
		r_chr[13'h0d80] = 8'h00;
		r_chr[13'h0d81] = 8'h00;
		r_chr[13'h0d82] = 8'h00;
		r_chr[13'h0d83] = 8'h00;
		r_chr[13'h0d84] = 8'h00;
		r_chr[13'h0d85] = 8'h00;
		r_chr[13'h0d86] = 8'h00;
		r_chr[13'h0d87] = 8'h00;
		r_chr[13'h0d88] = 8'h00;
		r_chr[13'h0d89] = 8'h00;
		r_chr[13'h0d8a] = 8'h00;
		r_chr[13'h0d8b] = 8'h00;
		r_chr[13'h0d8c] = 8'h00;
		r_chr[13'h0d8d] = 8'h00;
		r_chr[13'h0d8e] = 8'h00;
		r_chr[13'h0d8f] = 8'h00;
		r_chr[13'h0d90] = 8'h00;
		r_chr[13'h0d91] = 8'h00;
		r_chr[13'h0d92] = 8'h00;
		r_chr[13'h0d93] = 8'h00;
		r_chr[13'h0d94] = 8'h00;
		r_chr[13'h0d95] = 8'h00;
		r_chr[13'h0d96] = 8'h00;
		r_chr[13'h0d97] = 8'h00;
		r_chr[13'h0d98] = 8'h00;
		r_chr[13'h0d99] = 8'h00;
		r_chr[13'h0d9a] = 8'h00;
		r_chr[13'h0d9b] = 8'h00;
		r_chr[13'h0d9c] = 8'h00;
		r_chr[13'h0d9d] = 8'h00;
		r_chr[13'h0d9e] = 8'h00;
		r_chr[13'h0d9f] = 8'h00;
		r_chr[13'h0da0] = 8'h00;
		r_chr[13'h0da1] = 8'h00;
		r_chr[13'h0da2] = 8'h00;
		r_chr[13'h0da3] = 8'h00;
		r_chr[13'h0da4] = 8'h00;
		r_chr[13'h0da5] = 8'h00;
		r_chr[13'h0da6] = 8'h00;
		r_chr[13'h0da7] = 8'h00;
		r_chr[13'h0da8] = 8'h00;
		r_chr[13'h0da9] = 8'h00;
		r_chr[13'h0daa] = 8'h00;
		r_chr[13'h0dab] = 8'h00;
		r_chr[13'h0dac] = 8'h00;
		r_chr[13'h0dad] = 8'h00;
		r_chr[13'h0dae] = 8'h00;
		r_chr[13'h0daf] = 8'h00;
		r_chr[13'h0db0] = 8'h00;
		r_chr[13'h0db1] = 8'h00;
		r_chr[13'h0db2] = 8'h00;
		r_chr[13'h0db3] = 8'h00;
		r_chr[13'h0db4] = 8'h00;
		r_chr[13'h0db5] = 8'h00;
		r_chr[13'h0db6] = 8'h00;
		r_chr[13'h0db7] = 8'h00;
		r_chr[13'h0db8] = 8'h00;
		r_chr[13'h0db9] = 8'h00;
		r_chr[13'h0dba] = 8'h00;
		r_chr[13'h0dbb] = 8'h00;
		r_chr[13'h0dbc] = 8'h00;
		r_chr[13'h0dbd] = 8'h00;
		r_chr[13'h0dbe] = 8'h00;
		r_chr[13'h0dbf] = 8'h00;
		r_chr[13'h0dc0] = 8'h00;
		r_chr[13'h0dc1] = 8'h00;
		r_chr[13'h0dc2] = 8'h00;
		r_chr[13'h0dc3] = 8'h00;
		r_chr[13'h0dc4] = 8'h00;
		r_chr[13'h0dc5] = 8'h00;
		r_chr[13'h0dc6] = 8'h00;
		r_chr[13'h0dc7] = 8'h00;
		r_chr[13'h0dc8] = 8'h00;
		r_chr[13'h0dc9] = 8'h00;
		r_chr[13'h0dca] = 8'h00;
		r_chr[13'h0dcb] = 8'h00;
		r_chr[13'h0dcc] = 8'h00;
		r_chr[13'h0dcd] = 8'h00;
		r_chr[13'h0dce] = 8'h00;
		r_chr[13'h0dcf] = 8'h00;
		r_chr[13'h0dd0] = 8'h00;
		r_chr[13'h0dd1] = 8'h00;
		r_chr[13'h0dd2] = 8'h00;
		r_chr[13'h0dd3] = 8'h00;
		r_chr[13'h0dd4] = 8'h00;
		r_chr[13'h0dd5] = 8'h00;
		r_chr[13'h0dd6] = 8'h00;
		r_chr[13'h0dd7] = 8'h00;
		r_chr[13'h0dd8] = 8'h00;
		r_chr[13'h0dd9] = 8'h00;
		r_chr[13'h0dda] = 8'h00;
		r_chr[13'h0ddb] = 8'h00;
		r_chr[13'h0ddc] = 8'h00;
		r_chr[13'h0ddd] = 8'h00;
		r_chr[13'h0dde] = 8'h00;
		r_chr[13'h0ddf] = 8'h00;
		r_chr[13'h0de0] = 8'h00;
		r_chr[13'h0de1] = 8'h00;
		r_chr[13'h0de2] = 8'h00;
		r_chr[13'h0de3] = 8'h00;
		r_chr[13'h0de4] = 8'h00;
		r_chr[13'h0de5] = 8'h00;
		r_chr[13'h0de6] = 8'h00;
		r_chr[13'h0de7] = 8'h00;
		r_chr[13'h0de8] = 8'h00;
		r_chr[13'h0de9] = 8'h00;
		r_chr[13'h0dea] = 8'h00;
		r_chr[13'h0deb] = 8'h00;
		r_chr[13'h0dec] = 8'h00;
		r_chr[13'h0ded] = 8'h00;
		r_chr[13'h0dee] = 8'h00;
		r_chr[13'h0def] = 8'h00;
		r_chr[13'h0df0] = 8'h00;
		r_chr[13'h0df1] = 8'h00;
		r_chr[13'h0df2] = 8'h00;
		r_chr[13'h0df3] = 8'h00;
		r_chr[13'h0df4] = 8'h00;
		r_chr[13'h0df5] = 8'h00;
		r_chr[13'h0df6] = 8'h00;
		r_chr[13'h0df7] = 8'h00;
		r_chr[13'h0df8] = 8'h00;
		r_chr[13'h0df9] = 8'h00;
		r_chr[13'h0dfa] = 8'h00;
		r_chr[13'h0dfb] = 8'h00;
		r_chr[13'h0dfc] = 8'h00;
		r_chr[13'h0dfd] = 8'h00;
		r_chr[13'h0dfe] = 8'h00;
		r_chr[13'h0dff] = 8'h00;
		r_chr[13'h0e00] = 8'h00;
		r_chr[13'h0e01] = 8'h00;
		r_chr[13'h0e02] = 8'h00;
		r_chr[13'h0e03] = 8'h00;
		r_chr[13'h0e04] = 8'h00;
		r_chr[13'h0e05] = 8'h00;
		r_chr[13'h0e06] = 8'h00;
		r_chr[13'h0e07] = 8'h00;
		r_chr[13'h0e08] = 8'h00;
		r_chr[13'h0e09] = 8'h00;
		r_chr[13'h0e0a] = 8'h00;
		r_chr[13'h0e0b] = 8'h00;
		r_chr[13'h0e0c] = 8'h00;
		r_chr[13'h0e0d] = 8'h00;
		r_chr[13'h0e0e] = 8'h00;
		r_chr[13'h0e0f] = 8'h00;
		r_chr[13'h0e10] = 8'h00;
		r_chr[13'h0e11] = 8'h00;
		r_chr[13'h0e12] = 8'h00;
		r_chr[13'h0e13] = 8'h00;
		r_chr[13'h0e14] = 8'h00;
		r_chr[13'h0e15] = 8'h00;
		r_chr[13'h0e16] = 8'h00;
		r_chr[13'h0e17] = 8'h00;
		r_chr[13'h0e18] = 8'h00;
		r_chr[13'h0e19] = 8'h00;
		r_chr[13'h0e1a] = 8'h00;
		r_chr[13'h0e1b] = 8'h00;
		r_chr[13'h0e1c] = 8'h00;
		r_chr[13'h0e1d] = 8'h00;
		r_chr[13'h0e1e] = 8'h00;
		r_chr[13'h0e1f] = 8'h00;
		r_chr[13'h0e20] = 8'h00;
		r_chr[13'h0e21] = 8'h00;
		r_chr[13'h0e22] = 8'h00;
		r_chr[13'h0e23] = 8'h00;
		r_chr[13'h0e24] = 8'h00;
		r_chr[13'h0e25] = 8'h00;
		r_chr[13'h0e26] = 8'h00;
		r_chr[13'h0e27] = 8'h00;
		r_chr[13'h0e28] = 8'h00;
		r_chr[13'h0e29] = 8'h00;
		r_chr[13'h0e2a] = 8'h00;
		r_chr[13'h0e2b] = 8'h00;
		r_chr[13'h0e2c] = 8'h00;
		r_chr[13'h0e2d] = 8'h00;
		r_chr[13'h0e2e] = 8'h00;
		r_chr[13'h0e2f] = 8'h00;
		r_chr[13'h0e30] = 8'h00;
		r_chr[13'h0e31] = 8'h00;
		r_chr[13'h0e32] = 8'h00;
		r_chr[13'h0e33] = 8'h00;
		r_chr[13'h0e34] = 8'h00;
		r_chr[13'h0e35] = 8'h00;
		r_chr[13'h0e36] = 8'h00;
		r_chr[13'h0e37] = 8'h00;
		r_chr[13'h0e38] = 8'h00;
		r_chr[13'h0e39] = 8'h00;
		r_chr[13'h0e3a] = 8'h00;
		r_chr[13'h0e3b] = 8'h00;
		r_chr[13'h0e3c] = 8'h00;
		r_chr[13'h0e3d] = 8'h00;
		r_chr[13'h0e3e] = 8'h00;
		r_chr[13'h0e3f] = 8'h00;
		r_chr[13'h0e40] = 8'h00;
		r_chr[13'h0e41] = 8'h00;
		r_chr[13'h0e42] = 8'h00;
		r_chr[13'h0e43] = 8'h00;
		r_chr[13'h0e44] = 8'h00;
		r_chr[13'h0e45] = 8'h00;
		r_chr[13'h0e46] = 8'h00;
		r_chr[13'h0e47] = 8'h00;
		r_chr[13'h0e48] = 8'h00;
		r_chr[13'h0e49] = 8'h00;
		r_chr[13'h0e4a] = 8'h00;
		r_chr[13'h0e4b] = 8'h00;
		r_chr[13'h0e4c] = 8'h00;
		r_chr[13'h0e4d] = 8'h00;
		r_chr[13'h0e4e] = 8'h00;
		r_chr[13'h0e4f] = 8'h00;
		r_chr[13'h0e50] = 8'h00;
		r_chr[13'h0e51] = 8'h00;
		r_chr[13'h0e52] = 8'h00;
		r_chr[13'h0e53] = 8'h00;
		r_chr[13'h0e54] = 8'h00;
		r_chr[13'h0e55] = 8'h00;
		r_chr[13'h0e56] = 8'h00;
		r_chr[13'h0e57] = 8'h00;
		r_chr[13'h0e58] = 8'h00;
		r_chr[13'h0e59] = 8'h00;
		r_chr[13'h0e5a] = 8'h00;
		r_chr[13'h0e5b] = 8'h00;
		r_chr[13'h0e5c] = 8'h00;
		r_chr[13'h0e5d] = 8'h00;
		r_chr[13'h0e5e] = 8'h00;
		r_chr[13'h0e5f] = 8'h00;
		r_chr[13'h0e60] = 8'h00;
		r_chr[13'h0e61] = 8'h00;
		r_chr[13'h0e62] = 8'h00;
		r_chr[13'h0e63] = 8'h00;
		r_chr[13'h0e64] = 8'h00;
		r_chr[13'h0e65] = 8'h00;
		r_chr[13'h0e66] = 8'h00;
		r_chr[13'h0e67] = 8'h00;
		r_chr[13'h0e68] = 8'h00;
		r_chr[13'h0e69] = 8'h00;
		r_chr[13'h0e6a] = 8'h00;
		r_chr[13'h0e6b] = 8'h00;
		r_chr[13'h0e6c] = 8'h00;
		r_chr[13'h0e6d] = 8'h00;
		r_chr[13'h0e6e] = 8'h00;
		r_chr[13'h0e6f] = 8'h00;
		r_chr[13'h0e70] = 8'h00;
		r_chr[13'h0e71] = 8'h00;
		r_chr[13'h0e72] = 8'h00;
		r_chr[13'h0e73] = 8'h00;
		r_chr[13'h0e74] = 8'h00;
		r_chr[13'h0e75] = 8'h00;
		r_chr[13'h0e76] = 8'h00;
		r_chr[13'h0e77] = 8'h00;
		r_chr[13'h0e78] = 8'h00;
		r_chr[13'h0e79] = 8'h00;
		r_chr[13'h0e7a] = 8'h00;
		r_chr[13'h0e7b] = 8'h00;
		r_chr[13'h0e7c] = 8'h00;
		r_chr[13'h0e7d] = 8'h00;
		r_chr[13'h0e7e] = 8'h00;
		r_chr[13'h0e7f] = 8'h00;
		r_chr[13'h0e80] = 8'h00;
		r_chr[13'h0e81] = 8'h00;
		r_chr[13'h0e82] = 8'h00;
		r_chr[13'h0e83] = 8'h00;
		r_chr[13'h0e84] = 8'h00;
		r_chr[13'h0e85] = 8'h00;
		r_chr[13'h0e86] = 8'h00;
		r_chr[13'h0e87] = 8'h00;
		r_chr[13'h0e88] = 8'h00;
		r_chr[13'h0e89] = 8'h00;
		r_chr[13'h0e8a] = 8'h00;
		r_chr[13'h0e8b] = 8'h00;
		r_chr[13'h0e8c] = 8'h00;
		r_chr[13'h0e8d] = 8'h00;
		r_chr[13'h0e8e] = 8'h00;
		r_chr[13'h0e8f] = 8'h00;
		r_chr[13'h0e90] = 8'h00;
		r_chr[13'h0e91] = 8'h00;
		r_chr[13'h0e92] = 8'h00;
		r_chr[13'h0e93] = 8'h00;
		r_chr[13'h0e94] = 8'h00;
		r_chr[13'h0e95] = 8'h00;
		r_chr[13'h0e96] = 8'h00;
		r_chr[13'h0e97] = 8'h00;
		r_chr[13'h0e98] = 8'h00;
		r_chr[13'h0e99] = 8'h00;
		r_chr[13'h0e9a] = 8'h00;
		r_chr[13'h0e9b] = 8'h00;
		r_chr[13'h0e9c] = 8'h00;
		r_chr[13'h0e9d] = 8'h00;
		r_chr[13'h0e9e] = 8'h00;
		r_chr[13'h0e9f] = 8'h00;
		r_chr[13'h0ea0] = 8'h00;
		r_chr[13'h0ea1] = 8'h00;
		r_chr[13'h0ea2] = 8'h00;
		r_chr[13'h0ea3] = 8'h00;
		r_chr[13'h0ea4] = 8'h00;
		r_chr[13'h0ea5] = 8'h00;
		r_chr[13'h0ea6] = 8'h00;
		r_chr[13'h0ea7] = 8'h00;
		r_chr[13'h0ea8] = 8'h00;
		r_chr[13'h0ea9] = 8'h00;
		r_chr[13'h0eaa] = 8'h00;
		r_chr[13'h0eab] = 8'h00;
		r_chr[13'h0eac] = 8'h00;
		r_chr[13'h0ead] = 8'h00;
		r_chr[13'h0eae] = 8'h00;
		r_chr[13'h0eaf] = 8'h00;
		r_chr[13'h0eb0] = 8'h00;
		r_chr[13'h0eb1] = 8'h00;
		r_chr[13'h0eb2] = 8'h00;
		r_chr[13'h0eb3] = 8'h00;
		r_chr[13'h0eb4] = 8'h00;
		r_chr[13'h0eb5] = 8'h00;
		r_chr[13'h0eb6] = 8'h00;
		r_chr[13'h0eb7] = 8'h00;
		r_chr[13'h0eb8] = 8'h00;
		r_chr[13'h0eb9] = 8'h00;
		r_chr[13'h0eba] = 8'h00;
		r_chr[13'h0ebb] = 8'h00;
		r_chr[13'h0ebc] = 8'h00;
		r_chr[13'h0ebd] = 8'h00;
		r_chr[13'h0ebe] = 8'h00;
		r_chr[13'h0ebf] = 8'h00;
		r_chr[13'h0ec0] = 8'h00;
		r_chr[13'h0ec1] = 8'h00;
		r_chr[13'h0ec2] = 8'h00;
		r_chr[13'h0ec3] = 8'h00;
		r_chr[13'h0ec4] = 8'h00;
		r_chr[13'h0ec5] = 8'h00;
		r_chr[13'h0ec6] = 8'h00;
		r_chr[13'h0ec7] = 8'h00;
		r_chr[13'h0ec8] = 8'h00;
		r_chr[13'h0ec9] = 8'h00;
		r_chr[13'h0eca] = 8'h00;
		r_chr[13'h0ecb] = 8'h00;
		r_chr[13'h0ecc] = 8'h00;
		r_chr[13'h0ecd] = 8'h00;
		r_chr[13'h0ece] = 8'h00;
		r_chr[13'h0ecf] = 8'h00;
		r_chr[13'h0ed0] = 8'h00;
		r_chr[13'h0ed1] = 8'h00;
		r_chr[13'h0ed2] = 8'h00;
		r_chr[13'h0ed3] = 8'h00;
		r_chr[13'h0ed4] = 8'h00;
		r_chr[13'h0ed5] = 8'h00;
		r_chr[13'h0ed6] = 8'h00;
		r_chr[13'h0ed7] = 8'h00;
		r_chr[13'h0ed8] = 8'h00;
		r_chr[13'h0ed9] = 8'h00;
		r_chr[13'h0eda] = 8'h00;
		r_chr[13'h0edb] = 8'h00;
		r_chr[13'h0edc] = 8'h00;
		r_chr[13'h0edd] = 8'h00;
		r_chr[13'h0ede] = 8'h00;
		r_chr[13'h0edf] = 8'h00;
		r_chr[13'h0ee0] = 8'h00;
		r_chr[13'h0ee1] = 8'h00;
		r_chr[13'h0ee2] = 8'h00;
		r_chr[13'h0ee3] = 8'h00;
		r_chr[13'h0ee4] = 8'h00;
		r_chr[13'h0ee5] = 8'h00;
		r_chr[13'h0ee6] = 8'h00;
		r_chr[13'h0ee7] = 8'h00;
		r_chr[13'h0ee8] = 8'h00;
		r_chr[13'h0ee9] = 8'h00;
		r_chr[13'h0eea] = 8'h00;
		r_chr[13'h0eeb] = 8'h00;
		r_chr[13'h0eec] = 8'h00;
		r_chr[13'h0eed] = 8'h00;
		r_chr[13'h0eee] = 8'h00;
		r_chr[13'h0eef] = 8'h00;
		r_chr[13'h0ef0] = 8'h00;
		r_chr[13'h0ef1] = 8'h00;
		r_chr[13'h0ef2] = 8'h00;
		r_chr[13'h0ef3] = 8'h00;
		r_chr[13'h0ef4] = 8'h00;
		r_chr[13'h0ef5] = 8'h00;
		r_chr[13'h0ef6] = 8'h00;
		r_chr[13'h0ef7] = 8'h00;
		r_chr[13'h0ef8] = 8'h00;
		r_chr[13'h0ef9] = 8'h00;
		r_chr[13'h0efa] = 8'h00;
		r_chr[13'h0efb] = 8'h00;
		r_chr[13'h0efc] = 8'h00;
		r_chr[13'h0efd] = 8'h00;
		r_chr[13'h0efe] = 8'h00;
		r_chr[13'h0eff] = 8'h00;
		r_chr[13'h0f00] = 8'h00;
		r_chr[13'h0f01] = 8'h00;
		r_chr[13'h0f02] = 8'h00;
		r_chr[13'h0f03] = 8'h00;
		r_chr[13'h0f04] = 8'h00;
		r_chr[13'h0f05] = 8'h00;
		r_chr[13'h0f06] = 8'h00;
		r_chr[13'h0f07] = 8'h00;
		r_chr[13'h0f08] = 8'h00;
		r_chr[13'h0f09] = 8'h00;
		r_chr[13'h0f0a] = 8'h00;
		r_chr[13'h0f0b] = 8'h00;
		r_chr[13'h0f0c] = 8'h00;
		r_chr[13'h0f0d] = 8'h00;
		r_chr[13'h0f0e] = 8'h00;
		r_chr[13'h0f0f] = 8'h00;
		r_chr[13'h0f10] = 8'h00;
		r_chr[13'h0f11] = 8'h00;
		r_chr[13'h0f12] = 8'h00;
		r_chr[13'h0f13] = 8'h00;
		r_chr[13'h0f14] = 8'h00;
		r_chr[13'h0f15] = 8'h00;
		r_chr[13'h0f16] = 8'h00;
		r_chr[13'h0f17] = 8'h00;
		r_chr[13'h0f18] = 8'h00;
		r_chr[13'h0f19] = 8'h00;
		r_chr[13'h0f1a] = 8'h00;
		r_chr[13'h0f1b] = 8'h00;
		r_chr[13'h0f1c] = 8'h00;
		r_chr[13'h0f1d] = 8'h00;
		r_chr[13'h0f1e] = 8'h00;
		r_chr[13'h0f1f] = 8'h00;
		r_chr[13'h0f20] = 8'h00;
		r_chr[13'h0f21] = 8'h00;
		r_chr[13'h0f22] = 8'h00;
		r_chr[13'h0f23] = 8'h00;
		r_chr[13'h0f24] = 8'h00;
		r_chr[13'h0f25] = 8'h00;
		r_chr[13'h0f26] = 8'h00;
		r_chr[13'h0f27] = 8'h00;
		r_chr[13'h0f28] = 8'h00;
		r_chr[13'h0f29] = 8'h00;
		r_chr[13'h0f2a] = 8'h00;
		r_chr[13'h0f2b] = 8'h00;
		r_chr[13'h0f2c] = 8'h00;
		r_chr[13'h0f2d] = 8'h00;
		r_chr[13'h0f2e] = 8'h00;
		r_chr[13'h0f2f] = 8'h00;
		r_chr[13'h0f30] = 8'h00;
		r_chr[13'h0f31] = 8'h00;
		r_chr[13'h0f32] = 8'h00;
		r_chr[13'h0f33] = 8'h00;
		r_chr[13'h0f34] = 8'h00;
		r_chr[13'h0f35] = 8'h00;
		r_chr[13'h0f36] = 8'h00;
		r_chr[13'h0f37] = 8'h00;
		r_chr[13'h0f38] = 8'h00;
		r_chr[13'h0f39] = 8'h00;
		r_chr[13'h0f3a] = 8'h00;
		r_chr[13'h0f3b] = 8'h00;
		r_chr[13'h0f3c] = 8'h00;
		r_chr[13'h0f3d] = 8'h00;
		r_chr[13'h0f3e] = 8'h00;
		r_chr[13'h0f3f] = 8'h00;
		r_chr[13'h0f40] = 8'h00;
		r_chr[13'h0f41] = 8'h00;
		r_chr[13'h0f42] = 8'h00;
		r_chr[13'h0f43] = 8'h00;
		r_chr[13'h0f44] = 8'h00;
		r_chr[13'h0f45] = 8'h00;
		r_chr[13'h0f46] = 8'h00;
		r_chr[13'h0f47] = 8'h00;
		r_chr[13'h0f48] = 8'h00;
		r_chr[13'h0f49] = 8'h00;
		r_chr[13'h0f4a] = 8'h00;
		r_chr[13'h0f4b] = 8'h00;
		r_chr[13'h0f4c] = 8'h00;
		r_chr[13'h0f4d] = 8'h00;
		r_chr[13'h0f4e] = 8'h00;
		r_chr[13'h0f4f] = 8'h00;
		r_chr[13'h0f50] = 8'h00;
		r_chr[13'h0f51] = 8'h00;
		r_chr[13'h0f52] = 8'h00;
		r_chr[13'h0f53] = 8'h00;
		r_chr[13'h0f54] = 8'h00;
		r_chr[13'h0f55] = 8'h00;
		r_chr[13'h0f56] = 8'h00;
		r_chr[13'h0f57] = 8'h00;
		r_chr[13'h0f58] = 8'h00;
		r_chr[13'h0f59] = 8'h00;
		r_chr[13'h0f5a] = 8'h00;
		r_chr[13'h0f5b] = 8'h00;
		r_chr[13'h0f5c] = 8'h00;
		r_chr[13'h0f5d] = 8'h00;
		r_chr[13'h0f5e] = 8'h00;
		r_chr[13'h0f5f] = 8'h00;
		r_chr[13'h0f60] = 8'h00;
		r_chr[13'h0f61] = 8'h00;
		r_chr[13'h0f62] = 8'h00;
		r_chr[13'h0f63] = 8'h00;
		r_chr[13'h0f64] = 8'h00;
		r_chr[13'h0f65] = 8'h00;
		r_chr[13'h0f66] = 8'h00;
		r_chr[13'h0f67] = 8'h00;
		r_chr[13'h0f68] = 8'h00;
		r_chr[13'h0f69] = 8'h00;
		r_chr[13'h0f6a] = 8'h00;
		r_chr[13'h0f6b] = 8'h00;
		r_chr[13'h0f6c] = 8'h00;
		r_chr[13'h0f6d] = 8'h00;
		r_chr[13'h0f6e] = 8'h00;
		r_chr[13'h0f6f] = 8'h00;
		r_chr[13'h0f70] = 8'h00;
		r_chr[13'h0f71] = 8'h00;
		r_chr[13'h0f72] = 8'h00;
		r_chr[13'h0f73] = 8'h00;
		r_chr[13'h0f74] = 8'h00;
		r_chr[13'h0f75] = 8'h00;
		r_chr[13'h0f76] = 8'h00;
		r_chr[13'h0f77] = 8'h00;
		r_chr[13'h0f78] = 8'h00;
		r_chr[13'h0f79] = 8'h00;
		r_chr[13'h0f7a] = 8'h00;
		r_chr[13'h0f7b] = 8'h00;
		r_chr[13'h0f7c] = 8'h00;
		r_chr[13'h0f7d] = 8'h00;
		r_chr[13'h0f7e] = 8'h00;
		r_chr[13'h0f7f] = 8'h00;
		r_chr[13'h0f80] = 8'h00;
		r_chr[13'h0f81] = 8'h00;
		r_chr[13'h0f82] = 8'h00;
		r_chr[13'h0f83] = 8'h00;
		r_chr[13'h0f84] = 8'h00;
		r_chr[13'h0f85] = 8'h00;
		r_chr[13'h0f86] = 8'h00;
		r_chr[13'h0f87] = 8'h00;
		r_chr[13'h0f88] = 8'h00;
		r_chr[13'h0f89] = 8'h00;
		r_chr[13'h0f8a] = 8'h00;
		r_chr[13'h0f8b] = 8'h00;
		r_chr[13'h0f8c] = 8'h00;
		r_chr[13'h0f8d] = 8'h00;
		r_chr[13'h0f8e] = 8'h00;
		r_chr[13'h0f8f] = 8'h00;
		r_chr[13'h0f90] = 8'h00;
		r_chr[13'h0f91] = 8'h00;
		r_chr[13'h0f92] = 8'h00;
		r_chr[13'h0f93] = 8'h00;
		r_chr[13'h0f94] = 8'h00;
		r_chr[13'h0f95] = 8'h00;
		r_chr[13'h0f96] = 8'h00;
		r_chr[13'h0f97] = 8'h00;
		r_chr[13'h0f98] = 8'h00;
		r_chr[13'h0f99] = 8'h00;
		r_chr[13'h0f9a] = 8'h00;
		r_chr[13'h0f9b] = 8'h00;
		r_chr[13'h0f9c] = 8'h00;
		r_chr[13'h0f9d] = 8'h00;
		r_chr[13'h0f9e] = 8'h00;
		r_chr[13'h0f9f] = 8'h00;
		r_chr[13'h0fa0] = 8'h00;
		r_chr[13'h0fa1] = 8'h00;
		r_chr[13'h0fa2] = 8'h00;
		r_chr[13'h0fa3] = 8'h00;
		r_chr[13'h0fa4] = 8'h00;
		r_chr[13'h0fa5] = 8'h00;
		r_chr[13'h0fa6] = 8'h00;
		r_chr[13'h0fa7] = 8'h00;
		r_chr[13'h0fa8] = 8'h00;
		r_chr[13'h0fa9] = 8'h00;
		r_chr[13'h0faa] = 8'h00;
		r_chr[13'h0fab] = 8'h00;
		r_chr[13'h0fac] = 8'h00;
		r_chr[13'h0fad] = 8'h00;
		r_chr[13'h0fae] = 8'h00;
		r_chr[13'h0faf] = 8'h00;
		r_chr[13'h0fb0] = 8'h00;
		r_chr[13'h0fb1] = 8'h00;
		r_chr[13'h0fb2] = 8'h00;
		r_chr[13'h0fb3] = 8'h00;
		r_chr[13'h0fb4] = 8'h00;
		r_chr[13'h0fb5] = 8'h00;
		r_chr[13'h0fb6] = 8'h00;
		r_chr[13'h0fb7] = 8'h00;
		r_chr[13'h0fb8] = 8'h00;
		r_chr[13'h0fb9] = 8'h00;
		r_chr[13'h0fba] = 8'h00;
		r_chr[13'h0fbb] = 8'h00;
		r_chr[13'h0fbc] = 8'h00;
		r_chr[13'h0fbd] = 8'h00;
		r_chr[13'h0fbe] = 8'h00;
		r_chr[13'h0fbf] = 8'h00;
		r_chr[13'h0fc0] = 8'h00;
		r_chr[13'h0fc1] = 8'h00;
		r_chr[13'h0fc2] = 8'h00;
		r_chr[13'h0fc3] = 8'h00;
		r_chr[13'h0fc4] = 8'h00;
		r_chr[13'h0fc5] = 8'h00;
		r_chr[13'h0fc6] = 8'h00;
		r_chr[13'h0fc7] = 8'h00;
		r_chr[13'h0fc8] = 8'h00;
		r_chr[13'h0fc9] = 8'h00;
		r_chr[13'h0fca] = 8'h00;
		r_chr[13'h0fcb] = 8'h00;
		r_chr[13'h0fcc] = 8'h00;
		r_chr[13'h0fcd] = 8'h00;
		r_chr[13'h0fce] = 8'h00;
		r_chr[13'h0fcf] = 8'h00;
		r_chr[13'h0fd0] = 8'h00;
		r_chr[13'h0fd1] = 8'h00;
		r_chr[13'h0fd2] = 8'h00;
		r_chr[13'h0fd3] = 8'h00;
		r_chr[13'h0fd4] = 8'h00;
		r_chr[13'h0fd5] = 8'h00;
		r_chr[13'h0fd6] = 8'h00;
		r_chr[13'h0fd7] = 8'h00;
		r_chr[13'h0fd8] = 8'h00;
		r_chr[13'h0fd9] = 8'h00;
		r_chr[13'h0fda] = 8'h00;
		r_chr[13'h0fdb] = 8'h00;
		r_chr[13'h0fdc] = 8'h00;
		r_chr[13'h0fdd] = 8'h00;
		r_chr[13'h0fde] = 8'h00;
		r_chr[13'h0fdf] = 8'h00;
		r_chr[13'h0fe0] = 8'h00;
		r_chr[13'h0fe1] = 8'h00;
		r_chr[13'h0fe2] = 8'h00;
		r_chr[13'h0fe3] = 8'h00;
		r_chr[13'h0fe4] = 8'h00;
		r_chr[13'h0fe5] = 8'h00;
		r_chr[13'h0fe6] = 8'h00;
		r_chr[13'h0fe7] = 8'h00;
		r_chr[13'h0fe8] = 8'h00;
		r_chr[13'h0fe9] = 8'h00;
		r_chr[13'h0fea] = 8'h00;
		r_chr[13'h0feb] = 8'h00;
		r_chr[13'h0fec] = 8'h00;
		r_chr[13'h0fed] = 8'h00;
		r_chr[13'h0fee] = 8'h00;
		r_chr[13'h0fef] = 8'h00;
		r_chr[13'h0ff0] = 8'h00;
		r_chr[13'h0ff1] = 8'h00;
		r_chr[13'h0ff2] = 8'h00;
		r_chr[13'h0ff3] = 8'h00;
		r_chr[13'h0ff4] = 8'h00;
		r_chr[13'h0ff5] = 8'h00;
		r_chr[13'h0ff6] = 8'h00;
		r_chr[13'h0ff7] = 8'h00;
		r_chr[13'h0ff8] = 8'h00;
		r_chr[13'h0ff9] = 8'h00;
		r_chr[13'h0ffa] = 8'h00;
		r_chr[13'h0ffb] = 8'h00;
		r_chr[13'h0ffc] = 8'h00;
		r_chr[13'h0ffd] = 8'h00;
		r_chr[13'h0ffe] = 8'h00;
		r_chr[13'h0fff] = 8'h00;
		r_chr[13'h1000] = 8'h00;
		r_chr[13'h1001] = 8'h00;
		r_chr[13'h1002] = 8'h00;
		r_chr[13'h1003] = 8'h00;
		r_chr[13'h1004] = 8'h00;
		r_chr[13'h1005] = 8'h00;
		r_chr[13'h1006] = 8'h00;
		r_chr[13'h1007] = 8'h00;
		r_chr[13'h1008] = 8'h00;
		r_chr[13'h1009] = 8'h00;
		r_chr[13'h100a] = 8'h00;
		r_chr[13'h100b] = 8'h00;
		r_chr[13'h100c] = 8'h00;
		r_chr[13'h100d] = 8'h00;
		r_chr[13'h100e] = 8'h00;
		r_chr[13'h100f] = 8'h00;
		r_chr[13'h1010] = 8'h00;
		r_chr[13'h1011] = 8'h00;
		r_chr[13'h1012] = 8'h00;
		r_chr[13'h1013] = 8'h00;
		r_chr[13'h1014] = 8'h00;
		r_chr[13'h1015] = 8'h00;
		r_chr[13'h1016] = 8'h00;
		r_chr[13'h1017] = 8'h00;
		r_chr[13'h1018] = 8'h00;
		r_chr[13'h1019] = 8'h00;
		r_chr[13'h101a] = 8'h00;
		r_chr[13'h101b] = 8'h00;
		r_chr[13'h101c] = 8'h00;
		r_chr[13'h101d] = 8'h00;
		r_chr[13'h101e] = 8'h00;
		r_chr[13'h101f] = 8'h00;
		r_chr[13'h1020] = 8'h00;
		r_chr[13'h1021] = 8'h00;
		r_chr[13'h1022] = 8'h00;
		r_chr[13'h1023] = 8'h00;
		r_chr[13'h1024] = 8'h00;
		r_chr[13'h1025] = 8'h00;
		r_chr[13'h1026] = 8'h00;
		r_chr[13'h1027] = 8'h00;
		r_chr[13'h1028] = 8'h00;
		r_chr[13'h1029] = 8'h00;
		r_chr[13'h102a] = 8'h00;
		r_chr[13'h102b] = 8'h00;
		r_chr[13'h102c] = 8'h00;
		r_chr[13'h102d] = 8'h00;
		r_chr[13'h102e] = 8'h00;
		r_chr[13'h102f] = 8'h00;
		r_chr[13'h1030] = 8'h00;
		r_chr[13'h1031] = 8'h00;
		r_chr[13'h1032] = 8'h00;
		r_chr[13'h1033] = 8'h00;
		r_chr[13'h1034] = 8'h00;
		r_chr[13'h1035] = 8'h00;
		r_chr[13'h1036] = 8'h00;
		r_chr[13'h1037] = 8'h00;
		r_chr[13'h1038] = 8'h00;
		r_chr[13'h1039] = 8'h00;
		r_chr[13'h103a] = 8'h00;
		r_chr[13'h103b] = 8'h00;
		r_chr[13'h103c] = 8'h00;
		r_chr[13'h103d] = 8'h00;
		r_chr[13'h103e] = 8'h00;
		r_chr[13'h103f] = 8'h00;
		r_chr[13'h1040] = 8'h00;
		r_chr[13'h1041] = 8'h00;
		r_chr[13'h1042] = 8'h00;
		r_chr[13'h1043] = 8'h00;
		r_chr[13'h1044] = 8'h00;
		r_chr[13'h1045] = 8'h00;
		r_chr[13'h1046] = 8'h00;
		r_chr[13'h1047] = 8'h00;
		r_chr[13'h1048] = 8'h00;
		r_chr[13'h1049] = 8'h00;
		r_chr[13'h104a] = 8'h00;
		r_chr[13'h104b] = 8'h00;
		r_chr[13'h104c] = 8'h00;
		r_chr[13'h104d] = 8'h00;
		r_chr[13'h104e] = 8'h00;
		r_chr[13'h104f] = 8'h00;
		r_chr[13'h1050] = 8'h00;
		r_chr[13'h1051] = 8'h00;
		r_chr[13'h1052] = 8'h00;
		r_chr[13'h1053] = 8'h00;
		r_chr[13'h1054] = 8'h00;
		r_chr[13'h1055] = 8'h00;
		r_chr[13'h1056] = 8'h00;
		r_chr[13'h1057] = 8'h00;
		r_chr[13'h1058] = 8'h00;
		r_chr[13'h1059] = 8'h00;
		r_chr[13'h105a] = 8'h00;
		r_chr[13'h105b] = 8'h00;
		r_chr[13'h105c] = 8'h00;
		r_chr[13'h105d] = 8'h00;
		r_chr[13'h105e] = 8'h00;
		r_chr[13'h105f] = 8'h00;
		r_chr[13'h1060] = 8'h00;
		r_chr[13'h1061] = 8'h00;
		r_chr[13'h1062] = 8'h00;
		r_chr[13'h1063] = 8'h00;
		r_chr[13'h1064] = 8'h00;
		r_chr[13'h1065] = 8'h00;
		r_chr[13'h1066] = 8'h00;
		r_chr[13'h1067] = 8'h00;
		r_chr[13'h1068] = 8'h00;
		r_chr[13'h1069] = 8'h00;
		r_chr[13'h106a] = 8'h00;
		r_chr[13'h106b] = 8'h00;
		r_chr[13'h106c] = 8'h00;
		r_chr[13'h106d] = 8'h00;
		r_chr[13'h106e] = 8'h00;
		r_chr[13'h106f] = 8'h00;
		r_chr[13'h1070] = 8'h00;
		r_chr[13'h1071] = 8'h00;
		r_chr[13'h1072] = 8'h00;
		r_chr[13'h1073] = 8'h00;
		r_chr[13'h1074] = 8'h00;
		r_chr[13'h1075] = 8'h00;
		r_chr[13'h1076] = 8'h00;
		r_chr[13'h1077] = 8'h00;
		r_chr[13'h1078] = 8'h00;
		r_chr[13'h1079] = 8'h00;
		r_chr[13'h107a] = 8'h00;
		r_chr[13'h107b] = 8'h00;
		r_chr[13'h107c] = 8'h00;
		r_chr[13'h107d] = 8'h00;
		r_chr[13'h107e] = 8'h00;
		r_chr[13'h107f] = 8'h00;
		r_chr[13'h1080] = 8'h00;
		r_chr[13'h1081] = 8'h00;
		r_chr[13'h1082] = 8'h00;
		r_chr[13'h1083] = 8'h00;
		r_chr[13'h1084] = 8'h00;
		r_chr[13'h1085] = 8'h00;
		r_chr[13'h1086] = 8'h00;
		r_chr[13'h1087] = 8'h00;
		r_chr[13'h1088] = 8'h00;
		r_chr[13'h1089] = 8'h00;
		r_chr[13'h108a] = 8'h00;
		r_chr[13'h108b] = 8'h00;
		r_chr[13'h108c] = 8'h00;
		r_chr[13'h108d] = 8'h00;
		r_chr[13'h108e] = 8'h00;
		r_chr[13'h108f] = 8'h00;
		r_chr[13'h1090] = 8'h00;
		r_chr[13'h1091] = 8'h00;
		r_chr[13'h1092] = 8'h00;
		r_chr[13'h1093] = 8'h00;
		r_chr[13'h1094] = 8'h00;
		r_chr[13'h1095] = 8'h00;
		r_chr[13'h1096] = 8'h00;
		r_chr[13'h1097] = 8'h00;
		r_chr[13'h1098] = 8'h00;
		r_chr[13'h1099] = 8'h00;
		r_chr[13'h109a] = 8'h00;
		r_chr[13'h109b] = 8'h00;
		r_chr[13'h109c] = 8'h00;
		r_chr[13'h109d] = 8'h00;
		r_chr[13'h109e] = 8'h00;
		r_chr[13'h109f] = 8'h00;
		r_chr[13'h10a0] = 8'h00;
		r_chr[13'h10a1] = 8'h00;
		r_chr[13'h10a2] = 8'h00;
		r_chr[13'h10a3] = 8'h00;
		r_chr[13'h10a4] = 8'h00;
		r_chr[13'h10a5] = 8'h00;
		r_chr[13'h10a6] = 8'h00;
		r_chr[13'h10a7] = 8'h00;
		r_chr[13'h10a8] = 8'h00;
		r_chr[13'h10a9] = 8'h00;
		r_chr[13'h10aa] = 8'h00;
		r_chr[13'h10ab] = 8'h00;
		r_chr[13'h10ac] = 8'h00;
		r_chr[13'h10ad] = 8'h00;
		r_chr[13'h10ae] = 8'h00;
		r_chr[13'h10af] = 8'h00;
		r_chr[13'h10b0] = 8'h00;
		r_chr[13'h10b1] = 8'h00;
		r_chr[13'h10b2] = 8'h00;
		r_chr[13'h10b3] = 8'h00;
		r_chr[13'h10b4] = 8'h00;
		r_chr[13'h10b5] = 8'h00;
		r_chr[13'h10b6] = 8'h00;
		r_chr[13'h10b7] = 8'h00;
		r_chr[13'h10b8] = 8'h00;
		r_chr[13'h10b9] = 8'h00;
		r_chr[13'h10ba] = 8'h00;
		r_chr[13'h10bb] = 8'h00;
		r_chr[13'h10bc] = 8'h00;
		r_chr[13'h10bd] = 8'h00;
		r_chr[13'h10be] = 8'h00;
		r_chr[13'h10bf] = 8'h00;
		r_chr[13'h10c0] = 8'h00;
		r_chr[13'h10c1] = 8'h00;
		r_chr[13'h10c2] = 8'h00;
		r_chr[13'h10c3] = 8'h00;
		r_chr[13'h10c4] = 8'h00;
		r_chr[13'h10c5] = 8'h00;
		r_chr[13'h10c6] = 8'h00;
		r_chr[13'h10c7] = 8'h00;
		r_chr[13'h10c8] = 8'h00;
		r_chr[13'h10c9] = 8'h00;
		r_chr[13'h10ca] = 8'h00;
		r_chr[13'h10cb] = 8'h00;
		r_chr[13'h10cc] = 8'h00;
		r_chr[13'h10cd] = 8'h00;
		r_chr[13'h10ce] = 8'h00;
		r_chr[13'h10cf] = 8'h00;
		r_chr[13'h10d0] = 8'h00;
		r_chr[13'h10d1] = 8'h00;
		r_chr[13'h10d2] = 8'h00;
		r_chr[13'h10d3] = 8'h00;
		r_chr[13'h10d4] = 8'h00;
		r_chr[13'h10d5] = 8'h00;
		r_chr[13'h10d6] = 8'h00;
		r_chr[13'h10d7] = 8'h00;
		r_chr[13'h10d8] = 8'h00;
		r_chr[13'h10d9] = 8'h00;
		r_chr[13'h10da] = 8'h00;
		r_chr[13'h10db] = 8'h00;
		r_chr[13'h10dc] = 8'h00;
		r_chr[13'h10dd] = 8'h00;
		r_chr[13'h10de] = 8'h00;
		r_chr[13'h10df] = 8'h00;
		r_chr[13'h10e0] = 8'h00;
		r_chr[13'h10e1] = 8'h00;
		r_chr[13'h10e2] = 8'h00;
		r_chr[13'h10e3] = 8'h00;
		r_chr[13'h10e4] = 8'h00;
		r_chr[13'h10e5] = 8'h00;
		r_chr[13'h10e6] = 8'h00;
		r_chr[13'h10e7] = 8'h00;
		r_chr[13'h10e8] = 8'h00;
		r_chr[13'h10e9] = 8'h00;
		r_chr[13'h10ea] = 8'h00;
		r_chr[13'h10eb] = 8'h00;
		r_chr[13'h10ec] = 8'h00;
		r_chr[13'h10ed] = 8'h00;
		r_chr[13'h10ee] = 8'h00;
		r_chr[13'h10ef] = 8'h00;
		r_chr[13'h10f0] = 8'h00;
		r_chr[13'h10f1] = 8'h00;
		r_chr[13'h10f2] = 8'h00;
		r_chr[13'h10f3] = 8'h00;
		r_chr[13'h10f4] = 8'h00;
		r_chr[13'h10f5] = 8'h00;
		r_chr[13'h10f6] = 8'h00;
		r_chr[13'h10f7] = 8'h00;
		r_chr[13'h10f8] = 8'h00;
		r_chr[13'h10f9] = 8'h00;
		r_chr[13'h10fa] = 8'h00;
		r_chr[13'h10fb] = 8'h00;
		r_chr[13'h10fc] = 8'h00;
		r_chr[13'h10fd] = 8'h00;
		r_chr[13'h10fe] = 8'h00;
		r_chr[13'h10ff] = 8'h00;
		r_chr[13'h1100] = 8'h00;
		r_chr[13'h1101] = 8'h00;
		r_chr[13'h1102] = 8'h00;
		r_chr[13'h1103] = 8'h00;
		r_chr[13'h1104] = 8'h00;
		r_chr[13'h1105] = 8'h00;
		r_chr[13'h1106] = 8'h00;
		r_chr[13'h1107] = 8'h00;
		r_chr[13'h1108] = 8'h00;
		r_chr[13'h1109] = 8'h00;
		r_chr[13'h110a] = 8'h00;
		r_chr[13'h110b] = 8'h00;
		r_chr[13'h110c] = 8'h00;
		r_chr[13'h110d] = 8'h00;
		r_chr[13'h110e] = 8'h00;
		r_chr[13'h110f] = 8'h00;
		r_chr[13'h1110] = 8'h00;
		r_chr[13'h1111] = 8'h00;
		r_chr[13'h1112] = 8'h00;
		r_chr[13'h1113] = 8'h00;
		r_chr[13'h1114] = 8'h00;
		r_chr[13'h1115] = 8'h00;
		r_chr[13'h1116] = 8'h00;
		r_chr[13'h1117] = 8'h00;
		r_chr[13'h1118] = 8'h00;
		r_chr[13'h1119] = 8'h00;
		r_chr[13'h111a] = 8'h00;
		r_chr[13'h111b] = 8'h00;
		r_chr[13'h111c] = 8'h00;
		r_chr[13'h111d] = 8'h00;
		r_chr[13'h111e] = 8'h00;
		r_chr[13'h111f] = 8'h00;
		r_chr[13'h1120] = 8'h00;
		r_chr[13'h1121] = 8'h00;
		r_chr[13'h1122] = 8'h00;
		r_chr[13'h1123] = 8'h00;
		r_chr[13'h1124] = 8'h00;
		r_chr[13'h1125] = 8'h00;
		r_chr[13'h1126] = 8'h00;
		r_chr[13'h1127] = 8'h00;
		r_chr[13'h1128] = 8'h00;
		r_chr[13'h1129] = 8'h00;
		r_chr[13'h112a] = 8'h00;
		r_chr[13'h112b] = 8'h00;
		r_chr[13'h112c] = 8'h00;
		r_chr[13'h112d] = 8'h00;
		r_chr[13'h112e] = 8'h00;
		r_chr[13'h112f] = 8'h00;
		r_chr[13'h1130] = 8'h00;
		r_chr[13'h1131] = 8'h00;
		r_chr[13'h1132] = 8'h00;
		r_chr[13'h1133] = 8'h00;
		r_chr[13'h1134] = 8'h00;
		r_chr[13'h1135] = 8'h00;
		r_chr[13'h1136] = 8'h00;
		r_chr[13'h1137] = 8'h00;
		r_chr[13'h1138] = 8'h00;
		r_chr[13'h1139] = 8'h00;
		r_chr[13'h113a] = 8'h00;
		r_chr[13'h113b] = 8'h00;
		r_chr[13'h113c] = 8'h00;
		r_chr[13'h113d] = 8'h00;
		r_chr[13'h113e] = 8'h00;
		r_chr[13'h113f] = 8'h00;
		r_chr[13'h1140] = 8'h00;
		r_chr[13'h1141] = 8'h00;
		r_chr[13'h1142] = 8'h00;
		r_chr[13'h1143] = 8'h00;
		r_chr[13'h1144] = 8'h00;
		r_chr[13'h1145] = 8'h00;
		r_chr[13'h1146] = 8'h00;
		r_chr[13'h1147] = 8'h00;
		r_chr[13'h1148] = 8'h00;
		r_chr[13'h1149] = 8'h00;
		r_chr[13'h114a] = 8'h00;
		r_chr[13'h114b] = 8'h00;
		r_chr[13'h114c] = 8'h00;
		r_chr[13'h114d] = 8'h00;
		r_chr[13'h114e] = 8'h00;
		r_chr[13'h114f] = 8'h00;
		r_chr[13'h1150] = 8'h00;
		r_chr[13'h1151] = 8'h00;
		r_chr[13'h1152] = 8'h00;
		r_chr[13'h1153] = 8'h00;
		r_chr[13'h1154] = 8'h00;
		r_chr[13'h1155] = 8'h00;
		r_chr[13'h1156] = 8'h00;
		r_chr[13'h1157] = 8'h00;
		r_chr[13'h1158] = 8'h00;
		r_chr[13'h1159] = 8'h00;
		r_chr[13'h115a] = 8'h00;
		r_chr[13'h115b] = 8'h00;
		r_chr[13'h115c] = 8'h00;
		r_chr[13'h115d] = 8'h00;
		r_chr[13'h115e] = 8'h00;
		r_chr[13'h115f] = 8'h00;
		r_chr[13'h1160] = 8'h00;
		r_chr[13'h1161] = 8'h00;
		r_chr[13'h1162] = 8'h00;
		r_chr[13'h1163] = 8'h00;
		r_chr[13'h1164] = 8'h00;
		r_chr[13'h1165] = 8'h00;
		r_chr[13'h1166] = 8'h00;
		r_chr[13'h1167] = 8'h00;
		r_chr[13'h1168] = 8'h00;
		r_chr[13'h1169] = 8'h00;
		r_chr[13'h116a] = 8'h00;
		r_chr[13'h116b] = 8'h00;
		r_chr[13'h116c] = 8'h00;
		r_chr[13'h116d] = 8'h00;
		r_chr[13'h116e] = 8'h00;
		r_chr[13'h116f] = 8'h00;
		r_chr[13'h1170] = 8'h00;
		r_chr[13'h1171] = 8'h00;
		r_chr[13'h1172] = 8'h00;
		r_chr[13'h1173] = 8'h00;
		r_chr[13'h1174] = 8'h00;
		r_chr[13'h1175] = 8'h00;
		r_chr[13'h1176] = 8'h00;
		r_chr[13'h1177] = 8'h00;
		r_chr[13'h1178] = 8'h00;
		r_chr[13'h1179] = 8'h00;
		r_chr[13'h117a] = 8'h00;
		r_chr[13'h117b] = 8'h00;
		r_chr[13'h117c] = 8'h00;
		r_chr[13'h117d] = 8'h00;
		r_chr[13'h117e] = 8'h00;
		r_chr[13'h117f] = 8'h00;
		r_chr[13'h1180] = 8'h00;
		r_chr[13'h1181] = 8'h00;
		r_chr[13'h1182] = 8'h00;
		r_chr[13'h1183] = 8'h00;
		r_chr[13'h1184] = 8'h00;
		r_chr[13'h1185] = 8'h00;
		r_chr[13'h1186] = 8'h00;
		r_chr[13'h1187] = 8'h00;
		r_chr[13'h1188] = 8'h00;
		r_chr[13'h1189] = 8'h00;
		r_chr[13'h118a] = 8'h00;
		r_chr[13'h118b] = 8'h00;
		r_chr[13'h118c] = 8'h00;
		r_chr[13'h118d] = 8'h00;
		r_chr[13'h118e] = 8'h00;
		r_chr[13'h118f] = 8'h00;
		r_chr[13'h1190] = 8'h00;
		r_chr[13'h1191] = 8'h00;
		r_chr[13'h1192] = 8'h00;
		r_chr[13'h1193] = 8'h00;
		r_chr[13'h1194] = 8'h00;
		r_chr[13'h1195] = 8'h00;
		r_chr[13'h1196] = 8'h00;
		r_chr[13'h1197] = 8'h00;
		r_chr[13'h1198] = 8'h00;
		r_chr[13'h1199] = 8'h00;
		r_chr[13'h119a] = 8'h00;
		r_chr[13'h119b] = 8'h00;
		r_chr[13'h119c] = 8'h00;
		r_chr[13'h119d] = 8'h00;
		r_chr[13'h119e] = 8'h00;
		r_chr[13'h119f] = 8'h00;
		r_chr[13'h11a0] = 8'h00;
		r_chr[13'h11a1] = 8'h00;
		r_chr[13'h11a2] = 8'h00;
		r_chr[13'h11a3] = 8'h00;
		r_chr[13'h11a4] = 8'h00;
		r_chr[13'h11a5] = 8'h00;
		r_chr[13'h11a6] = 8'h00;
		r_chr[13'h11a7] = 8'h00;
		r_chr[13'h11a8] = 8'h00;
		r_chr[13'h11a9] = 8'h00;
		r_chr[13'h11aa] = 8'h00;
		r_chr[13'h11ab] = 8'h00;
		r_chr[13'h11ac] = 8'h00;
		r_chr[13'h11ad] = 8'h00;
		r_chr[13'h11ae] = 8'h00;
		r_chr[13'h11af] = 8'h00;
		r_chr[13'h11b0] = 8'h00;
		r_chr[13'h11b1] = 8'h00;
		r_chr[13'h11b2] = 8'h00;
		r_chr[13'h11b3] = 8'h00;
		r_chr[13'h11b4] = 8'h00;
		r_chr[13'h11b5] = 8'h00;
		r_chr[13'h11b6] = 8'h00;
		r_chr[13'h11b7] = 8'h00;
		r_chr[13'h11b8] = 8'h00;
		r_chr[13'h11b9] = 8'h00;
		r_chr[13'h11ba] = 8'h00;
		r_chr[13'h11bb] = 8'h00;
		r_chr[13'h11bc] = 8'h00;
		r_chr[13'h11bd] = 8'h00;
		r_chr[13'h11be] = 8'h00;
		r_chr[13'h11bf] = 8'h00;
		r_chr[13'h11c0] = 8'h00;
		r_chr[13'h11c1] = 8'h00;
		r_chr[13'h11c2] = 8'h00;
		r_chr[13'h11c3] = 8'h00;
		r_chr[13'h11c4] = 8'h00;
		r_chr[13'h11c5] = 8'h00;
		r_chr[13'h11c6] = 8'h00;
		r_chr[13'h11c7] = 8'h00;
		r_chr[13'h11c8] = 8'h00;
		r_chr[13'h11c9] = 8'h00;
		r_chr[13'h11ca] = 8'h00;
		r_chr[13'h11cb] = 8'h00;
		r_chr[13'h11cc] = 8'h00;
		r_chr[13'h11cd] = 8'h00;
		r_chr[13'h11ce] = 8'h00;
		r_chr[13'h11cf] = 8'h00;
		r_chr[13'h11d0] = 8'h00;
		r_chr[13'h11d1] = 8'h00;
		r_chr[13'h11d2] = 8'h00;
		r_chr[13'h11d3] = 8'h00;
		r_chr[13'h11d4] = 8'h00;
		r_chr[13'h11d5] = 8'h00;
		r_chr[13'h11d6] = 8'h00;
		r_chr[13'h11d7] = 8'h00;
		r_chr[13'h11d8] = 8'h00;
		r_chr[13'h11d9] = 8'h00;
		r_chr[13'h11da] = 8'h00;
		r_chr[13'h11db] = 8'h00;
		r_chr[13'h11dc] = 8'h00;
		r_chr[13'h11dd] = 8'h00;
		r_chr[13'h11de] = 8'h00;
		r_chr[13'h11df] = 8'h00;
		r_chr[13'h11e0] = 8'h00;
		r_chr[13'h11e1] = 8'h00;
		r_chr[13'h11e2] = 8'h00;
		r_chr[13'h11e3] = 8'h00;
		r_chr[13'h11e4] = 8'h00;
		r_chr[13'h11e5] = 8'h00;
		r_chr[13'h11e6] = 8'h00;
		r_chr[13'h11e7] = 8'h00;
		r_chr[13'h11e8] = 8'h00;
		r_chr[13'h11e9] = 8'h00;
		r_chr[13'h11ea] = 8'h00;
		r_chr[13'h11eb] = 8'h00;
		r_chr[13'h11ec] = 8'h00;
		r_chr[13'h11ed] = 8'h00;
		r_chr[13'h11ee] = 8'h00;
		r_chr[13'h11ef] = 8'h00;
		r_chr[13'h11f0] = 8'h00;
		r_chr[13'h11f1] = 8'h00;
		r_chr[13'h11f2] = 8'h00;
		r_chr[13'h11f3] = 8'h00;
		r_chr[13'h11f4] = 8'h00;
		r_chr[13'h11f5] = 8'h00;
		r_chr[13'h11f6] = 8'h00;
		r_chr[13'h11f7] = 8'h00;
		r_chr[13'h11f8] = 8'h00;
		r_chr[13'h11f9] = 8'h00;
		r_chr[13'h11fa] = 8'h00;
		r_chr[13'h11fb] = 8'h00;
		r_chr[13'h11fc] = 8'h00;
		r_chr[13'h11fd] = 8'h00;
		r_chr[13'h11fe] = 8'h00;
		r_chr[13'h11ff] = 8'h00;
		r_chr[13'h1200] = 8'h00;
		r_chr[13'h1201] = 8'h00;
		r_chr[13'h1202] = 8'h00;
		r_chr[13'h1203] = 8'h00;
		r_chr[13'h1204] = 8'h00;
		r_chr[13'h1205] = 8'h00;
		r_chr[13'h1206] = 8'h00;
		r_chr[13'h1207] = 8'h00;
		r_chr[13'h1208] = 8'h00;
		r_chr[13'h1209] = 8'h00;
		r_chr[13'h120a] = 8'h00;
		r_chr[13'h120b] = 8'h00;
		r_chr[13'h120c] = 8'h00;
		r_chr[13'h120d] = 8'h00;
		r_chr[13'h120e] = 8'h00;
		r_chr[13'h120f] = 8'h00;
		r_chr[13'h1210] = 8'h00;
		r_chr[13'h1211] = 8'h00;
		r_chr[13'h1212] = 8'h00;
		r_chr[13'h1213] = 8'h00;
		r_chr[13'h1214] = 8'h00;
		r_chr[13'h1215] = 8'h00;
		r_chr[13'h1216] = 8'h00;
		r_chr[13'h1217] = 8'h00;
		r_chr[13'h1218] = 8'h00;
		r_chr[13'h1219] = 8'h00;
		r_chr[13'h121a] = 8'h00;
		r_chr[13'h121b] = 8'h00;
		r_chr[13'h121c] = 8'h00;
		r_chr[13'h121d] = 8'h00;
		r_chr[13'h121e] = 8'h00;
		r_chr[13'h121f] = 8'h00;
		r_chr[13'h1220] = 8'h00;
		r_chr[13'h1221] = 8'h00;
		r_chr[13'h1222] = 8'h00;
		r_chr[13'h1223] = 8'h00;
		r_chr[13'h1224] = 8'h00;
		r_chr[13'h1225] = 8'h00;
		r_chr[13'h1226] = 8'h00;
		r_chr[13'h1227] = 8'h00;
		r_chr[13'h1228] = 8'h00;
		r_chr[13'h1229] = 8'h00;
		r_chr[13'h122a] = 8'h00;
		r_chr[13'h122b] = 8'h00;
		r_chr[13'h122c] = 8'h00;
		r_chr[13'h122d] = 8'h00;
		r_chr[13'h122e] = 8'h00;
		r_chr[13'h122f] = 8'h00;
		r_chr[13'h1230] = 8'h00;
		r_chr[13'h1231] = 8'h00;
		r_chr[13'h1232] = 8'h00;
		r_chr[13'h1233] = 8'h00;
		r_chr[13'h1234] = 8'h00;
		r_chr[13'h1235] = 8'h00;
		r_chr[13'h1236] = 8'h00;
		r_chr[13'h1237] = 8'h00;
		r_chr[13'h1238] = 8'h00;
		r_chr[13'h1239] = 8'h00;
		r_chr[13'h123a] = 8'h00;
		r_chr[13'h123b] = 8'h00;
		r_chr[13'h123c] = 8'h00;
		r_chr[13'h123d] = 8'h00;
		r_chr[13'h123e] = 8'h00;
		r_chr[13'h123f] = 8'h00;
		r_chr[13'h1240] = 8'h00;
		r_chr[13'h1241] = 8'h00;
		r_chr[13'h1242] = 8'h00;
		r_chr[13'h1243] = 8'h00;
		r_chr[13'h1244] = 8'h00;
		r_chr[13'h1245] = 8'h00;
		r_chr[13'h1246] = 8'h00;
		r_chr[13'h1247] = 8'h00;
		r_chr[13'h1248] = 8'h00;
		r_chr[13'h1249] = 8'h00;
		r_chr[13'h124a] = 8'h00;
		r_chr[13'h124b] = 8'h00;
		r_chr[13'h124c] = 8'h00;
		r_chr[13'h124d] = 8'h00;
		r_chr[13'h124e] = 8'h00;
		r_chr[13'h124f] = 8'h00;
		r_chr[13'h1250] = 8'h00;
		r_chr[13'h1251] = 8'h00;
		r_chr[13'h1252] = 8'h00;
		r_chr[13'h1253] = 8'h00;
		r_chr[13'h1254] = 8'h00;
		r_chr[13'h1255] = 8'h00;
		r_chr[13'h1256] = 8'h00;
		r_chr[13'h1257] = 8'h00;
		r_chr[13'h1258] = 8'h00;
		r_chr[13'h1259] = 8'h00;
		r_chr[13'h125a] = 8'h00;
		r_chr[13'h125b] = 8'h00;
		r_chr[13'h125c] = 8'h00;
		r_chr[13'h125d] = 8'h00;
		r_chr[13'h125e] = 8'h00;
		r_chr[13'h125f] = 8'h00;
		r_chr[13'h1260] = 8'h00;
		r_chr[13'h1261] = 8'h00;
		r_chr[13'h1262] = 8'h00;
		r_chr[13'h1263] = 8'h00;
		r_chr[13'h1264] = 8'h00;
		r_chr[13'h1265] = 8'h00;
		r_chr[13'h1266] = 8'h00;
		r_chr[13'h1267] = 8'h00;
		r_chr[13'h1268] = 8'h00;
		r_chr[13'h1269] = 8'h00;
		r_chr[13'h126a] = 8'h00;
		r_chr[13'h126b] = 8'h00;
		r_chr[13'h126c] = 8'h00;
		r_chr[13'h126d] = 8'h00;
		r_chr[13'h126e] = 8'h00;
		r_chr[13'h126f] = 8'h00;
		r_chr[13'h1270] = 8'h00;
		r_chr[13'h1271] = 8'h00;
		r_chr[13'h1272] = 8'h00;
		r_chr[13'h1273] = 8'h00;
		r_chr[13'h1274] = 8'h00;
		r_chr[13'h1275] = 8'h00;
		r_chr[13'h1276] = 8'h00;
		r_chr[13'h1277] = 8'h00;
		r_chr[13'h1278] = 8'h00;
		r_chr[13'h1279] = 8'h00;
		r_chr[13'h127a] = 8'h00;
		r_chr[13'h127b] = 8'h00;
		r_chr[13'h127c] = 8'h00;
		r_chr[13'h127d] = 8'h00;
		r_chr[13'h127e] = 8'h00;
		r_chr[13'h127f] = 8'h00;
		r_chr[13'h1280] = 8'h00;
		r_chr[13'h1281] = 8'h00;
		r_chr[13'h1282] = 8'h00;
		r_chr[13'h1283] = 8'h00;
		r_chr[13'h1284] = 8'h00;
		r_chr[13'h1285] = 8'h00;
		r_chr[13'h1286] = 8'h00;
		r_chr[13'h1287] = 8'h00;
		r_chr[13'h1288] = 8'h00;
		r_chr[13'h1289] = 8'h00;
		r_chr[13'h128a] = 8'h00;
		r_chr[13'h128b] = 8'h00;
		r_chr[13'h128c] = 8'h00;
		r_chr[13'h128d] = 8'h00;
		r_chr[13'h128e] = 8'h00;
		r_chr[13'h128f] = 8'h00;
		r_chr[13'h1290] = 8'h00;
		r_chr[13'h1291] = 8'h00;
		r_chr[13'h1292] = 8'h00;
		r_chr[13'h1293] = 8'h00;
		r_chr[13'h1294] = 8'h00;
		r_chr[13'h1295] = 8'h00;
		r_chr[13'h1296] = 8'h00;
		r_chr[13'h1297] = 8'h00;
		r_chr[13'h1298] = 8'h00;
		r_chr[13'h1299] = 8'h00;
		r_chr[13'h129a] = 8'h00;
		r_chr[13'h129b] = 8'h00;
		r_chr[13'h129c] = 8'h00;
		r_chr[13'h129d] = 8'h00;
		r_chr[13'h129e] = 8'h00;
		r_chr[13'h129f] = 8'h00;
		r_chr[13'h12a0] = 8'h00;
		r_chr[13'h12a1] = 8'h00;
		r_chr[13'h12a2] = 8'h00;
		r_chr[13'h12a3] = 8'h00;
		r_chr[13'h12a4] = 8'h00;
		r_chr[13'h12a5] = 8'h00;
		r_chr[13'h12a6] = 8'h00;
		r_chr[13'h12a7] = 8'h00;
		r_chr[13'h12a8] = 8'h00;
		r_chr[13'h12a9] = 8'h00;
		r_chr[13'h12aa] = 8'h00;
		r_chr[13'h12ab] = 8'h00;
		r_chr[13'h12ac] = 8'h00;
		r_chr[13'h12ad] = 8'h00;
		r_chr[13'h12ae] = 8'h00;
		r_chr[13'h12af] = 8'h00;
		r_chr[13'h12b0] = 8'h00;
		r_chr[13'h12b1] = 8'h00;
		r_chr[13'h12b2] = 8'h00;
		r_chr[13'h12b3] = 8'h00;
		r_chr[13'h12b4] = 8'h00;
		r_chr[13'h12b5] = 8'h00;
		r_chr[13'h12b6] = 8'h00;
		r_chr[13'h12b7] = 8'h00;
		r_chr[13'h12b8] = 8'h00;
		r_chr[13'h12b9] = 8'h00;
		r_chr[13'h12ba] = 8'h00;
		r_chr[13'h12bb] = 8'h00;
		r_chr[13'h12bc] = 8'h00;
		r_chr[13'h12bd] = 8'h00;
		r_chr[13'h12be] = 8'h00;
		r_chr[13'h12bf] = 8'h00;
		r_chr[13'h12c0] = 8'h00;
		r_chr[13'h12c1] = 8'h00;
		r_chr[13'h12c2] = 8'h00;
		r_chr[13'h12c3] = 8'h00;
		r_chr[13'h12c4] = 8'h00;
		r_chr[13'h12c5] = 8'h00;
		r_chr[13'h12c6] = 8'h00;
		r_chr[13'h12c7] = 8'h00;
		r_chr[13'h12c8] = 8'h00;
		r_chr[13'h12c9] = 8'h00;
		r_chr[13'h12ca] = 8'h00;
		r_chr[13'h12cb] = 8'h00;
		r_chr[13'h12cc] = 8'h00;
		r_chr[13'h12cd] = 8'h00;
		r_chr[13'h12ce] = 8'h00;
		r_chr[13'h12cf] = 8'h00;
		r_chr[13'h12d0] = 8'h00;
		r_chr[13'h12d1] = 8'h00;
		r_chr[13'h12d2] = 8'h00;
		r_chr[13'h12d3] = 8'h00;
		r_chr[13'h12d4] = 8'h00;
		r_chr[13'h12d5] = 8'h00;
		r_chr[13'h12d6] = 8'h00;
		r_chr[13'h12d7] = 8'h00;
		r_chr[13'h12d8] = 8'h00;
		r_chr[13'h12d9] = 8'h00;
		r_chr[13'h12da] = 8'h00;
		r_chr[13'h12db] = 8'h00;
		r_chr[13'h12dc] = 8'h00;
		r_chr[13'h12dd] = 8'h00;
		r_chr[13'h12de] = 8'h00;
		r_chr[13'h12df] = 8'h00;
		r_chr[13'h12e0] = 8'h00;
		r_chr[13'h12e1] = 8'h00;
		r_chr[13'h12e2] = 8'h00;
		r_chr[13'h12e3] = 8'h00;
		r_chr[13'h12e4] = 8'h00;
		r_chr[13'h12e5] = 8'h00;
		r_chr[13'h12e6] = 8'h00;
		r_chr[13'h12e7] = 8'h00;
		r_chr[13'h12e8] = 8'h00;
		r_chr[13'h12e9] = 8'h00;
		r_chr[13'h12ea] = 8'h00;
		r_chr[13'h12eb] = 8'h00;
		r_chr[13'h12ec] = 8'h00;
		r_chr[13'h12ed] = 8'h00;
		r_chr[13'h12ee] = 8'h00;
		r_chr[13'h12ef] = 8'h00;
		r_chr[13'h12f0] = 8'h00;
		r_chr[13'h12f1] = 8'h00;
		r_chr[13'h12f2] = 8'h00;
		r_chr[13'h12f3] = 8'h00;
		r_chr[13'h12f4] = 8'h00;
		r_chr[13'h12f5] = 8'h00;
		r_chr[13'h12f6] = 8'h00;
		r_chr[13'h12f7] = 8'h00;
		r_chr[13'h12f8] = 8'h00;
		r_chr[13'h12f9] = 8'h00;
		r_chr[13'h12fa] = 8'h00;
		r_chr[13'h12fb] = 8'h00;
		r_chr[13'h12fc] = 8'h00;
		r_chr[13'h12fd] = 8'h00;
		r_chr[13'h12fe] = 8'h00;
		r_chr[13'h12ff] = 8'h00;
		r_chr[13'h1300] = 8'h00;
		r_chr[13'h1301] = 8'h00;
		r_chr[13'h1302] = 8'h00;
		r_chr[13'h1303] = 8'h00;
		r_chr[13'h1304] = 8'h00;
		r_chr[13'h1305] = 8'h00;
		r_chr[13'h1306] = 8'h00;
		r_chr[13'h1307] = 8'h00;
		r_chr[13'h1308] = 8'h00;
		r_chr[13'h1309] = 8'h00;
		r_chr[13'h130a] = 8'h00;
		r_chr[13'h130b] = 8'h00;
		r_chr[13'h130c] = 8'h00;
		r_chr[13'h130d] = 8'h00;
		r_chr[13'h130e] = 8'h00;
		r_chr[13'h130f] = 8'h00;
		r_chr[13'h1310] = 8'h00;
		r_chr[13'h1311] = 8'h00;
		r_chr[13'h1312] = 8'h00;
		r_chr[13'h1313] = 8'h00;
		r_chr[13'h1314] = 8'h00;
		r_chr[13'h1315] = 8'h00;
		r_chr[13'h1316] = 8'h00;
		r_chr[13'h1317] = 8'h00;
		r_chr[13'h1318] = 8'h00;
		r_chr[13'h1319] = 8'h00;
		r_chr[13'h131a] = 8'h00;
		r_chr[13'h131b] = 8'h00;
		r_chr[13'h131c] = 8'h00;
		r_chr[13'h131d] = 8'h00;
		r_chr[13'h131e] = 8'h00;
		r_chr[13'h131f] = 8'h00;
		r_chr[13'h1320] = 8'h00;
		r_chr[13'h1321] = 8'h00;
		r_chr[13'h1322] = 8'h00;
		r_chr[13'h1323] = 8'h00;
		r_chr[13'h1324] = 8'h00;
		r_chr[13'h1325] = 8'h00;
		r_chr[13'h1326] = 8'h00;
		r_chr[13'h1327] = 8'h00;
		r_chr[13'h1328] = 8'h00;
		r_chr[13'h1329] = 8'h00;
		r_chr[13'h132a] = 8'h00;
		r_chr[13'h132b] = 8'h00;
		r_chr[13'h132c] = 8'h00;
		r_chr[13'h132d] = 8'h00;
		r_chr[13'h132e] = 8'h00;
		r_chr[13'h132f] = 8'h00;
		r_chr[13'h1330] = 8'h00;
		r_chr[13'h1331] = 8'h00;
		r_chr[13'h1332] = 8'h00;
		r_chr[13'h1333] = 8'h00;
		r_chr[13'h1334] = 8'h00;
		r_chr[13'h1335] = 8'h00;
		r_chr[13'h1336] = 8'h00;
		r_chr[13'h1337] = 8'h00;
		r_chr[13'h1338] = 8'h00;
		r_chr[13'h1339] = 8'h00;
		r_chr[13'h133a] = 8'h00;
		r_chr[13'h133b] = 8'h00;
		r_chr[13'h133c] = 8'h00;
		r_chr[13'h133d] = 8'h00;
		r_chr[13'h133e] = 8'h00;
		r_chr[13'h133f] = 8'h00;
		r_chr[13'h1340] = 8'h00;
		r_chr[13'h1341] = 8'h00;
		r_chr[13'h1342] = 8'h00;
		r_chr[13'h1343] = 8'h00;
		r_chr[13'h1344] = 8'h00;
		r_chr[13'h1345] = 8'h00;
		r_chr[13'h1346] = 8'h00;
		r_chr[13'h1347] = 8'h00;
		r_chr[13'h1348] = 8'h00;
		r_chr[13'h1349] = 8'h00;
		r_chr[13'h134a] = 8'h00;
		r_chr[13'h134b] = 8'h00;
		r_chr[13'h134c] = 8'h00;
		r_chr[13'h134d] = 8'h00;
		r_chr[13'h134e] = 8'h00;
		r_chr[13'h134f] = 8'h00;
		r_chr[13'h1350] = 8'h00;
		r_chr[13'h1351] = 8'h00;
		r_chr[13'h1352] = 8'h00;
		r_chr[13'h1353] = 8'h00;
		r_chr[13'h1354] = 8'h00;
		r_chr[13'h1355] = 8'h00;
		r_chr[13'h1356] = 8'h00;
		r_chr[13'h1357] = 8'h00;
		r_chr[13'h1358] = 8'h00;
		r_chr[13'h1359] = 8'h00;
		r_chr[13'h135a] = 8'h00;
		r_chr[13'h135b] = 8'h00;
		r_chr[13'h135c] = 8'h00;
		r_chr[13'h135d] = 8'h00;
		r_chr[13'h135e] = 8'h00;
		r_chr[13'h135f] = 8'h00;
		r_chr[13'h1360] = 8'h00;
		r_chr[13'h1361] = 8'h00;
		r_chr[13'h1362] = 8'h00;
		r_chr[13'h1363] = 8'h00;
		r_chr[13'h1364] = 8'h00;
		r_chr[13'h1365] = 8'h00;
		r_chr[13'h1366] = 8'h00;
		r_chr[13'h1367] = 8'h00;
		r_chr[13'h1368] = 8'h00;
		r_chr[13'h1369] = 8'h00;
		r_chr[13'h136a] = 8'h00;
		r_chr[13'h136b] = 8'h00;
		r_chr[13'h136c] = 8'h00;
		r_chr[13'h136d] = 8'h00;
		r_chr[13'h136e] = 8'h00;
		r_chr[13'h136f] = 8'h00;
		r_chr[13'h1370] = 8'h00;
		r_chr[13'h1371] = 8'h00;
		r_chr[13'h1372] = 8'h00;
		r_chr[13'h1373] = 8'h00;
		r_chr[13'h1374] = 8'h00;
		r_chr[13'h1375] = 8'h00;
		r_chr[13'h1376] = 8'h00;
		r_chr[13'h1377] = 8'h00;
		r_chr[13'h1378] = 8'h00;
		r_chr[13'h1379] = 8'h00;
		r_chr[13'h137a] = 8'h00;
		r_chr[13'h137b] = 8'h00;
		r_chr[13'h137c] = 8'h00;
		r_chr[13'h137d] = 8'h00;
		r_chr[13'h137e] = 8'h00;
		r_chr[13'h137f] = 8'h00;
		r_chr[13'h1380] = 8'h00;
		r_chr[13'h1381] = 8'h00;
		r_chr[13'h1382] = 8'h00;
		r_chr[13'h1383] = 8'h00;
		r_chr[13'h1384] = 8'h00;
		r_chr[13'h1385] = 8'h00;
		r_chr[13'h1386] = 8'h00;
		r_chr[13'h1387] = 8'h00;
		r_chr[13'h1388] = 8'h00;
		r_chr[13'h1389] = 8'h00;
		r_chr[13'h138a] = 8'h00;
		r_chr[13'h138b] = 8'h00;
		r_chr[13'h138c] = 8'h00;
		r_chr[13'h138d] = 8'h00;
		r_chr[13'h138e] = 8'h00;
		r_chr[13'h138f] = 8'h00;
		r_chr[13'h1390] = 8'h00;
		r_chr[13'h1391] = 8'h00;
		r_chr[13'h1392] = 8'h00;
		r_chr[13'h1393] = 8'h00;
		r_chr[13'h1394] = 8'h00;
		r_chr[13'h1395] = 8'h00;
		r_chr[13'h1396] = 8'h00;
		r_chr[13'h1397] = 8'h00;
		r_chr[13'h1398] = 8'h00;
		r_chr[13'h1399] = 8'h00;
		r_chr[13'h139a] = 8'h00;
		r_chr[13'h139b] = 8'h00;
		r_chr[13'h139c] = 8'h00;
		r_chr[13'h139d] = 8'h00;
		r_chr[13'h139e] = 8'h00;
		r_chr[13'h139f] = 8'h00;
		r_chr[13'h13a0] = 8'h00;
		r_chr[13'h13a1] = 8'h00;
		r_chr[13'h13a2] = 8'h00;
		r_chr[13'h13a3] = 8'h00;
		r_chr[13'h13a4] = 8'h00;
		r_chr[13'h13a5] = 8'h00;
		r_chr[13'h13a6] = 8'h00;
		r_chr[13'h13a7] = 8'h00;
		r_chr[13'h13a8] = 8'h00;
		r_chr[13'h13a9] = 8'h00;
		r_chr[13'h13aa] = 8'h00;
		r_chr[13'h13ab] = 8'h00;
		r_chr[13'h13ac] = 8'h00;
		r_chr[13'h13ad] = 8'h00;
		r_chr[13'h13ae] = 8'h00;
		r_chr[13'h13af] = 8'h00;
		r_chr[13'h13b0] = 8'h00;
		r_chr[13'h13b1] = 8'h00;
		r_chr[13'h13b2] = 8'h00;
		r_chr[13'h13b3] = 8'h00;
		r_chr[13'h13b4] = 8'h00;
		r_chr[13'h13b5] = 8'h00;
		r_chr[13'h13b6] = 8'h00;
		r_chr[13'h13b7] = 8'h00;
		r_chr[13'h13b8] = 8'h00;
		r_chr[13'h13b9] = 8'h00;
		r_chr[13'h13ba] = 8'h00;
		r_chr[13'h13bb] = 8'h00;
		r_chr[13'h13bc] = 8'h00;
		r_chr[13'h13bd] = 8'h00;
		r_chr[13'h13be] = 8'h00;
		r_chr[13'h13bf] = 8'h00;
		r_chr[13'h13c0] = 8'h00;
		r_chr[13'h13c1] = 8'h00;
		r_chr[13'h13c2] = 8'h00;
		r_chr[13'h13c3] = 8'h00;
		r_chr[13'h13c4] = 8'h00;
		r_chr[13'h13c5] = 8'h00;
		r_chr[13'h13c6] = 8'h00;
		r_chr[13'h13c7] = 8'h00;
		r_chr[13'h13c8] = 8'h00;
		r_chr[13'h13c9] = 8'h00;
		r_chr[13'h13ca] = 8'h00;
		r_chr[13'h13cb] = 8'h00;
		r_chr[13'h13cc] = 8'h00;
		r_chr[13'h13cd] = 8'h00;
		r_chr[13'h13ce] = 8'h00;
		r_chr[13'h13cf] = 8'h00;
		r_chr[13'h13d0] = 8'h00;
		r_chr[13'h13d1] = 8'h00;
		r_chr[13'h13d2] = 8'h00;
		r_chr[13'h13d3] = 8'h00;
		r_chr[13'h13d4] = 8'h00;
		r_chr[13'h13d5] = 8'h00;
		r_chr[13'h13d6] = 8'h00;
		r_chr[13'h13d7] = 8'h00;
		r_chr[13'h13d8] = 8'h00;
		r_chr[13'h13d9] = 8'h00;
		r_chr[13'h13da] = 8'h00;
		r_chr[13'h13db] = 8'h00;
		r_chr[13'h13dc] = 8'h00;
		r_chr[13'h13dd] = 8'h00;
		r_chr[13'h13de] = 8'h00;
		r_chr[13'h13df] = 8'h00;
		r_chr[13'h13e0] = 8'h00;
		r_chr[13'h13e1] = 8'h00;
		r_chr[13'h13e2] = 8'h00;
		r_chr[13'h13e3] = 8'h00;
		r_chr[13'h13e4] = 8'h00;
		r_chr[13'h13e5] = 8'h00;
		r_chr[13'h13e6] = 8'h00;
		r_chr[13'h13e7] = 8'h00;
		r_chr[13'h13e8] = 8'h00;
		r_chr[13'h13e9] = 8'h00;
		r_chr[13'h13ea] = 8'h00;
		r_chr[13'h13eb] = 8'h00;
		r_chr[13'h13ec] = 8'h00;
		r_chr[13'h13ed] = 8'h00;
		r_chr[13'h13ee] = 8'h00;
		r_chr[13'h13ef] = 8'h00;
		r_chr[13'h13f0] = 8'h00;
		r_chr[13'h13f1] = 8'h00;
		r_chr[13'h13f2] = 8'h00;
		r_chr[13'h13f3] = 8'h00;
		r_chr[13'h13f4] = 8'h00;
		r_chr[13'h13f5] = 8'h00;
		r_chr[13'h13f6] = 8'h00;
		r_chr[13'h13f7] = 8'h00;
		r_chr[13'h13f8] = 8'h00;
		r_chr[13'h13f9] = 8'h00;
		r_chr[13'h13fa] = 8'h00;
		r_chr[13'h13fb] = 8'h00;
		r_chr[13'h13fc] = 8'h00;
		r_chr[13'h13fd] = 8'h00;
		r_chr[13'h13fe] = 8'h00;
		r_chr[13'h13ff] = 8'h00;
		r_chr[13'h1400] = 8'h00;
		r_chr[13'h1401] = 8'h00;
		r_chr[13'h1402] = 8'h00;
		r_chr[13'h1403] = 8'h00;
		r_chr[13'h1404] = 8'h00;
		r_chr[13'h1405] = 8'h00;
		r_chr[13'h1406] = 8'h00;
		r_chr[13'h1407] = 8'h00;
		r_chr[13'h1408] = 8'h00;
		r_chr[13'h1409] = 8'h00;
		r_chr[13'h140a] = 8'h00;
		r_chr[13'h140b] = 8'h00;
		r_chr[13'h140c] = 8'h00;
		r_chr[13'h140d] = 8'h00;
		r_chr[13'h140e] = 8'h00;
		r_chr[13'h140f] = 8'h00;
		r_chr[13'h1410] = 8'h00;
		r_chr[13'h1411] = 8'h00;
		r_chr[13'h1412] = 8'h00;
		r_chr[13'h1413] = 8'h00;
		r_chr[13'h1414] = 8'h00;
		r_chr[13'h1415] = 8'h00;
		r_chr[13'h1416] = 8'h00;
		r_chr[13'h1417] = 8'h00;
		r_chr[13'h1418] = 8'h00;
		r_chr[13'h1419] = 8'h00;
		r_chr[13'h141a] = 8'h00;
		r_chr[13'h141b] = 8'h00;
		r_chr[13'h141c] = 8'h00;
		r_chr[13'h141d] = 8'h00;
		r_chr[13'h141e] = 8'h00;
		r_chr[13'h141f] = 8'h00;
		r_chr[13'h1420] = 8'h00;
		r_chr[13'h1421] = 8'h00;
		r_chr[13'h1422] = 8'h00;
		r_chr[13'h1423] = 8'h00;
		r_chr[13'h1424] = 8'h00;
		r_chr[13'h1425] = 8'h00;
		r_chr[13'h1426] = 8'h00;
		r_chr[13'h1427] = 8'h00;
		r_chr[13'h1428] = 8'h00;
		r_chr[13'h1429] = 8'h00;
		r_chr[13'h142a] = 8'h00;
		r_chr[13'h142b] = 8'h00;
		r_chr[13'h142c] = 8'h00;
		r_chr[13'h142d] = 8'h00;
		r_chr[13'h142e] = 8'h00;
		r_chr[13'h142f] = 8'h00;
		r_chr[13'h1430] = 8'h00;
		r_chr[13'h1431] = 8'h00;
		r_chr[13'h1432] = 8'h00;
		r_chr[13'h1433] = 8'h00;
		r_chr[13'h1434] = 8'h00;
		r_chr[13'h1435] = 8'h00;
		r_chr[13'h1436] = 8'h00;
		r_chr[13'h1437] = 8'h00;
		r_chr[13'h1438] = 8'h00;
		r_chr[13'h1439] = 8'h00;
		r_chr[13'h143a] = 8'h00;
		r_chr[13'h143b] = 8'h00;
		r_chr[13'h143c] = 8'h00;
		r_chr[13'h143d] = 8'h00;
		r_chr[13'h143e] = 8'h00;
		r_chr[13'h143f] = 8'h00;
		r_chr[13'h1440] = 8'h00;
		r_chr[13'h1441] = 8'h00;
		r_chr[13'h1442] = 8'h00;
		r_chr[13'h1443] = 8'h00;
		r_chr[13'h1444] = 8'h00;
		r_chr[13'h1445] = 8'h00;
		r_chr[13'h1446] = 8'h00;
		r_chr[13'h1447] = 8'h00;
		r_chr[13'h1448] = 8'h00;
		r_chr[13'h1449] = 8'h00;
		r_chr[13'h144a] = 8'h00;
		r_chr[13'h144b] = 8'h00;
		r_chr[13'h144c] = 8'h00;
		r_chr[13'h144d] = 8'h00;
		r_chr[13'h144e] = 8'h00;
		r_chr[13'h144f] = 8'h00;
		r_chr[13'h1450] = 8'h00;
		r_chr[13'h1451] = 8'h00;
		r_chr[13'h1452] = 8'h00;
		r_chr[13'h1453] = 8'h00;
		r_chr[13'h1454] = 8'h00;
		r_chr[13'h1455] = 8'h00;
		r_chr[13'h1456] = 8'h00;
		r_chr[13'h1457] = 8'h00;
		r_chr[13'h1458] = 8'h00;
		r_chr[13'h1459] = 8'h00;
		r_chr[13'h145a] = 8'h00;
		r_chr[13'h145b] = 8'h00;
		r_chr[13'h145c] = 8'h00;
		r_chr[13'h145d] = 8'h00;
		r_chr[13'h145e] = 8'h00;
		r_chr[13'h145f] = 8'h00;
		r_chr[13'h1460] = 8'h00;
		r_chr[13'h1461] = 8'h00;
		r_chr[13'h1462] = 8'h00;
		r_chr[13'h1463] = 8'h00;
		r_chr[13'h1464] = 8'h00;
		r_chr[13'h1465] = 8'h00;
		r_chr[13'h1466] = 8'h00;
		r_chr[13'h1467] = 8'h00;
		r_chr[13'h1468] = 8'h00;
		r_chr[13'h1469] = 8'h00;
		r_chr[13'h146a] = 8'h00;
		r_chr[13'h146b] = 8'h00;
		r_chr[13'h146c] = 8'h00;
		r_chr[13'h146d] = 8'h00;
		r_chr[13'h146e] = 8'h00;
		r_chr[13'h146f] = 8'h00;
		r_chr[13'h1470] = 8'h00;
		r_chr[13'h1471] = 8'h00;
		r_chr[13'h1472] = 8'h00;
		r_chr[13'h1473] = 8'h00;
		r_chr[13'h1474] = 8'h00;
		r_chr[13'h1475] = 8'h00;
		r_chr[13'h1476] = 8'h00;
		r_chr[13'h1477] = 8'h00;
		r_chr[13'h1478] = 8'h00;
		r_chr[13'h1479] = 8'h00;
		r_chr[13'h147a] = 8'h00;
		r_chr[13'h147b] = 8'h00;
		r_chr[13'h147c] = 8'h00;
		r_chr[13'h147d] = 8'h00;
		r_chr[13'h147e] = 8'h00;
		r_chr[13'h147f] = 8'h00;
		r_chr[13'h1480] = 8'h00;
		r_chr[13'h1481] = 8'h00;
		r_chr[13'h1482] = 8'h00;
		r_chr[13'h1483] = 8'h00;
		r_chr[13'h1484] = 8'h00;
		r_chr[13'h1485] = 8'h00;
		r_chr[13'h1486] = 8'h00;
		r_chr[13'h1487] = 8'h00;
		r_chr[13'h1488] = 8'h00;
		r_chr[13'h1489] = 8'h00;
		r_chr[13'h148a] = 8'h00;
		r_chr[13'h148b] = 8'h00;
		r_chr[13'h148c] = 8'h00;
		r_chr[13'h148d] = 8'h00;
		r_chr[13'h148e] = 8'h00;
		r_chr[13'h148f] = 8'h00;
		r_chr[13'h1490] = 8'h00;
		r_chr[13'h1491] = 8'h00;
		r_chr[13'h1492] = 8'h00;
		r_chr[13'h1493] = 8'h00;
		r_chr[13'h1494] = 8'h00;
		r_chr[13'h1495] = 8'h00;
		r_chr[13'h1496] = 8'h00;
		r_chr[13'h1497] = 8'h00;
		r_chr[13'h1498] = 8'h00;
		r_chr[13'h1499] = 8'h00;
		r_chr[13'h149a] = 8'h00;
		r_chr[13'h149b] = 8'h00;
		r_chr[13'h149c] = 8'h00;
		r_chr[13'h149d] = 8'h00;
		r_chr[13'h149e] = 8'h00;
		r_chr[13'h149f] = 8'h00;
		r_chr[13'h14a0] = 8'h00;
		r_chr[13'h14a1] = 8'h00;
		r_chr[13'h14a2] = 8'h00;
		r_chr[13'h14a3] = 8'h00;
		r_chr[13'h14a4] = 8'h00;
		r_chr[13'h14a5] = 8'h00;
		r_chr[13'h14a6] = 8'h00;
		r_chr[13'h14a7] = 8'h00;
		r_chr[13'h14a8] = 8'h00;
		r_chr[13'h14a9] = 8'h00;
		r_chr[13'h14aa] = 8'h00;
		r_chr[13'h14ab] = 8'h00;
		r_chr[13'h14ac] = 8'h00;
		r_chr[13'h14ad] = 8'h00;
		r_chr[13'h14ae] = 8'h00;
		r_chr[13'h14af] = 8'h00;
		r_chr[13'h14b0] = 8'h00;
		r_chr[13'h14b1] = 8'h00;
		r_chr[13'h14b2] = 8'h00;
		r_chr[13'h14b3] = 8'h00;
		r_chr[13'h14b4] = 8'h00;
		r_chr[13'h14b5] = 8'h00;
		r_chr[13'h14b6] = 8'h00;
		r_chr[13'h14b7] = 8'h00;
		r_chr[13'h14b8] = 8'h00;
		r_chr[13'h14b9] = 8'h00;
		r_chr[13'h14ba] = 8'h00;
		r_chr[13'h14bb] = 8'h00;
		r_chr[13'h14bc] = 8'h00;
		r_chr[13'h14bd] = 8'h00;
		r_chr[13'h14be] = 8'h00;
		r_chr[13'h14bf] = 8'h00;
		r_chr[13'h14c0] = 8'h00;
		r_chr[13'h14c1] = 8'h00;
		r_chr[13'h14c2] = 8'h00;
		r_chr[13'h14c3] = 8'h00;
		r_chr[13'h14c4] = 8'h00;
		r_chr[13'h14c5] = 8'h00;
		r_chr[13'h14c6] = 8'h00;
		r_chr[13'h14c7] = 8'h00;
		r_chr[13'h14c8] = 8'h00;
		r_chr[13'h14c9] = 8'h00;
		r_chr[13'h14ca] = 8'h00;
		r_chr[13'h14cb] = 8'h00;
		r_chr[13'h14cc] = 8'h00;
		r_chr[13'h14cd] = 8'h00;
		r_chr[13'h14ce] = 8'h00;
		r_chr[13'h14cf] = 8'h00;
		r_chr[13'h14d0] = 8'h00;
		r_chr[13'h14d1] = 8'h00;
		r_chr[13'h14d2] = 8'h00;
		r_chr[13'h14d3] = 8'h00;
		r_chr[13'h14d4] = 8'h00;
		r_chr[13'h14d5] = 8'h00;
		r_chr[13'h14d6] = 8'h00;
		r_chr[13'h14d7] = 8'h00;
		r_chr[13'h14d8] = 8'h00;
		r_chr[13'h14d9] = 8'h00;
		r_chr[13'h14da] = 8'h00;
		r_chr[13'h14db] = 8'h00;
		r_chr[13'h14dc] = 8'h00;
		r_chr[13'h14dd] = 8'h00;
		r_chr[13'h14de] = 8'h00;
		r_chr[13'h14df] = 8'h00;
		r_chr[13'h14e0] = 8'h00;
		r_chr[13'h14e1] = 8'h00;
		r_chr[13'h14e2] = 8'h00;
		r_chr[13'h14e3] = 8'h00;
		r_chr[13'h14e4] = 8'h00;
		r_chr[13'h14e5] = 8'h00;
		r_chr[13'h14e6] = 8'h00;
		r_chr[13'h14e7] = 8'h00;
		r_chr[13'h14e8] = 8'h00;
		r_chr[13'h14e9] = 8'h00;
		r_chr[13'h14ea] = 8'h00;
		r_chr[13'h14eb] = 8'h00;
		r_chr[13'h14ec] = 8'h00;
		r_chr[13'h14ed] = 8'h00;
		r_chr[13'h14ee] = 8'h00;
		r_chr[13'h14ef] = 8'h00;
		r_chr[13'h14f0] = 8'h00;
		r_chr[13'h14f1] = 8'h00;
		r_chr[13'h14f2] = 8'h00;
		r_chr[13'h14f3] = 8'h00;
		r_chr[13'h14f4] = 8'h00;
		r_chr[13'h14f5] = 8'h00;
		r_chr[13'h14f6] = 8'h00;
		r_chr[13'h14f7] = 8'h00;
		r_chr[13'h14f8] = 8'h00;
		r_chr[13'h14f9] = 8'h00;
		r_chr[13'h14fa] = 8'h00;
		r_chr[13'h14fb] = 8'h00;
		r_chr[13'h14fc] = 8'h00;
		r_chr[13'h14fd] = 8'h00;
		r_chr[13'h14fe] = 8'h00;
		r_chr[13'h14ff] = 8'h00;
		r_chr[13'h1500] = 8'h00;
		r_chr[13'h1501] = 8'h00;
		r_chr[13'h1502] = 8'h00;
		r_chr[13'h1503] = 8'h00;
		r_chr[13'h1504] = 8'h00;
		r_chr[13'h1505] = 8'h00;
		r_chr[13'h1506] = 8'h00;
		r_chr[13'h1507] = 8'h00;
		r_chr[13'h1508] = 8'h00;
		r_chr[13'h1509] = 8'h00;
		r_chr[13'h150a] = 8'h00;
		r_chr[13'h150b] = 8'h00;
		r_chr[13'h150c] = 8'h00;
		r_chr[13'h150d] = 8'h00;
		r_chr[13'h150e] = 8'h00;
		r_chr[13'h150f] = 8'h00;
		r_chr[13'h1510] = 8'h00;
		r_chr[13'h1511] = 8'h00;
		r_chr[13'h1512] = 8'h00;
		r_chr[13'h1513] = 8'h00;
		r_chr[13'h1514] = 8'h00;
		r_chr[13'h1515] = 8'h00;
		r_chr[13'h1516] = 8'h00;
		r_chr[13'h1517] = 8'h00;
		r_chr[13'h1518] = 8'h00;
		r_chr[13'h1519] = 8'h00;
		r_chr[13'h151a] = 8'h00;
		r_chr[13'h151b] = 8'h00;
		r_chr[13'h151c] = 8'h00;
		r_chr[13'h151d] = 8'h00;
		r_chr[13'h151e] = 8'h00;
		r_chr[13'h151f] = 8'h00;
		r_chr[13'h1520] = 8'h00;
		r_chr[13'h1521] = 8'h00;
		r_chr[13'h1522] = 8'h00;
		r_chr[13'h1523] = 8'h00;
		r_chr[13'h1524] = 8'h00;
		r_chr[13'h1525] = 8'h00;
		r_chr[13'h1526] = 8'h00;
		r_chr[13'h1527] = 8'h00;
		r_chr[13'h1528] = 8'h00;
		r_chr[13'h1529] = 8'h00;
		r_chr[13'h152a] = 8'h00;
		r_chr[13'h152b] = 8'h00;
		r_chr[13'h152c] = 8'h00;
		r_chr[13'h152d] = 8'h00;
		r_chr[13'h152e] = 8'h00;
		r_chr[13'h152f] = 8'h00;
		r_chr[13'h1530] = 8'h00;
		r_chr[13'h1531] = 8'h00;
		r_chr[13'h1532] = 8'h00;
		r_chr[13'h1533] = 8'h00;
		r_chr[13'h1534] = 8'h00;
		r_chr[13'h1535] = 8'h00;
		r_chr[13'h1536] = 8'h00;
		r_chr[13'h1537] = 8'h00;
		r_chr[13'h1538] = 8'h00;
		r_chr[13'h1539] = 8'h00;
		r_chr[13'h153a] = 8'h00;
		r_chr[13'h153b] = 8'h00;
		r_chr[13'h153c] = 8'h00;
		r_chr[13'h153d] = 8'h00;
		r_chr[13'h153e] = 8'h00;
		r_chr[13'h153f] = 8'h00;
		r_chr[13'h1540] = 8'h00;
		r_chr[13'h1541] = 8'h00;
		r_chr[13'h1542] = 8'h00;
		r_chr[13'h1543] = 8'h00;
		r_chr[13'h1544] = 8'h00;
		r_chr[13'h1545] = 8'h00;
		r_chr[13'h1546] = 8'h00;
		r_chr[13'h1547] = 8'h00;
		r_chr[13'h1548] = 8'h00;
		r_chr[13'h1549] = 8'h00;
		r_chr[13'h154a] = 8'h00;
		r_chr[13'h154b] = 8'h00;
		r_chr[13'h154c] = 8'h00;
		r_chr[13'h154d] = 8'h00;
		r_chr[13'h154e] = 8'h00;
		r_chr[13'h154f] = 8'h00;
		r_chr[13'h1550] = 8'h00;
		r_chr[13'h1551] = 8'h00;
		r_chr[13'h1552] = 8'h00;
		r_chr[13'h1553] = 8'h00;
		r_chr[13'h1554] = 8'h00;
		r_chr[13'h1555] = 8'h00;
		r_chr[13'h1556] = 8'h00;
		r_chr[13'h1557] = 8'h00;
		r_chr[13'h1558] = 8'h00;
		r_chr[13'h1559] = 8'h00;
		r_chr[13'h155a] = 8'h00;
		r_chr[13'h155b] = 8'h00;
		r_chr[13'h155c] = 8'h00;
		r_chr[13'h155d] = 8'h00;
		r_chr[13'h155e] = 8'h00;
		r_chr[13'h155f] = 8'h00;
		r_chr[13'h1560] = 8'h00;
		r_chr[13'h1561] = 8'h00;
		r_chr[13'h1562] = 8'h00;
		r_chr[13'h1563] = 8'h00;
		r_chr[13'h1564] = 8'h00;
		r_chr[13'h1565] = 8'h00;
		r_chr[13'h1566] = 8'h00;
		r_chr[13'h1567] = 8'h00;
		r_chr[13'h1568] = 8'h00;
		r_chr[13'h1569] = 8'h00;
		r_chr[13'h156a] = 8'h00;
		r_chr[13'h156b] = 8'h00;
		r_chr[13'h156c] = 8'h00;
		r_chr[13'h156d] = 8'h00;
		r_chr[13'h156e] = 8'h00;
		r_chr[13'h156f] = 8'h00;
		r_chr[13'h1570] = 8'h00;
		r_chr[13'h1571] = 8'h00;
		r_chr[13'h1572] = 8'h00;
		r_chr[13'h1573] = 8'h00;
		r_chr[13'h1574] = 8'h00;
		r_chr[13'h1575] = 8'h00;
		r_chr[13'h1576] = 8'h00;
		r_chr[13'h1577] = 8'h00;
		r_chr[13'h1578] = 8'h00;
		r_chr[13'h1579] = 8'h00;
		r_chr[13'h157a] = 8'h00;
		r_chr[13'h157b] = 8'h00;
		r_chr[13'h157c] = 8'h00;
		r_chr[13'h157d] = 8'h00;
		r_chr[13'h157e] = 8'h00;
		r_chr[13'h157f] = 8'h00;
		r_chr[13'h1580] = 8'h00;
		r_chr[13'h1581] = 8'h00;
		r_chr[13'h1582] = 8'h00;
		r_chr[13'h1583] = 8'h00;
		r_chr[13'h1584] = 8'h00;
		r_chr[13'h1585] = 8'h00;
		r_chr[13'h1586] = 8'h00;
		r_chr[13'h1587] = 8'h00;
		r_chr[13'h1588] = 8'h00;
		r_chr[13'h1589] = 8'h00;
		r_chr[13'h158a] = 8'h00;
		r_chr[13'h158b] = 8'h00;
		r_chr[13'h158c] = 8'h00;
		r_chr[13'h158d] = 8'h00;
		r_chr[13'h158e] = 8'h00;
		r_chr[13'h158f] = 8'h00;
		r_chr[13'h1590] = 8'h00;
		r_chr[13'h1591] = 8'h00;
		r_chr[13'h1592] = 8'h00;
		r_chr[13'h1593] = 8'h00;
		r_chr[13'h1594] = 8'h00;
		r_chr[13'h1595] = 8'h00;
		r_chr[13'h1596] = 8'h00;
		r_chr[13'h1597] = 8'h00;
		r_chr[13'h1598] = 8'h00;
		r_chr[13'h1599] = 8'h00;
		r_chr[13'h159a] = 8'h00;
		r_chr[13'h159b] = 8'h00;
		r_chr[13'h159c] = 8'h00;
		r_chr[13'h159d] = 8'h00;
		r_chr[13'h159e] = 8'h00;
		r_chr[13'h159f] = 8'h00;
		r_chr[13'h15a0] = 8'h00;
		r_chr[13'h15a1] = 8'h00;
		r_chr[13'h15a2] = 8'h00;
		r_chr[13'h15a3] = 8'h00;
		r_chr[13'h15a4] = 8'h00;
		r_chr[13'h15a5] = 8'h00;
		r_chr[13'h15a6] = 8'h00;
		r_chr[13'h15a7] = 8'h00;
		r_chr[13'h15a8] = 8'h00;
		r_chr[13'h15a9] = 8'h00;
		r_chr[13'h15aa] = 8'h00;
		r_chr[13'h15ab] = 8'h00;
		r_chr[13'h15ac] = 8'h00;
		r_chr[13'h15ad] = 8'h00;
		r_chr[13'h15ae] = 8'h00;
		r_chr[13'h15af] = 8'h00;
		r_chr[13'h15b0] = 8'h00;
		r_chr[13'h15b1] = 8'h00;
		r_chr[13'h15b2] = 8'h00;
		r_chr[13'h15b3] = 8'h00;
		r_chr[13'h15b4] = 8'h00;
		r_chr[13'h15b5] = 8'h00;
		r_chr[13'h15b6] = 8'h00;
		r_chr[13'h15b7] = 8'h00;
		r_chr[13'h15b8] = 8'h00;
		r_chr[13'h15b9] = 8'h00;
		r_chr[13'h15ba] = 8'h00;
		r_chr[13'h15bb] = 8'h00;
		r_chr[13'h15bc] = 8'h00;
		r_chr[13'h15bd] = 8'h00;
		r_chr[13'h15be] = 8'h00;
		r_chr[13'h15bf] = 8'h00;
		r_chr[13'h15c0] = 8'h00;
		r_chr[13'h15c1] = 8'h00;
		r_chr[13'h15c2] = 8'h00;
		r_chr[13'h15c3] = 8'h00;
		r_chr[13'h15c4] = 8'h00;
		r_chr[13'h15c5] = 8'h00;
		r_chr[13'h15c6] = 8'h00;
		r_chr[13'h15c7] = 8'h00;
		r_chr[13'h15c8] = 8'h00;
		r_chr[13'h15c9] = 8'h00;
		r_chr[13'h15ca] = 8'h00;
		r_chr[13'h15cb] = 8'h00;
		r_chr[13'h15cc] = 8'h00;
		r_chr[13'h15cd] = 8'h00;
		r_chr[13'h15ce] = 8'h00;
		r_chr[13'h15cf] = 8'h00;
		r_chr[13'h15d0] = 8'h00;
		r_chr[13'h15d1] = 8'h00;
		r_chr[13'h15d2] = 8'h00;
		r_chr[13'h15d3] = 8'h00;
		r_chr[13'h15d4] = 8'h00;
		r_chr[13'h15d5] = 8'h00;
		r_chr[13'h15d6] = 8'h00;
		r_chr[13'h15d7] = 8'h00;
		r_chr[13'h15d8] = 8'h00;
		r_chr[13'h15d9] = 8'h00;
		r_chr[13'h15da] = 8'h00;
		r_chr[13'h15db] = 8'h00;
		r_chr[13'h15dc] = 8'h00;
		r_chr[13'h15dd] = 8'h00;
		r_chr[13'h15de] = 8'h00;
		r_chr[13'h15df] = 8'h00;
		r_chr[13'h15e0] = 8'h00;
		r_chr[13'h15e1] = 8'h00;
		r_chr[13'h15e2] = 8'h00;
		r_chr[13'h15e3] = 8'h00;
		r_chr[13'h15e4] = 8'h00;
		r_chr[13'h15e5] = 8'h00;
		r_chr[13'h15e6] = 8'h00;
		r_chr[13'h15e7] = 8'h00;
		r_chr[13'h15e8] = 8'h00;
		r_chr[13'h15e9] = 8'h00;
		r_chr[13'h15ea] = 8'h00;
		r_chr[13'h15eb] = 8'h00;
		r_chr[13'h15ec] = 8'h00;
		r_chr[13'h15ed] = 8'h00;
		r_chr[13'h15ee] = 8'h00;
		r_chr[13'h15ef] = 8'h00;
		r_chr[13'h15f0] = 8'h00;
		r_chr[13'h15f1] = 8'h00;
		r_chr[13'h15f2] = 8'h00;
		r_chr[13'h15f3] = 8'h00;
		r_chr[13'h15f4] = 8'h00;
		r_chr[13'h15f5] = 8'h00;
		r_chr[13'h15f6] = 8'h00;
		r_chr[13'h15f7] = 8'h00;
		r_chr[13'h15f8] = 8'h00;
		r_chr[13'h15f9] = 8'h00;
		r_chr[13'h15fa] = 8'h00;
		r_chr[13'h15fb] = 8'h00;
		r_chr[13'h15fc] = 8'h00;
		r_chr[13'h15fd] = 8'h00;
		r_chr[13'h15fe] = 8'h00;
		r_chr[13'h15ff] = 8'h00;
		r_chr[13'h1600] = 8'h00;
		r_chr[13'h1601] = 8'h00;
		r_chr[13'h1602] = 8'h00;
		r_chr[13'h1603] = 8'h00;
		r_chr[13'h1604] = 8'h00;
		r_chr[13'h1605] = 8'h00;
		r_chr[13'h1606] = 8'h00;
		r_chr[13'h1607] = 8'h00;
		r_chr[13'h1608] = 8'h00;
		r_chr[13'h1609] = 8'h00;
		r_chr[13'h160a] = 8'h00;
		r_chr[13'h160b] = 8'h00;
		r_chr[13'h160c] = 8'h00;
		r_chr[13'h160d] = 8'h00;
		r_chr[13'h160e] = 8'h00;
		r_chr[13'h160f] = 8'h00;
		r_chr[13'h1610] = 8'h00;
		r_chr[13'h1611] = 8'h00;
		r_chr[13'h1612] = 8'h00;
		r_chr[13'h1613] = 8'h00;
		r_chr[13'h1614] = 8'h00;
		r_chr[13'h1615] = 8'h00;
		r_chr[13'h1616] = 8'h00;
		r_chr[13'h1617] = 8'h00;
		r_chr[13'h1618] = 8'h00;
		r_chr[13'h1619] = 8'h00;
		r_chr[13'h161a] = 8'h00;
		r_chr[13'h161b] = 8'h00;
		r_chr[13'h161c] = 8'h00;
		r_chr[13'h161d] = 8'h00;
		r_chr[13'h161e] = 8'h00;
		r_chr[13'h161f] = 8'h00;
		r_chr[13'h1620] = 8'h00;
		r_chr[13'h1621] = 8'h00;
		r_chr[13'h1622] = 8'h00;
		r_chr[13'h1623] = 8'h00;
		r_chr[13'h1624] = 8'h00;
		r_chr[13'h1625] = 8'h00;
		r_chr[13'h1626] = 8'h00;
		r_chr[13'h1627] = 8'h00;
		r_chr[13'h1628] = 8'h00;
		r_chr[13'h1629] = 8'h00;
		r_chr[13'h162a] = 8'h00;
		r_chr[13'h162b] = 8'h00;
		r_chr[13'h162c] = 8'h00;
		r_chr[13'h162d] = 8'h00;
		r_chr[13'h162e] = 8'h00;
		r_chr[13'h162f] = 8'h00;
		r_chr[13'h1630] = 8'h00;
		r_chr[13'h1631] = 8'h00;
		r_chr[13'h1632] = 8'h00;
		r_chr[13'h1633] = 8'h00;
		r_chr[13'h1634] = 8'h00;
		r_chr[13'h1635] = 8'h00;
		r_chr[13'h1636] = 8'h00;
		r_chr[13'h1637] = 8'h00;
		r_chr[13'h1638] = 8'h00;
		r_chr[13'h1639] = 8'h00;
		r_chr[13'h163a] = 8'h00;
		r_chr[13'h163b] = 8'h00;
		r_chr[13'h163c] = 8'h00;
		r_chr[13'h163d] = 8'h00;
		r_chr[13'h163e] = 8'h00;
		r_chr[13'h163f] = 8'h00;
		r_chr[13'h1640] = 8'h00;
		r_chr[13'h1641] = 8'h00;
		r_chr[13'h1642] = 8'h00;
		r_chr[13'h1643] = 8'h00;
		r_chr[13'h1644] = 8'h00;
		r_chr[13'h1645] = 8'h00;
		r_chr[13'h1646] = 8'h00;
		r_chr[13'h1647] = 8'h00;
		r_chr[13'h1648] = 8'h00;
		r_chr[13'h1649] = 8'h00;
		r_chr[13'h164a] = 8'h00;
		r_chr[13'h164b] = 8'h00;
		r_chr[13'h164c] = 8'h00;
		r_chr[13'h164d] = 8'h00;
		r_chr[13'h164e] = 8'h00;
		r_chr[13'h164f] = 8'h00;
		r_chr[13'h1650] = 8'h00;
		r_chr[13'h1651] = 8'h00;
		r_chr[13'h1652] = 8'h00;
		r_chr[13'h1653] = 8'h00;
		r_chr[13'h1654] = 8'h00;
		r_chr[13'h1655] = 8'h00;
		r_chr[13'h1656] = 8'h00;
		r_chr[13'h1657] = 8'h00;
		r_chr[13'h1658] = 8'h00;
		r_chr[13'h1659] = 8'h00;
		r_chr[13'h165a] = 8'h00;
		r_chr[13'h165b] = 8'h00;
		r_chr[13'h165c] = 8'h00;
		r_chr[13'h165d] = 8'h00;
		r_chr[13'h165e] = 8'h00;
		r_chr[13'h165f] = 8'h00;
		r_chr[13'h1660] = 8'h00;
		r_chr[13'h1661] = 8'h00;
		r_chr[13'h1662] = 8'h00;
		r_chr[13'h1663] = 8'h00;
		r_chr[13'h1664] = 8'h00;
		r_chr[13'h1665] = 8'h00;
		r_chr[13'h1666] = 8'h00;
		r_chr[13'h1667] = 8'h00;
		r_chr[13'h1668] = 8'h00;
		r_chr[13'h1669] = 8'h00;
		r_chr[13'h166a] = 8'h00;
		r_chr[13'h166b] = 8'h00;
		r_chr[13'h166c] = 8'h00;
		r_chr[13'h166d] = 8'h00;
		r_chr[13'h166e] = 8'h00;
		r_chr[13'h166f] = 8'h00;
		r_chr[13'h1670] = 8'h00;
		r_chr[13'h1671] = 8'h00;
		r_chr[13'h1672] = 8'h00;
		r_chr[13'h1673] = 8'h00;
		r_chr[13'h1674] = 8'h00;
		r_chr[13'h1675] = 8'h00;
		r_chr[13'h1676] = 8'h00;
		r_chr[13'h1677] = 8'h00;
		r_chr[13'h1678] = 8'h00;
		r_chr[13'h1679] = 8'h00;
		r_chr[13'h167a] = 8'h00;
		r_chr[13'h167b] = 8'h00;
		r_chr[13'h167c] = 8'h00;
		r_chr[13'h167d] = 8'h00;
		r_chr[13'h167e] = 8'h00;
		r_chr[13'h167f] = 8'h00;
		r_chr[13'h1680] = 8'h00;
		r_chr[13'h1681] = 8'h00;
		r_chr[13'h1682] = 8'h00;
		r_chr[13'h1683] = 8'h00;
		r_chr[13'h1684] = 8'h00;
		r_chr[13'h1685] = 8'h00;
		r_chr[13'h1686] = 8'h00;
		r_chr[13'h1687] = 8'h00;
		r_chr[13'h1688] = 8'h00;
		r_chr[13'h1689] = 8'h00;
		r_chr[13'h168a] = 8'h00;
		r_chr[13'h168b] = 8'h00;
		r_chr[13'h168c] = 8'h00;
		r_chr[13'h168d] = 8'h00;
		r_chr[13'h168e] = 8'h00;
		r_chr[13'h168f] = 8'h00;
		r_chr[13'h1690] = 8'h00;
		r_chr[13'h1691] = 8'h00;
		r_chr[13'h1692] = 8'h00;
		r_chr[13'h1693] = 8'h00;
		r_chr[13'h1694] = 8'h00;
		r_chr[13'h1695] = 8'h00;
		r_chr[13'h1696] = 8'h00;
		r_chr[13'h1697] = 8'h00;
		r_chr[13'h1698] = 8'h00;
		r_chr[13'h1699] = 8'h00;
		r_chr[13'h169a] = 8'h00;
		r_chr[13'h169b] = 8'h00;
		r_chr[13'h169c] = 8'h00;
		r_chr[13'h169d] = 8'h00;
		r_chr[13'h169e] = 8'h00;
		r_chr[13'h169f] = 8'h00;
		r_chr[13'h16a0] = 8'h00;
		r_chr[13'h16a1] = 8'h00;
		r_chr[13'h16a2] = 8'h00;
		r_chr[13'h16a3] = 8'h00;
		r_chr[13'h16a4] = 8'h00;
		r_chr[13'h16a5] = 8'h00;
		r_chr[13'h16a6] = 8'h00;
		r_chr[13'h16a7] = 8'h00;
		r_chr[13'h16a8] = 8'h00;
		r_chr[13'h16a9] = 8'h00;
		r_chr[13'h16aa] = 8'h00;
		r_chr[13'h16ab] = 8'h00;
		r_chr[13'h16ac] = 8'h00;
		r_chr[13'h16ad] = 8'h00;
		r_chr[13'h16ae] = 8'h00;
		r_chr[13'h16af] = 8'h00;
		r_chr[13'h16b0] = 8'h00;
		r_chr[13'h16b1] = 8'h00;
		r_chr[13'h16b2] = 8'h00;
		r_chr[13'h16b3] = 8'h00;
		r_chr[13'h16b4] = 8'h00;
		r_chr[13'h16b5] = 8'h00;
		r_chr[13'h16b6] = 8'h00;
		r_chr[13'h16b7] = 8'h00;
		r_chr[13'h16b8] = 8'h00;
		r_chr[13'h16b9] = 8'h00;
		r_chr[13'h16ba] = 8'h00;
		r_chr[13'h16bb] = 8'h00;
		r_chr[13'h16bc] = 8'h00;
		r_chr[13'h16bd] = 8'h00;
		r_chr[13'h16be] = 8'h00;
		r_chr[13'h16bf] = 8'h00;
		r_chr[13'h16c0] = 8'h00;
		r_chr[13'h16c1] = 8'h00;
		r_chr[13'h16c2] = 8'h00;
		r_chr[13'h16c3] = 8'h00;
		r_chr[13'h16c4] = 8'h00;
		r_chr[13'h16c5] = 8'h00;
		r_chr[13'h16c6] = 8'h00;
		r_chr[13'h16c7] = 8'h00;
		r_chr[13'h16c8] = 8'h00;
		r_chr[13'h16c9] = 8'h00;
		r_chr[13'h16ca] = 8'h00;
		r_chr[13'h16cb] = 8'h00;
		r_chr[13'h16cc] = 8'h00;
		r_chr[13'h16cd] = 8'h00;
		r_chr[13'h16ce] = 8'h00;
		r_chr[13'h16cf] = 8'h00;
		r_chr[13'h16d0] = 8'h00;
		r_chr[13'h16d1] = 8'h00;
		r_chr[13'h16d2] = 8'h00;
		r_chr[13'h16d3] = 8'h00;
		r_chr[13'h16d4] = 8'h00;
		r_chr[13'h16d5] = 8'h00;
		r_chr[13'h16d6] = 8'h00;
		r_chr[13'h16d7] = 8'h00;
		r_chr[13'h16d8] = 8'h00;
		r_chr[13'h16d9] = 8'h00;
		r_chr[13'h16da] = 8'h00;
		r_chr[13'h16db] = 8'h00;
		r_chr[13'h16dc] = 8'h00;
		r_chr[13'h16dd] = 8'h00;
		r_chr[13'h16de] = 8'h00;
		r_chr[13'h16df] = 8'h00;
		r_chr[13'h16e0] = 8'h00;
		r_chr[13'h16e1] = 8'h00;
		r_chr[13'h16e2] = 8'h00;
		r_chr[13'h16e3] = 8'h00;
		r_chr[13'h16e4] = 8'h00;
		r_chr[13'h16e5] = 8'h00;
		r_chr[13'h16e6] = 8'h00;
		r_chr[13'h16e7] = 8'h00;
		r_chr[13'h16e8] = 8'h00;
		r_chr[13'h16e9] = 8'h00;
		r_chr[13'h16ea] = 8'h00;
		r_chr[13'h16eb] = 8'h00;
		r_chr[13'h16ec] = 8'h00;
		r_chr[13'h16ed] = 8'h00;
		r_chr[13'h16ee] = 8'h00;
		r_chr[13'h16ef] = 8'h00;
		r_chr[13'h16f0] = 8'h00;
		r_chr[13'h16f1] = 8'h00;
		r_chr[13'h16f2] = 8'h00;
		r_chr[13'h16f3] = 8'h00;
		r_chr[13'h16f4] = 8'h00;
		r_chr[13'h16f5] = 8'h00;
		r_chr[13'h16f6] = 8'h00;
		r_chr[13'h16f7] = 8'h00;
		r_chr[13'h16f8] = 8'h00;
		r_chr[13'h16f9] = 8'h00;
		r_chr[13'h16fa] = 8'h00;
		r_chr[13'h16fb] = 8'h00;
		r_chr[13'h16fc] = 8'h00;
		r_chr[13'h16fd] = 8'h00;
		r_chr[13'h16fe] = 8'h00;
		r_chr[13'h16ff] = 8'h00;
		r_chr[13'h1700] = 8'h00;
		r_chr[13'h1701] = 8'h00;
		r_chr[13'h1702] = 8'h00;
		r_chr[13'h1703] = 8'h00;
		r_chr[13'h1704] = 8'h00;
		r_chr[13'h1705] = 8'h00;
		r_chr[13'h1706] = 8'h00;
		r_chr[13'h1707] = 8'h00;
		r_chr[13'h1708] = 8'h00;
		r_chr[13'h1709] = 8'h00;
		r_chr[13'h170a] = 8'h00;
		r_chr[13'h170b] = 8'h00;
		r_chr[13'h170c] = 8'h00;
		r_chr[13'h170d] = 8'h00;
		r_chr[13'h170e] = 8'h00;
		r_chr[13'h170f] = 8'h00;
		r_chr[13'h1710] = 8'h00;
		r_chr[13'h1711] = 8'h00;
		r_chr[13'h1712] = 8'h00;
		r_chr[13'h1713] = 8'h00;
		r_chr[13'h1714] = 8'h00;
		r_chr[13'h1715] = 8'h00;
		r_chr[13'h1716] = 8'h00;
		r_chr[13'h1717] = 8'h00;
		r_chr[13'h1718] = 8'h00;
		r_chr[13'h1719] = 8'h00;
		r_chr[13'h171a] = 8'h00;
		r_chr[13'h171b] = 8'h00;
		r_chr[13'h171c] = 8'h00;
		r_chr[13'h171d] = 8'h00;
		r_chr[13'h171e] = 8'h00;
		r_chr[13'h171f] = 8'h00;
		r_chr[13'h1720] = 8'h00;
		r_chr[13'h1721] = 8'h00;
		r_chr[13'h1722] = 8'h00;
		r_chr[13'h1723] = 8'h00;
		r_chr[13'h1724] = 8'h00;
		r_chr[13'h1725] = 8'h00;
		r_chr[13'h1726] = 8'h00;
		r_chr[13'h1727] = 8'h00;
		r_chr[13'h1728] = 8'h00;
		r_chr[13'h1729] = 8'h00;
		r_chr[13'h172a] = 8'h00;
		r_chr[13'h172b] = 8'h00;
		r_chr[13'h172c] = 8'h00;
		r_chr[13'h172d] = 8'h00;
		r_chr[13'h172e] = 8'h00;
		r_chr[13'h172f] = 8'h00;
		r_chr[13'h1730] = 8'h00;
		r_chr[13'h1731] = 8'h00;
		r_chr[13'h1732] = 8'h00;
		r_chr[13'h1733] = 8'h00;
		r_chr[13'h1734] = 8'h00;
		r_chr[13'h1735] = 8'h00;
		r_chr[13'h1736] = 8'h00;
		r_chr[13'h1737] = 8'h00;
		r_chr[13'h1738] = 8'h00;
		r_chr[13'h1739] = 8'h00;
		r_chr[13'h173a] = 8'h00;
		r_chr[13'h173b] = 8'h00;
		r_chr[13'h173c] = 8'h00;
		r_chr[13'h173d] = 8'h00;
		r_chr[13'h173e] = 8'h00;
		r_chr[13'h173f] = 8'h00;
		r_chr[13'h1740] = 8'h00;
		r_chr[13'h1741] = 8'h00;
		r_chr[13'h1742] = 8'h00;
		r_chr[13'h1743] = 8'h00;
		r_chr[13'h1744] = 8'h00;
		r_chr[13'h1745] = 8'h00;
		r_chr[13'h1746] = 8'h00;
		r_chr[13'h1747] = 8'h00;
		r_chr[13'h1748] = 8'h00;
		r_chr[13'h1749] = 8'h00;
		r_chr[13'h174a] = 8'h00;
		r_chr[13'h174b] = 8'h00;
		r_chr[13'h174c] = 8'h00;
		r_chr[13'h174d] = 8'h00;
		r_chr[13'h174e] = 8'h00;
		r_chr[13'h174f] = 8'h00;
		r_chr[13'h1750] = 8'h00;
		r_chr[13'h1751] = 8'h00;
		r_chr[13'h1752] = 8'h00;
		r_chr[13'h1753] = 8'h00;
		r_chr[13'h1754] = 8'h00;
		r_chr[13'h1755] = 8'h00;
		r_chr[13'h1756] = 8'h00;
		r_chr[13'h1757] = 8'h00;
		r_chr[13'h1758] = 8'h00;
		r_chr[13'h1759] = 8'h00;
		r_chr[13'h175a] = 8'h00;
		r_chr[13'h175b] = 8'h00;
		r_chr[13'h175c] = 8'h00;
		r_chr[13'h175d] = 8'h00;
		r_chr[13'h175e] = 8'h00;
		r_chr[13'h175f] = 8'h00;
		r_chr[13'h1760] = 8'h00;
		r_chr[13'h1761] = 8'h00;
		r_chr[13'h1762] = 8'h00;
		r_chr[13'h1763] = 8'h00;
		r_chr[13'h1764] = 8'h00;
		r_chr[13'h1765] = 8'h00;
		r_chr[13'h1766] = 8'h00;
		r_chr[13'h1767] = 8'h00;
		r_chr[13'h1768] = 8'h00;
		r_chr[13'h1769] = 8'h00;
		r_chr[13'h176a] = 8'h00;
		r_chr[13'h176b] = 8'h00;
		r_chr[13'h176c] = 8'h00;
		r_chr[13'h176d] = 8'h00;
		r_chr[13'h176e] = 8'h00;
		r_chr[13'h176f] = 8'h00;
		r_chr[13'h1770] = 8'h00;
		r_chr[13'h1771] = 8'h00;
		r_chr[13'h1772] = 8'h00;
		r_chr[13'h1773] = 8'h00;
		r_chr[13'h1774] = 8'h00;
		r_chr[13'h1775] = 8'h00;
		r_chr[13'h1776] = 8'h00;
		r_chr[13'h1777] = 8'h00;
		r_chr[13'h1778] = 8'h00;
		r_chr[13'h1779] = 8'h00;
		r_chr[13'h177a] = 8'h00;
		r_chr[13'h177b] = 8'h00;
		r_chr[13'h177c] = 8'h00;
		r_chr[13'h177d] = 8'h00;
		r_chr[13'h177e] = 8'h00;
		r_chr[13'h177f] = 8'h00;
		r_chr[13'h1780] = 8'h00;
		r_chr[13'h1781] = 8'h00;
		r_chr[13'h1782] = 8'h00;
		r_chr[13'h1783] = 8'h00;
		r_chr[13'h1784] = 8'h00;
		r_chr[13'h1785] = 8'h00;
		r_chr[13'h1786] = 8'h00;
		r_chr[13'h1787] = 8'h00;
		r_chr[13'h1788] = 8'h00;
		r_chr[13'h1789] = 8'h00;
		r_chr[13'h178a] = 8'h00;
		r_chr[13'h178b] = 8'h00;
		r_chr[13'h178c] = 8'h00;
		r_chr[13'h178d] = 8'h00;
		r_chr[13'h178e] = 8'h00;
		r_chr[13'h178f] = 8'h00;
		r_chr[13'h1790] = 8'h00;
		r_chr[13'h1791] = 8'h00;
		r_chr[13'h1792] = 8'h00;
		r_chr[13'h1793] = 8'h00;
		r_chr[13'h1794] = 8'h00;
		r_chr[13'h1795] = 8'h00;
		r_chr[13'h1796] = 8'h00;
		r_chr[13'h1797] = 8'h00;
		r_chr[13'h1798] = 8'h00;
		r_chr[13'h1799] = 8'h00;
		r_chr[13'h179a] = 8'h00;
		r_chr[13'h179b] = 8'h00;
		r_chr[13'h179c] = 8'h00;
		r_chr[13'h179d] = 8'h00;
		r_chr[13'h179e] = 8'h00;
		r_chr[13'h179f] = 8'h00;
		r_chr[13'h17a0] = 8'h00;
		r_chr[13'h17a1] = 8'h00;
		r_chr[13'h17a2] = 8'h00;
		r_chr[13'h17a3] = 8'h00;
		r_chr[13'h17a4] = 8'h00;
		r_chr[13'h17a5] = 8'h00;
		r_chr[13'h17a6] = 8'h00;
		r_chr[13'h17a7] = 8'h00;
		r_chr[13'h17a8] = 8'h00;
		r_chr[13'h17a9] = 8'h00;
		r_chr[13'h17aa] = 8'h00;
		r_chr[13'h17ab] = 8'h00;
		r_chr[13'h17ac] = 8'h00;
		r_chr[13'h17ad] = 8'h00;
		r_chr[13'h17ae] = 8'h00;
		r_chr[13'h17af] = 8'h00;
		r_chr[13'h17b0] = 8'h00;
		r_chr[13'h17b1] = 8'h00;
		r_chr[13'h17b2] = 8'h00;
		r_chr[13'h17b3] = 8'h00;
		r_chr[13'h17b4] = 8'h00;
		r_chr[13'h17b5] = 8'h00;
		r_chr[13'h17b6] = 8'h00;
		r_chr[13'h17b7] = 8'h00;
		r_chr[13'h17b8] = 8'h00;
		r_chr[13'h17b9] = 8'h00;
		r_chr[13'h17ba] = 8'h00;
		r_chr[13'h17bb] = 8'h00;
		r_chr[13'h17bc] = 8'h00;
		r_chr[13'h17bd] = 8'h00;
		r_chr[13'h17be] = 8'h00;
		r_chr[13'h17bf] = 8'h00;
		r_chr[13'h17c0] = 8'h00;
		r_chr[13'h17c1] = 8'h00;
		r_chr[13'h17c2] = 8'h00;
		r_chr[13'h17c3] = 8'h00;
		r_chr[13'h17c4] = 8'h00;
		r_chr[13'h17c5] = 8'h00;
		r_chr[13'h17c6] = 8'h00;
		r_chr[13'h17c7] = 8'h00;
		r_chr[13'h17c8] = 8'h00;
		r_chr[13'h17c9] = 8'h00;
		r_chr[13'h17ca] = 8'h00;
		r_chr[13'h17cb] = 8'h00;
		r_chr[13'h17cc] = 8'h00;
		r_chr[13'h17cd] = 8'h00;
		r_chr[13'h17ce] = 8'h00;
		r_chr[13'h17cf] = 8'h00;
		r_chr[13'h17d0] = 8'h00;
		r_chr[13'h17d1] = 8'h00;
		r_chr[13'h17d2] = 8'h00;
		r_chr[13'h17d3] = 8'h00;
		r_chr[13'h17d4] = 8'h00;
		r_chr[13'h17d5] = 8'h00;
		r_chr[13'h17d6] = 8'h00;
		r_chr[13'h17d7] = 8'h00;
		r_chr[13'h17d8] = 8'h00;
		r_chr[13'h17d9] = 8'h00;
		r_chr[13'h17da] = 8'h00;
		r_chr[13'h17db] = 8'h00;
		r_chr[13'h17dc] = 8'h00;
		r_chr[13'h17dd] = 8'h00;
		r_chr[13'h17de] = 8'h00;
		r_chr[13'h17df] = 8'h00;
		r_chr[13'h17e0] = 8'h00;
		r_chr[13'h17e1] = 8'h00;
		r_chr[13'h17e2] = 8'h00;
		r_chr[13'h17e3] = 8'h00;
		r_chr[13'h17e4] = 8'h00;
		r_chr[13'h17e5] = 8'h00;
		r_chr[13'h17e6] = 8'h00;
		r_chr[13'h17e7] = 8'h00;
		r_chr[13'h17e8] = 8'h00;
		r_chr[13'h17e9] = 8'h00;
		r_chr[13'h17ea] = 8'h00;
		r_chr[13'h17eb] = 8'h00;
		r_chr[13'h17ec] = 8'h00;
		r_chr[13'h17ed] = 8'h00;
		r_chr[13'h17ee] = 8'h00;
		r_chr[13'h17ef] = 8'h00;
		r_chr[13'h17f0] = 8'h00;
		r_chr[13'h17f1] = 8'h00;
		r_chr[13'h17f2] = 8'h00;
		r_chr[13'h17f3] = 8'h00;
		r_chr[13'h17f4] = 8'h00;
		r_chr[13'h17f5] = 8'h00;
		r_chr[13'h17f6] = 8'h00;
		r_chr[13'h17f7] = 8'h00;
		r_chr[13'h17f8] = 8'h00;
		r_chr[13'h17f9] = 8'h00;
		r_chr[13'h17fa] = 8'h00;
		r_chr[13'h17fb] = 8'h00;
		r_chr[13'h17fc] = 8'h00;
		r_chr[13'h17fd] = 8'h00;
		r_chr[13'h17fe] = 8'h00;
		r_chr[13'h17ff] = 8'h00;
		r_chr[13'h1800] = 8'h00;
		r_chr[13'h1801] = 8'h00;
		r_chr[13'h1802] = 8'h00;
		r_chr[13'h1803] = 8'h00;
		r_chr[13'h1804] = 8'h00;
		r_chr[13'h1805] = 8'h00;
		r_chr[13'h1806] = 8'h00;
		r_chr[13'h1807] = 8'h00;
		r_chr[13'h1808] = 8'h00;
		r_chr[13'h1809] = 8'h00;
		r_chr[13'h180a] = 8'h00;
		r_chr[13'h180b] = 8'h00;
		r_chr[13'h180c] = 8'h00;
		r_chr[13'h180d] = 8'h00;
		r_chr[13'h180e] = 8'h00;
		r_chr[13'h180f] = 8'h00;
		r_chr[13'h1810] = 8'h00;
		r_chr[13'h1811] = 8'h00;
		r_chr[13'h1812] = 8'h00;
		r_chr[13'h1813] = 8'h00;
		r_chr[13'h1814] = 8'h00;
		r_chr[13'h1815] = 8'h00;
		r_chr[13'h1816] = 8'h00;
		r_chr[13'h1817] = 8'h00;
		r_chr[13'h1818] = 8'h00;
		r_chr[13'h1819] = 8'h00;
		r_chr[13'h181a] = 8'h00;
		r_chr[13'h181b] = 8'h00;
		r_chr[13'h181c] = 8'h00;
		r_chr[13'h181d] = 8'h00;
		r_chr[13'h181e] = 8'h00;
		r_chr[13'h181f] = 8'h00;
		r_chr[13'h1820] = 8'h00;
		r_chr[13'h1821] = 8'h00;
		r_chr[13'h1822] = 8'h00;
		r_chr[13'h1823] = 8'h00;
		r_chr[13'h1824] = 8'h00;
		r_chr[13'h1825] = 8'h00;
		r_chr[13'h1826] = 8'h00;
		r_chr[13'h1827] = 8'h00;
		r_chr[13'h1828] = 8'h00;
		r_chr[13'h1829] = 8'h00;
		r_chr[13'h182a] = 8'h00;
		r_chr[13'h182b] = 8'h00;
		r_chr[13'h182c] = 8'h00;
		r_chr[13'h182d] = 8'h00;
		r_chr[13'h182e] = 8'h00;
		r_chr[13'h182f] = 8'h00;
		r_chr[13'h1830] = 8'h00;
		r_chr[13'h1831] = 8'h00;
		r_chr[13'h1832] = 8'h00;
		r_chr[13'h1833] = 8'h00;
		r_chr[13'h1834] = 8'h00;
		r_chr[13'h1835] = 8'h00;
		r_chr[13'h1836] = 8'h00;
		r_chr[13'h1837] = 8'h00;
		r_chr[13'h1838] = 8'h00;
		r_chr[13'h1839] = 8'h00;
		r_chr[13'h183a] = 8'h00;
		r_chr[13'h183b] = 8'h00;
		r_chr[13'h183c] = 8'h00;
		r_chr[13'h183d] = 8'h00;
		r_chr[13'h183e] = 8'h00;
		r_chr[13'h183f] = 8'h00;
		r_chr[13'h1840] = 8'h00;
		r_chr[13'h1841] = 8'h00;
		r_chr[13'h1842] = 8'h00;
		r_chr[13'h1843] = 8'h00;
		r_chr[13'h1844] = 8'h00;
		r_chr[13'h1845] = 8'h00;
		r_chr[13'h1846] = 8'h00;
		r_chr[13'h1847] = 8'h00;
		r_chr[13'h1848] = 8'h00;
		r_chr[13'h1849] = 8'h00;
		r_chr[13'h184a] = 8'h00;
		r_chr[13'h184b] = 8'h00;
		r_chr[13'h184c] = 8'h00;
		r_chr[13'h184d] = 8'h00;
		r_chr[13'h184e] = 8'h00;
		r_chr[13'h184f] = 8'h00;
		r_chr[13'h1850] = 8'h00;
		r_chr[13'h1851] = 8'h00;
		r_chr[13'h1852] = 8'h00;
		r_chr[13'h1853] = 8'h00;
		r_chr[13'h1854] = 8'h00;
		r_chr[13'h1855] = 8'h00;
		r_chr[13'h1856] = 8'h00;
		r_chr[13'h1857] = 8'h00;
		r_chr[13'h1858] = 8'h00;
		r_chr[13'h1859] = 8'h00;
		r_chr[13'h185a] = 8'h00;
		r_chr[13'h185b] = 8'h00;
		r_chr[13'h185c] = 8'h00;
		r_chr[13'h185d] = 8'h00;
		r_chr[13'h185e] = 8'h00;
		r_chr[13'h185f] = 8'h00;
		r_chr[13'h1860] = 8'h00;
		r_chr[13'h1861] = 8'h00;
		r_chr[13'h1862] = 8'h00;
		r_chr[13'h1863] = 8'h00;
		r_chr[13'h1864] = 8'h00;
		r_chr[13'h1865] = 8'h00;
		r_chr[13'h1866] = 8'h00;
		r_chr[13'h1867] = 8'h00;
		r_chr[13'h1868] = 8'h00;
		r_chr[13'h1869] = 8'h00;
		r_chr[13'h186a] = 8'h00;
		r_chr[13'h186b] = 8'h00;
		r_chr[13'h186c] = 8'h00;
		r_chr[13'h186d] = 8'h00;
		r_chr[13'h186e] = 8'h00;
		r_chr[13'h186f] = 8'h00;
		r_chr[13'h1870] = 8'h00;
		r_chr[13'h1871] = 8'h00;
		r_chr[13'h1872] = 8'h00;
		r_chr[13'h1873] = 8'h00;
		r_chr[13'h1874] = 8'h00;
		r_chr[13'h1875] = 8'h00;
		r_chr[13'h1876] = 8'h00;
		r_chr[13'h1877] = 8'h00;
		r_chr[13'h1878] = 8'h00;
		r_chr[13'h1879] = 8'h00;
		r_chr[13'h187a] = 8'h00;
		r_chr[13'h187b] = 8'h00;
		r_chr[13'h187c] = 8'h00;
		r_chr[13'h187d] = 8'h00;
		r_chr[13'h187e] = 8'h00;
		r_chr[13'h187f] = 8'h00;
		r_chr[13'h1880] = 8'h00;
		r_chr[13'h1881] = 8'h00;
		r_chr[13'h1882] = 8'h00;
		r_chr[13'h1883] = 8'h00;
		r_chr[13'h1884] = 8'h00;
		r_chr[13'h1885] = 8'h00;
		r_chr[13'h1886] = 8'h00;
		r_chr[13'h1887] = 8'h00;
		r_chr[13'h1888] = 8'h00;
		r_chr[13'h1889] = 8'h00;
		r_chr[13'h188a] = 8'h00;
		r_chr[13'h188b] = 8'h00;
		r_chr[13'h188c] = 8'h00;
		r_chr[13'h188d] = 8'h00;
		r_chr[13'h188e] = 8'h00;
		r_chr[13'h188f] = 8'h00;
		r_chr[13'h1890] = 8'h00;
		r_chr[13'h1891] = 8'h00;
		r_chr[13'h1892] = 8'h00;
		r_chr[13'h1893] = 8'h00;
		r_chr[13'h1894] = 8'h00;
		r_chr[13'h1895] = 8'h00;
		r_chr[13'h1896] = 8'h00;
		r_chr[13'h1897] = 8'h00;
		r_chr[13'h1898] = 8'h00;
		r_chr[13'h1899] = 8'h00;
		r_chr[13'h189a] = 8'h00;
		r_chr[13'h189b] = 8'h00;
		r_chr[13'h189c] = 8'h00;
		r_chr[13'h189d] = 8'h00;
		r_chr[13'h189e] = 8'h00;
		r_chr[13'h189f] = 8'h00;
		r_chr[13'h18a0] = 8'h00;
		r_chr[13'h18a1] = 8'h00;
		r_chr[13'h18a2] = 8'h00;
		r_chr[13'h18a3] = 8'h00;
		r_chr[13'h18a4] = 8'h00;
		r_chr[13'h18a5] = 8'h00;
		r_chr[13'h18a6] = 8'h00;
		r_chr[13'h18a7] = 8'h00;
		r_chr[13'h18a8] = 8'h00;
		r_chr[13'h18a9] = 8'h00;
		r_chr[13'h18aa] = 8'h00;
		r_chr[13'h18ab] = 8'h00;
		r_chr[13'h18ac] = 8'h00;
		r_chr[13'h18ad] = 8'h00;
		r_chr[13'h18ae] = 8'h00;
		r_chr[13'h18af] = 8'h00;
		r_chr[13'h18b0] = 8'h00;
		r_chr[13'h18b1] = 8'h00;
		r_chr[13'h18b2] = 8'h00;
		r_chr[13'h18b3] = 8'h00;
		r_chr[13'h18b4] = 8'h00;
		r_chr[13'h18b5] = 8'h00;
		r_chr[13'h18b6] = 8'h00;
		r_chr[13'h18b7] = 8'h00;
		r_chr[13'h18b8] = 8'h00;
		r_chr[13'h18b9] = 8'h00;
		r_chr[13'h18ba] = 8'h00;
		r_chr[13'h18bb] = 8'h00;
		r_chr[13'h18bc] = 8'h00;
		r_chr[13'h18bd] = 8'h00;
		r_chr[13'h18be] = 8'h00;
		r_chr[13'h18bf] = 8'h00;
		r_chr[13'h18c0] = 8'h00;
		r_chr[13'h18c1] = 8'h00;
		r_chr[13'h18c2] = 8'h00;
		r_chr[13'h18c3] = 8'h00;
		r_chr[13'h18c4] = 8'h00;
		r_chr[13'h18c5] = 8'h00;
		r_chr[13'h18c6] = 8'h00;
		r_chr[13'h18c7] = 8'h00;
		r_chr[13'h18c8] = 8'h00;
		r_chr[13'h18c9] = 8'h00;
		r_chr[13'h18ca] = 8'h00;
		r_chr[13'h18cb] = 8'h00;
		r_chr[13'h18cc] = 8'h00;
		r_chr[13'h18cd] = 8'h00;
		r_chr[13'h18ce] = 8'h00;
		r_chr[13'h18cf] = 8'h00;
		r_chr[13'h18d0] = 8'h00;
		r_chr[13'h18d1] = 8'h00;
		r_chr[13'h18d2] = 8'h00;
		r_chr[13'h18d3] = 8'h00;
		r_chr[13'h18d4] = 8'h00;
		r_chr[13'h18d5] = 8'h00;
		r_chr[13'h18d6] = 8'h00;
		r_chr[13'h18d7] = 8'h00;
		r_chr[13'h18d8] = 8'h00;
		r_chr[13'h18d9] = 8'h00;
		r_chr[13'h18da] = 8'h00;
		r_chr[13'h18db] = 8'h00;
		r_chr[13'h18dc] = 8'h00;
		r_chr[13'h18dd] = 8'h00;
		r_chr[13'h18de] = 8'h00;
		r_chr[13'h18df] = 8'h00;
		r_chr[13'h18e0] = 8'h00;
		r_chr[13'h18e1] = 8'h00;
		r_chr[13'h18e2] = 8'h00;
		r_chr[13'h18e3] = 8'h00;
		r_chr[13'h18e4] = 8'h00;
		r_chr[13'h18e5] = 8'h00;
		r_chr[13'h18e6] = 8'h00;
		r_chr[13'h18e7] = 8'h00;
		r_chr[13'h18e8] = 8'h00;
		r_chr[13'h18e9] = 8'h00;
		r_chr[13'h18ea] = 8'h00;
		r_chr[13'h18eb] = 8'h00;
		r_chr[13'h18ec] = 8'h00;
		r_chr[13'h18ed] = 8'h00;
		r_chr[13'h18ee] = 8'h00;
		r_chr[13'h18ef] = 8'h00;
		r_chr[13'h18f0] = 8'h00;
		r_chr[13'h18f1] = 8'h00;
		r_chr[13'h18f2] = 8'h00;
		r_chr[13'h18f3] = 8'h00;
		r_chr[13'h18f4] = 8'h00;
		r_chr[13'h18f5] = 8'h00;
		r_chr[13'h18f6] = 8'h00;
		r_chr[13'h18f7] = 8'h00;
		r_chr[13'h18f8] = 8'h00;
		r_chr[13'h18f9] = 8'h00;
		r_chr[13'h18fa] = 8'h00;
		r_chr[13'h18fb] = 8'h00;
		r_chr[13'h18fc] = 8'h00;
		r_chr[13'h18fd] = 8'h00;
		r_chr[13'h18fe] = 8'h00;
		r_chr[13'h18ff] = 8'h00;
		r_chr[13'h1900] = 8'h00;
		r_chr[13'h1901] = 8'h00;
		r_chr[13'h1902] = 8'h00;
		r_chr[13'h1903] = 8'h00;
		r_chr[13'h1904] = 8'h00;
		r_chr[13'h1905] = 8'h00;
		r_chr[13'h1906] = 8'h00;
		r_chr[13'h1907] = 8'h00;
		r_chr[13'h1908] = 8'h00;
		r_chr[13'h1909] = 8'h00;
		r_chr[13'h190a] = 8'h00;
		r_chr[13'h190b] = 8'h00;
		r_chr[13'h190c] = 8'h00;
		r_chr[13'h190d] = 8'h00;
		r_chr[13'h190e] = 8'h00;
		r_chr[13'h190f] = 8'h00;
		r_chr[13'h1910] = 8'h00;
		r_chr[13'h1911] = 8'h00;
		r_chr[13'h1912] = 8'h00;
		r_chr[13'h1913] = 8'h00;
		r_chr[13'h1914] = 8'h00;
		r_chr[13'h1915] = 8'h00;
		r_chr[13'h1916] = 8'h00;
		r_chr[13'h1917] = 8'h00;
		r_chr[13'h1918] = 8'h00;
		r_chr[13'h1919] = 8'h00;
		r_chr[13'h191a] = 8'h00;
		r_chr[13'h191b] = 8'h00;
		r_chr[13'h191c] = 8'h00;
		r_chr[13'h191d] = 8'h00;
		r_chr[13'h191e] = 8'h00;
		r_chr[13'h191f] = 8'h00;
		r_chr[13'h1920] = 8'h00;
		r_chr[13'h1921] = 8'h00;
		r_chr[13'h1922] = 8'h00;
		r_chr[13'h1923] = 8'h00;
		r_chr[13'h1924] = 8'h00;
		r_chr[13'h1925] = 8'h00;
		r_chr[13'h1926] = 8'h00;
		r_chr[13'h1927] = 8'h00;
		r_chr[13'h1928] = 8'h00;
		r_chr[13'h1929] = 8'h00;
		r_chr[13'h192a] = 8'h00;
		r_chr[13'h192b] = 8'h00;
		r_chr[13'h192c] = 8'h00;
		r_chr[13'h192d] = 8'h00;
		r_chr[13'h192e] = 8'h00;
		r_chr[13'h192f] = 8'h00;
		r_chr[13'h1930] = 8'h00;
		r_chr[13'h1931] = 8'h00;
		r_chr[13'h1932] = 8'h00;
		r_chr[13'h1933] = 8'h00;
		r_chr[13'h1934] = 8'h00;
		r_chr[13'h1935] = 8'h00;
		r_chr[13'h1936] = 8'h00;
		r_chr[13'h1937] = 8'h00;
		r_chr[13'h1938] = 8'h00;
		r_chr[13'h1939] = 8'h00;
		r_chr[13'h193a] = 8'h00;
		r_chr[13'h193b] = 8'h00;
		r_chr[13'h193c] = 8'h00;
		r_chr[13'h193d] = 8'h00;
		r_chr[13'h193e] = 8'h00;
		r_chr[13'h193f] = 8'h00;
		r_chr[13'h1940] = 8'h00;
		r_chr[13'h1941] = 8'h00;
		r_chr[13'h1942] = 8'h00;
		r_chr[13'h1943] = 8'h00;
		r_chr[13'h1944] = 8'h00;
		r_chr[13'h1945] = 8'h00;
		r_chr[13'h1946] = 8'h00;
		r_chr[13'h1947] = 8'h00;
		r_chr[13'h1948] = 8'h00;
		r_chr[13'h1949] = 8'h00;
		r_chr[13'h194a] = 8'h00;
		r_chr[13'h194b] = 8'h00;
		r_chr[13'h194c] = 8'h00;
		r_chr[13'h194d] = 8'h00;
		r_chr[13'h194e] = 8'h00;
		r_chr[13'h194f] = 8'h00;
		r_chr[13'h1950] = 8'h00;
		r_chr[13'h1951] = 8'h00;
		r_chr[13'h1952] = 8'h00;
		r_chr[13'h1953] = 8'h00;
		r_chr[13'h1954] = 8'h00;
		r_chr[13'h1955] = 8'h00;
		r_chr[13'h1956] = 8'h00;
		r_chr[13'h1957] = 8'h00;
		r_chr[13'h1958] = 8'h00;
		r_chr[13'h1959] = 8'h00;
		r_chr[13'h195a] = 8'h00;
		r_chr[13'h195b] = 8'h00;
		r_chr[13'h195c] = 8'h00;
		r_chr[13'h195d] = 8'h00;
		r_chr[13'h195e] = 8'h00;
		r_chr[13'h195f] = 8'h00;
		r_chr[13'h1960] = 8'h00;
		r_chr[13'h1961] = 8'h00;
		r_chr[13'h1962] = 8'h00;
		r_chr[13'h1963] = 8'h00;
		r_chr[13'h1964] = 8'h00;
		r_chr[13'h1965] = 8'h00;
		r_chr[13'h1966] = 8'h00;
		r_chr[13'h1967] = 8'h00;
		r_chr[13'h1968] = 8'h00;
		r_chr[13'h1969] = 8'h00;
		r_chr[13'h196a] = 8'h00;
		r_chr[13'h196b] = 8'h00;
		r_chr[13'h196c] = 8'h00;
		r_chr[13'h196d] = 8'h00;
		r_chr[13'h196e] = 8'h00;
		r_chr[13'h196f] = 8'h00;
		r_chr[13'h1970] = 8'h00;
		r_chr[13'h1971] = 8'h00;
		r_chr[13'h1972] = 8'h00;
		r_chr[13'h1973] = 8'h00;
		r_chr[13'h1974] = 8'h00;
		r_chr[13'h1975] = 8'h00;
		r_chr[13'h1976] = 8'h00;
		r_chr[13'h1977] = 8'h00;
		r_chr[13'h1978] = 8'h00;
		r_chr[13'h1979] = 8'h00;
		r_chr[13'h197a] = 8'h00;
		r_chr[13'h197b] = 8'h00;
		r_chr[13'h197c] = 8'h00;
		r_chr[13'h197d] = 8'h00;
		r_chr[13'h197e] = 8'h00;
		r_chr[13'h197f] = 8'h00;
		r_chr[13'h1980] = 8'h00;
		r_chr[13'h1981] = 8'h00;
		r_chr[13'h1982] = 8'h00;
		r_chr[13'h1983] = 8'h00;
		r_chr[13'h1984] = 8'h00;
		r_chr[13'h1985] = 8'h00;
		r_chr[13'h1986] = 8'h00;
		r_chr[13'h1987] = 8'h00;
		r_chr[13'h1988] = 8'h00;
		r_chr[13'h1989] = 8'h00;
		r_chr[13'h198a] = 8'h00;
		r_chr[13'h198b] = 8'h00;
		r_chr[13'h198c] = 8'h00;
		r_chr[13'h198d] = 8'h00;
		r_chr[13'h198e] = 8'h00;
		r_chr[13'h198f] = 8'h00;
		r_chr[13'h1990] = 8'h00;
		r_chr[13'h1991] = 8'h00;
		r_chr[13'h1992] = 8'h00;
		r_chr[13'h1993] = 8'h00;
		r_chr[13'h1994] = 8'h00;
		r_chr[13'h1995] = 8'h00;
		r_chr[13'h1996] = 8'h00;
		r_chr[13'h1997] = 8'h00;
		r_chr[13'h1998] = 8'h00;
		r_chr[13'h1999] = 8'h00;
		r_chr[13'h199a] = 8'h00;
		r_chr[13'h199b] = 8'h00;
		r_chr[13'h199c] = 8'h00;
		r_chr[13'h199d] = 8'h00;
		r_chr[13'h199e] = 8'h00;
		r_chr[13'h199f] = 8'h00;
		r_chr[13'h19a0] = 8'h00;
		r_chr[13'h19a1] = 8'h00;
		r_chr[13'h19a2] = 8'h00;
		r_chr[13'h19a3] = 8'h00;
		r_chr[13'h19a4] = 8'h00;
		r_chr[13'h19a5] = 8'h00;
		r_chr[13'h19a6] = 8'h00;
		r_chr[13'h19a7] = 8'h00;
		r_chr[13'h19a8] = 8'h00;
		r_chr[13'h19a9] = 8'h00;
		r_chr[13'h19aa] = 8'h00;
		r_chr[13'h19ab] = 8'h00;
		r_chr[13'h19ac] = 8'h00;
		r_chr[13'h19ad] = 8'h00;
		r_chr[13'h19ae] = 8'h00;
		r_chr[13'h19af] = 8'h00;
		r_chr[13'h19b0] = 8'h00;
		r_chr[13'h19b1] = 8'h00;
		r_chr[13'h19b2] = 8'h00;
		r_chr[13'h19b3] = 8'h00;
		r_chr[13'h19b4] = 8'h00;
		r_chr[13'h19b5] = 8'h00;
		r_chr[13'h19b6] = 8'h00;
		r_chr[13'h19b7] = 8'h00;
		r_chr[13'h19b8] = 8'h00;
		r_chr[13'h19b9] = 8'h00;
		r_chr[13'h19ba] = 8'h00;
		r_chr[13'h19bb] = 8'h00;
		r_chr[13'h19bc] = 8'h00;
		r_chr[13'h19bd] = 8'h00;
		r_chr[13'h19be] = 8'h00;
		r_chr[13'h19bf] = 8'h00;
		r_chr[13'h19c0] = 8'h00;
		r_chr[13'h19c1] = 8'h00;
		r_chr[13'h19c2] = 8'h00;
		r_chr[13'h19c3] = 8'h00;
		r_chr[13'h19c4] = 8'h00;
		r_chr[13'h19c5] = 8'h00;
		r_chr[13'h19c6] = 8'h00;
		r_chr[13'h19c7] = 8'h00;
		r_chr[13'h19c8] = 8'h00;
		r_chr[13'h19c9] = 8'h00;
		r_chr[13'h19ca] = 8'h00;
		r_chr[13'h19cb] = 8'h00;
		r_chr[13'h19cc] = 8'h00;
		r_chr[13'h19cd] = 8'h00;
		r_chr[13'h19ce] = 8'h00;
		r_chr[13'h19cf] = 8'h00;
		r_chr[13'h19d0] = 8'h00;
		r_chr[13'h19d1] = 8'h00;
		r_chr[13'h19d2] = 8'h00;
		r_chr[13'h19d3] = 8'h00;
		r_chr[13'h19d4] = 8'h00;
		r_chr[13'h19d5] = 8'h00;
		r_chr[13'h19d6] = 8'h00;
		r_chr[13'h19d7] = 8'h00;
		r_chr[13'h19d8] = 8'h00;
		r_chr[13'h19d9] = 8'h00;
		r_chr[13'h19da] = 8'h00;
		r_chr[13'h19db] = 8'h00;
		r_chr[13'h19dc] = 8'h00;
		r_chr[13'h19dd] = 8'h00;
		r_chr[13'h19de] = 8'h00;
		r_chr[13'h19df] = 8'h00;
		r_chr[13'h19e0] = 8'h00;
		r_chr[13'h19e1] = 8'h00;
		r_chr[13'h19e2] = 8'h00;
		r_chr[13'h19e3] = 8'h00;
		r_chr[13'h19e4] = 8'h00;
		r_chr[13'h19e5] = 8'h00;
		r_chr[13'h19e6] = 8'h00;
		r_chr[13'h19e7] = 8'h00;
		r_chr[13'h19e8] = 8'h00;
		r_chr[13'h19e9] = 8'h00;
		r_chr[13'h19ea] = 8'h00;
		r_chr[13'h19eb] = 8'h00;
		r_chr[13'h19ec] = 8'h00;
		r_chr[13'h19ed] = 8'h00;
		r_chr[13'h19ee] = 8'h00;
		r_chr[13'h19ef] = 8'h00;
		r_chr[13'h19f0] = 8'h00;
		r_chr[13'h19f1] = 8'h00;
		r_chr[13'h19f2] = 8'h00;
		r_chr[13'h19f3] = 8'h00;
		r_chr[13'h19f4] = 8'h00;
		r_chr[13'h19f5] = 8'h00;
		r_chr[13'h19f6] = 8'h00;
		r_chr[13'h19f7] = 8'h00;
		r_chr[13'h19f8] = 8'h00;
		r_chr[13'h19f9] = 8'h00;
		r_chr[13'h19fa] = 8'h00;
		r_chr[13'h19fb] = 8'h00;
		r_chr[13'h19fc] = 8'h00;
		r_chr[13'h19fd] = 8'h00;
		r_chr[13'h19fe] = 8'h00;
		r_chr[13'h19ff] = 8'h00;
		r_chr[13'h1a00] = 8'h00;
		r_chr[13'h1a01] = 8'h00;
		r_chr[13'h1a02] = 8'h00;
		r_chr[13'h1a03] = 8'h00;
		r_chr[13'h1a04] = 8'h00;
		r_chr[13'h1a05] = 8'h00;
		r_chr[13'h1a06] = 8'h00;
		r_chr[13'h1a07] = 8'h00;
		r_chr[13'h1a08] = 8'h00;
		r_chr[13'h1a09] = 8'h00;
		r_chr[13'h1a0a] = 8'h00;
		r_chr[13'h1a0b] = 8'h00;
		r_chr[13'h1a0c] = 8'h00;
		r_chr[13'h1a0d] = 8'h00;
		r_chr[13'h1a0e] = 8'h00;
		r_chr[13'h1a0f] = 8'h00;
		r_chr[13'h1a10] = 8'h00;
		r_chr[13'h1a11] = 8'h00;
		r_chr[13'h1a12] = 8'h00;
		r_chr[13'h1a13] = 8'h00;
		r_chr[13'h1a14] = 8'h00;
		r_chr[13'h1a15] = 8'h00;
		r_chr[13'h1a16] = 8'h00;
		r_chr[13'h1a17] = 8'h00;
		r_chr[13'h1a18] = 8'h00;
		r_chr[13'h1a19] = 8'h00;
		r_chr[13'h1a1a] = 8'h00;
		r_chr[13'h1a1b] = 8'h00;
		r_chr[13'h1a1c] = 8'h00;
		r_chr[13'h1a1d] = 8'h00;
		r_chr[13'h1a1e] = 8'h00;
		r_chr[13'h1a1f] = 8'h00;
		r_chr[13'h1a20] = 8'h00;
		r_chr[13'h1a21] = 8'h00;
		r_chr[13'h1a22] = 8'h00;
		r_chr[13'h1a23] = 8'h00;
		r_chr[13'h1a24] = 8'h00;
		r_chr[13'h1a25] = 8'h00;
		r_chr[13'h1a26] = 8'h00;
		r_chr[13'h1a27] = 8'h00;
		r_chr[13'h1a28] = 8'h00;
		r_chr[13'h1a29] = 8'h00;
		r_chr[13'h1a2a] = 8'h00;
		r_chr[13'h1a2b] = 8'h00;
		r_chr[13'h1a2c] = 8'h00;
		r_chr[13'h1a2d] = 8'h00;
		r_chr[13'h1a2e] = 8'h00;
		r_chr[13'h1a2f] = 8'h00;
		r_chr[13'h1a30] = 8'h00;
		r_chr[13'h1a31] = 8'h00;
		r_chr[13'h1a32] = 8'h00;
		r_chr[13'h1a33] = 8'h00;
		r_chr[13'h1a34] = 8'h00;
		r_chr[13'h1a35] = 8'h00;
		r_chr[13'h1a36] = 8'h00;
		r_chr[13'h1a37] = 8'h00;
		r_chr[13'h1a38] = 8'h00;
		r_chr[13'h1a39] = 8'h00;
		r_chr[13'h1a3a] = 8'h00;
		r_chr[13'h1a3b] = 8'h00;
		r_chr[13'h1a3c] = 8'h00;
		r_chr[13'h1a3d] = 8'h00;
		r_chr[13'h1a3e] = 8'h00;
		r_chr[13'h1a3f] = 8'h00;
		r_chr[13'h1a40] = 8'h00;
		r_chr[13'h1a41] = 8'h00;
		r_chr[13'h1a42] = 8'h00;
		r_chr[13'h1a43] = 8'h00;
		r_chr[13'h1a44] = 8'h00;
		r_chr[13'h1a45] = 8'h00;
		r_chr[13'h1a46] = 8'h00;
		r_chr[13'h1a47] = 8'h00;
		r_chr[13'h1a48] = 8'h00;
		r_chr[13'h1a49] = 8'h00;
		r_chr[13'h1a4a] = 8'h00;
		r_chr[13'h1a4b] = 8'h00;
		r_chr[13'h1a4c] = 8'h00;
		r_chr[13'h1a4d] = 8'h00;
		r_chr[13'h1a4e] = 8'h00;
		r_chr[13'h1a4f] = 8'h00;
		r_chr[13'h1a50] = 8'h00;
		r_chr[13'h1a51] = 8'h00;
		r_chr[13'h1a52] = 8'h00;
		r_chr[13'h1a53] = 8'h00;
		r_chr[13'h1a54] = 8'h00;
		r_chr[13'h1a55] = 8'h00;
		r_chr[13'h1a56] = 8'h00;
		r_chr[13'h1a57] = 8'h00;
		r_chr[13'h1a58] = 8'h00;
		r_chr[13'h1a59] = 8'h00;
		r_chr[13'h1a5a] = 8'h00;
		r_chr[13'h1a5b] = 8'h00;
		r_chr[13'h1a5c] = 8'h00;
		r_chr[13'h1a5d] = 8'h00;
		r_chr[13'h1a5e] = 8'h00;
		r_chr[13'h1a5f] = 8'h00;
		r_chr[13'h1a60] = 8'h00;
		r_chr[13'h1a61] = 8'h00;
		r_chr[13'h1a62] = 8'h00;
		r_chr[13'h1a63] = 8'h00;
		r_chr[13'h1a64] = 8'h00;
		r_chr[13'h1a65] = 8'h00;
		r_chr[13'h1a66] = 8'h00;
		r_chr[13'h1a67] = 8'h00;
		r_chr[13'h1a68] = 8'h00;
		r_chr[13'h1a69] = 8'h00;
		r_chr[13'h1a6a] = 8'h00;
		r_chr[13'h1a6b] = 8'h00;
		r_chr[13'h1a6c] = 8'h00;
		r_chr[13'h1a6d] = 8'h00;
		r_chr[13'h1a6e] = 8'h00;
		r_chr[13'h1a6f] = 8'h00;
		r_chr[13'h1a70] = 8'h00;
		r_chr[13'h1a71] = 8'h00;
		r_chr[13'h1a72] = 8'h00;
		r_chr[13'h1a73] = 8'h00;
		r_chr[13'h1a74] = 8'h00;
		r_chr[13'h1a75] = 8'h00;
		r_chr[13'h1a76] = 8'h00;
		r_chr[13'h1a77] = 8'h00;
		r_chr[13'h1a78] = 8'h00;
		r_chr[13'h1a79] = 8'h00;
		r_chr[13'h1a7a] = 8'h00;
		r_chr[13'h1a7b] = 8'h00;
		r_chr[13'h1a7c] = 8'h00;
		r_chr[13'h1a7d] = 8'h00;
		r_chr[13'h1a7e] = 8'h00;
		r_chr[13'h1a7f] = 8'h00;
		r_chr[13'h1a80] = 8'h00;
		r_chr[13'h1a81] = 8'h00;
		r_chr[13'h1a82] = 8'h00;
		r_chr[13'h1a83] = 8'h00;
		r_chr[13'h1a84] = 8'h00;
		r_chr[13'h1a85] = 8'h00;
		r_chr[13'h1a86] = 8'h00;
		r_chr[13'h1a87] = 8'h00;
		r_chr[13'h1a88] = 8'h00;
		r_chr[13'h1a89] = 8'h00;
		r_chr[13'h1a8a] = 8'h00;
		r_chr[13'h1a8b] = 8'h00;
		r_chr[13'h1a8c] = 8'h00;
		r_chr[13'h1a8d] = 8'h00;
		r_chr[13'h1a8e] = 8'h00;
		r_chr[13'h1a8f] = 8'h00;
		r_chr[13'h1a90] = 8'h00;
		r_chr[13'h1a91] = 8'h00;
		r_chr[13'h1a92] = 8'h00;
		r_chr[13'h1a93] = 8'h00;
		r_chr[13'h1a94] = 8'h00;
		r_chr[13'h1a95] = 8'h00;
		r_chr[13'h1a96] = 8'h00;
		r_chr[13'h1a97] = 8'h00;
		r_chr[13'h1a98] = 8'h00;
		r_chr[13'h1a99] = 8'h00;
		r_chr[13'h1a9a] = 8'h00;
		r_chr[13'h1a9b] = 8'h00;
		r_chr[13'h1a9c] = 8'h00;
		r_chr[13'h1a9d] = 8'h00;
		r_chr[13'h1a9e] = 8'h00;
		r_chr[13'h1a9f] = 8'h00;
		r_chr[13'h1aa0] = 8'h00;
		r_chr[13'h1aa1] = 8'h00;
		r_chr[13'h1aa2] = 8'h00;
		r_chr[13'h1aa3] = 8'h00;
		r_chr[13'h1aa4] = 8'h00;
		r_chr[13'h1aa5] = 8'h00;
		r_chr[13'h1aa6] = 8'h00;
		r_chr[13'h1aa7] = 8'h00;
		r_chr[13'h1aa8] = 8'h00;
		r_chr[13'h1aa9] = 8'h00;
		r_chr[13'h1aaa] = 8'h00;
		r_chr[13'h1aab] = 8'h00;
		r_chr[13'h1aac] = 8'h00;
		r_chr[13'h1aad] = 8'h00;
		r_chr[13'h1aae] = 8'h00;
		r_chr[13'h1aaf] = 8'h00;
		r_chr[13'h1ab0] = 8'h00;
		r_chr[13'h1ab1] = 8'h00;
		r_chr[13'h1ab2] = 8'h00;
		r_chr[13'h1ab3] = 8'h00;
		r_chr[13'h1ab4] = 8'h00;
		r_chr[13'h1ab5] = 8'h00;
		r_chr[13'h1ab6] = 8'h00;
		r_chr[13'h1ab7] = 8'h00;
		r_chr[13'h1ab8] = 8'h00;
		r_chr[13'h1ab9] = 8'h00;
		r_chr[13'h1aba] = 8'h00;
		r_chr[13'h1abb] = 8'h00;
		r_chr[13'h1abc] = 8'h00;
		r_chr[13'h1abd] = 8'h00;
		r_chr[13'h1abe] = 8'h00;
		r_chr[13'h1abf] = 8'h00;
		r_chr[13'h1ac0] = 8'h00;
		r_chr[13'h1ac1] = 8'h00;
		r_chr[13'h1ac2] = 8'h00;
		r_chr[13'h1ac3] = 8'h00;
		r_chr[13'h1ac4] = 8'h00;
		r_chr[13'h1ac5] = 8'h00;
		r_chr[13'h1ac6] = 8'h00;
		r_chr[13'h1ac7] = 8'h00;
		r_chr[13'h1ac8] = 8'h00;
		r_chr[13'h1ac9] = 8'h00;
		r_chr[13'h1aca] = 8'h00;
		r_chr[13'h1acb] = 8'h00;
		r_chr[13'h1acc] = 8'h00;
		r_chr[13'h1acd] = 8'h00;
		r_chr[13'h1ace] = 8'h00;
		r_chr[13'h1acf] = 8'h00;
		r_chr[13'h1ad0] = 8'h00;
		r_chr[13'h1ad1] = 8'h00;
		r_chr[13'h1ad2] = 8'h00;
		r_chr[13'h1ad3] = 8'h00;
		r_chr[13'h1ad4] = 8'h00;
		r_chr[13'h1ad5] = 8'h00;
		r_chr[13'h1ad6] = 8'h00;
		r_chr[13'h1ad7] = 8'h00;
		r_chr[13'h1ad8] = 8'h00;
		r_chr[13'h1ad9] = 8'h00;
		r_chr[13'h1ada] = 8'h00;
		r_chr[13'h1adb] = 8'h00;
		r_chr[13'h1adc] = 8'h00;
		r_chr[13'h1add] = 8'h00;
		r_chr[13'h1ade] = 8'h00;
		r_chr[13'h1adf] = 8'h00;
		r_chr[13'h1ae0] = 8'h00;
		r_chr[13'h1ae1] = 8'h00;
		r_chr[13'h1ae2] = 8'h00;
		r_chr[13'h1ae3] = 8'h00;
		r_chr[13'h1ae4] = 8'h00;
		r_chr[13'h1ae5] = 8'h00;
		r_chr[13'h1ae6] = 8'h00;
		r_chr[13'h1ae7] = 8'h00;
		r_chr[13'h1ae8] = 8'h00;
		r_chr[13'h1ae9] = 8'h00;
		r_chr[13'h1aea] = 8'h00;
		r_chr[13'h1aeb] = 8'h00;
		r_chr[13'h1aec] = 8'h00;
		r_chr[13'h1aed] = 8'h00;
		r_chr[13'h1aee] = 8'h00;
		r_chr[13'h1aef] = 8'h00;
		r_chr[13'h1af0] = 8'h00;
		r_chr[13'h1af1] = 8'h00;
		r_chr[13'h1af2] = 8'h00;
		r_chr[13'h1af3] = 8'h00;
		r_chr[13'h1af4] = 8'h00;
		r_chr[13'h1af5] = 8'h00;
		r_chr[13'h1af6] = 8'h00;
		r_chr[13'h1af7] = 8'h00;
		r_chr[13'h1af8] = 8'h00;
		r_chr[13'h1af9] = 8'h00;
		r_chr[13'h1afa] = 8'h00;
		r_chr[13'h1afb] = 8'h00;
		r_chr[13'h1afc] = 8'h00;
		r_chr[13'h1afd] = 8'h00;
		r_chr[13'h1afe] = 8'h00;
		r_chr[13'h1aff] = 8'h00;
		r_chr[13'h1b00] = 8'h00;
		r_chr[13'h1b01] = 8'h00;
		r_chr[13'h1b02] = 8'h00;
		r_chr[13'h1b03] = 8'h00;
		r_chr[13'h1b04] = 8'h00;
		r_chr[13'h1b05] = 8'h00;
		r_chr[13'h1b06] = 8'h00;
		r_chr[13'h1b07] = 8'h00;
		r_chr[13'h1b08] = 8'h00;
		r_chr[13'h1b09] = 8'h00;
		r_chr[13'h1b0a] = 8'h00;
		r_chr[13'h1b0b] = 8'h00;
		r_chr[13'h1b0c] = 8'h00;
		r_chr[13'h1b0d] = 8'h00;
		r_chr[13'h1b0e] = 8'h00;
		r_chr[13'h1b0f] = 8'h00;
		r_chr[13'h1b10] = 8'h00;
		r_chr[13'h1b11] = 8'h00;
		r_chr[13'h1b12] = 8'h00;
		r_chr[13'h1b13] = 8'h00;
		r_chr[13'h1b14] = 8'h00;
		r_chr[13'h1b15] = 8'h00;
		r_chr[13'h1b16] = 8'h00;
		r_chr[13'h1b17] = 8'h00;
		r_chr[13'h1b18] = 8'h00;
		r_chr[13'h1b19] = 8'h00;
		r_chr[13'h1b1a] = 8'h00;
		r_chr[13'h1b1b] = 8'h00;
		r_chr[13'h1b1c] = 8'h00;
		r_chr[13'h1b1d] = 8'h00;
		r_chr[13'h1b1e] = 8'h00;
		r_chr[13'h1b1f] = 8'h00;
		r_chr[13'h1b20] = 8'h00;
		r_chr[13'h1b21] = 8'h00;
		r_chr[13'h1b22] = 8'h00;
		r_chr[13'h1b23] = 8'h00;
		r_chr[13'h1b24] = 8'h00;
		r_chr[13'h1b25] = 8'h00;
		r_chr[13'h1b26] = 8'h00;
		r_chr[13'h1b27] = 8'h00;
		r_chr[13'h1b28] = 8'h00;
		r_chr[13'h1b29] = 8'h00;
		r_chr[13'h1b2a] = 8'h00;
		r_chr[13'h1b2b] = 8'h00;
		r_chr[13'h1b2c] = 8'h00;
		r_chr[13'h1b2d] = 8'h00;
		r_chr[13'h1b2e] = 8'h00;
		r_chr[13'h1b2f] = 8'h00;
		r_chr[13'h1b30] = 8'h00;
		r_chr[13'h1b31] = 8'h00;
		r_chr[13'h1b32] = 8'h00;
		r_chr[13'h1b33] = 8'h00;
		r_chr[13'h1b34] = 8'h00;
		r_chr[13'h1b35] = 8'h00;
		r_chr[13'h1b36] = 8'h00;
		r_chr[13'h1b37] = 8'h00;
		r_chr[13'h1b38] = 8'h00;
		r_chr[13'h1b39] = 8'h00;
		r_chr[13'h1b3a] = 8'h00;
		r_chr[13'h1b3b] = 8'h00;
		r_chr[13'h1b3c] = 8'h00;
		r_chr[13'h1b3d] = 8'h00;
		r_chr[13'h1b3e] = 8'h00;
		r_chr[13'h1b3f] = 8'h00;
		r_chr[13'h1b40] = 8'h00;
		r_chr[13'h1b41] = 8'h00;
		r_chr[13'h1b42] = 8'h00;
		r_chr[13'h1b43] = 8'h00;
		r_chr[13'h1b44] = 8'h00;
		r_chr[13'h1b45] = 8'h00;
		r_chr[13'h1b46] = 8'h00;
		r_chr[13'h1b47] = 8'h00;
		r_chr[13'h1b48] = 8'h00;
		r_chr[13'h1b49] = 8'h00;
		r_chr[13'h1b4a] = 8'h00;
		r_chr[13'h1b4b] = 8'h00;
		r_chr[13'h1b4c] = 8'h00;
		r_chr[13'h1b4d] = 8'h00;
		r_chr[13'h1b4e] = 8'h00;
		r_chr[13'h1b4f] = 8'h00;
		r_chr[13'h1b50] = 8'h00;
		r_chr[13'h1b51] = 8'h00;
		r_chr[13'h1b52] = 8'h00;
		r_chr[13'h1b53] = 8'h00;
		r_chr[13'h1b54] = 8'h00;
		r_chr[13'h1b55] = 8'h00;
		r_chr[13'h1b56] = 8'h00;
		r_chr[13'h1b57] = 8'h00;
		r_chr[13'h1b58] = 8'h00;
		r_chr[13'h1b59] = 8'h00;
		r_chr[13'h1b5a] = 8'h00;
		r_chr[13'h1b5b] = 8'h00;
		r_chr[13'h1b5c] = 8'h00;
		r_chr[13'h1b5d] = 8'h00;
		r_chr[13'h1b5e] = 8'h00;
		r_chr[13'h1b5f] = 8'h00;
		r_chr[13'h1b60] = 8'h00;
		r_chr[13'h1b61] = 8'h00;
		r_chr[13'h1b62] = 8'h00;
		r_chr[13'h1b63] = 8'h00;
		r_chr[13'h1b64] = 8'h00;
		r_chr[13'h1b65] = 8'h00;
		r_chr[13'h1b66] = 8'h00;
		r_chr[13'h1b67] = 8'h00;
		r_chr[13'h1b68] = 8'h00;
		r_chr[13'h1b69] = 8'h00;
		r_chr[13'h1b6a] = 8'h00;
		r_chr[13'h1b6b] = 8'h00;
		r_chr[13'h1b6c] = 8'h00;
		r_chr[13'h1b6d] = 8'h00;
		r_chr[13'h1b6e] = 8'h00;
		r_chr[13'h1b6f] = 8'h00;
		r_chr[13'h1b70] = 8'h00;
		r_chr[13'h1b71] = 8'h00;
		r_chr[13'h1b72] = 8'h00;
		r_chr[13'h1b73] = 8'h00;
		r_chr[13'h1b74] = 8'h00;
		r_chr[13'h1b75] = 8'h00;
		r_chr[13'h1b76] = 8'h00;
		r_chr[13'h1b77] = 8'h00;
		r_chr[13'h1b78] = 8'h00;
		r_chr[13'h1b79] = 8'h00;
		r_chr[13'h1b7a] = 8'h00;
		r_chr[13'h1b7b] = 8'h00;
		r_chr[13'h1b7c] = 8'h00;
		r_chr[13'h1b7d] = 8'h00;
		r_chr[13'h1b7e] = 8'h00;
		r_chr[13'h1b7f] = 8'h00;
		r_chr[13'h1b80] = 8'h00;
		r_chr[13'h1b81] = 8'h00;
		r_chr[13'h1b82] = 8'h00;
		r_chr[13'h1b83] = 8'h00;
		r_chr[13'h1b84] = 8'h00;
		r_chr[13'h1b85] = 8'h00;
		r_chr[13'h1b86] = 8'h00;
		r_chr[13'h1b87] = 8'h00;
		r_chr[13'h1b88] = 8'h00;
		r_chr[13'h1b89] = 8'h00;
		r_chr[13'h1b8a] = 8'h00;
		r_chr[13'h1b8b] = 8'h00;
		r_chr[13'h1b8c] = 8'h00;
		r_chr[13'h1b8d] = 8'h00;
		r_chr[13'h1b8e] = 8'h00;
		r_chr[13'h1b8f] = 8'h00;
		r_chr[13'h1b90] = 8'h00;
		r_chr[13'h1b91] = 8'h00;
		r_chr[13'h1b92] = 8'h00;
		r_chr[13'h1b93] = 8'h00;
		r_chr[13'h1b94] = 8'h00;
		r_chr[13'h1b95] = 8'h00;
		r_chr[13'h1b96] = 8'h00;
		r_chr[13'h1b97] = 8'h00;
		r_chr[13'h1b98] = 8'h00;
		r_chr[13'h1b99] = 8'h00;
		r_chr[13'h1b9a] = 8'h00;
		r_chr[13'h1b9b] = 8'h00;
		r_chr[13'h1b9c] = 8'h00;
		r_chr[13'h1b9d] = 8'h00;
		r_chr[13'h1b9e] = 8'h00;
		r_chr[13'h1b9f] = 8'h00;
		r_chr[13'h1ba0] = 8'h00;
		r_chr[13'h1ba1] = 8'h00;
		r_chr[13'h1ba2] = 8'h00;
		r_chr[13'h1ba3] = 8'h00;
		r_chr[13'h1ba4] = 8'h00;
		r_chr[13'h1ba5] = 8'h00;
		r_chr[13'h1ba6] = 8'h00;
		r_chr[13'h1ba7] = 8'h00;
		r_chr[13'h1ba8] = 8'h00;
		r_chr[13'h1ba9] = 8'h00;
		r_chr[13'h1baa] = 8'h00;
		r_chr[13'h1bab] = 8'h00;
		r_chr[13'h1bac] = 8'h00;
		r_chr[13'h1bad] = 8'h00;
		r_chr[13'h1bae] = 8'h00;
		r_chr[13'h1baf] = 8'h00;
		r_chr[13'h1bb0] = 8'h00;
		r_chr[13'h1bb1] = 8'h00;
		r_chr[13'h1bb2] = 8'h00;
		r_chr[13'h1bb3] = 8'h00;
		r_chr[13'h1bb4] = 8'h00;
		r_chr[13'h1bb5] = 8'h00;
		r_chr[13'h1bb6] = 8'h00;
		r_chr[13'h1bb7] = 8'h00;
		r_chr[13'h1bb8] = 8'h00;
		r_chr[13'h1bb9] = 8'h00;
		r_chr[13'h1bba] = 8'h00;
		r_chr[13'h1bbb] = 8'h00;
		r_chr[13'h1bbc] = 8'h00;
		r_chr[13'h1bbd] = 8'h00;
		r_chr[13'h1bbe] = 8'h00;
		r_chr[13'h1bbf] = 8'h00;
		r_chr[13'h1bc0] = 8'h00;
		r_chr[13'h1bc1] = 8'h00;
		r_chr[13'h1bc2] = 8'h00;
		r_chr[13'h1bc3] = 8'h00;
		r_chr[13'h1bc4] = 8'h00;
		r_chr[13'h1bc5] = 8'h00;
		r_chr[13'h1bc6] = 8'h00;
		r_chr[13'h1bc7] = 8'h00;
		r_chr[13'h1bc8] = 8'h00;
		r_chr[13'h1bc9] = 8'h00;
		r_chr[13'h1bca] = 8'h00;
		r_chr[13'h1bcb] = 8'h00;
		r_chr[13'h1bcc] = 8'h00;
		r_chr[13'h1bcd] = 8'h00;
		r_chr[13'h1bce] = 8'h00;
		r_chr[13'h1bcf] = 8'h00;
		r_chr[13'h1bd0] = 8'h00;
		r_chr[13'h1bd1] = 8'h00;
		r_chr[13'h1bd2] = 8'h00;
		r_chr[13'h1bd3] = 8'h00;
		r_chr[13'h1bd4] = 8'h00;
		r_chr[13'h1bd5] = 8'h00;
		r_chr[13'h1bd6] = 8'h00;
		r_chr[13'h1bd7] = 8'h00;
		r_chr[13'h1bd8] = 8'h00;
		r_chr[13'h1bd9] = 8'h00;
		r_chr[13'h1bda] = 8'h00;
		r_chr[13'h1bdb] = 8'h00;
		r_chr[13'h1bdc] = 8'h00;
		r_chr[13'h1bdd] = 8'h00;
		r_chr[13'h1bde] = 8'h00;
		r_chr[13'h1bdf] = 8'h00;
		r_chr[13'h1be0] = 8'h00;
		r_chr[13'h1be1] = 8'h00;
		r_chr[13'h1be2] = 8'h00;
		r_chr[13'h1be3] = 8'h00;
		r_chr[13'h1be4] = 8'h00;
		r_chr[13'h1be5] = 8'h00;
		r_chr[13'h1be6] = 8'h00;
		r_chr[13'h1be7] = 8'h00;
		r_chr[13'h1be8] = 8'h00;
		r_chr[13'h1be9] = 8'h00;
		r_chr[13'h1bea] = 8'h00;
		r_chr[13'h1beb] = 8'h00;
		r_chr[13'h1bec] = 8'h00;
		r_chr[13'h1bed] = 8'h00;
		r_chr[13'h1bee] = 8'h00;
		r_chr[13'h1bef] = 8'h00;
		r_chr[13'h1bf0] = 8'h00;
		r_chr[13'h1bf1] = 8'h00;
		r_chr[13'h1bf2] = 8'h00;
		r_chr[13'h1bf3] = 8'h00;
		r_chr[13'h1bf4] = 8'h00;
		r_chr[13'h1bf5] = 8'h00;
		r_chr[13'h1bf6] = 8'h00;
		r_chr[13'h1bf7] = 8'h00;
		r_chr[13'h1bf8] = 8'h00;
		r_chr[13'h1bf9] = 8'h00;
		r_chr[13'h1bfa] = 8'h00;
		r_chr[13'h1bfb] = 8'h00;
		r_chr[13'h1bfc] = 8'h00;
		r_chr[13'h1bfd] = 8'h00;
		r_chr[13'h1bfe] = 8'h00;
		r_chr[13'h1bff] = 8'h00;
		r_chr[13'h1c00] = 8'h00;
		r_chr[13'h1c01] = 8'h00;
		r_chr[13'h1c02] = 8'h00;
		r_chr[13'h1c03] = 8'h00;
		r_chr[13'h1c04] = 8'h00;
		r_chr[13'h1c05] = 8'h00;
		r_chr[13'h1c06] = 8'h00;
		r_chr[13'h1c07] = 8'h00;
		r_chr[13'h1c08] = 8'h00;
		r_chr[13'h1c09] = 8'h00;
		r_chr[13'h1c0a] = 8'h00;
		r_chr[13'h1c0b] = 8'h00;
		r_chr[13'h1c0c] = 8'h00;
		r_chr[13'h1c0d] = 8'h00;
		r_chr[13'h1c0e] = 8'h00;
		r_chr[13'h1c0f] = 8'h00;
		r_chr[13'h1c10] = 8'h00;
		r_chr[13'h1c11] = 8'h00;
		r_chr[13'h1c12] = 8'h00;
		r_chr[13'h1c13] = 8'h00;
		r_chr[13'h1c14] = 8'h00;
		r_chr[13'h1c15] = 8'h00;
		r_chr[13'h1c16] = 8'h00;
		r_chr[13'h1c17] = 8'h00;
		r_chr[13'h1c18] = 8'h00;
		r_chr[13'h1c19] = 8'h00;
		r_chr[13'h1c1a] = 8'h00;
		r_chr[13'h1c1b] = 8'h00;
		r_chr[13'h1c1c] = 8'h00;
		r_chr[13'h1c1d] = 8'h00;
		r_chr[13'h1c1e] = 8'h00;
		r_chr[13'h1c1f] = 8'h00;
		r_chr[13'h1c20] = 8'h00;
		r_chr[13'h1c21] = 8'h00;
		r_chr[13'h1c22] = 8'h00;
		r_chr[13'h1c23] = 8'h00;
		r_chr[13'h1c24] = 8'h00;
		r_chr[13'h1c25] = 8'h00;
		r_chr[13'h1c26] = 8'h00;
		r_chr[13'h1c27] = 8'h00;
		r_chr[13'h1c28] = 8'h00;
		r_chr[13'h1c29] = 8'h00;
		r_chr[13'h1c2a] = 8'h00;
		r_chr[13'h1c2b] = 8'h00;
		r_chr[13'h1c2c] = 8'h00;
		r_chr[13'h1c2d] = 8'h00;
		r_chr[13'h1c2e] = 8'h00;
		r_chr[13'h1c2f] = 8'h00;
		r_chr[13'h1c30] = 8'h00;
		r_chr[13'h1c31] = 8'h00;
		r_chr[13'h1c32] = 8'h00;
		r_chr[13'h1c33] = 8'h00;
		r_chr[13'h1c34] = 8'h00;
		r_chr[13'h1c35] = 8'h00;
		r_chr[13'h1c36] = 8'h00;
		r_chr[13'h1c37] = 8'h00;
		r_chr[13'h1c38] = 8'h00;
		r_chr[13'h1c39] = 8'h00;
		r_chr[13'h1c3a] = 8'h00;
		r_chr[13'h1c3b] = 8'h00;
		r_chr[13'h1c3c] = 8'h00;
		r_chr[13'h1c3d] = 8'h00;
		r_chr[13'h1c3e] = 8'h00;
		r_chr[13'h1c3f] = 8'h00;
		r_chr[13'h1c40] = 8'h00;
		r_chr[13'h1c41] = 8'h00;
		r_chr[13'h1c42] = 8'h00;
		r_chr[13'h1c43] = 8'h00;
		r_chr[13'h1c44] = 8'h00;
		r_chr[13'h1c45] = 8'h00;
		r_chr[13'h1c46] = 8'h00;
		r_chr[13'h1c47] = 8'h00;
		r_chr[13'h1c48] = 8'h00;
		r_chr[13'h1c49] = 8'h00;
		r_chr[13'h1c4a] = 8'h00;
		r_chr[13'h1c4b] = 8'h00;
		r_chr[13'h1c4c] = 8'h00;
		r_chr[13'h1c4d] = 8'h00;
		r_chr[13'h1c4e] = 8'h00;
		r_chr[13'h1c4f] = 8'h00;
		r_chr[13'h1c50] = 8'h00;
		r_chr[13'h1c51] = 8'h00;
		r_chr[13'h1c52] = 8'h00;
		r_chr[13'h1c53] = 8'h00;
		r_chr[13'h1c54] = 8'h00;
		r_chr[13'h1c55] = 8'h00;
		r_chr[13'h1c56] = 8'h00;
		r_chr[13'h1c57] = 8'h00;
		r_chr[13'h1c58] = 8'h00;
		r_chr[13'h1c59] = 8'h00;
		r_chr[13'h1c5a] = 8'h00;
		r_chr[13'h1c5b] = 8'h00;
		r_chr[13'h1c5c] = 8'h00;
		r_chr[13'h1c5d] = 8'h00;
		r_chr[13'h1c5e] = 8'h00;
		r_chr[13'h1c5f] = 8'h00;
		r_chr[13'h1c60] = 8'h00;
		r_chr[13'h1c61] = 8'h00;
		r_chr[13'h1c62] = 8'h00;
		r_chr[13'h1c63] = 8'h00;
		r_chr[13'h1c64] = 8'h00;
		r_chr[13'h1c65] = 8'h00;
		r_chr[13'h1c66] = 8'h00;
		r_chr[13'h1c67] = 8'h00;
		r_chr[13'h1c68] = 8'h00;
		r_chr[13'h1c69] = 8'h00;
		r_chr[13'h1c6a] = 8'h00;
		r_chr[13'h1c6b] = 8'h00;
		r_chr[13'h1c6c] = 8'h00;
		r_chr[13'h1c6d] = 8'h00;
		r_chr[13'h1c6e] = 8'h00;
		r_chr[13'h1c6f] = 8'h00;
		r_chr[13'h1c70] = 8'h00;
		r_chr[13'h1c71] = 8'h00;
		r_chr[13'h1c72] = 8'h00;
		r_chr[13'h1c73] = 8'h00;
		r_chr[13'h1c74] = 8'h00;
		r_chr[13'h1c75] = 8'h00;
		r_chr[13'h1c76] = 8'h00;
		r_chr[13'h1c77] = 8'h00;
		r_chr[13'h1c78] = 8'h00;
		r_chr[13'h1c79] = 8'h00;
		r_chr[13'h1c7a] = 8'h00;
		r_chr[13'h1c7b] = 8'h00;
		r_chr[13'h1c7c] = 8'h00;
		r_chr[13'h1c7d] = 8'h00;
		r_chr[13'h1c7e] = 8'h00;
		r_chr[13'h1c7f] = 8'h00;
		r_chr[13'h1c80] = 8'h00;
		r_chr[13'h1c81] = 8'h00;
		r_chr[13'h1c82] = 8'h00;
		r_chr[13'h1c83] = 8'h00;
		r_chr[13'h1c84] = 8'h00;
		r_chr[13'h1c85] = 8'h00;
		r_chr[13'h1c86] = 8'h00;
		r_chr[13'h1c87] = 8'h00;
		r_chr[13'h1c88] = 8'h00;
		r_chr[13'h1c89] = 8'h00;
		r_chr[13'h1c8a] = 8'h00;
		r_chr[13'h1c8b] = 8'h00;
		r_chr[13'h1c8c] = 8'h00;
		r_chr[13'h1c8d] = 8'h00;
		r_chr[13'h1c8e] = 8'h00;
		r_chr[13'h1c8f] = 8'h00;
		r_chr[13'h1c90] = 8'h00;
		r_chr[13'h1c91] = 8'h00;
		r_chr[13'h1c92] = 8'h00;
		r_chr[13'h1c93] = 8'h00;
		r_chr[13'h1c94] = 8'h00;
		r_chr[13'h1c95] = 8'h00;
		r_chr[13'h1c96] = 8'h00;
		r_chr[13'h1c97] = 8'h00;
		r_chr[13'h1c98] = 8'h00;
		r_chr[13'h1c99] = 8'h00;
		r_chr[13'h1c9a] = 8'h00;
		r_chr[13'h1c9b] = 8'h00;
		r_chr[13'h1c9c] = 8'h00;
		r_chr[13'h1c9d] = 8'h00;
		r_chr[13'h1c9e] = 8'h00;
		r_chr[13'h1c9f] = 8'h00;
		r_chr[13'h1ca0] = 8'h00;
		r_chr[13'h1ca1] = 8'h00;
		r_chr[13'h1ca2] = 8'h00;
		r_chr[13'h1ca3] = 8'h00;
		r_chr[13'h1ca4] = 8'h00;
		r_chr[13'h1ca5] = 8'h00;
		r_chr[13'h1ca6] = 8'h00;
		r_chr[13'h1ca7] = 8'h00;
		r_chr[13'h1ca8] = 8'h00;
		r_chr[13'h1ca9] = 8'h00;
		r_chr[13'h1caa] = 8'h00;
		r_chr[13'h1cab] = 8'h00;
		r_chr[13'h1cac] = 8'h00;
		r_chr[13'h1cad] = 8'h00;
		r_chr[13'h1cae] = 8'h00;
		r_chr[13'h1caf] = 8'h00;
		r_chr[13'h1cb0] = 8'h00;
		r_chr[13'h1cb1] = 8'h00;
		r_chr[13'h1cb2] = 8'h00;
		r_chr[13'h1cb3] = 8'h00;
		r_chr[13'h1cb4] = 8'h00;
		r_chr[13'h1cb5] = 8'h00;
		r_chr[13'h1cb6] = 8'h00;
		r_chr[13'h1cb7] = 8'h00;
		r_chr[13'h1cb8] = 8'h00;
		r_chr[13'h1cb9] = 8'h00;
		r_chr[13'h1cba] = 8'h00;
		r_chr[13'h1cbb] = 8'h00;
		r_chr[13'h1cbc] = 8'h00;
		r_chr[13'h1cbd] = 8'h00;
		r_chr[13'h1cbe] = 8'h00;
		r_chr[13'h1cbf] = 8'h00;
		r_chr[13'h1cc0] = 8'h00;
		r_chr[13'h1cc1] = 8'h00;
		r_chr[13'h1cc2] = 8'h00;
		r_chr[13'h1cc3] = 8'h00;
		r_chr[13'h1cc4] = 8'h00;
		r_chr[13'h1cc5] = 8'h00;
		r_chr[13'h1cc6] = 8'h00;
		r_chr[13'h1cc7] = 8'h00;
		r_chr[13'h1cc8] = 8'h00;
		r_chr[13'h1cc9] = 8'h00;
		r_chr[13'h1cca] = 8'h00;
		r_chr[13'h1ccb] = 8'h00;
		r_chr[13'h1ccc] = 8'h00;
		r_chr[13'h1ccd] = 8'h00;
		r_chr[13'h1cce] = 8'h00;
		r_chr[13'h1ccf] = 8'h00;
		r_chr[13'h1cd0] = 8'h00;
		r_chr[13'h1cd1] = 8'h00;
		r_chr[13'h1cd2] = 8'h00;
		r_chr[13'h1cd3] = 8'h00;
		r_chr[13'h1cd4] = 8'h00;
		r_chr[13'h1cd5] = 8'h00;
		r_chr[13'h1cd6] = 8'h00;
		r_chr[13'h1cd7] = 8'h00;
		r_chr[13'h1cd8] = 8'h00;
		r_chr[13'h1cd9] = 8'h00;
		r_chr[13'h1cda] = 8'h00;
		r_chr[13'h1cdb] = 8'h00;
		r_chr[13'h1cdc] = 8'h00;
		r_chr[13'h1cdd] = 8'h00;
		r_chr[13'h1cde] = 8'h00;
		r_chr[13'h1cdf] = 8'h00;
		r_chr[13'h1ce0] = 8'h00;
		r_chr[13'h1ce1] = 8'h00;
		r_chr[13'h1ce2] = 8'h00;
		r_chr[13'h1ce3] = 8'h00;
		r_chr[13'h1ce4] = 8'h00;
		r_chr[13'h1ce5] = 8'h00;
		r_chr[13'h1ce6] = 8'h00;
		r_chr[13'h1ce7] = 8'h00;
		r_chr[13'h1ce8] = 8'h00;
		r_chr[13'h1ce9] = 8'h00;
		r_chr[13'h1cea] = 8'h00;
		r_chr[13'h1ceb] = 8'h00;
		r_chr[13'h1cec] = 8'h00;
		r_chr[13'h1ced] = 8'h00;
		r_chr[13'h1cee] = 8'h00;
		r_chr[13'h1cef] = 8'h00;
		r_chr[13'h1cf0] = 8'h00;
		r_chr[13'h1cf1] = 8'h00;
		r_chr[13'h1cf2] = 8'h00;
		r_chr[13'h1cf3] = 8'h00;
		r_chr[13'h1cf4] = 8'h00;
		r_chr[13'h1cf5] = 8'h00;
		r_chr[13'h1cf6] = 8'h00;
		r_chr[13'h1cf7] = 8'h00;
		r_chr[13'h1cf8] = 8'h00;
		r_chr[13'h1cf9] = 8'h00;
		r_chr[13'h1cfa] = 8'h00;
		r_chr[13'h1cfb] = 8'h00;
		r_chr[13'h1cfc] = 8'h00;
		r_chr[13'h1cfd] = 8'h00;
		r_chr[13'h1cfe] = 8'h00;
		r_chr[13'h1cff] = 8'h00;
		r_chr[13'h1d00] = 8'h00;
		r_chr[13'h1d01] = 8'h00;
		r_chr[13'h1d02] = 8'h00;
		r_chr[13'h1d03] = 8'h00;
		r_chr[13'h1d04] = 8'h00;
		r_chr[13'h1d05] = 8'h00;
		r_chr[13'h1d06] = 8'h00;
		r_chr[13'h1d07] = 8'h00;
		r_chr[13'h1d08] = 8'h00;
		r_chr[13'h1d09] = 8'h00;
		r_chr[13'h1d0a] = 8'h00;
		r_chr[13'h1d0b] = 8'h00;
		r_chr[13'h1d0c] = 8'h00;
		r_chr[13'h1d0d] = 8'h00;
		r_chr[13'h1d0e] = 8'h00;
		r_chr[13'h1d0f] = 8'h00;
		r_chr[13'h1d10] = 8'h00;
		r_chr[13'h1d11] = 8'h00;
		r_chr[13'h1d12] = 8'h00;
		r_chr[13'h1d13] = 8'h00;
		r_chr[13'h1d14] = 8'h00;
		r_chr[13'h1d15] = 8'h00;
		r_chr[13'h1d16] = 8'h00;
		r_chr[13'h1d17] = 8'h00;
		r_chr[13'h1d18] = 8'h00;
		r_chr[13'h1d19] = 8'h00;
		r_chr[13'h1d1a] = 8'h00;
		r_chr[13'h1d1b] = 8'h00;
		r_chr[13'h1d1c] = 8'h00;
		r_chr[13'h1d1d] = 8'h00;
		r_chr[13'h1d1e] = 8'h00;
		r_chr[13'h1d1f] = 8'h00;
		r_chr[13'h1d20] = 8'h00;
		r_chr[13'h1d21] = 8'h00;
		r_chr[13'h1d22] = 8'h00;
		r_chr[13'h1d23] = 8'h00;
		r_chr[13'h1d24] = 8'h00;
		r_chr[13'h1d25] = 8'h00;
		r_chr[13'h1d26] = 8'h00;
		r_chr[13'h1d27] = 8'h00;
		r_chr[13'h1d28] = 8'h00;
		r_chr[13'h1d29] = 8'h00;
		r_chr[13'h1d2a] = 8'h00;
		r_chr[13'h1d2b] = 8'h00;
		r_chr[13'h1d2c] = 8'h00;
		r_chr[13'h1d2d] = 8'h00;
		r_chr[13'h1d2e] = 8'h00;
		r_chr[13'h1d2f] = 8'h00;
		r_chr[13'h1d30] = 8'h00;
		r_chr[13'h1d31] = 8'h00;
		r_chr[13'h1d32] = 8'h00;
		r_chr[13'h1d33] = 8'h00;
		r_chr[13'h1d34] = 8'h00;
		r_chr[13'h1d35] = 8'h00;
		r_chr[13'h1d36] = 8'h00;
		r_chr[13'h1d37] = 8'h00;
		r_chr[13'h1d38] = 8'h00;
		r_chr[13'h1d39] = 8'h00;
		r_chr[13'h1d3a] = 8'h00;
		r_chr[13'h1d3b] = 8'h00;
		r_chr[13'h1d3c] = 8'h00;
		r_chr[13'h1d3d] = 8'h00;
		r_chr[13'h1d3e] = 8'h00;
		r_chr[13'h1d3f] = 8'h00;
		r_chr[13'h1d40] = 8'h00;
		r_chr[13'h1d41] = 8'h00;
		r_chr[13'h1d42] = 8'h00;
		r_chr[13'h1d43] = 8'h00;
		r_chr[13'h1d44] = 8'h00;
		r_chr[13'h1d45] = 8'h00;
		r_chr[13'h1d46] = 8'h00;
		r_chr[13'h1d47] = 8'h00;
		r_chr[13'h1d48] = 8'h00;
		r_chr[13'h1d49] = 8'h00;
		r_chr[13'h1d4a] = 8'h00;
		r_chr[13'h1d4b] = 8'h00;
		r_chr[13'h1d4c] = 8'h00;
		r_chr[13'h1d4d] = 8'h00;
		r_chr[13'h1d4e] = 8'h00;
		r_chr[13'h1d4f] = 8'h00;
		r_chr[13'h1d50] = 8'h00;
		r_chr[13'h1d51] = 8'h00;
		r_chr[13'h1d52] = 8'h00;
		r_chr[13'h1d53] = 8'h00;
		r_chr[13'h1d54] = 8'h00;
		r_chr[13'h1d55] = 8'h00;
		r_chr[13'h1d56] = 8'h00;
		r_chr[13'h1d57] = 8'h00;
		r_chr[13'h1d58] = 8'h00;
		r_chr[13'h1d59] = 8'h00;
		r_chr[13'h1d5a] = 8'h00;
		r_chr[13'h1d5b] = 8'h00;
		r_chr[13'h1d5c] = 8'h00;
		r_chr[13'h1d5d] = 8'h00;
		r_chr[13'h1d5e] = 8'h00;
		r_chr[13'h1d5f] = 8'h00;
		r_chr[13'h1d60] = 8'h00;
		r_chr[13'h1d61] = 8'h00;
		r_chr[13'h1d62] = 8'h00;
		r_chr[13'h1d63] = 8'h00;
		r_chr[13'h1d64] = 8'h00;
		r_chr[13'h1d65] = 8'h00;
		r_chr[13'h1d66] = 8'h00;
		r_chr[13'h1d67] = 8'h00;
		r_chr[13'h1d68] = 8'h00;
		r_chr[13'h1d69] = 8'h00;
		r_chr[13'h1d6a] = 8'h00;
		r_chr[13'h1d6b] = 8'h00;
		r_chr[13'h1d6c] = 8'h00;
		r_chr[13'h1d6d] = 8'h00;
		r_chr[13'h1d6e] = 8'h00;
		r_chr[13'h1d6f] = 8'h00;
		r_chr[13'h1d70] = 8'h00;
		r_chr[13'h1d71] = 8'h00;
		r_chr[13'h1d72] = 8'h00;
		r_chr[13'h1d73] = 8'h00;
		r_chr[13'h1d74] = 8'h00;
		r_chr[13'h1d75] = 8'h00;
		r_chr[13'h1d76] = 8'h00;
		r_chr[13'h1d77] = 8'h00;
		r_chr[13'h1d78] = 8'h00;
		r_chr[13'h1d79] = 8'h00;
		r_chr[13'h1d7a] = 8'h00;
		r_chr[13'h1d7b] = 8'h00;
		r_chr[13'h1d7c] = 8'h00;
		r_chr[13'h1d7d] = 8'h00;
		r_chr[13'h1d7e] = 8'h00;
		r_chr[13'h1d7f] = 8'h00;
		r_chr[13'h1d80] = 8'h00;
		r_chr[13'h1d81] = 8'h00;
		r_chr[13'h1d82] = 8'h00;
		r_chr[13'h1d83] = 8'h00;
		r_chr[13'h1d84] = 8'h00;
		r_chr[13'h1d85] = 8'h00;
		r_chr[13'h1d86] = 8'h00;
		r_chr[13'h1d87] = 8'h00;
		r_chr[13'h1d88] = 8'h00;
		r_chr[13'h1d89] = 8'h00;
		r_chr[13'h1d8a] = 8'h00;
		r_chr[13'h1d8b] = 8'h00;
		r_chr[13'h1d8c] = 8'h00;
		r_chr[13'h1d8d] = 8'h00;
		r_chr[13'h1d8e] = 8'h00;
		r_chr[13'h1d8f] = 8'h00;
		r_chr[13'h1d90] = 8'h00;
		r_chr[13'h1d91] = 8'h00;
		r_chr[13'h1d92] = 8'h00;
		r_chr[13'h1d93] = 8'h00;
		r_chr[13'h1d94] = 8'h00;
		r_chr[13'h1d95] = 8'h00;
		r_chr[13'h1d96] = 8'h00;
		r_chr[13'h1d97] = 8'h00;
		r_chr[13'h1d98] = 8'h00;
		r_chr[13'h1d99] = 8'h00;
		r_chr[13'h1d9a] = 8'h00;
		r_chr[13'h1d9b] = 8'h00;
		r_chr[13'h1d9c] = 8'h00;
		r_chr[13'h1d9d] = 8'h00;
		r_chr[13'h1d9e] = 8'h00;
		r_chr[13'h1d9f] = 8'h00;
		r_chr[13'h1da0] = 8'h00;
		r_chr[13'h1da1] = 8'h00;
		r_chr[13'h1da2] = 8'h00;
		r_chr[13'h1da3] = 8'h00;
		r_chr[13'h1da4] = 8'h00;
		r_chr[13'h1da5] = 8'h00;
		r_chr[13'h1da6] = 8'h00;
		r_chr[13'h1da7] = 8'h00;
		r_chr[13'h1da8] = 8'h00;
		r_chr[13'h1da9] = 8'h00;
		r_chr[13'h1daa] = 8'h00;
		r_chr[13'h1dab] = 8'h00;
		r_chr[13'h1dac] = 8'h00;
		r_chr[13'h1dad] = 8'h00;
		r_chr[13'h1dae] = 8'h00;
		r_chr[13'h1daf] = 8'h00;
		r_chr[13'h1db0] = 8'h00;
		r_chr[13'h1db1] = 8'h00;
		r_chr[13'h1db2] = 8'h00;
		r_chr[13'h1db3] = 8'h00;
		r_chr[13'h1db4] = 8'h00;
		r_chr[13'h1db5] = 8'h00;
		r_chr[13'h1db6] = 8'h00;
		r_chr[13'h1db7] = 8'h00;
		r_chr[13'h1db8] = 8'h00;
		r_chr[13'h1db9] = 8'h00;
		r_chr[13'h1dba] = 8'h00;
		r_chr[13'h1dbb] = 8'h00;
		r_chr[13'h1dbc] = 8'h00;
		r_chr[13'h1dbd] = 8'h00;
		r_chr[13'h1dbe] = 8'h00;
		r_chr[13'h1dbf] = 8'h00;
		r_chr[13'h1dc0] = 8'h00;
		r_chr[13'h1dc1] = 8'h00;
		r_chr[13'h1dc2] = 8'h00;
		r_chr[13'h1dc3] = 8'h00;
		r_chr[13'h1dc4] = 8'h00;
		r_chr[13'h1dc5] = 8'h00;
		r_chr[13'h1dc6] = 8'h00;
		r_chr[13'h1dc7] = 8'h00;
		r_chr[13'h1dc8] = 8'h00;
		r_chr[13'h1dc9] = 8'h00;
		r_chr[13'h1dca] = 8'h00;
		r_chr[13'h1dcb] = 8'h00;
		r_chr[13'h1dcc] = 8'h00;
		r_chr[13'h1dcd] = 8'h00;
		r_chr[13'h1dce] = 8'h00;
		r_chr[13'h1dcf] = 8'h00;
		r_chr[13'h1dd0] = 8'h00;
		r_chr[13'h1dd1] = 8'h00;
		r_chr[13'h1dd2] = 8'h00;
		r_chr[13'h1dd3] = 8'h00;
		r_chr[13'h1dd4] = 8'h00;
		r_chr[13'h1dd5] = 8'h00;
		r_chr[13'h1dd6] = 8'h00;
		r_chr[13'h1dd7] = 8'h00;
		r_chr[13'h1dd8] = 8'h00;
		r_chr[13'h1dd9] = 8'h00;
		r_chr[13'h1dda] = 8'h00;
		r_chr[13'h1ddb] = 8'h00;
		r_chr[13'h1ddc] = 8'h00;
		r_chr[13'h1ddd] = 8'h00;
		r_chr[13'h1dde] = 8'h00;
		r_chr[13'h1ddf] = 8'h00;
		r_chr[13'h1de0] = 8'h00;
		r_chr[13'h1de1] = 8'h00;
		r_chr[13'h1de2] = 8'h00;
		r_chr[13'h1de3] = 8'h00;
		r_chr[13'h1de4] = 8'h00;
		r_chr[13'h1de5] = 8'h00;
		r_chr[13'h1de6] = 8'h00;
		r_chr[13'h1de7] = 8'h00;
		r_chr[13'h1de8] = 8'h00;
		r_chr[13'h1de9] = 8'h00;
		r_chr[13'h1dea] = 8'h00;
		r_chr[13'h1deb] = 8'h00;
		r_chr[13'h1dec] = 8'h00;
		r_chr[13'h1ded] = 8'h00;
		r_chr[13'h1dee] = 8'h00;
		r_chr[13'h1def] = 8'h00;
		r_chr[13'h1df0] = 8'h00;
		r_chr[13'h1df1] = 8'h00;
		r_chr[13'h1df2] = 8'h00;
		r_chr[13'h1df3] = 8'h00;
		r_chr[13'h1df4] = 8'h00;
		r_chr[13'h1df5] = 8'h00;
		r_chr[13'h1df6] = 8'h00;
		r_chr[13'h1df7] = 8'h00;
		r_chr[13'h1df8] = 8'h00;
		r_chr[13'h1df9] = 8'h00;
		r_chr[13'h1dfa] = 8'h00;
		r_chr[13'h1dfb] = 8'h00;
		r_chr[13'h1dfc] = 8'h00;
		r_chr[13'h1dfd] = 8'h00;
		r_chr[13'h1dfe] = 8'h00;
		r_chr[13'h1dff] = 8'h00;
		r_chr[13'h1e00] = 8'h00;
		r_chr[13'h1e01] = 8'h00;
		r_chr[13'h1e02] = 8'h00;
		r_chr[13'h1e03] = 8'h00;
		r_chr[13'h1e04] = 8'h00;
		r_chr[13'h1e05] = 8'h00;
		r_chr[13'h1e06] = 8'h00;
		r_chr[13'h1e07] = 8'h00;
		r_chr[13'h1e08] = 8'h00;
		r_chr[13'h1e09] = 8'h00;
		r_chr[13'h1e0a] = 8'h00;
		r_chr[13'h1e0b] = 8'h00;
		r_chr[13'h1e0c] = 8'h00;
		r_chr[13'h1e0d] = 8'h00;
		r_chr[13'h1e0e] = 8'h00;
		r_chr[13'h1e0f] = 8'h00;
		r_chr[13'h1e10] = 8'h00;
		r_chr[13'h1e11] = 8'h00;
		r_chr[13'h1e12] = 8'h00;
		r_chr[13'h1e13] = 8'h00;
		r_chr[13'h1e14] = 8'h00;
		r_chr[13'h1e15] = 8'h00;
		r_chr[13'h1e16] = 8'h00;
		r_chr[13'h1e17] = 8'h00;
		r_chr[13'h1e18] = 8'h00;
		r_chr[13'h1e19] = 8'h00;
		r_chr[13'h1e1a] = 8'h00;
		r_chr[13'h1e1b] = 8'h00;
		r_chr[13'h1e1c] = 8'h00;
		r_chr[13'h1e1d] = 8'h00;
		r_chr[13'h1e1e] = 8'h00;
		r_chr[13'h1e1f] = 8'h00;
		r_chr[13'h1e20] = 8'h00;
		r_chr[13'h1e21] = 8'h00;
		r_chr[13'h1e22] = 8'h00;
		r_chr[13'h1e23] = 8'h00;
		r_chr[13'h1e24] = 8'h00;
		r_chr[13'h1e25] = 8'h00;
		r_chr[13'h1e26] = 8'h00;
		r_chr[13'h1e27] = 8'h00;
		r_chr[13'h1e28] = 8'h00;
		r_chr[13'h1e29] = 8'h00;
		r_chr[13'h1e2a] = 8'h00;
		r_chr[13'h1e2b] = 8'h00;
		r_chr[13'h1e2c] = 8'h00;
		r_chr[13'h1e2d] = 8'h00;
		r_chr[13'h1e2e] = 8'h00;
		r_chr[13'h1e2f] = 8'h00;
		r_chr[13'h1e30] = 8'h00;
		r_chr[13'h1e31] = 8'h00;
		r_chr[13'h1e32] = 8'h00;
		r_chr[13'h1e33] = 8'h00;
		r_chr[13'h1e34] = 8'h00;
		r_chr[13'h1e35] = 8'h00;
		r_chr[13'h1e36] = 8'h00;
		r_chr[13'h1e37] = 8'h00;
		r_chr[13'h1e38] = 8'h00;
		r_chr[13'h1e39] = 8'h00;
		r_chr[13'h1e3a] = 8'h00;
		r_chr[13'h1e3b] = 8'h00;
		r_chr[13'h1e3c] = 8'h00;
		r_chr[13'h1e3d] = 8'h00;
		r_chr[13'h1e3e] = 8'h00;
		r_chr[13'h1e3f] = 8'h00;
		r_chr[13'h1e40] = 8'h00;
		r_chr[13'h1e41] = 8'h00;
		r_chr[13'h1e42] = 8'h00;
		r_chr[13'h1e43] = 8'h00;
		r_chr[13'h1e44] = 8'h00;
		r_chr[13'h1e45] = 8'h00;
		r_chr[13'h1e46] = 8'h00;
		r_chr[13'h1e47] = 8'h00;
		r_chr[13'h1e48] = 8'h00;
		r_chr[13'h1e49] = 8'h00;
		r_chr[13'h1e4a] = 8'h00;
		r_chr[13'h1e4b] = 8'h00;
		r_chr[13'h1e4c] = 8'h00;
		r_chr[13'h1e4d] = 8'h00;
		r_chr[13'h1e4e] = 8'h00;
		r_chr[13'h1e4f] = 8'h00;
		r_chr[13'h1e50] = 8'h00;
		r_chr[13'h1e51] = 8'h00;
		r_chr[13'h1e52] = 8'h00;
		r_chr[13'h1e53] = 8'h00;
		r_chr[13'h1e54] = 8'h00;
		r_chr[13'h1e55] = 8'h00;
		r_chr[13'h1e56] = 8'h00;
		r_chr[13'h1e57] = 8'h00;
		r_chr[13'h1e58] = 8'h00;
		r_chr[13'h1e59] = 8'h00;
		r_chr[13'h1e5a] = 8'h00;
		r_chr[13'h1e5b] = 8'h00;
		r_chr[13'h1e5c] = 8'h00;
		r_chr[13'h1e5d] = 8'h00;
		r_chr[13'h1e5e] = 8'h00;
		r_chr[13'h1e5f] = 8'h00;
		r_chr[13'h1e60] = 8'h00;
		r_chr[13'h1e61] = 8'h00;
		r_chr[13'h1e62] = 8'h00;
		r_chr[13'h1e63] = 8'h00;
		r_chr[13'h1e64] = 8'h00;
		r_chr[13'h1e65] = 8'h00;
		r_chr[13'h1e66] = 8'h00;
		r_chr[13'h1e67] = 8'h00;
		r_chr[13'h1e68] = 8'h00;
		r_chr[13'h1e69] = 8'h00;
		r_chr[13'h1e6a] = 8'h00;
		r_chr[13'h1e6b] = 8'h00;
		r_chr[13'h1e6c] = 8'h00;
		r_chr[13'h1e6d] = 8'h00;
		r_chr[13'h1e6e] = 8'h00;
		r_chr[13'h1e6f] = 8'h00;
		r_chr[13'h1e70] = 8'h00;
		r_chr[13'h1e71] = 8'h00;
		r_chr[13'h1e72] = 8'h00;
		r_chr[13'h1e73] = 8'h00;
		r_chr[13'h1e74] = 8'h00;
		r_chr[13'h1e75] = 8'h00;
		r_chr[13'h1e76] = 8'h00;
		r_chr[13'h1e77] = 8'h00;
		r_chr[13'h1e78] = 8'h00;
		r_chr[13'h1e79] = 8'h00;
		r_chr[13'h1e7a] = 8'h00;
		r_chr[13'h1e7b] = 8'h00;
		r_chr[13'h1e7c] = 8'h00;
		r_chr[13'h1e7d] = 8'h00;
		r_chr[13'h1e7e] = 8'h00;
		r_chr[13'h1e7f] = 8'h00;
		r_chr[13'h1e80] = 8'h00;
		r_chr[13'h1e81] = 8'h00;
		r_chr[13'h1e82] = 8'h00;
		r_chr[13'h1e83] = 8'h00;
		r_chr[13'h1e84] = 8'h00;
		r_chr[13'h1e85] = 8'h00;
		r_chr[13'h1e86] = 8'h00;
		r_chr[13'h1e87] = 8'h00;
		r_chr[13'h1e88] = 8'h00;
		r_chr[13'h1e89] = 8'h00;
		r_chr[13'h1e8a] = 8'h00;
		r_chr[13'h1e8b] = 8'h00;
		r_chr[13'h1e8c] = 8'h00;
		r_chr[13'h1e8d] = 8'h00;
		r_chr[13'h1e8e] = 8'h00;
		r_chr[13'h1e8f] = 8'h00;
		r_chr[13'h1e90] = 8'h00;
		r_chr[13'h1e91] = 8'h00;
		r_chr[13'h1e92] = 8'h00;
		r_chr[13'h1e93] = 8'h00;
		r_chr[13'h1e94] = 8'h00;
		r_chr[13'h1e95] = 8'h00;
		r_chr[13'h1e96] = 8'h00;
		r_chr[13'h1e97] = 8'h00;
		r_chr[13'h1e98] = 8'h00;
		r_chr[13'h1e99] = 8'h00;
		r_chr[13'h1e9a] = 8'h00;
		r_chr[13'h1e9b] = 8'h00;
		r_chr[13'h1e9c] = 8'h00;
		r_chr[13'h1e9d] = 8'h00;
		r_chr[13'h1e9e] = 8'h00;
		r_chr[13'h1e9f] = 8'h00;
		r_chr[13'h1ea0] = 8'h00;
		r_chr[13'h1ea1] = 8'h00;
		r_chr[13'h1ea2] = 8'h00;
		r_chr[13'h1ea3] = 8'h00;
		r_chr[13'h1ea4] = 8'h00;
		r_chr[13'h1ea5] = 8'h00;
		r_chr[13'h1ea6] = 8'h00;
		r_chr[13'h1ea7] = 8'h00;
		r_chr[13'h1ea8] = 8'h00;
		r_chr[13'h1ea9] = 8'h00;
		r_chr[13'h1eaa] = 8'h00;
		r_chr[13'h1eab] = 8'h00;
		r_chr[13'h1eac] = 8'h00;
		r_chr[13'h1ead] = 8'h00;
		r_chr[13'h1eae] = 8'h00;
		r_chr[13'h1eaf] = 8'h00;
		r_chr[13'h1eb0] = 8'h00;
		r_chr[13'h1eb1] = 8'h00;
		r_chr[13'h1eb2] = 8'h00;
		r_chr[13'h1eb3] = 8'h00;
		r_chr[13'h1eb4] = 8'h00;
		r_chr[13'h1eb5] = 8'h00;
		r_chr[13'h1eb6] = 8'h00;
		r_chr[13'h1eb7] = 8'h00;
		r_chr[13'h1eb8] = 8'h00;
		r_chr[13'h1eb9] = 8'h00;
		r_chr[13'h1eba] = 8'h00;
		r_chr[13'h1ebb] = 8'h00;
		r_chr[13'h1ebc] = 8'h00;
		r_chr[13'h1ebd] = 8'h00;
		r_chr[13'h1ebe] = 8'h00;
		r_chr[13'h1ebf] = 8'h00;
		r_chr[13'h1ec0] = 8'h00;
		r_chr[13'h1ec1] = 8'h00;
		r_chr[13'h1ec2] = 8'h00;
		r_chr[13'h1ec3] = 8'h00;
		r_chr[13'h1ec4] = 8'h00;
		r_chr[13'h1ec5] = 8'h00;
		r_chr[13'h1ec6] = 8'h00;
		r_chr[13'h1ec7] = 8'h00;
		r_chr[13'h1ec8] = 8'h00;
		r_chr[13'h1ec9] = 8'h00;
		r_chr[13'h1eca] = 8'h00;
		r_chr[13'h1ecb] = 8'h00;
		r_chr[13'h1ecc] = 8'h00;
		r_chr[13'h1ecd] = 8'h00;
		r_chr[13'h1ece] = 8'h00;
		r_chr[13'h1ecf] = 8'h00;
		r_chr[13'h1ed0] = 8'h00;
		r_chr[13'h1ed1] = 8'h00;
		r_chr[13'h1ed2] = 8'h00;
		r_chr[13'h1ed3] = 8'h00;
		r_chr[13'h1ed4] = 8'h00;
		r_chr[13'h1ed5] = 8'h00;
		r_chr[13'h1ed6] = 8'h00;
		r_chr[13'h1ed7] = 8'h00;
		r_chr[13'h1ed8] = 8'h00;
		r_chr[13'h1ed9] = 8'h00;
		r_chr[13'h1eda] = 8'h00;
		r_chr[13'h1edb] = 8'h00;
		r_chr[13'h1edc] = 8'h00;
		r_chr[13'h1edd] = 8'h00;
		r_chr[13'h1ede] = 8'h00;
		r_chr[13'h1edf] = 8'h00;
		r_chr[13'h1ee0] = 8'h00;
		r_chr[13'h1ee1] = 8'h00;
		r_chr[13'h1ee2] = 8'h00;
		r_chr[13'h1ee3] = 8'h00;
		r_chr[13'h1ee4] = 8'h00;
		r_chr[13'h1ee5] = 8'h00;
		r_chr[13'h1ee6] = 8'h00;
		r_chr[13'h1ee7] = 8'h00;
		r_chr[13'h1ee8] = 8'h00;
		r_chr[13'h1ee9] = 8'h00;
		r_chr[13'h1eea] = 8'h00;
		r_chr[13'h1eeb] = 8'h00;
		r_chr[13'h1eec] = 8'h00;
		r_chr[13'h1eed] = 8'h00;
		r_chr[13'h1eee] = 8'h00;
		r_chr[13'h1eef] = 8'h00;
		r_chr[13'h1ef0] = 8'h00;
		r_chr[13'h1ef1] = 8'h00;
		r_chr[13'h1ef2] = 8'h00;
		r_chr[13'h1ef3] = 8'h00;
		r_chr[13'h1ef4] = 8'h00;
		r_chr[13'h1ef5] = 8'h00;
		r_chr[13'h1ef6] = 8'h00;
		r_chr[13'h1ef7] = 8'h00;
		r_chr[13'h1ef8] = 8'h00;
		r_chr[13'h1ef9] = 8'h00;
		r_chr[13'h1efa] = 8'h00;
		r_chr[13'h1efb] = 8'h00;
		r_chr[13'h1efc] = 8'h00;
		r_chr[13'h1efd] = 8'h00;
		r_chr[13'h1efe] = 8'h00;
		r_chr[13'h1eff] = 8'h00;
		r_chr[13'h1f00] = 8'h00;
		r_chr[13'h1f01] = 8'h00;
		r_chr[13'h1f02] = 8'h00;
		r_chr[13'h1f03] = 8'h00;
		r_chr[13'h1f04] = 8'h00;
		r_chr[13'h1f05] = 8'h00;
		r_chr[13'h1f06] = 8'h00;
		r_chr[13'h1f07] = 8'h00;
		r_chr[13'h1f08] = 8'h00;
		r_chr[13'h1f09] = 8'h00;
		r_chr[13'h1f0a] = 8'h00;
		r_chr[13'h1f0b] = 8'h00;
		r_chr[13'h1f0c] = 8'h00;
		r_chr[13'h1f0d] = 8'h00;
		r_chr[13'h1f0e] = 8'h00;
		r_chr[13'h1f0f] = 8'h00;
		r_chr[13'h1f10] = 8'h00;
		r_chr[13'h1f11] = 8'h00;
		r_chr[13'h1f12] = 8'h00;
		r_chr[13'h1f13] = 8'h00;
		r_chr[13'h1f14] = 8'h00;
		r_chr[13'h1f15] = 8'h00;
		r_chr[13'h1f16] = 8'h00;
		r_chr[13'h1f17] = 8'h00;
		r_chr[13'h1f18] = 8'h00;
		r_chr[13'h1f19] = 8'h00;
		r_chr[13'h1f1a] = 8'h00;
		r_chr[13'h1f1b] = 8'h00;
		r_chr[13'h1f1c] = 8'h00;
		r_chr[13'h1f1d] = 8'h00;
		r_chr[13'h1f1e] = 8'h00;
		r_chr[13'h1f1f] = 8'h00;
		r_chr[13'h1f20] = 8'h00;
		r_chr[13'h1f21] = 8'h00;
		r_chr[13'h1f22] = 8'h00;
		r_chr[13'h1f23] = 8'h00;
		r_chr[13'h1f24] = 8'h00;
		r_chr[13'h1f25] = 8'h00;
		r_chr[13'h1f26] = 8'h00;
		r_chr[13'h1f27] = 8'h00;
		r_chr[13'h1f28] = 8'h00;
		r_chr[13'h1f29] = 8'h00;
		r_chr[13'h1f2a] = 8'h00;
		r_chr[13'h1f2b] = 8'h00;
		r_chr[13'h1f2c] = 8'h00;
		r_chr[13'h1f2d] = 8'h00;
		r_chr[13'h1f2e] = 8'h00;
		r_chr[13'h1f2f] = 8'h00;
		r_chr[13'h1f30] = 8'h00;
		r_chr[13'h1f31] = 8'h00;
		r_chr[13'h1f32] = 8'h00;
		r_chr[13'h1f33] = 8'h00;
		r_chr[13'h1f34] = 8'h00;
		r_chr[13'h1f35] = 8'h00;
		r_chr[13'h1f36] = 8'h00;
		r_chr[13'h1f37] = 8'h00;
		r_chr[13'h1f38] = 8'h00;
		r_chr[13'h1f39] = 8'h00;
		r_chr[13'h1f3a] = 8'h00;
		r_chr[13'h1f3b] = 8'h00;
		r_chr[13'h1f3c] = 8'h00;
		r_chr[13'h1f3d] = 8'h00;
		r_chr[13'h1f3e] = 8'h00;
		r_chr[13'h1f3f] = 8'h00;
		r_chr[13'h1f40] = 8'h00;
		r_chr[13'h1f41] = 8'h00;
		r_chr[13'h1f42] = 8'h00;
		r_chr[13'h1f43] = 8'h00;
		r_chr[13'h1f44] = 8'h00;
		r_chr[13'h1f45] = 8'h00;
		r_chr[13'h1f46] = 8'h00;
		r_chr[13'h1f47] = 8'h00;
		r_chr[13'h1f48] = 8'h00;
		r_chr[13'h1f49] = 8'h00;
		r_chr[13'h1f4a] = 8'h00;
		r_chr[13'h1f4b] = 8'h00;
		r_chr[13'h1f4c] = 8'h00;
		r_chr[13'h1f4d] = 8'h00;
		r_chr[13'h1f4e] = 8'h00;
		r_chr[13'h1f4f] = 8'h00;
		r_chr[13'h1f50] = 8'h00;
		r_chr[13'h1f51] = 8'h00;
		r_chr[13'h1f52] = 8'h00;
		r_chr[13'h1f53] = 8'h00;
		r_chr[13'h1f54] = 8'h00;
		r_chr[13'h1f55] = 8'h00;
		r_chr[13'h1f56] = 8'h00;
		r_chr[13'h1f57] = 8'h00;
		r_chr[13'h1f58] = 8'h00;
		r_chr[13'h1f59] = 8'h00;
		r_chr[13'h1f5a] = 8'h00;
		r_chr[13'h1f5b] = 8'h00;
		r_chr[13'h1f5c] = 8'h00;
		r_chr[13'h1f5d] = 8'h00;
		r_chr[13'h1f5e] = 8'h00;
		r_chr[13'h1f5f] = 8'h00;
		r_chr[13'h1f60] = 8'h00;
		r_chr[13'h1f61] = 8'h00;
		r_chr[13'h1f62] = 8'h00;
		r_chr[13'h1f63] = 8'h00;
		r_chr[13'h1f64] = 8'h00;
		r_chr[13'h1f65] = 8'h00;
		r_chr[13'h1f66] = 8'h00;
		r_chr[13'h1f67] = 8'h00;
		r_chr[13'h1f68] = 8'h00;
		r_chr[13'h1f69] = 8'h00;
		r_chr[13'h1f6a] = 8'h00;
		r_chr[13'h1f6b] = 8'h00;
		r_chr[13'h1f6c] = 8'h00;
		r_chr[13'h1f6d] = 8'h00;
		r_chr[13'h1f6e] = 8'h00;
		r_chr[13'h1f6f] = 8'h00;
		r_chr[13'h1f70] = 8'h00;
		r_chr[13'h1f71] = 8'h00;
		r_chr[13'h1f72] = 8'h00;
		r_chr[13'h1f73] = 8'h00;
		r_chr[13'h1f74] = 8'h00;
		r_chr[13'h1f75] = 8'h00;
		r_chr[13'h1f76] = 8'h00;
		r_chr[13'h1f77] = 8'h00;
		r_chr[13'h1f78] = 8'h00;
		r_chr[13'h1f79] = 8'h00;
		r_chr[13'h1f7a] = 8'h00;
		r_chr[13'h1f7b] = 8'h00;
		r_chr[13'h1f7c] = 8'h00;
		r_chr[13'h1f7d] = 8'h00;
		r_chr[13'h1f7e] = 8'h00;
		r_chr[13'h1f7f] = 8'h00;
		r_chr[13'h1f80] = 8'h00;
		r_chr[13'h1f81] = 8'h00;
		r_chr[13'h1f82] = 8'h00;
		r_chr[13'h1f83] = 8'h00;
		r_chr[13'h1f84] = 8'h00;
		r_chr[13'h1f85] = 8'h00;
		r_chr[13'h1f86] = 8'h00;
		r_chr[13'h1f87] = 8'h00;
		r_chr[13'h1f88] = 8'h00;
		r_chr[13'h1f89] = 8'h00;
		r_chr[13'h1f8a] = 8'h00;
		r_chr[13'h1f8b] = 8'h00;
		r_chr[13'h1f8c] = 8'h00;
		r_chr[13'h1f8d] = 8'h00;
		r_chr[13'h1f8e] = 8'h00;
		r_chr[13'h1f8f] = 8'h00;
		r_chr[13'h1f90] = 8'h00;
		r_chr[13'h1f91] = 8'h00;
		r_chr[13'h1f92] = 8'h00;
		r_chr[13'h1f93] = 8'h00;
		r_chr[13'h1f94] = 8'h00;
		r_chr[13'h1f95] = 8'h00;
		r_chr[13'h1f96] = 8'h00;
		r_chr[13'h1f97] = 8'h00;
		r_chr[13'h1f98] = 8'h00;
		r_chr[13'h1f99] = 8'h00;
		r_chr[13'h1f9a] = 8'h00;
		r_chr[13'h1f9b] = 8'h00;
		r_chr[13'h1f9c] = 8'h00;
		r_chr[13'h1f9d] = 8'h00;
		r_chr[13'h1f9e] = 8'h00;
		r_chr[13'h1f9f] = 8'h00;
		r_chr[13'h1fa0] = 8'h00;
		r_chr[13'h1fa1] = 8'h00;
		r_chr[13'h1fa2] = 8'h00;
		r_chr[13'h1fa3] = 8'h00;
		r_chr[13'h1fa4] = 8'h00;
		r_chr[13'h1fa5] = 8'h00;
		r_chr[13'h1fa6] = 8'h00;
		r_chr[13'h1fa7] = 8'h00;
		r_chr[13'h1fa8] = 8'h00;
		r_chr[13'h1fa9] = 8'h00;
		r_chr[13'h1faa] = 8'h00;
		r_chr[13'h1fab] = 8'h00;
		r_chr[13'h1fac] = 8'h00;
		r_chr[13'h1fad] = 8'h00;
		r_chr[13'h1fae] = 8'h00;
		r_chr[13'h1faf] = 8'h00;
		r_chr[13'h1fb0] = 8'h00;
		r_chr[13'h1fb1] = 8'h00;
		r_chr[13'h1fb2] = 8'h00;
		r_chr[13'h1fb3] = 8'h00;
		r_chr[13'h1fb4] = 8'h00;
		r_chr[13'h1fb5] = 8'h00;
		r_chr[13'h1fb6] = 8'h00;
		r_chr[13'h1fb7] = 8'h00;
		r_chr[13'h1fb8] = 8'h00;
		r_chr[13'h1fb9] = 8'h00;
		r_chr[13'h1fba] = 8'h00;
		r_chr[13'h1fbb] = 8'h00;
		r_chr[13'h1fbc] = 8'h00;
		r_chr[13'h1fbd] = 8'h00;
		r_chr[13'h1fbe] = 8'h00;
		r_chr[13'h1fbf] = 8'h00;
		r_chr[13'h1fc0] = 8'h00;
		r_chr[13'h1fc1] = 8'h00;
		r_chr[13'h1fc2] = 8'h00;
		r_chr[13'h1fc3] = 8'h00;
		r_chr[13'h1fc4] = 8'h00;
		r_chr[13'h1fc5] = 8'h00;
		r_chr[13'h1fc6] = 8'h00;
		r_chr[13'h1fc7] = 8'h00;
		r_chr[13'h1fc8] = 8'h00;
		r_chr[13'h1fc9] = 8'h00;
		r_chr[13'h1fca] = 8'h00;
		r_chr[13'h1fcb] = 8'h00;
		r_chr[13'h1fcc] = 8'h00;
		r_chr[13'h1fcd] = 8'h00;
		r_chr[13'h1fce] = 8'h00;
		r_chr[13'h1fcf] = 8'h00;
		r_chr[13'h1fd0] = 8'h00;
		r_chr[13'h1fd1] = 8'h00;
		r_chr[13'h1fd2] = 8'h00;
		r_chr[13'h1fd3] = 8'h00;
		r_chr[13'h1fd4] = 8'h00;
		r_chr[13'h1fd5] = 8'h00;
		r_chr[13'h1fd6] = 8'h00;
		r_chr[13'h1fd7] = 8'h00;
		r_chr[13'h1fd8] = 8'h00;
		r_chr[13'h1fd9] = 8'h00;
		r_chr[13'h1fda] = 8'h00;
		r_chr[13'h1fdb] = 8'h00;
		r_chr[13'h1fdc] = 8'h00;
		r_chr[13'h1fdd] = 8'h00;
		r_chr[13'h1fde] = 8'h00;
		r_chr[13'h1fdf] = 8'h00;
		r_chr[13'h1fe0] = 8'h00;
		r_chr[13'h1fe1] = 8'h00;
		r_chr[13'h1fe2] = 8'h00;
		r_chr[13'h1fe3] = 8'h00;
		r_chr[13'h1fe4] = 8'h00;
		r_chr[13'h1fe5] = 8'h00;
		r_chr[13'h1fe6] = 8'h00;
		r_chr[13'h1fe7] = 8'h00;
		r_chr[13'h1fe8] = 8'h00;
		r_chr[13'h1fe9] = 8'h00;
		r_chr[13'h1fea] = 8'h00;
		r_chr[13'h1feb] = 8'h00;
		r_chr[13'h1fec] = 8'h00;
		r_chr[13'h1fed] = 8'h00;
		r_chr[13'h1fee] = 8'h00;
		r_chr[13'h1fef] = 8'h00;
		r_chr[13'h1ff0] = 8'h00;
		r_chr[13'h1ff1] = 8'h00;
		r_chr[13'h1ff2] = 8'h00;
		r_chr[13'h1ff3] = 8'h00;
		r_chr[13'h1ff4] = 8'h00;
		r_chr[13'h1ff5] = 8'h00;
		r_chr[13'h1ff6] = 8'h00;
		r_chr[13'h1ff7] = 8'h00;
		r_chr[13'h1ff8] = 8'h00;
		r_chr[13'h1ff9] = 8'h00;
		r_chr[13'h1ffa] = 8'h00;
		r_chr[13'h1ffb] = 8'h00;
		r_chr[13'h1ffc] = 8'h00;
		r_chr[13'h1ffd] = 8'h00;
		r_chr[13'h1ffe] = 8'h00;
		r_chr[13'h1fff] = 8'h00;
		begin : sv2v_autoblock_7
			reg signed [31:0] idx;
			for (idx = 0; idx < 256; idx = idx + 1)
				r_oam[idx] = 8'hff;
		end
	end
	always @(posedge i_pix_clk)
		if (!i_rst_n) begin
			r_h <= 10'd0;
			r_v <= 10'd0;
			r_v_frame <= 15'd0;
			r_v_scanline <= 15'd0;
			r_fine_x <= 3'd0;
		end
		else begin
			if ((i_ppu_dat_wr && (w_ppu_adr >= 14'h0000)) && (w_ppu_adr <= 14'h1fff))
				r_chr[w_ppu_adr[12:0]] <= i_ppu_dat_out;
			if ((i_ppu_dat_wr && (w_ppu_adr >= 14'h3f00)) && (w_ppu_adr <= 14'h3fff))
				r_pal[f_pal_adr(w_ppu_adr[4:0])] <= i_ppu_dat_out;
			if ((i_ppu_dat_wr && (w_ppu_adr >= 14'h2000)) && (w_ppu_adr <= 14'h2fff))
				r_nametable[w_ppu_nt_adr] <= i_ppu_dat_out;
			if (i_oam_wr)
				r_oam[i_oam_adr] <= i_oam_dat;
			if (r_h == (H_TOTAL - 1)) begin
				r_h <= 10'd0;
				if (r_v == (V_TOTAL - 1))
					r_v <= 10'd0;
				else
					r_v <= r_v + 10'd1;
			end
			else
				r_h <= r_h + 10'd1;
			if ((r_v == 10'd522) && (r_h == 10'd0))
				r_v_frame <= w_t_reg;
			if ((r_v < NES_WIN_H) && (r_v[0] == 1'b0)) begin
				if (r_h == NES_X_OFF) begin
					r_v_scanline <= {r_v_frame[14:11], w_t_reg[10], r_v_frame[9:5], w_t_reg[4:0]};
					r_fine_x <= i_ppu_scroll_x[2:0];
				end
				if (r_h == NES_X_END) begin
					if (r_v_frame[14:12] < 3'd7)
						r_v_frame[14:12] <= r_v_frame[14:12] + 3'd1;
					else begin
						r_v_frame[14:12] <= 3'd0;
						if (r_v_frame[9:5] == 5'd29) begin
							r_v_frame[9:5] <= 5'd0;
							r_v_frame[11] <= ~r_v_frame[11];
						end
						else if (r_v_frame[9:5] == 5'd31)
							r_v_frame[9:5] <= 5'd0;
						else
							r_v_frame[9:5] <= r_v_frame[9:5] + 5'd1;
					end
				end
			end
		end
	initial _sv2v_0 = 0;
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
	wire [7:0] core_vga_r;
	wire [7:0] core_vga_g;
	wire [7:0] core_vga_b;
	assign led = sw;
	assign vga_r = core_vga_r[7:5];
	assign vga_g = core_vga_g[7:5];
	assign vga_b = core_vga_b[7:6];
	nes core(
		.i_clk(clk_50mhz),
		.i_rst_n(~btn[3]),
		.i_btn1_a_n(~sw[0]),
		.i_btn1_b_n(~sw[1]),
		.i_btn1_sel_n(~sw[2]),
		.i_btn1_start_n(~sw[3]),
		.i_btn1_up_n(~sw[4]),
		.i_btn1_down_n(~sw[5]),
		.i_btn1_left_n(~sw[6]),
		.i_btn1_right_n(~sw[7]),
		.i_btn2_a_n(1'b1),
		.i_btn2_b_n(1'b1),
		.i_btn2_sel_n(1'b1),
		.i_btn2_start_n(1'b1),
		.i_btn2_up_n(1'b1),
		.i_btn2_down_n(1'b1),
		.i_btn2_left_n(1'b1),
		.i_btn2_right_n(1'b1),
		.o_beep(),
		.o_vga_hsync(vga_hsync),
		.o_vga_vsync(vga_vsync),
		.o_vga_r(core_vga_r),
		.o_vga_g(core_vga_g),
		.o_vga_b(core_vga_b)
	);
endmodule
`default_nettype wire