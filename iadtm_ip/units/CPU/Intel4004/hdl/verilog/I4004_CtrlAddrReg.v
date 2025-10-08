`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 		 Nishitha Reddy Vankeyreddy
// 
// Create Date:    13:30:14 10/08/2014 
// Design Name: 
// Module Name:    Control_for_address_and_index_register 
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
module I4004_CtrlAddrReg (
	// timing block signals
	input  wire			PH1,  					// Clock phase-1
	input  wire			PH2,  					// Clock phase-2
	input  wire			A1,						// Lower 4bit address to ROM
	input  wire			A2,						// Middle 4bit address to ROM
	input  wire			A3,						// Higher 4bit address to ROM
	input  wire			M1,						// opr to CPU
	input  wire			M2,						// opa to CPU and ROM's and RAM's if IO
	input  wire			X1,						// opa out
	input  wire			X2,						// Data /address to RAM's and ROM's if IO or SRC ; Data to CPU is IOR
	input  wire			X3,						// Address to RAM's if SRC
	input  wire			RST_B,					// reset signal
	//other inputs
	input  wire			test,
	input  wire			carry,
	input  wire	[3:0]	acc,
	//input from the instruction register
	input  wire [3:0] opa,
	input  wire [3:0] opr,
	input  wire [3:0] opa_d,
	input  wire [3:0] opr_d,
	//inputs from instruction decoder
	input wire nop,
	input wire jcn,
	input wire fim,
	input wire ldm,
	input wire jun,
	input wire jms,
	input wire isz,
	input wire jin,
	input wire inc,
	// output address
	output reg [11:00] ProgramCounter, 
	output reg [03:00] index_reg,
	output reg [03:00] acc_imm,
	output reg double_cycle);

	/************* Temporary registers declaration **********************/
	reg [11:00] temp_ProgramCounter;          // PC
	reg [03:00] int_index_reg [15:00]; // internal 4 x 16 registers
	reg         int_double_cycle;      // flag to intiate double cycle instructions
	reg [03:00] temp_jun;              // stores the the upper 4 bits during the first cycle of the jun ins.
	reg         jmp_jcn;               // temp reg to test conditions for jump
	reg [03:00] jmp_cond;              // condition register for jcn reg
	reg [03:0]  double_cycle_store;    // temp registers needed to store values during first cycle of a double cycle
	/************* Integers declarations ********************************/
	integer index_reg_no;
	integer pair_1;                    // stores the number of the first reg of a reg pair
	integer pair_2;                    // stores the number of the second reg of a reg pair
	integer i;
	/********************************************************************/


		
		
		
		
		
		
endmodule

