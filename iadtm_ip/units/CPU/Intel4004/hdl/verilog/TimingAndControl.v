`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    07:52:53 08/24/2014 
// Design Name: 
// Module Name:    TimingAndControl 
// Project Name: 
// Target Devices: 
// Tool versions: 
// Description: 
//
// Dependencies: 
//
// Revision: 
// Revision 0.01 - File Created
// Additional Comments: 
//
//////////////////////////////////////////////////////////////////////////////////
module TimingAndControl(
	input  wire         PH1,
	input  wire         PH2,
	input  wire         RESET,
	output wire 		  SYNC,

	output wire         A1,
	output wire         A2,
	output wire         A3,
	output wire         M1,
	output wire         M2,
	output wire         X1,
	output wire         X2,
	output wire         X3);

	parameter 	SA1 = 3'b000,
					3'b001 = SA2, 
					3'b010 = SA3, 
					3'b011 = M1,  // Retrieve Nibble 1 of byte instruction
					3'b100 = M2,  // Retrieve Nibble 2 of byte instruction
					3'b101 = X1, 
					3'b110 = X2,
					3'b111 = X3,

	reg  [02:00] timing_sm, next_timing_sm;
	reg [11:00] ProgramCounter;
	

	always@(posedge PH2, posedge RESET)
		if (RESET)
			timing_sm <= SA1;
		else
			timing_sm <= next_timing_sm;
	
	always@(posedge PH2, posedge RESET)
		if (RESET)
			ProgramCounter <= 12'd0;
		else if (A3) // After A3 is executed
			ProgramCounter <= ProgramCounter + 3;
		
	always@*
		case(timing_sm)
			SA1: next_timing_sm = SA2;
			SA2: next_timing_sm = SA3;
			SA3: next_timing_sm = M1;
		endcase


	assign A1 = timing_sm == SA1;
	assign A2 = timing_sm == SA2;
	assign A3 = timing_sm == SA3;
	assign M1 = timing_sm == M1;
	assign M2 = timing_sm == M2;
	assign X1 = timing_sm == X1;
	assign X2    = timing_sm == X2;
	assign X3    = timing_sm == X3;
	assign SYNCH = timing_sm == A3;
	
	assign SYNCH = timing_sm == SA3;

endmodule
