`timescale 1ns / 1ps

////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer:
//
// Create Date:   18:29:33 09/13/2014
// Design Name:   TimingAndControl
// Module Name:   C:/Users/msivaraj/Downloads/Intel4004-2014-09-13/Intel4004/DES/tb_TimingAndControl.v
// Project Name:  Intel4004
// Target Device:  
// Tool versions:  
// Description: 
//
// Verilog Test Fixture created by ISE for module: TimingAndControl
//
// Dependencies:
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
////////////////////////////////////////////////////////////////////////////////

module tb_TimingAndControl;

	// Inputs
	reg PH1;
	reg PH2;
	reg RESET;

	// Outputs
	wire SYNC;
	wire A1;
	wire A2;
	wire A3;
	wire M1;
	wire M2;
	wire X1;
	wire X2;
	wire X3;

	// Instantiate the Unit Under Test (UUT)
	TimingAndControl uut (
		.PH1(PH1), 
		.PH2(PH2), 
		.RESET(RESET), 
		.SYNC(SYNC), 
		.A1(A1), 
		.A2(A2), 
		.A3(A3), 
		.M1(M1), 
		.M2(M2), 
		.X1(X1), 
		.X2(X2), 
		.X3(X3)
	);

	initial begin
		// Initialize Inputs
		PH1 = 0;
		PH2 = 0;
		RESET = 0;

		// Wait 100 ns for global reset to finish
		#2;
        RESET = 1;
		 
		#5 RESET = 0;
		// Add stimulus here
		
	end
      
		always  
		#10 PH2 <=  ! PH2;
		
endmodule

