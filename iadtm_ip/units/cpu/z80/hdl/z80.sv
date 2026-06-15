//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        z80.sv
//  Module:      z80
//  Description:
//      Minimal synthesizable top-level shell for a Z80-compatible CPU core.
//      This exposes the external bus and control pins so the internal fetch,
//      decode, execute, and bus-sequencing blocks can be wired in incrementally.
//
//  Date:        2026-06-15
//---------------------------------------------------------------------------------------
`default_nettype none
module z80
#(  //------------------------------------------//---------------------------------------
	// Parameters                               // Descriptions
	//------------------------------------------//---------------------------------------
	parameter integer A = 16,                   // Address bus width in bits
	parameter integer D = 8                     // Data bus width in bits
)  (//------------------------------------------//---------------------------------------
	// Clocks and resets                        // Descriptions
	//------------------------------------------//---------------------------------------
	input  wire          i_clk,                 // System clock
	input  wire          i_rstn,                // Active-low asynchronous reset
	//------------------------------------------//---------------------------------------
	// External control inputs                  // Descriptions
	//------------------------------------------//---------------------------------------
	input  wire          i_wait_n,              // Active-low wait request
	input  wire          i_int_n,               // Active-low maskable interrupt request
	input  wire          i_nmi_n,               // Active-low non-maskable interrupt request
	input  wire          i_busrq_n,             // Active-low bus request
	//------------------------------------------//---------------------------------------
	// External data bus                        // Descriptions
	//------------------------------------------//---------------------------------------
	input  wire  [D-1:0] i_dat,                 // Read data bus
	output logic [D-1:0] o_dat,                 // Write data bus
	output logic [A-1:0] o_adr,                 // Address bus
	//------------------------------------------//---------------------------------------
	// External control outputs                 // Descriptions
	//------------------------------------------//---------------------------------------
	output logic         o_m1_n,                // Machine cycle 1 (active-low)
	output logic         o_mreq_n,              // Memory request (active-low)
	output logic         o_iorq_n,              // I/O request (active-low)
	output logic         o_rd_n,                // Read strobe (active-low)
	output logic         o_wr_n,                // Write strobe (active-low)
	output logic         o_rfsh_n,              // Refresh strobe (active-low)
	output logic         o_halt_n,               // HALT status (active-low)
	output logic         o_busak_n               // Bus acknowledge (active-low)
);

	//-----------------------------------------------------------------------------------
	//  Local nets
	//-----------------------------------------------------------------------------------
	typedef enum logic [3:0] {
		S_FETCH = 4'd0,
		S_PREFIX = 4'd1,
		S_DECODE = 4'd2,
		S_EXEC = 4'd3,
		S_MEM_RD = 4'd4,
		S_MEM_WR = 4'd5,
		S_IO_RD = 4'd6,
		S_IO_WR = 4'd7,
		S_HALT = 4'd8
	} state_t;

	state_t      r_state_q;                     // Current control state
	state_t      r_state_next;                  // Next control state
	logic [A-1:0] r_pc_q;                       // Program counter
	logic [A-1:0] r_pc_next;                    // Next program counter value
	logic [D-1:0] r_ir_q;                       // Latched opcode
	logic [D-1:0] r_ir_next;                    // Next opcode value
	logic [D-1:0] r_prefix_q;                   // Latched prefix byte
	logic [D-1:0] r_prefix_next;                // Next prefix byte value
	logic         w_wait_stall;                 // Wait-state request (active when low)
	logic         w_int_request;                // Maskable interrupt request
	logic         w_nmi_request;                // Non-maskable interrupt request
	logic         w_busrq_request;              // Bus request request
	logic         w_is_prefix_opcode;
	logic         w_is_mem_rd_opcode;
	logic         w_is_mem_wr_opcode;
	logic         w_is_io_rd_opcode;
	logic         w_is_io_wr_opcode;
	logic         w_is_reg_alu_opcode;
	logic         w_is_block_op_opcode;
	logic         w_is_stack_op_opcode;
	logic         w_is_branch_op_opcode;
	logic         w_is_indexed_prefix;
	logic         w_is_cb_prefixed;
	logic         w_is_ed_prefixed;

	assign w_wait_stall  = ~i_wait_n;
	assign w_int_request = ~i_int_n;
	assign w_nmi_request = ~i_nmi_n;
	assign w_busrq_request = ~i_busrq_n;
	assign w_is_prefix_opcode = (r_ir_q == 8'hDD) || (r_ir_q == 8'hFD) ||
	                            (r_ir_q == 8'hED) || (r_ir_q == 8'hCB);
	assign w_is_cb_prefixed = (r_prefix_q == 8'hCB);
	assign w_is_ed_prefixed = (r_prefix_q == 8'hED);
	assign w_is_indexed_prefix = (r_prefix_q == 8'hDD) || (r_prefix_q == 8'hFD);
	assign w_is_mem_rd_opcode = (r_ir_q == 8'h3A) || (r_ir_q == 8'h2A) ||
	                            (r_ir_q == 8'h7E) || (r_ir_q == 8'h46) ||
	                            (r_ir_q == 8'h4E) || (r_ir_q == 8'h56) ||
	                            (r_ir_q == 8'h5E) || (r_ir_q == 8'h66) ||
	                            (r_ir_q == 8'h6E) || (r_ir_q == 8'h7C) ||
	                            (r_ir_q == 8'h7D);
	assign w_is_mem_wr_opcode = (r_ir_q == 8'h32) || (r_ir_q == 8'h22) ||
	                            (r_ir_q == 8'h70) || (r_ir_q == 8'h71) ||
	                            (r_ir_q == 8'h72) || (r_ir_q == 8'h73) ||
	                            (r_ir_q == 8'h74) || (r_ir_q == 8'h75) ||
	                            (r_ir_q == 8'h77);
	assign w_is_io_rd_opcode = (r_ir_q == 8'hDB) ||
	                           (w_is_ed_prefixed && (r_ir_q == 8'hA2 || r_ir_q == 8'hB2));
	assign w_is_io_wr_opcode = (r_ir_q == 8'hD3) ||
	                           (w_is_ed_prefixed && (r_ir_q == 8'h92 || r_ir_q == 8'h93));
	assign w_is_reg_alu_opcode = (r_ir_q[7:6] == 2'b10) || (r_ir_q == 8'h04) ||
	                             (r_ir_q == 8'h0C) || (r_ir_q == 8'h14) ||
	                             (r_ir_q == 8'h1C) || (r_ir_q == 8'h24) ||
	                             (r_ir_q == 8'h2C) || (r_ir_q == 8'h34) ||
	                             (r_ir_q == 8'h3C);
	assign w_is_block_op_opcode = w_is_ed_prefixed &&
	                             ((r_ir_q == 8'hA0) || (r_ir_q == 8'hA1) ||
	                              (r_ir_q == 8'hA8) || (r_ir_q == 8'hA9) ||
	                              (r_ir_q == 8'hB0) || (r_ir_q == 8'hB1) ||
	                              (r_ir_q == 8'hB8) || (r_ir_q == 8'hB9));
	assign w_is_stack_op_opcode = (r_ir_q == 8'hC1) || (r_ir_q == 8'hD1) ||
	                             (r_ir_q == 8'hE1) || (r_ir_q == 8'hF1) ||
	                             (r_ir_q == 8'hC5) || (r_ir_q == 8'hD5) ||
	                             (r_ir_q == 8'hE5) || (r_ir_q == 8'hF5);
	assign w_is_branch_op_opcode = (r_ir_q == 8'h18) || (r_ir_q == 8'h20) ||
	                              (r_ir_q == 8'h28) || (r_ir_q == 8'h30) ||
	                              (r_ir_q == 8'h38) || (r_ir_q == 8'h10) ||
	                              (r_ir_q == 8'hC3) || (r_ir_q == 8'hC2) ||
	                              (r_ir_q == 8'hCA) || (r_ir_q == 8'hD2) ||
	                              (r_ir_q == 8'hDA) || (r_ir_q == 8'hE2) ||
	                              (r_ir_q == 8'hEA) || (r_ir_q == 8'hF2) ||
	                              (r_ir_q == 8'hFA);

	always_comb begin : Z80_CONTROL
		r_state_next = r_state_q;
		r_pc_next = r_pc_q;
		r_ir_next = r_ir_q;
		r_prefix_next = r_prefix_q;

		o_dat = '0;
		o_adr = r_pc_q;
		o_m1_n = 1'b1;
		o_mreq_n = 1'b1;
		o_iorq_n = 1'b1;
		o_rd_n = 1'b1;
		o_wr_n = 1'b1;
		o_rfsh_n = 1'b1;
		o_halt_n = 1'b1;
		o_busak_n = 1'b1;

		if (w_busrq_request) begin
			o_busak_n = 1'b0;
			o_adr = '0;
		end else begin
			unique case (r_state_q)
				S_FETCH: begin
					o_m1_n = 1'b0;
					o_mreq_n = 1'b0;
					o_rd_n = 1'b0;
					o_rfsh_n = 1'b0;
					o_adr = r_pc_q;

					if (!w_wait_stall) begin
						r_ir_next = i_dat;
						r_pc_next = r_pc_q + A'(16'd1);
						if ((i_dat == 8'hDD) || (i_dat == 8'hFD) ||
						    (i_dat == 8'hED) || (i_dat == 8'hCB)) begin
							r_prefix_next = i_dat;
							r_state_next = S_PREFIX;
						end else begin
							r_prefix_next = '0;
							r_state_next = S_DECODE;
						end
					end
				end

				S_PREFIX: begin
					o_m1_n = 1'b0;
					o_mreq_n = 1'b0;
					o_rd_n = 1'b0;
					o_rfsh_n = 1'b0;
					o_adr = r_pc_q;

					if (!w_wait_stall) begin
						r_ir_next = i_dat;
						r_pc_next = r_pc_q + A'(16'd1);
						if ((i_dat == 8'hDD) || (i_dat == 8'hFD) ||
						    (i_dat == 8'hED) || (i_dat == 8'hCB)) begin
							r_prefix_next = i_dat;
							r_state_next = S_PREFIX;
						end else begin
							r_prefix_next = '0;
							r_state_next = S_DECODE;
						end
					end
				end

				S_DECODE: begin
					o_adr = r_pc_q;

					unique case (r_ir_q)
						8'h00: begin
							r_state_next = S_FETCH;
						end

						8'h76: begin
							r_state_next = S_HALT;
						end

						8'hCB, 8'hDD, 8'hED, 8'hFD: begin
							r_state_next = S_PREFIX;
						end

						8'h3A, 8'h2A: begin
							r_state_next = S_MEM_RD;
						end

						8'h32, 8'h22: begin
							r_state_next = S_MEM_WR;
						end

						8'hDB: begin
							r_state_next = S_IO_RD;
						end

						8'hD3: begin
							r_state_next = S_IO_WR;
						end

						8'hC1, 8'hD1, 8'hE1, 8'hF1,
						8'hC5, 8'hD5, 8'hE5, 8'hF5: begin
							r_state_next = S_MEM_RD;
						end

						8'h18, 8'h20, 8'h28, 8'h30, 8'h38,
						8'h10, 8'hC3, 8'hC2, 8'hCA, 8'hD2,
						8'hDA, 8'hE2, 8'hEA, 8'hF2, 8'hFA: begin
							r_state_next = S_EXEC;
						end

						8'h04, 8'h0C, 8'h14, 8'h1C,
						8'h24, 8'h2C, 8'h34, 8'h3C: begin
							r_state_next = S_EXEC;
						end

						default: begin
							r_state_next = S_EXEC;
						end
					endcase
				end

				S_EXEC: begin
					o_adr = r_pc_q;
					if (w_is_reg_alu_opcode || w_is_stack_op_opcode ||
					    w_is_branch_op_opcode || w_is_block_op_opcode ||
					    w_is_cb_prefixed) begin
						r_state_next = S_FETCH;
					end else if (w_is_mem_rd_opcode) begin
						r_state_next = S_MEM_RD;
					end else if (w_is_mem_wr_opcode) begin
						r_state_next = S_MEM_WR;
					end else if (w_is_io_rd_opcode) begin
						r_state_next = S_IO_RD;
					end else if (w_is_io_wr_opcode) begin
						r_state_next = S_IO_WR;
					end else begin
						r_state_next = S_FETCH;
					end
					r_prefix_next = '0;
				end

				S_MEM_RD: begin
					o_mreq_n = 1'b0;
					o_rd_n = 1'b0;
					o_adr = r_pc_q;

					if (!w_wait_stall) begin
						r_state_next = S_EXEC;
					end
				end

				S_MEM_WR: begin
					o_mreq_n = 1'b0;
					o_wr_n = 1'b0;
					o_adr = r_pc_q;
					o_dat = i_dat;

					if (!w_wait_stall) begin
						r_state_next = S_EXEC;
					end
				end

				S_IO_RD: begin
					o_iorq_n = 1'b0;
					o_rd_n = 1'b0;
					o_adr = r_pc_q;

					if (!w_wait_stall) begin
						r_state_next = S_EXEC;
					end
				end

				S_IO_WR: begin
					o_iorq_n = 1'b0;
					o_wr_n = 1'b0;
					o_adr = r_pc_q;
					o_dat = i_dat;

					if (!w_wait_stall) begin
						r_state_next = S_EXEC;
					end
				end

				S_HALT: begin
					o_halt_n = 1'b0;
					o_adr = r_pc_q;
					o_m1_n = 1'b1;
					o_mreq_n = 1'b1;
					o_iorq_n = 1'b1;
					o_rd_n = 1'b1;
					o_wr_n = 1'b1;
					o_rfsh_n = 1'b1;

					if (w_nmi_request || w_int_request) begin
						r_prefix_next = '0;
						r_state_next = S_FETCH;
					end
				end

				default: begin
					r_state_next = S_FETCH;
				end
			endcase
		end
	end

	always_ff @(posedge i_clk, negedge i_rstn) begin : Z80_TOP_LEVEL
		if (!i_rstn) begin
			r_state_q <= S_FETCH;
			r_pc_q <= '0;
			r_ir_q <= '0;
			r_prefix_q <= '0;
		end else begin
			r_state_q <= r_state_next;
			r_pc_q <= r_pc_next;
			r_ir_q <= r_ir_next;
			r_prefix_q <= r_prefix_next;
		end
	end : Z80_TOP_LEVEL

endmodule : z80
`default_nettype wire
