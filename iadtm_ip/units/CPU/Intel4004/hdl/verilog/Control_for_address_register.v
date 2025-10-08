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
module Control_for_address_and_index_register(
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
	//other inputs
	input  wire			test,
	input  wire			carry,
	input  wire	[3:0]	acc,
	//input from the instruction register
	input  wire [3:0] OPA,
	input  wire [3:0] OPR,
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
	output reg [3:0] add_inc, 
	output reg [3:0] index_reg,
	output reg [3:0] acc_imm,
	output reg double_cycle);
	
	/************* Temporary registers declaration **********************/
	reg [11:0] temp_add_inc; 									// PC
	reg [3:0] int_index_reg [15:0] ;							// intertal 4 x 16 registers
	reg int_double_cycle; 										// flag to intiate double cycle instructions
	reg [3:0] temp_jun;											// stores the the upper 4 bits during the first cycle of the jun ins.
	reg jmp_jcn; 													// temp reg to test conditions for jump
	reg [3:0] jmp_cond; 											// condition register for jcn reg
	reg [3:0] double_cycle_store; 							// temp registers needed to store values during first cycle of a double cycle
	/************* Integers declarations ********************************/
	integer index_reg_no=0;
	integer pair_1=0;												// stores the number of the first reg of a reg pair
	integer pair_2=0;												// stores the number of the second reg of a reg pair
	integer i;
	/********************************************************************/
	
	always @(posedge PH2) 
		begin
			if (reset) 
				begin
					for (i=0; i<16; i=i+1) int_index_reg[i] <= 4'b0000;
					temp_add_inc <= 12'b0000_0000_0000;
					add_inc <= 0;
					index_reg <= 0;
					acc_imm <=0;
					double_cycle <=0;
					int_double_cycle <=0; 						// flag to intiate double cycle instructions
					temp_jun <=0;									// stores the the upper 4 bits during the first cycle of the jun ins.
					jmp_jcn <=0; 									// temp reg to test conditions for jump
					jmp_cond <=0; 									// condition register for jcn reg
					double_cycle_store<=0;
				end
			else
				begin
						if (X1)	
							begin
								case(OPA)							// decode reg index no
										4'b0000: index_reg_no = 'd0; 
										4'b0001: index_reg_no = 'd1; 
										4'b0010: index_reg_no = 'd2; 
										4'b0011: index_reg_no = 'd3; 
										4'b0100: index_reg_no = 'd4; 
										4'b0101: index_reg_no = 'd5;  
										4'b0110: index_reg_no = 'd6;
										4'b0111: index_reg_no = 'd7; 
										4'b1000: index_reg_no = 'd8; 
										4'b1001: index_reg_no = 'd9; 
										4'b1010: index_reg_no = 'd10; 
										4'b1011: index_reg_no = 'd11; 
										4'b1100: index_reg_no = 'd12; 
										4'b1101: index_reg_no = 'd13; 
										4'b1110: index_reg_no = 'd14; 
										4'b1111: index_reg_no = 'd15; 
										default : index_reg_no = 'd0;
								endcase	
								/**************************************************************************************************************************/
								if(int_double_cycle==0);		// excute the for single cycle instructions or the first cycle of a double cycle instruction
									begin
										if(nop) add_inc <= add_inc + 12'b0000_0000_0010;												// NOP Instruction
										else if(inc) int_index_reg[index_reg_no] = int_index_reg[index_reg_no] + 1'b1;		// INC Instruction
										else if(jcn) 																								// JCN Instruction
											begin
											int_double_cycle <=1;
											jmp_cond <= OPA;
											end
										else if(fim==1)																							// FIM Instruction
											begin
											pair_1 <= index_reg_no;
											pair_2 <= index_reg_no + 1;
											int_double_cycle <=1;
											end
										else if(ldm)	acc_imm <= OPA;																		// LDM Instruction
										else if(jun)																								// JUN instruction
											begin
											int_double_cycle <=1;
											temp_jun <= OPA;
											end
										else if(jin)																								// JIN Instruction
											temp_add_inc <= {temp_add_inc[11:8],int_index_reg[index_reg_no-1],int_index_reg[index_reg_no]};
										else if(isz)																								// ISZ Instruction
											begin 
											int_index_reg[index_reg_no] <= int_index_reg[index_reg_no] + 1;
												if(index_reg[index_reg_no] ==0) int_double_cycle <=0;	
												else int_double_cycle <=1;	
											end
										else if(jms)																								// JMS Instruction
											begin
												double_cycle_store <= int_index_reg[index_reg_no];
												int_double_cycle <=1;
											end
										else if(~jin) temp_add_inc <= temp_add_inc + 12'b0000_0000_0010;							// ~ JIN Instruction
									end																												// End of int_double_cycle	
								/**************************************************************************************************************************/
								if(int_double_cycle==1)	
									begin
										if(fim)																										// FIM Instruction
											begin												
												int_index_reg[pair_1] <= OPR;
												int_index_reg[pair_2] <= OPA;
											end
										else if(jun) temp_add_inc <= {temp_jun,OPR,OPA};												// JUN instruction
										else if(jcn)
											begin
												jmp_jcn <= (~jmp_cond[3] & ( (((&acc)==0) & jmp_cond[2])	| ((carry==1)&jmp_cond[1]) | ((test==0)&jmp_cond[0])) )   |   (jmp_cond[3] & ( (((&acc)==1) & ~jmp_cond[2])	| ((carry==0)&~jmp_cond[1]) | ((test==1)&~jmp_cond[0])) ); // crazy boolean equation !
													if(jmp_jcn) temp_add_inc <= {temp_add_inc[11:8],OPR,OPA};
													else 	begin end 																				// To avoid latches 		
											end	
										else if(isz) temp_add_inc <= {temp_add_inc[11:8],OPR,OPA};									// ISZ Instruction						
										else if(jms) temp_add_inc <= {double_cycle_store,OPR,OPA};									// JMS Instruction	
										int_double_cycle <=0; 																					// Reset the double cycle flag
									end																												// End of int couble cycle=1
							end																														// End of X2	
					/****************************** address being sent to ROM as 4 bits over 3 cycles **************************************************/
					else if (A1) add_inc <= temp_add_inc[3:0];																			// First nibble sent 
					else if (A2) add_inc <= temp_add_inc[7:4];																			// Second nibble sent
					else if (A3) add_inc <= temp_add_inc[11:8];																			// Third nibble sent 
				end																																	// end of else 
		end																																			// end of always block			
endmodule
