`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 		Nishitha Reddy Vankeyreddy
// 
// Create Date:    19:49:00 10/06/2014 
// Design Name: 
// Module Name:    In_Out_Buffer_Control 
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
module In_Out_Buffer_Control(
   // Inputs from the Timing block
	input  wire			A1,	//Lower 4bit address to ROM
	input  wire			A2,	//Middle 4bit address to ROM
	input  wire			A3,	//Higher 4bit address to ROM
	input  wire			M1,	//OPR to CPU
	input  wire			M2,	//OPA to CPU and ROM's and RAM's if IO
	input  wire			X1,	//OPA out
	input  wire			X2,	//Data /address to RAM's and ROM's if IO or SRC ; Data to CPU is IOR
	input  wire			X3,	//Address to RAM's if SRC
	// Outputs from the buffer control
	output wire 		write_read);
	
	wire INSTR_RD = M1 | M2;
	wire MEMRY_RD = X1 | X2 | X3;
	wire ADD_WR   = A1 | A2 | A3 ;

	assign wr_rd = ~ADD_WR | INSTR_RD | MEMRY_RD;

endmodule
