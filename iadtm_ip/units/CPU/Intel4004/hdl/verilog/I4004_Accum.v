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
	xhc_i,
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
	input wire       xhc_i;
	output reg [4:0] acc_o; //outputs sent from the accumulator and adder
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
			else if (ld_i)            acc_o  <= acc_imm;
			else if (cmc_i)  carry_o         <= ~carry_o;
			else if (cma_i)           acc_o  <= ~acc_o;
			else if (ral_i) {carry_o, acc_o} <= {acc_o, carry_o};
			else if (rar_i) {carry_o, acc_o} <= {acc_o[0], carry_o, acc_o[3:1]};
			else if (tcc_i) {carry_o, acc_o} <= {4'b0000, carry_o};
			else if (dac_i) {carry_o, acc_o} <= {carry,acc_o} - 'd1;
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
///////////////////////////////////////////////////////////////////////////////
///////////////////////////////////////////////////////////////////////////////
`ifdef STRUCTURAL
	input reset,
	input [3:0] in,
	input x2,
	input clk,
	input add,
	input clb,
	input clc,
	input iac,
	input nop,
	input sub,
	input ld,
	input cmc,
	input cma,
	input ral,
	input rar,
	input tcc,
	input dac,
	input stc,
	input tcs,
	input daa,
	input kbp,
	input dcl,
	output carry,
	output [3:0] acc

	wire [4:0] out0, out1, out2, out3, out4, out5, out6, out7, out8, out9, out10, out11, temp0, temp1, temp2, sum;

	not (cy_bar, carry);
	not (a0_bar, acc[0]);
	not (a1_bar, acc[1]);
	not (a2_bar, acc[2]);
	not (a3_bar, acc[3]);

	mux_5 mux0   (out0, 0, {0,in}, add);
	mux_5 mux1   (out1, out0, 5'b00001, iac);
	mux_5 mux1_2 (temp0, out1, 5'b11110, dac);
	mux_5 mux1_3 (temp1, temp0, {cy_bar,a3_bar,a2_bar,a1_bar,a0_bar},sub);
	adder adder0 (sum, {carry,acc}, temp1); 
	mux_5 mux2   (out2, sum, {0,acc}, clc);
	mux_5 mux3   (out3, out2, 5'b00000, clb);
	mux_5 mux4   (out4, out3, {cy_bar,acc}, cmc);
	mux_5 mux5   (out5, out4, {carry,a3_bar,a2_bar,a1_bar,a0_bar}, cma);
	mux_5 mux6   (out6, out5, {acc[3],acc[2],acc[1],acc[0],carry}, ral);
	mux_5 mux7   (out7, out6, {acc[0],carry,acc[3],acc[2],acc[1]}, rar);
	mux_5 mux8   (temp2, 5'b00000, 5'b00001, carry);
	mux_5 mux9   (out8, out7, temp2, tcc);
	mux_5 mux10  (out9, out8, {1,acc}, stc);
	mux_5 mux11  (out10, out9, {carry,in}, ld);
	mux_5 mux12  (out11, out10, {carry,acc}, nop);

	FDRE Cy(.Q(carry),.C(clk),.CE(x2),.D(out11[4]),.R(reset));
	FDRE ACC3(.Q(acc[3]),.C(clk),.CE(x2),.D(out11[3]),.R(reset));
	FDRE ACC2(.Q(acc[2]),.C(clk),.CE(x2),.D(out11[2]),.R(reset));
	FDRE ACC1(.Q(acc[1]),.C(clk),.CE(x2),.D(out11[1]),.R(reset));
	FDRE ACC0(.Q(acc[0]),.C(clk),.CE(x2),.D(out11[0]),.R(reset));

	`endif
	`ifdef DATAFLOW

	input reset,
	input [3:0] in,
	input x2,
	input clk,
	input add,
	input clb,
	input clc,
	input iac,
	input nop,
	input sub,
	input ld,
	input cmc,
	input cma,
	input ral,
	input rar,
	input tcc,
	input dac,
	input stc,
	input tcs,
	input daa,
	input kbp,
	output carry,
	output [3:0] acc
	);
	wire[4:0] a,b,c,d,e,f,g,h,i,j,k,l,m,n;

	assign a = add ? ({carry, acc}  + {0,in}) : 5'd0; 
	assign b = iac ? ({carry, acc}  +   5'd1) : 5'd0;
	assign c = sub ? ({carry, acc}  +    ~in) : 5'd0;
	assign d = ld  ? {carry,   in}            : 5'd0;
	assign e = cmc ? {~carry, acc}            : 5'd0;
	assign f = cma ? {carry, ~acc}            : 5'd0;
	assign g = ral ? {acc[3], acc[2], acc[1], acc[0],  carry} : 5'd0;
	assign h = rar ? {acc[0], carry,  acc[3], acc[2], acc[1]} : 5'd0;
	assign i = tcc ? {0, carry ? 4'd1 : 4'd0} : 5'd0;
	assign j = dac ? ({carry, acc} - 1) : 5'd0;
	assign k = stc ? ({stc ? 1 : 0, acc}) : 5'd0;
	assign l = clb ? 5'd0 : 5'd0;
	assign m = clc ? {0, acc} : 5'd0;;
	assign n = nop ? {carry, acc} : 5'd0;
	assign o = tcs ? (carry ? 5'b01010 : 5'b01001) : 5'd0;
	assign p = daa ? ((carry ? ({carry, acc} + 6) : 5'd0)) : ((acc > 9) ? ({carry, acc} + 6) : 5'd0);
	assign q = kbp ? ((acc == 0) ? {carry, 4'd0} : 
		((acc == 1) ? {carry, 4'd1} : 
			((acc == 2) ? {carry, 4'd2} :
				((acc == 4) ? {carry, 4'd3} :
					((acc == 8) ? {carry, 4'd4} : {carry, 4'd15}))))) : 5'd0;
	assign {carry,acc} = reset ? 5'd0 : (clk ? (x2 ? (a + b + c + d + e + f + g + h + i + j + k  + l + m + n) : 0) : {carry,acc});

	FDRE Cy  (.Q(carry), .C(clk),.CE(x2),.D(out11[4]),.R(reset));
	FDRE ACC3(.Q(acc[3]),.C(clk),.CE(x2),.D(out11[3]),.R(reset));
	FDRE ACC2(.Q(acc[2]),.C(clk),.CE(x2),.D(out11[2]),.R(reset));
	FDRE ACC1(.Q(acc[1]),.C(clk),.CE(x2),.D(out11[1]),.R(reset));
	FDRE ACC0(.Q(acc[0]),.C(clk),.CE(x2),.D(out11[0]),.R(reset));

	`endif
endmodule