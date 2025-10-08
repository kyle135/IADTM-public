`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: Arizona state university
// Engineer: Nishitha Reddy Vankeyreddy
// 
// Create Date:    18:34:10 10/06/2014 
// Design Name:    Intel 4004 CPU
// Module Name:    Timing_Control 
// Project Name: 	 Intel 4004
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
module Timing_Control(

	// Inputs to the timing block
   input  wire         PH1,	// Clock phase-1
	input  wire         PH2,	// Clock phase-2
	input  wire         reset,	// reset signal
	 
	//outputs from the timing block 
	output  reg			A1,		// Lower 4bit address to ROM
	output  reg			A2,		// Middle 4bit address to ROM
	output  reg			A3,		// Higher 4bit address to ROM
	output  reg			M1,		// OPR to CPU
	output  reg			M2,		// OPA to CPU and ROM's and RAM's if IO
	output  reg			X1,		// OPA out
	output  reg			X2,		// Data/address to RAM's and ROM's if IO or SRC ; Data to CPU is IOR
	output  reg			X3);		// Address to RAM's if SRC
	
	parameter 	SA1 = 3'b000,	// Send the lower nibble ---- Address is 12 bits wide
					SA2 = 3'b001,  // send the middle nibble --- Address is 12 bits wide
					SA3 = 3'b010,  // send the upper nibble ---- Address is 12 bits wide
					SM1 = 3'b011,  // Retrieve Nibble 1 of byte instruction
					SM2 = 3'b100,  // Retrieve Nibble 2 of byte instruction
					SX1 = 3'b101,	// not used  
					SX2 = 3'b110,	// Data/Address sent  
					SX3 = 3'b111;	// Address sent to RAM
					
	reg  [02:00] timing_state, next_timing_state;
	
	/*****************next state logic********************/
	always@(posedge PH2)			// Address is sent to ROM from CPU
		if (reset)
			timing_state <= SA1;	
		else
			timing_state <= next_timing_state;
	
	/********************state assignments*****************/	
	always@(timing_state)
		begin
		case(timing_state)
			SA1: begin
					A1 = 1;
					A2 = 0;
					A3 = 0;
					M1 = 0;
					M2 = 0;
					X1 = 0;
					X2 = 0;
					X3 = 0;
					SYNC = 1;
					next_timing_state = SA2;
					end
			SA2: 
					begin
					A1 = 0;
					A2 = 1;
					A3 = 0;
					M1 = 0;
					M2 = 0;
					X1 = 0;
					X2 = 0;
					X3 = 0;
					SYNC = 1;
					next_timing_state = SA3;
					end
			SA3: 
					begin
					A1 = 0;
					A2 = 0;
					A3 = 1;
					M1 = 0;
					M2 = 0;
					X1 = 0;
					X2 = 0;
					X3 = 0;
					SYNC = 1;
					next_timing_state = SM1;
					end
			SM1 :
					begin
					A1 = 0;
					A2 = 0;
					A3 = 0;
					M1 = 1;
					M2 = 0;
					X1 = 0;
					X2 = 0;
					X3 = 0;
					
					SYNC = 1;
					next_timing_state = SM2;
					end
			SM2	: 
					begin
					A1 = 0;
					A2 = 0;
					A3 = 0;
					M1 = 0;
					M2 = 1;
					X1 = 0;
					X2 = 0;
					X3 = 0;
					SYNC = 1;
					next_timing_state = SX1;
					end
			SX1 : 
					begin
					A1 = 0;
					A2 = 0;
					A3 = 0;
					M1 = 0;
					M2 = 0;
					X1 = 1;
					X2 = 0;
					X3 = 0;
					SYNC = 1;
					next_timing_state = SX2;
					end
			SX2 : 
					begin
					A1 = 0;
					A2 = 0;
					A3 = 0;
					M1 = 0;
					M2 = 0;
					X1 = 0;
					X2 = 1;
					X3 = 0;
					SYNC = 1;
					next_timing_state = SX3;
					end

			SX3 :  
					begin
					A1 = 0;
					A2 = 0;
					A3 = 0;
					M1 = 0;
					M2 = 0;
					X1 = 0;
					X2 = 0;
					X3 = 1;
					SYNC = 0;
					next_timing_state = SA1;
					end
					
			default : 
			
			next_timing_state = SA1;
				
		endcase
	end

endmodule
