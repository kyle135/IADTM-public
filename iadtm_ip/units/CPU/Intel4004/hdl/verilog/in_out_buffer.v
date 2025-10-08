`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date:    23:31:34 09/13/2014 
// Design Name: 
// Module Name:    in_out_buffer 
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
module in_out_buffer(DO, 
                     W_Rb, 
                     DI, 
                     D);

    input [3:0] DO;
    input W_Rb;
   output [3:0] DI;
    inout [3:0] D;
   
   wire XLXN_8;
   wire XLXN_9;
	wire XLXN_10;
	wire XLXN_11;
	
	//D0
   BUFGCE_1  XLXI_2 (.CE(W_Rb), 
                    .I(D[0]), 
                    .O(DI[0]));
   BUFGCE_1  XLXI_3 (.CE(XLXN_8), 
                    .I(DO[0]), 
                    .O(D[0]));
   INV  XLXI_16 (.I(W_Rb), 
               .O(XLXN_8));
					
	//D1
   BUFGCE_1  XLXI_4 (.CE(W_Rb), 
                    .I(D[1]), 
                    .O(DI[1]));
   BUFGCE_1  XLXI_5 (.CE(XLXN_9), 
                    .I(DO[1]), 
                    .O(D[1]));
   INV  XLXI_17 (.I(W_Rb), 
               .O(XLXN_9));
					
	//D2
   BUFGCE_1  XLXI_6 (.CE(W_Rb), 
                    .I(D[2]), 
                    .O(DI[2]));
   BUFGCE_1  XLXI_7 (.CE(XLXN_10), 
                    .I(DO[2]), 
                    .O(D[2]));
   INV  XLXI_18 (.I(W_Rb), 
               .O(XLXN_10));
					
	//D3
   BUFGCE_1  XLXI_8 (.CE(W_Rb), 
                    .I(D[3]), 
                    .O(DI[3]));
   BUFGCE_1  XLXI_9 (.CE(XLXN_11), 
                    .I(DO[3]), 
                    .O(D[3]));
   INV  XLXI_19 (.I(W_Rb), 
               .O(XLXN_11));
					
					
					
endmodule


