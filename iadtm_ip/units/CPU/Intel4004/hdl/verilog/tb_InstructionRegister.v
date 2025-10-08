`timescale 1ns / 1ps

////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer:
//
// Create Date:   19:32:37 09/13/2014
// Design Name:   InstructionRegister
// Module Name:   C:/Users/msivaraj/Downloads/Intel4004-2014-09-13/Intel4004/DES/tb_InstructionRegister.v
// Project Name:  Intel4004
// Target Device:  
// Tool versions:  
// Description: 
//
// Verilog Test Fixture created by ISE for module: InstructionRegister
//
// Dependencies:
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
////////////////////////////////////////////////////////////////////////////////

module tb_InstructionRegister;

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
	reg [3:0] OPA;
	reg [3:0] OPR;

	// Outputs
	wire [3:0] O_OPA;
	wire [3:0] O_OPR;

	// Instantiate the Unit Under Test (UUT)
	InstructionRegister uut (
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
		.OPA(OPA), 
		.OPR(OPR), 
		.O_OPA(O_OPA), 
		.O_OPR(O_OPR)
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
		OPA = 0;
		OPR = 0;

		// Wait 100 ns for global reset to finish
		#100;
        
		// Add stimulus here

	end
      
endmodule

