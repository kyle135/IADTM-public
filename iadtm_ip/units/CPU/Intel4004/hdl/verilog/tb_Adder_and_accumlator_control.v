`timescale 1ns / 1ps

////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer:
//
// Create Date:   19:16:32 09/13/2014
// Design Name:   Adder_and_accumlator_control
// Module Name:   C:/Users/msivaraj/Downloads/Intel4004-2014-09-13/Intel4004/DES/tb_Adder_and_accumlator_control.v
// Project Name:  Intel4004
// Target Device:  
// Tool versions:  
// Description: 
//
// Verilog Test Fixture created by ISE for module: Adder_and_accumlator_control
//
// Dependencies:
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
////////////////////////////////////////////////////////////////////////////////

module tb_Adder_and_accumlator_control;

	// Inputs
	reg PH1;
	reg PH2;
	reg A1;
	reg A2;
	reg A3;
	reg M1;
	reg M2;
	reg X1;
	reg X2;
	reg X3;
	reg reset;
	reg [3:0] index_reg;
	reg [3:0] acc_imm;
	reg add;
	reg sub;
	reg ld;
	reg xch;
	reg clb;
	reg clc;
	reg cma;
	reg ral;
	reg rar;
	reg cmc;
	reg iac;
	reg dac;
	reg stc;
	reg ldm;

	// Outputs
	wire [4:0] acc;
	wire carry;

	// Instantiate the Unit Under Test (UUT)
	Adder_and_accumlator_control uut (
		.PH1(PH1), 
		.PH2(PH2), 
		.A1(A1), 
		.A2(A2), 
		.A3(A3), 
		.M1(M1), 
		.M2(M2), 
		.X1(X1), 
		.X2(X2), 
		.X3(X3), 
		.reset(reset), 
		.index_reg(index_reg), 
		.acc_imm(acc_imm), 
		.add(add), 
		.sub(sub), 
		.ld(ld), 
		.xch(xch), 
		.clb(clb), 
		.clc(clc), 
		.cma(cma), 
		.ral(ral), 
		.rar(rar), 
		.cmc(cmc), 
		.iac(iac), 
		.dac(dac), 
		.stc(stc), 
		.ldm(ldm), 
		.acc(acc), 
		.carry(carry)
	);

	initial begin
		// Initialize Inputs
		PH1 = 0;
		PH2 = 0;
		A1 = 0;
		A2 = 0;
		A3 = 0;
		M1 = 0;
		M2 = 0;
		X1 = 0;
		X2 = 0;
		X3 = 0;
		reset = 0;
		index_reg = 0;
		acc_imm = 0;
		add = 0;
		sub = 0;
		ld = 0;
		xch = 0;
		clb = 0;
		clc = 0;
		cma = 0;
		ral = 0;
		rar = 0;
		cmc = 0;
		iac = 0;
		dac = 0;
		stc = 0;
		ldm = 0;

		// Wait 100 ns for global reset to finish
		#100;
        
		// Add stimulus here

	end
      
endmodule

