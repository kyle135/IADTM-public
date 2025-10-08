`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    14:17:19 10/24/2014 
// Design Name: 
// Module Name:    I4001_TmgCtrl 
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
module I4004_TmgCtrl_beh (
	// Inputs to the timing block
	input  wire       PH1,     // Clock
	input  wire       PH2,     // Clock
	input  wire       RST_B,   // reset signal
	//outputs from the timing block
	output  reg       SYNC_B,  //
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
	always@(posedge PH2, negedge RST_B)			// Address is sent to ROM from CPU
		if (~RST_B)
			timing_state <= SA1;	
		else
			timing_state <= next_timing_state;
	
	/********************state assignments*****************/	
	always@(timing_state) begin
		A1     = 0;
		A2     = 0;
		A3     = 0;
		M1     = 0;
		M2     = 0;
		X1     = 0;
		X2     = 0;
		X3     = 0;
		SYNC_B = 1;
		case(timing_state)
			SA1: begin
				A1 = 1;
				next_timing_state = SA2;
			end
			SA2: begin
				A2 = 1;
				next_timing_state = SA3;
			end
			SA3: begin
				A3 = 1;
				next_timing_state = SM1;
			end
			SM1: begin
				M1 = 1;
				next_timing_state = SM2;
			end
			SM2: begin
				M2 = 1;
				next_timing_state = SX1;
			end
			SX1: begin
				X1 = 1;
				next_timing_state = SX2;
			end
			SX2: begin
				X2 = 1;
				next_timing_state = SX3;
			end
			SX3: begin
				X3 = 1;
				SYNC_B = 0;
				next_timing_state = SA1;
			end
			default: begin
					next_timing_state = SA1;
			end
		endcase
	end


endmodule
