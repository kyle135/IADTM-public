////////////////////////////////////////////////////////////////////////////////////////////////////
// Company: Arizona State University
// Author:   Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Design Name: Solution
// Module Name:  led_display 
// Project Name: Lab 01
// Target Devices: xc3s200-5ft256
// Tool versions: Xilinx ISE 13.3
// Description:  The LED Display module is responsible for controlling the LEDs for one of direction
// of traffic, i.e. either east-west or north south. The module receives a signal from the signal 
// handler (push_2_walk_edge) to indicate a pedestrian is seeking to cross the crosswalk. The output 
// of this signal (op_walk_pending) will blink approximately 4 times a second (125ms on, 125ms off) 
// when a pedestrian is waiting for his request to be serviced. The "walk_in_progress" output will 
// use to indicate when a request is being serviced.
//
// The red, yellow, and green lights will be changed, from red to green to yellow, only when the 
// light transition input signal (next_light) is seen. The signal (next_light) is a single 
// clock-cycle pulse.
//
// +-----+-----+------------------+------------------+----------------------+----------------------+
// | E/W | N/S | Walk Pending E/W | Walk Pending N/S | Walk in Progress E/W | Walk in Progress N/S |
// +-----+-----+------------------+------------------+----------------------+----------------------+
// |     |     | If the user      | If the user      | This output will     | This output will     |
// |     |     | presses the walk | presses the walk | remain OFF ('0') in  | remain OFF ('0') in  | 
// |     |     | button, while in | button, while in | this state.          | this state.          |
// |     |     | the state, the   | the state, the   |                      |                      |
// |     |     | walk pending     | walk pending     |                      |                      |
// |     |     | light will blink | light will blink |                      |                      |
// | RED | RED | until the request| until the request|                      |                      |
// |     |     | is serviced.     | is serviced.     |                      |                      | 
// |     |     |                  |                  |                      |                      |
// |     |     | The request will | The request will |                      |                      |
// |     |     | be serviced the  | be serviced the  |                      |                      |
// |     |     | next time the E/W| next time the N/W|                      |                      |
// |     |     | light turns from | light turns from |                      |                      |
// |     |     | RED to GREEN.    | RED to GREEN.    |                      |                      |
// +-----+-----+------------------+------------------+----------------------+----------------------+
// |     |     | If the user      | If a walk was    | This output will     | If there was a  walk |
// |     |     | presses the walk | pending for N/S, | remain OFF ('0') in  | pending upon entering|
// |     |     | button, while in | this light will  | this state.          | this state, this     | 
// |     |     | the state, the   | be cleared.      |                      | output will be ON    |
// |     |     | walk pending     |                  |                      | ('1'). Otherwise, it |
// |     |     | light will blink | If the N/S Walk  |                      | will be OFF ('0').   |
// |     |     | until the request| button is pressed|                      |                      |
// | RED | GRE | is serviced.     | while in this    |                      |                      |
// |     |     |                  | state, it will be|                      |                      |
// |     |     | The request will | ignored.         |                      |                      |
// |     |     | be serviced the  |                  |                      |                      |
// |     |     | next time the E/W|                  |                      |                      |
// |     |     | light turns from |                  |                      |                      |
// |     |     | RED to GREEN.    |                  |                      |                      |
// +-----+-----+------------------+------------------+----------------------+----------------------+
// |     |     | If the user      | The light will   | This output will     | If there was a walk  |
// |     |     | presses the walk | remain off.      | remain OFF ('0') in  | in progress upon     |
// |     |     | button, while in |                  | this state.          | entering this state, |
// | RED | YEL | this state, the  | If the N/S Walk  |                      | this output will be  |
// |     |     | walk pending     | button is pressed|                      | ON ('1'). Otherwise, |
// |     |     | light will blink | while in this    |                      | it will be OFF ('0').|
// |     |     | until the request| state, it will be|                      |                      |
// |     |     | is serviced.     | ignored.         |                      |                      |
// |     |     |                  |                  |                      |                      |
// |     |     | The request will |                  |                      |                      |
// |     |     | be serviced the  |                  |                      |                      |
// |     |     | next time the E/W|                  |                      |                      |
// |     |     | light turns from |                  |                      |                      |
// |     |     | RED to GREEN.    |                  |                      |                      |
// +-----+-----+------------------+------------------+----------------------+----------------------+
// |     |     | If a walk was    | If the user      | If there was a walk  | This output will     |
// | GRE | RED | pending for E/W, | presses  the walk| pending upon entering| remain OFF ('0') in  |
// |     |     | this light will  | button, while in | this state, this     | this state.          |
// |     |     | be cleared.      | this state, the  | output will be ON    |                      |
// |     |     |                  | walk pending     | ('1'). Otherwise, it |                      |
// |     |     | If the E/W Walk  | light will blink | will be OFF ('0').   |                      |
// |     |     | button is pressed| until the request|                      |                      |
// |     |     | while in this    | is serviced.     |                      |                      |
// |     |     | state, it will be|                  |                      |                      |
// |     |     | ignored.         |                  |                      |                      |
// |     |     |                  |                  |                      |                      |
// |     |     |                  | The request will |                      |                      |
// |     |     |                  | serviced the next|                      |                      |
// |     |     |                  | time the N/S     |                      |                      |
// |     |     |                  | light turns from |                      |                      |
// |     |     |                  | RED to GREEN     |                      |                      |
// +-----+-----+------------------+------------------+----------------------+----------------------+
// | YEL | RED | The light will   | If the user      | If there was a walk  | This output will     |
// |     |     | remain off.      | pressed the walk | pending upon entering| remain OFF ('0') in  |
// |     |     |                  | button, while in | output will be ON    |                      |
// |     |     | If the E/W Walk  | this state, the  | ('1'). Otherwise, it |                      |
// |     |     | button is pressed| walk pending     | will be OFF ('0').   |                      |
// |     |     | while in this    | light will blink |                      |                      |
// |     |     | state, it will be| unit the request |                      |                      |
// |     |     | ignored.         | is serviced.     |                      |                      |
// |     |     |                  |                  |                      |                      |
// |     |     |                  | The request will |                      |                      |
// |     |     |                  | serviced the next|                      |                      |
// |     |     |                  | time the N/S     |                      |                      |
// |     |     |                  | light turns from |                      |                      |
// |     |     |                  | RED to GREEN     |                      |                      |
// +-----+-----+------------------+------------------+----------------------+----------------------+
//
// Dependencies: 
// - None
// Revision: 
// Revision 0.01 - File Created
// Additional Comments: 
//
//////////////////////////////////////////////////////////////////////////////////

