`timescale 1ns / 1ps

////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer:
//
// Create Date:   19:50:19 09/13/2014
// Design Name:   cpu_top
// Module Name:   C:/Users/msivaraj/Downloads/Intel4004-2014-09-13/Intel4004/DES/tb_cpu_top.v
// Project Name:  Intel4004
// Target Device:  
// Tool versions:  
// Description: 
//
// Verilog Test Fixture created by ISE for module: cpu_top
//
// Dependencies:
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
////////////////////////////////////////////////////////////////////////////////

module tb_cpu_top;

	// Inputs
	reg PH1;
	reg PH2;
	reg RESET;
	reg test;

	// Outputs
	wire CM_ROM;
	wire [3:0] CM_RAM;
	wire SYNC;

	// Bidirs
	reg [3:0] D;

	// Instantiate the Unit Under Test (UUT)
	cpu_top uut (
		.PH1(PH1), 
		.PH2(PH2), 
		.RESET(RESET), 
		.CM_ROM(CM_ROM), 
		.CM_RAM(CM_RAM), 
		.SYNC(SYNC), 
		.D(D), 
		.test(test)
	);

	initial begin
		// Initialize Inputs
		PH1 = 0;
		PH2 = 0;
		RESET = 0;
		test = 0;
        
		// Wait 100 ns for global reset to finish
		#7;
        RESET = 1;
		 
		#12 RESET = 0;
		// Add stimulus here	
		// a very crude method of testing, DO NOT DO THIS
		 
		 #20 D = 4'b 0010;
		 #20 D = 4'b 1111;
		 #20 D = 4'b 0010;
		 #20 D = 4'b 1111;
		 #20 D = 4'b 0010;
		 #20 D = 4'b 1111;
		 #20 D = 4'b 0010;
		 #20 D = 4'b 1111;
		 #20 D = 4'b 0010;
		 #20 D = 4'b 1111;
		 #20 D = 4'b 0010;
		 #20 D = 4'b 1111;
		 #20 D = 4'b 0010;
		 #20 D = 4'b 1111;
		 #20 D = 4'b 0010;
		 #20 D = 4'b 1111;
		 #20 D = 4'b 0010;
		 #20 D = 4'b 1111;
		 #20 D = 4'b 0010;
		 #20 D = 4'b 1111;
		 #20 D = 4'b 0010;
		 #20 D = 4'b 1111;
		 #20 D = 4'b 0010;
		 #20 D = 4'b 1111;
		 		 

		
	end

		always  
			begin
		#10 PH2 <=  ! PH2;
			end
		
		
		
		
		
		

				
			
		
    
	
		
	 
		
		
		
		




      
endmodule

