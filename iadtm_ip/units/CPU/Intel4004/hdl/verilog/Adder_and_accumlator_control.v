`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    20:44:02 09/12/2014 
// Design Name: 
// Module Name:    Adder_and_accumlator_control 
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
module Adder_and_accumlator_control(
	//timing signals
	
	input  wire			PH1,
	input  wire			PH2,
	input  wire			A1,
	input  wire			A2,
	input  wire			A3,
	input  wire			M1,
	input  wire			M2,
	input  wire			X1,
	input  wire			X2,
	input  wire			X3,
	input  wire			reset,
	
	// value of the index register selected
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
	
	output reg [4:0] acc,
	output reg carry
    );
	
	reg [3:0] OPA_A;//this is just a temp internal register , it has nothing to do with OPA !!
	reg [3:0] temp;		
	reg temp_1;		
			
	always @(posedge PH2) 
		begin
			if (reset) 
				begin
				acc <= 5'b00000;
				carry <= 0;
				end
			else
				begin
					if (X2)
						begin
							OPA_A <= index_reg;
							// instructions begin here
							// add;
							if (add)
								begin
									acc <= OPA_A + acc;
								end
							//sub;
							if (sub)
								begin
									acc <= OPA_A - acc;
								end
							//ld;
							if(ld)
								begin
									acc <= OPA_A;
								end 
							//xch;
							if(xch)
								begin
									temp <= OPA_A;
									OPA_A <= acc;
									acc <= temp;
								end
							//clb
							if(clb)
								begin
									acc <= 5'b0;
								end
							//clc
							if(clc)
								begin
									acc[4] <= 0;
								end
							//iac
							if(iac)
								begin
									acc <= acc + 1;
								end
							//cmc
							if(cmc)
								begin
									acc[4] <= ~acc[4];
								end
							//cma
							if(cma)
								begin
									acc[3] <= ~acc[3];
									acc[2] <= ~acc[2];
									acc[1] <= ~acc[1];
									acc[0] <= ~acc[0];
								end
							//ral
							if(ral)
								begin
									temp_1 <= acc[4];
									acc <= acc << 1;
									acc[0] <= temp_1;
								end
							//rar
							if(rar)
								begin
									temp_1 <= acc[4];
									acc <= acc >> 1;
									acc[4] <= temp_1;
								end
							//dac
							if(dac)
								begin
									acc <= acc - 5'b00001;
								end
							//stc
							if(stc)
								begin
									acc[4] <= 1;
								end
							if(ldm)
								begin
									acc <=  acc_imm;
								end
							carry <= acc[4];
							
						end
				end
		end
				
	

endmodule
