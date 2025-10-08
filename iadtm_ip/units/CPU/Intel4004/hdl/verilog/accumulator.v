`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 		Nishitha Reddy Vankeyreddy
// 
// Create Date:    18:39:39 10/06/2014 
// Design Name: 
// Module Name:    adder_accumulator 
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
module adder_accumulator(
	// timing block signals
	input  wire			PH1,										// Clock phase-1
	input  wire			PH2,  									// Clock phase-2
	input  wire			A1,										// Lower 4bit address to ROM
	input  wire			A2,										// Middle 4bit address to ROM
	input  wire			A3,										// Higher 4bit address to ROM
	input  wire			M1,										// OPR to CPU
	input  wire			M2,										// OPA to CPU and ROM's and RAM's if IO
	input  wire			X1,										// OPA out
	input  wire			X2,										// Data /address to RAM's and ROM's if IO or SRC ; Data to CPU is IOR
	input  wire			X3,										// Address to RAM's if SRC
	input  wire			reset,									// reset signal
	//	value of the index register selected
	input wire [3:0] index_reg,
	// value for the imm. value loaded into the acc
	input wire [3:0] acc_imm,
	//inputs coming from the instruction decoder
	input wire add,
	input wire sub,
	input wire ld,
	input wire xch,
	input wire clb,
	input wire clc,
	input wire cma,
	input wire ral,
	input wire rar,
	input wire cmc,
	input wire iac,
	input wire dac,
	input wire stc,
	input wire ldm,
	//outputs sent from the accumulator and adder
	output reg [4:0] acc,
	output reg carry);
	
	/**************temporary registers declaration********************/
	reg [3:0] OPA_A; //this is just a temp internal register , it has nothing to do with OPA !!
	reg [3:0] temp;  // used to store data while changing contents to the accumulator 		
	reg temp_1;		  // used to store the MSB while shifting 
	/*****************************************************************/
	
	always@(posedge PH2)
	begin
		if(reset)													// Reset block
			begin
				acc<= 5'd0;											// The output is set to zero
				carry<= 'd0;											// The carry is also set to zero
			end
		else
			begin
				if (X2)
					begin
						OPA_A <= index_reg;						// instructions begin here 
						if(add) acc <= OPA_A + acc;			// Add instruction
						else if (sub) acc <= OPA_A - acc;	// Sub instruction
						else if(ld)	acc <= OPA_A;				// Load instruction
						else if(xch)								// XCH instruction
								begin
									temp <= OPA_A;
									OPA_A <= acc;
									acc <= temp;
								end
						else if(clb) acc <= 5'b0;				// CLB instruction
						else if(clc) acc[4] <= 0;				// CLC instruction
						else if(iac) acc <= acc + 1; 			// IAC instruction 
						else if(cmc) acc[4] <= ~acc[4];		// CMC instruction
						else if(cma) 								// CMA instruction
								begin
									acc[3] <= ~acc[3];
									acc[2] <= ~acc[2];
									acc[1] <= ~acc[1];
									acc[0] <= ~acc[0];
								end
						else if(ral)								// RAL instruction
								begin
									temp_1 <= acc[4];
									acc <= acc << 1;
									acc[0] <= temp_1;
								end
						else if(rar)								// RAR instruction
								begin
									temp_1 <= acc[4];
									acc <= acc >> 1;
									acc[4] <= temp_1;
								end
						else if(dac) acc <= acc - 5'b00001;	// DAC instruction
						else if(stc) acc[4] <= 1;				// STC instruction
					   else if(ldm) acc <=  acc_imm;			// LDM instruction
						else begin acc<='dx; end 				// To avoid latches
							carry <= acc[4];						// Carry computed 
						end
				end
		end
				
	
endmodule
