`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company:  Arizona State University
// Engineer: Nishitha Reddy Vankeyreddy, Kyle D. Gilsdorf
//
// Create Date:    13:30:14 10/08/2014
// Design Name:    Intel 4004 CPU
// Module Name:    I4004_CtrlAddrReg
// Project Name:   MCS4
// Description:    Control for Address and Index Registers.
//                 Manages the 16x4-bit index register file, program counter
//                 updates, multi-cycle instruction sequencing, and subroutine
//                 stack control (JMS push / BBL pop).
//
// Revision: 0.03 - Added BBL, XCH, SRC, FIN; integrated stack push/pop.
//////////////////////////////////////////////////////////////////////////////////
module I4004_CtrlAddrReg (
	// Clock and reset
	input  wire        clk_i,
	input  wire        reset_b_i,
	// Timing signals from I4004_TmgCtrl
	input  wire        A1,           // Lower 4-bit address to ROM
	input  wire        A2,           // Middle 4-bit address to ROM
	input  wire        A3,           // Higher 4-bit address to ROM
	input  wire        M1,           // OPR to CPU
	input  wire        M2,           // OPA to CPU and ROM/RAM if IO
	input  wire        X1,           // Execution phase 1
	input  wire        X2,           // Data/address to RAM/ROM if IO or SRC
	input  wire        X3,           // Address to RAMs if SRC
	// Other inputs
	input  wire        test,
	input  wire        carry,
	input  wire [3:0]  acc,
	// Input from the instruction register
	input  wire [3:0]  opa,
	input  wire [3:0]  opr,
	input  wire [3:0]  opa_d,
	input  wire [3:0]  opr_d,
	// Inputs from instruction decoder
	input  wire        nop,
	input  wire        jcn,
	input  wire        fim,
	input  wire        ldm,
	input  wire        jun,
	input  wire        jms,
	input  wire        isz,
	input  wire        jin,
	input  wire        inc,
	input  wire        bbl,
	input  wire        xch,
	input  wire        src,
	input  wire        fin,
	input  wire        ld,
	input  wire        add_instr,
	input  wire        sub_instr,
	// Stack interface
	input  wire [11:0] stack_addr_i,  // Return address from stack top
	output reg         stack_push_o,  // Push current PC+2 onto stack
	output reg         stack_pop_o,   // Pop return address from stack
	output reg  [11:0] stack_data_o,  // Address to push onto stack
	// Outputs
	output reg [11:0]  ProgramCounter,
	output reg [3:0]   index_reg,
	output reg [3:0]   acc_imm,
	output reg         double_cycle
);

	/************* Temporary registers declaration **********************/
	reg [11:0] temp_ProgramCounter;
	reg [3:0]  int_index_reg [15:0];
	reg        int_double_cycle;
	reg [3:0]  temp_jun;
	reg        jmp_jcn;
	reg [3:0]  jmp_cond;
	reg [3:0]  double_cycle_store; // Stores OPR of first cycle to identify instruction during second cycle
	/************* Integers declarations ********************************/
	integer pair_1;
	integer pair_2;
	integer i;
	/********************************************************************/

	always @(posedge clk_i or negedge reset_b_i) begin
		if (~reset_b_i) begin
			for (i = 0; i < 16; i = i + 1)
				int_index_reg[i] <= 4'd0;
			temp_ProgramCounter <= 12'd0;
			ProgramCounter      <= 12'd0;
			index_reg           <= 4'd0;
			acc_imm             <= 4'd0;
			double_cycle        <= 1'b0;
			int_double_cycle    <= 1'b0;
			temp_jun            <= 4'd0;
			jmp_jcn             <= 1'b0;
			jmp_cond            <= 4'd0;
			double_cycle_store  <= 4'd0;
			stack_push_o        <= 1'b0;
			stack_pop_o         <= 1'b0;
			stack_data_o        <= 12'd0;
		end else begin
			// Default: de-assert single-cycle stack strobes
			stack_push_o <= 1'b0;
			stack_pop_o  <= 1'b0;

			if (X1) begin
				// Output selected index register value during X1 so it is
				// stable for the accumulator to sample on the next edge (X2).
				index_reg <= int_index_reg[opa];

				if (!int_double_cycle) begin
					//------------------------------------------------------
					// Single-cycle or first cycle of double-cycle instruction
					//------------------------------------------------------
					if (nop) begin
						temp_ProgramCounter <= temp_ProgramCounter + 12'd1;
					end else if (inc) begin
						int_index_reg[opa] <= int_index_reg[opa] + 4'd1;
						temp_ProgramCounter <= temp_ProgramCounter + 12'd1;
					end else if (jcn) begin
						int_double_cycle    <= 1'b1;
						jmp_cond            <= opa;
						double_cycle_store  <= opr;
						temp_ProgramCounter <= temp_ProgramCounter + 12'd1;
					end else if (fim) begin
						int_double_cycle    <= 1'b1;
						pair_1              <= {opa[3:1], 1'b0}; // even register
						pair_2              <= {opa[3:1], 1'b1}; // odd register
						double_cycle_store  <= opr;
						temp_ProgramCounter <= temp_ProgramCounter + 12'd1;
					end else if (ldm) begin
						acc_imm             <= opa;
						temp_ProgramCounter <= temp_ProgramCounter + 12'd1;
					end else if (jun) begin
						int_double_cycle    <= 1'b1;
						temp_jun            <= opa;
						double_cycle_store  <= opr;
						temp_ProgramCounter <= temp_ProgramCounter + 12'd1;
					end else if (jin) begin
						// PC = {PC[11:8], reg_pair}
						temp_ProgramCounter <= {temp_ProgramCounter[11:8],
						                        int_index_reg[{opa[3:1], 1'b0}],
						                        int_index_reg[{opa[3:1], 1'b1}]};
					end else if (isz) begin
						int_index_reg[opa]  <= int_index_reg[opa] + 4'd1;
						double_cycle_store  <= opr;
						if ((int_index_reg[opa] + 4'd1) != 4'd0) begin
							int_double_cycle    <= 1'b1;
							temp_ProgramCounter <= temp_ProgramCounter + 12'd1;
						end else begin
							temp_ProgramCounter <= temp_ProgramCounter + 12'd2;
						end
					end else if (jms) begin
						// Push return address (PC+2) onto stack
						stack_push_o        <= 1'b1;
						stack_data_o        <= temp_ProgramCounter + 12'd2;
						int_double_cycle    <= 1'b1;
						temp_jun            <= opa;
						double_cycle_store  <= opr;
						temp_ProgramCounter <= temp_ProgramCounter + 12'd1;
					end else if (bbl) begin
						// Branch back: pop return address, load OPA to accumulator
						stack_pop_o         <= 1'b1;
						temp_ProgramCounter <= stack_addr_i;
						acc_imm             <= opa; // OPA data loaded to accumulator via acc_imm
					end else if (xch) begin
						// Exchange accumulator and register: write acc to register
						int_index_reg[opa]  <= acc;
						// index_reg output already provides old reg value to accumulator
						temp_ProgramCounter <= temp_ProgramCounter + 12'd1;
					end else if (ld || add_instr || sub_instr) begin
						// LD/ADD/SUB: index_reg already output above, just advance PC
						temp_ProgramCounter <= temp_ProgramCounter + 12'd1;
					end else if (src) begin
						// SRC: register pair contents sent on bus during X2/X3
						// I4004_IoBuffCtrl handles the actual data routing
						temp_ProgramCounter <= temp_ProgramCounter + 12'd1;
					end else if (fin) begin
						// FIN: Fetch Indirect from ROM via register pair 0
						// Register pair 0 address sent to ROM; result loaded on next cycle
						int_double_cycle    <= 1'b1;
						pair_1              <= {opa[3:1], 1'b0};
						pair_2              <= {opa[3:1], 1'b1};
						double_cycle_store  <= opr;
						// Do not advance PC — the address phase re-uses the current PC
					end else begin
						// All other single-cycle instructions: just advance PC
						temp_ProgramCounter <= temp_ProgramCounter + 12'd1;
					end
				end else begin
					//------------------------------------------------------
					// Second cycle of double-cycle instructions.
					// opr/opa now contain the second word (address data).
					// Use double_cycle_store to identify the instruction.
					//------------------------------------------------------
					int_double_cycle <= 1'b0;

					if (double_cycle_store == 4'b0001) begin // JCN
						jmp_jcn = (jmp_cond[2] & (acc == 4'd0)) |
						          (jmp_cond[1] & carry)          |
						          (jmp_cond[0] & ~test);
						if (jmp_cond[3]) jmp_jcn = ~jmp_jcn; // C1: invert condition
						if (jmp_jcn)
							temp_ProgramCounter <= {temp_ProgramCounter[11:8], opr, opa};
						else
							temp_ProgramCounter <= temp_ProgramCounter + 12'd1;
					end else if (double_cycle_store == 4'b0010) begin // FIM
						int_index_reg[pair_1] <= opr;
						int_index_reg[pair_2] <= opa;
						temp_ProgramCounter   <= temp_ProgramCounter + 12'd1;
					end else if (double_cycle_store == 4'b0100) begin // JUN
						temp_ProgramCounter <= {temp_jun, opr, opa};
					end else if (double_cycle_store == 4'b0101) begin // JMS
						temp_ProgramCounter <= {temp_jun, opr, opa};
					end else if (double_cycle_store == 4'b0111) begin // ISZ
						temp_ProgramCounter <= {temp_ProgramCounter[11:8], opr, opa};
					end else if (double_cycle_store == 4'b0011) begin // FIN (2nd cycle)
						// Data from ROM bus (opr:opa) loaded into target register pair
						int_index_reg[pair_1] <= opr;
						int_index_reg[pair_2] <= opa;
						temp_ProgramCounter   <= temp_ProgramCounter + 12'd1;
					end else begin
						temp_ProgramCounter <= temp_ProgramCounter + 12'd1;
					end
				end
			end

			// Output program counter (updates one cycle after temp_ProgramCounter changes)
			ProgramCounter <= temp_ProgramCounter;
			// Output double-cycle status
			double_cycle   <= int_double_cycle;
		end
	end

endmodule

