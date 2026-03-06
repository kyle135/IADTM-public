`timescale 1ns / 1ps

`define BEHAVIORAL

module I4004_Accum (
	// Inputs (alphabetical order
	clk_i, 
	reset_b_i, 
	x2_i, 
	index_reg_i, 
	acc_imm_i,
	add_i,
	clb_i, clc_i, cma_i, cmc_i,
	daa_i, dac_i, dcl_i, 
	iac_i,  
	kbp_i, 
	ld_i, ldm_i,
	nop_i,
	ral_i, rar_i, 
	stc_i, sub_i, 
	tcc_i,   tcs_i,
	xch_i,
	// outputs
	carry_o, acc_o);

	`ifdef BEHAVIORAL
	// timing block signals
	input wire       clk_i;       // Clock phase-2
	input wire       reset_b_i;   // reset signal
	input wire       x2_i;        // 
	input wire [3:0] index_reg_i; // value of the index register selected
	input wire [3:0] acc_imm_i;   // value for the imm. value loaded into the acc
	input wire       add_i;       //inputs coming from the instruction decoder
	input wire       clb_i, clc_i, cma_i, cmc_i;
	input wire       daa_i, dac_i, dcl_i;
	input wire       iac_i;
	input wire       kbp_i;
	input wire       ld_i, ldm_i;
	input wire       nop_i;
	input wire       ral_i, rar_i;
	input wire       stc_i, sub_i;
	input wire       tcc_i, tcs_i;
	input wire       xch_i;
	output reg [3:0] acc_o; // 4-bit accumulator
	output reg       carry_o;

	/**************temporary registers declaration********************/
	reg [3:0] temp;  // used to store data while changing contents to the accumulator       
	reg temp_1;      // used to store the MSB while shifting 
	/*****************************************************************/

	always@ (posedge clk_i, negedge reset_b_i) begin
		if (~reset_b_i) begin
			acc_o <= 0;
			carry_o <= 0;
		end
		else if (x2_i) begin
			if      (add_i) {carry_o, acc_o} <= acc_o + acc_imm_i;
			else if (clb_i) {carry_o, acc_o} <= 0;
			else if (clc_i)  carry_o       <= 0;
			else if (iac_i) {carry_o, acc_o} <= acc_o + 'd1;
			else if (sub_i) {carry_o, acc_o} <= {carry_o, acc_o} + ~acc_imm_i;
			else if (ld_i)            acc_o  <= acc_imm_i;
			else if (cmc_i)  carry_o         <= ~carry_o;
			else if (cma_i)           acc_o  <= ~acc_o;
			else if (ral_i) {carry_o, acc_o} <= {acc_o, carry_o};
			else if (rar_i) {carry_o, acc_o} <= {acc_o[0], carry_o, acc_o[3:1]};
			else if (tcc_i) {carry_o, acc_o} <= {4'b0000, carry_o};
			else if (dac_i) {carry_o, acc_o} <= {carry_o, acc_o} - 'd1;
			else if (stc_i) {carry_o, acc_o} <= {1'd1, acc_o};
			else if (tcs_i == 1) begin 
				if (carry_o == 0)
					{carry_o, acc_o} <= {1'b0, 4'b1001};
				else
					{carry_o, acc_o} <= {1'b0, 4'b1010};
			end
			else if (daa_i) begin
				if (carry_o == 1 || acc_o > 9)
					{carry_o, acc_o} <= acc_o + 'd6;
			end
			else if (kbp_i) begin
				case(acc_o)
					4'b0000: acc_o <= 4'b0000;
					4'b0001: acc_o <= 4'b0001;
					4'b0010: acc_o <= 4'b0010;
					4'b0100: acc_o <= 4'b0011;
					4'b1000: acc_o <= 4'b0100;
					default: acc_o <= 4'b1111;
				endcase
			end   
		end
	end

`endif
endmodule