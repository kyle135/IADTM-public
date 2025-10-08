`timescale 1ns / 1ps

////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer:
//
// Create Date:   19:22:54 09/13/2014
// Design Name:   Control_for_Address_and_Index_registers
// Module Name:   C:/Users/msivaraj/Downloads/Intel4004-2014-09-13/Intel4004/DES/Control_for_Address_and_Index_reg.v
// Project Name:  Intel4004
// Target Device:  
// Tool versions:  
// Description: 
//
// Verilog Test Fixture created by ISE for module: Control_for_Address_and_Index_registers
//
// Dependencies:
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
////////////////////////////////////////////////////////////////////////////////

module Control_for_Address_and_Index_reg;

	// Inputs
	reg sysclk;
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
	reg test;
	reg carry;
	reg [3:0] acc;
	reg [3:0] OPA;
	reg [3:0] OPR;
	reg nop;
	reg jcn;
	reg fim;
	reg ldm;
	reg jun;
	reg jms;
	reg isz;
	reg jin;

	// Outputs
	wire [3:0] add_inc;
	wire [3:0] index_reg;
	wire [3:0] acc_imm;
	wire double_cycle;

	// Instantiate the Unit Under Test (UUT)
	Control_for_Address_and_Index_registers uut (
		.sysclk(sysclk), 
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
		.test(test), 
		.carry(carry), 
		.acc(acc), 
		.OPA(OPA), 
		.OPR(OPR), 
		.nop(nop), 
		.jcn(jcn), 
		.fim(fim), 
		.ldm(ldm), 
		.jun(jun), 
		.jms(jms), 
		.isz(isz), 
		.jin(jin), 
		.add_inc(add_inc), 
		.index_reg(index_reg), 
		.acc_imm(acc_imm), 
		.double_cycle(double_cycle)
	);

	initial begin
		// Initialize Inputs
		sysclk = 0;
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
		test = 0;
		carry = 0;
		acc = 0;
		OPA = 0;
		OPR = 0;
		nop = 0;
		jcn = 0;
		fim = 0;
		ldm = 0;
		jun = 0;
		jms = 0;
		isz = 0;
		jin = 0;

		// Wait 100 ns for global reset to finish
		#100;
        
		// Add stimulus here

	end
      
endmodule

