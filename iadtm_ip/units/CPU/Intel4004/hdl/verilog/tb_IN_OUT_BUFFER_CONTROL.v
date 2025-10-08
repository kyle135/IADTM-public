`timescale 1ns / 1ps

////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer:
//
// Create Date:   22:39:10 09/13/2014
// Design Name:   IN_OUT_BUFFER_CONTROL
// Module Name:   C:/Users/msivaraj/Downloads/Intel4004-2014-09-13/Intel4004/DES/tb_IN_OUT_BUFFER_CONTROL.v
// Project Name:  Intel4004
// Target Device:  
// Tool versions:  
// Description: 
//
// Verilog Test Fixture created by ISE for module: IN_OUT_BUFFER_CONTROL
//
// Dependencies:
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
////////////////////////////////////////////////////////////////////////////////

module tb_IN_OUT_BUFFER_CONTROL;

	// Inputs
	reg A1;
	reg A2;
	reg A3;
	reg M1;
	reg M2;
	reg X1;
	reg X2;
	reg X3;

	// Outputs
	wire wr_rd;

	// Instantiate the Unit Under Test (UUT)
	IN_OUT_BUFFER_CONTROL uut (
		.A1(A1), 
		.A2(A2), 
		.A3(A3), 
		.M1(M1), 
		.M2(M2), 
		.X1(X1), 
		.X2(X2), 
		.X3(X3), 
		.wr_rd(wr_rd)
	);

	initial begin
		// Initialize Inputs
		A1 = 0;
		A2 = 0;
		A3 = 0;
		M1 = 0;
		M2 = 0;
		X1 = 0;
		X2 = 0;
		X3 = 0;

		// Wait 100 ns for global reset to finish
		#100;
        
		// Add stimulus here

	end
      
endmodule

