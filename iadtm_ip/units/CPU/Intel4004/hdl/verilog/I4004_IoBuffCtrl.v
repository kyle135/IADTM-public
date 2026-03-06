`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer:       Nishitha Reddy Vankeyreddy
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
module I4004_IoBuffCtrl (
	// Inputs from the Timing block
	input  wire         a1_i,             // Lower 4bit address to ROM
	input  wire         a2_i,             // Middle 4bit address to ROM
	input  wire         a3_i,             // Higher 4bit address to ROM
	input  wire         m1_i,             // OPR to CPU
	input  wire         m2_i,             // OPA to CPU and ROM's and RAM's if IO
	input  wire         x1_i,             // OPA out
	input  wire         x2_i,             // Data /address to RAM's and ROM's if IO or SRC ; Data to CPU is IOR
	input  wire         x3_i,             // Address to RAM's if SRC
	input  wire [03:00] dataFromCPU_i,    //
	input  wire [11:00] programCounter_i, 
	output wire [03:00] dataToPins_o,     // Outputs from the buffer control
	output wire         outputToPins_o);

	wire instructionRead = m1_i | m2_i;
	wire memoryRead      = x1_i | x2_i | x3_i;
	wire addressWrite    = a1_i | a2_i | a3_i;

	assign outputToPins_o = ~addressWrite | instructionRead | memoryRead;

	assign dataToPins_o = a1_i ? programCounter_i[03:00] :
	a2_i ? programCounter_i[07:04] :
	a3_i ? programCounter_i[11:08] : 
	x2_i ? dataFromCPU_i           :
	x3_i ? dataFromCPU_i           :
	4'd0;

endmodule
