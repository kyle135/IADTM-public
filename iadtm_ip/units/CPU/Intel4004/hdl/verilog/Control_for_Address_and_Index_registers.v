`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    21:45:48 09/12/2014 
// Design Name: 
// Module Name:    Control_for_Address_and_Index_registers 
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
module Control_for_Address_and_Index_registers(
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
	output reg double_cycle
    );
	
	// Internal Registers needed
	reg [11:0] temp_add_inc; // PC
	reg [3:0] int_index_reg [15:0] ;	//intertal 4 x 16 registers
	reg int_double_cycle; // flag to intiate double cycle instructions
	
	
	reg [3:0] temp_jun;// stores the the upper 4 bits during the first cycle of the jun ins.
	reg jmp_jcn; // temp reg to test conditions for jump
	reg [3:0] jmp_cond; // condition register for jcn reg
	reg [3:0] double_cycle_store; // temp registers needed to store values during first cycle of a double cycle 
	
	//integers required for index regesiter selection
	integer index_reg_no=0;
	integer pair_1=0;// stores the number of the first reg of a reg pair
	integer pair_2=0;// stores the number of the second reg of a reg pair
	
	integer i;
	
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
					
					int_double_cycle <=0; // flag to intiate double cycle instructions
					temp_jun <=0;// stores the the upper 4 bits during the first cycle of the jun ins.
					jmp_jcn <=0; // temp reg to test conditions for jump
					jmp_cond <=0; // condition register for jcn reg
					double_cycle_store<=0;
				end
			else
				begin
						if (X1)	
							begin
							
							//decode reg index no
							case(OPA)
										4'b0000: index_reg_no = 0; 
										4'b0001: index_reg_no = 1; 
										4'b0010: index_reg_no = 2; 
										4'b0011: index_reg_no = 3; 
										4'b0100: index_reg_no = 4; 
										4'b0101: index_reg_no = 5;  
										4'b0110: index_reg_no = 6;
										4'b0111: index_reg_no = 7; 
										4'b1000: index_reg_no = 8; 
										4'b1001: index_reg_no = 9; 
										4'b1010: index_reg_no = 10; 
										4'b1011: index_reg_no = 11; 
										4'b1100: index_reg_no = 12; 
										4'b1101: index_reg_no = 13; 
										4'b1110: index_reg_no = 14; 
										4'b1111: index_reg_no = 15; 
										default : index_reg_no = 0;
								endcase	
								
								
								
								// excute the for single cycle instructions or the first cycle of a double cycle instruction
								if(int_double_cycle==0);
									begin
									
										//nop
										if(nop)
											begin
											//add_inc <= add_inc + 12'b0000_0000_0010;
											end
										
										//inc
										if(inc)
											begin
												int_index_reg[index_reg_no] = int_index_reg[index_reg_no] + 1'b1;
											end
										
										//jcn	
										if(jcn)
											begin
											int_double_cycle <=1;
											jmp_cond <= OPA;
											end
											
										//fim
										if(fim==1)
											begin
											pair_1 <= index_reg_no;
											pair_2 <= index_reg_no + 1;
											int_double_cycle <=1;
											end
											
										//ldm
										if(ldm)
											begin
											acc_imm <= OPA;
											end
											
										//jun
										if(jun)
											begin
											int_double_cycle <=1;
											temp_jun <= OPA;
											end
											
										//jin
										if(jin)
											begin
											
											temp_add_inc <= {temp_add_inc[11:8],int_index_reg[index_reg_no-1],int_index_reg[index_reg_no]};
											end
											
										//isz
										if(isz)
											begin 
											int_index_reg[index_reg_no] <= int_index_reg[index_reg_no] + 1;
												if(index_reg[index_reg_no] ==0) 
													begin	
														int_double_cycle <=0;
													end
												else
													begin
														int_double_cycle <=1;	
													end	
											end
											
										//jms
										if(jms)
											begin
												double_cycle_store <= int_index_reg[index_reg_no];
												int_double_cycle <=1;
											end
											
										if(~jin)
											begin
											temp_add_inc <= temp_add_inc + 12'b0000_0000_0010;
											end 
									end
									
								if(int_double_cycle==1)	
									begin
									
										if(fim)
											begin												
												int_index_reg[pair_1] <= OPR;
												int_index_reg[pair_2] <= OPA;
											end
												
										if(jun)
											begin
												temp_add_inc <= {temp_jun,OPR,OPA};
											end
												
										if(jcn)
											begin
												jmp_jcn <= (~jmp_cond[3] & ( (((&acc)==0) & jmp_cond[2])	| ((carry==1)&jmp_cond[1]) | ((test==0)&jmp_cond[0])) )   |   (jmp_cond[3] & ( (((&acc)==1) & ~jmp_cond[2])	| ((carry==0)&~jmp_cond[1]) | ((test==1)&~jmp_cond[0])) ); // crazy boolean equation !
												
													if(jmp_jcn)
														begin
															temp_add_inc <= {temp_add_inc[11:8],OPR,OPA};
														end
											end
												
										if(isz)
											begin
												temp_add_inc <= {temp_add_inc[11:8],OPR,OPA};		
											end
											
										if(jms)
											begin
												temp_add_inc <= {double_cycle_store,OPR,OPA};
											end
											
										int_double_cycle <=0; // reset the double cycle flag
									end	
							
								
							end
							
						
					
					//address being sent to ROM as 4 bits over 3 cycles 
					if (A1)
						begin
							add_inc <= temp_add_inc[3:0];
						end
					if (A2)
						begin
							add_inc <= temp_add_inc[7:4];
						end
					if (A3)
						begin
							add_inc <= temp_add_inc[11:8];
						end
								
				end		
		end
					
endmodule
