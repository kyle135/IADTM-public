//////////////////////////////////////////////////////////////////////////////////
// Engineer: Kyle D. Gilsdorf
// Create Date: 08:07:29 11/04/2011 
// Design Name: Solution
// Module Name: seg_display 
// Project Name: Lab #1
// Description: The 7-Segment LED Display module drives the 4 separate LED 
// 7-Segment LED Display devices mounted on the FPGA Board.
//
// Dependencies: 
// - my_clock
//
// Revision 0.01 - File Created
// Additional Comments: 
// - I have provided the entire alphabet so that you can change this to display
//   other text as well.
//////////////////////////////////////////////////////////////////////////////////

`timescale 1 ns / 1 ns

module slowclock (
    input  wire clk,        //
    output wire clk_800Hz); //
    
    parameter MSB = 16;
    reg [MSB:0] count1 = 0;

    always@(posedge clk)
        count1 <= count1 + 1;

    assign clk_800Hz = count1[MSB];

endmodule


module seg_display (
    input wire         clk,            // System Clock
    input wire         reset_b,        // Push Button for System Reset.
    /////////////////////////////////////
    // State-Machine Interface
    /////////////////////////////////////
    input wire  [02:00] traffic_state, // 
    /////////////////////////////////////
    // 7-Segment LED Display Interface
    /////////////////////////////////////
    output wire         dp_dis,        // Period Display
    output reg  [03:00] dis_control,   // Select which of the 4x7-Segment LED Displays to activate.
    output reg  [06:00] led_dis);      // Select which of the 7 LED's in the 7-Segment LED Display
                                       // 
    
    parameter RED    = 3'b100;
    parameter YELLOW = 3'b010;
    parameter GREEN  = 3'b001;

    ///////////////////////////
    // 7-Segment LED Display //
    //       aaaaaaaa        //
    //      f         b      //
    //      f         b      //
    //      f         b      //
    //      f         b      //
    //       ggggggggg       //
    //      e         c      //
    //      e         c      //
    //      e         c      //
    //      e         c      //
    //       ddddddddd       //
    ///////////////////////////
    //                   6543210
    //                   gfedcba
    parameter A     = 7'b0000100;
    parameter B     = 7'b0000011;
    parameter C     = 7'b1000110;
    parameter D     = 7'b0100001;
    parameter E     = 7'b0000110;
    parameter F     = 7'b0001110;
    parameter G     = 7'b0010000;
    parameter H     = 7'b0001011;
    parameter I     = 7'b1001111;
    parameter J     = 7'b1100001;
    parameter K     = 7'b0001001;
    parameter L     = 7'b1000111;
    parameter M     = 7'b1101010;
    parameter N     = 7'b0101011;
    parameter O     = 7'b1000000;
    parameter P     = 7'b0001100;
    parameter Q     = 7'b0011000;
    parameter R     = 7'b0101111;
    parameter S     = 7'b0010010;
    parameter T     = 7'b0000111;
    parameter U     = 7'b1000001;
    parameter V     = 7'b1100011;
    parameter W     = 7'b1010101;
    parameter X     = 7'b0001001;
    parameter Y     = 7'b0010001;
    parameter Z     = 7'b0100100;
    parameter empty = 7'b1111111;

   /***********************************************************
    * Signal Declaration                                      *
    ***********************************************************/
	 
    wire        clk_800Hz; 
    reg [01:00] count;

   /***********************************************************
    * Combinational Logic                                     *
    ***********************************************************/
    
	assign dp_dis = 1'b1;

   /***********************************************************
    * Synchronous Logic                                       *
    ***********************************************************/

    always @(posedge clk_800Hz, negedge reset_b)
        if (~reset_b) begin
            count <= 2'd0;
            led_dis <= empty;
				dis_control <= 4'b1111;
        end
        else begin
            count  <= count + 1;
            case(traffic_state)
                // [Requirements] 4 x 7-Segment LED Display:
                // � When the opposing light turns red, the 7-Segment LED display will show "stop". 
                RED:
                    case (count)
                        0 : begin  led_dis <= P;     dis_control <= 4'b1110; end
                        1 : begin  led_dis <= O;     dis_control <= 4'b1101; end 
                        2 : begin  led_dis <= T;     dis_control <= 4'b1011; end  
                        3 : begin  led_dis <= S;     dis_control <= 4'b0111; end
                    endcase
                // [Requirements] 4 x 7-Segment LED Display:
                // � When the opposing light turns yellow, the 7-Segment LED display will show "run-". 
                YELLOW:
                    case (count)
                        0 : begin  led_dis <= empty; dis_control <= 4'b1110; end
                        1 : begin  led_dis <= N;     dis_control <= 4'b1101; end 
                        2 : begin  led_dis <= U;     dis_control <= 4'b1011; end  
                        3 : begin  led_dis <= R;     dis_control <= 4'b0111; end
                    endcase
                // [Requirements] 4 x 7-Segment LED Display:
                // � When the request to walk is processed for the opposing light, the 7-Segment LED 
                //   display will show "go--" once the opposing light turns green. 
                GREEN:
                    case (count)
                        0 : begin  led_dis <= empty; dis_control <= 4'b1110; end
                        1 : begin  led_dis <= empty; dis_control <= 4'b1101; end 
                        2 : begin  led_dis <= O;     dis_control <= 4'b1011; end  
                        3 : begin  led_dis <= G;     dis_control <= 4'b0111; end
                    endcase
                // [Requirements] 4 x 7-Segment LED Display:
                // � If neither traffic direction has a pedestrian currently walking, the 7-Segment
                //   LED display will show "none".
                default:
                    case (count)
                        0 : begin  led_dis <= E;     dis_control <= 4'b1110; end
                        1 : begin  led_dis <= N;     dis_control <= 4'b1101; end 
                        2 : begin  led_dis <= O;     dis_control <= 4'b1011; end  
                        3 : begin  led_dis <= N;     dis_control <= 4'b0111; end
                    endcase
            endcase
        end
        
   /***********************************************************
    * Module Instantiation                                    *
    ***********************************************************/
                
    slowclock
        my_clock (
            .clk       (clk),        // I      50MHz
            .clk_800Hz (clk_800Hz)); // I      800Hz
        
endmodule