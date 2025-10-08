`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 		Nishitha Reddy Vankeyreddy
// 
// Create Date:    20:01:16 10/06/2014 
// Design Name: 
// Module Name:    In_out_buffers 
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
module In_out_buffers(
    input [3:0] Din,			// data in
	 input write_read,		// obtained from the input-output buffer control 
	 output [3:0] Dout,		// Data sent to OPR and OPA
	 inout [3:0] D);
	 
	 wire XLXN_8;				// required for the negation of clock enable for Din-0
    wire XLXN_9;				// required for the negation of clock enable for Din-1
	 wire XLXN_10;				// required for the negation of clock enable for Din-2
	 wire XLXN_11;				// required for the negation of clock enable for Din-3
	
	/****************Din-0*******************/
	 BUFGCE_1  XLXI_2 (.CE(write_read), 
                      .I(D[0]), 
                      .O(Dout[0]));
	 BUFGCE_1  XLXI_3 (.CE(XLXN_8), 
                      .I(Din[0]), 
                      .O(D[0]));
    INV  XLXI_16 (.I(write_read), 
                  .O(XLXN_8));
						
	/****************Din-1*******************/
	 BUFGCE_1  XLXI_4 (.CE(write_read), 
                      .I(D[1]), 
                      .O(Dout[1]));
	 BUFGCE_1  XLXI_5 (.CE(XLXN_9), 
                      .I(Din[1]), 
                      .O(D[1]));
    INV  XLXI_17 (.I(write_read), 
                  .O(XLXN_9));
						
	/****************Din-2*******************/
	 BUFGCE_1  XLXI_6 (.CE(write_read), 
                      .I(D[2]), 
                      .O(Dout[2]));
    BUFGCE_1  XLXI_7 (.CE(XLXN_10), 
                      .I(Din[2]), 
                      .O(D[2]));
    INV  XLXI_18 (.I(write_read), 
                  .O(XLXN_10));
					
	/****************Din-3*******************/
   BUFGCE_1  XLXI_8 (.CE(write_read), 
                     .I(D[3]), 
                     .O(Dout[3]));
   BUFGCE_1  XLXI_9 (.CE(XLXN_11), 
                     .I(Din[3]), 
                     .O(D[3]));
   INV  XLXI_19 (.I(write_read), 
                 .O(XLXN_11));
endmodule