`timescale 1ns / 1ns

module led_display (
   ////////////////////////////////
   // Global Signals
   ////////////////////////////////
   input  wire clk,              // 50MHz Clock
   input  wire reset_b,          // Active-Low Reset. All LEDs should glow when asserted.
   ////////////////////////////////
   // Button Handler Interface
   ////////////////////////////////
   input  wire p2w_edge,         // Edged detected button push from pedestrian. Only sampled 
                                 // when the output of this module is RED, i.e. not walking.
   ////////////////////////////////
   // Traffic FSM Control Signals
   ////////////////////////////////
   input  wire next_light,       // A Single Clock-Cycle pulse indicating that the LED output 
                                 // needs to transition to the next clock cycle.
   ////////////////////////////////
   // 7-Segment LED Display Control Signals
   ////////////////////////////////
   output reg   walk_in_progress,// A level signal used to indicate that
   ////////////////////////////////
   // LED Outputs
   ///////////////////////////////
    output wire op_walk_pending, // Indicator that a pedestrian is waiting for his request to 
                                 // walk to be serviced. This light blink will 
    output reg  op_green,        // LED Output to indicate GREEN light is active.
    output reg  op_yellow,       // LED Output to indicate YELLOW light is active.
    output reg  op_red);         // LED Output to indicate RED light is active.

    parameter LIGHT_IS_RED       = 3'b001;
    parameter LIGHT_IS_YELLOW    = 3'b010;
    parameter LIGHT_IS_GREEN     = 3'b100;
    parameter LIGHT_IS_RESET     = 3'b111;
  
    parameter CLOCK_PERIOD  = 20;
    parameter MILLISECOND   = 1000000;
    parameter DELAY_IN_MS   = 125;
    parameter NUM_OF_CLOCKS = (MILLISECOND * DELAY_IN_MS) / CLOCK_PERIOD;
  
    reg     out_of_reset;
    reg     op_walk_pending_blinking;
    reg     op_walk_pending_solid;
    
    integer counter;
  
   /***********************************************************
    * Combinational Logic                                     *
    ***********************************************************/

    assign op_walk_pending = op_walk_pending_blinking & op_walk_pending_solid;

   /***********************************************************
    * Synchronous Logic                                       *
    ***********************************************************/

    always@(posedge clk, negedge reset_b)
        if      (~reset_b)                      {op_red, op_yellow, op_green} <= LIGHT_IS_RESET;
        else if (next_light)                    {op_yellow, op_green, op_red} <= {op_green, op_red, op_yellow};
        else if (op_yellow & op_green & op_red) {op_yellow, op_green, op_red} <= LIGHT_IS_RED;

    always@(posedge clk, negedge reset_b)
        if (~reset_b) begin
            // [Requirements] 2 x 3 LEDs ( Red, Yellow,  Green)  will be used for N-S/E-W
            //                traffic control:
            // o When the reset button is pressed, all LEDs will glow.
            // [Requirements] 1 x push button for system reset:
            // o All LEDs should glow when "reset_b" is asserted, i.e. the reset button 
            //   is pushed, and assume a default state when "reset_b" is de-asserted.
            op_walk_pending_solid <= 1'b0;
            out_of_reset <= 1'b0;
        end
        else if (~out_of_reset) begin
            out_of_reset <= 1'b1;
            op_walk_pending_solid <= 1'b0;
            walk_in_progress <= 1'b0;  
        end
        else if (op_red) begin
            ///////////////////////////////////////////////////////////////////		  
            // The following K-Map assumes that we will always be in the op_red
            // state and handling inputs.
            //
            //             op_walk_pending_solid             
            // +-------+----+------------------------------+ 
            // | next  | p2w \walk_in_progress/walk_pending| 
            // | light | edge \   00     01     11     10  | 
            // +-------+-------+------+------+------+------+  
            // |      0 0      |   0  |   1  |   1  |  0   | 
            // +---------------+------+------+------+------+ 
            // |      0 1      |   1  |   1  |   1  |  1   | 
            // +---------------+------+------+------+------+ 
            // |      1 1      |   0  |   0  |   0  |  0   | 
            // +---------------+------+------+------+------+ 
            // |      1 0      |   0  |   0  |   0  |  0   | 
            // +---------------+------+------+------+------+ 
            ///////////////////////////////////////////////////////////////////
            if      (~next_light &  p2w_edge)                         op_walk_pending_solid <= 1'b1;
				else if (~next_light & ~p2w_edge & op_walk_pending_solid) op_walk_pending_solid <= 1'b1;
				else                                                      op_walk_pending_solid <= 1'b0;
            
            ///////////////////////////////////////////////////////////////////		  
            // The following K-Map assumes that we will always be in the op_red
            // state and handling inputs.
            //
            //             walk_in_progress
            // +-------+----+------------------------------+ 
            // | next  | p2w \walk_in_progress/walk_pending| 
            // | light | edge \   00     01     11     10  | 
            // +-------+-------+------+------+------+------+  
            // |      0 0      |   0  |   0  |   1  |   1  | 
            // +---------------+------+------+------+------+ 
            // |      0 1      |   0  |   0  |   0  |   0  | 
            // +---------------+------+------+------+------+ 
            // |      1 1      |   1  |   1  |   1  |   1  | 
            // +---------------+------+------+------+------+ 
            // |      1 0      |   0  |   1  |   1  |   0  | 
            // +---------------+------+------+------+------+ 
            ///////////////////////////////////////////////////////////////////
            if      (~next_light & ~p2w_edge &  walk_in_progress)     walk_in_progress <= 1'b1;
				else if ( next_light &  p2w_edge)                         walk_in_progress <= 1'b1;
				else if ( next_light &           & op_walk_pending_solid) walk_in_progress <= 1'b1;
				else                                                      walk_in_progress <= 1'b0;
        end			

    // [Requirements] 2 x Push Button to be used as "Push to Walk":
    // o If the button is pressed by pedestrian while he is staring at a RED light, 
    //   the request will be accepted and the outputs "PEND_WALK_NS" or "PEND_WALK_EW"
    //   will blink approximately 4 times a second (125ms on, 125ms off).
    always@(posedge clk or negedge reset_b)
        if (~reset_b) begin
            counter <= 'd0;
            op_walk_pending_blinking <= 1'b0;
        end
        else if (counter == NUM_OF_CLOCKS) begin
            counter <= 0;
            op_walk_pending_blinking <= ~op_walk_pending_blinking;
        end
        else begin
            counter <= counter + 1;
        end

   /***********************************************************
    * Module Instantiation                                    *
    ***********************************************************/

endmodule