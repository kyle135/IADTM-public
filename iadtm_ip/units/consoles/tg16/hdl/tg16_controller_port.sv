//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        tg16_controller_port.sv
//  Module:      tg16_controller_port
//  Description:
//      A standard two-button TG16 pad, as its multiplexer chip: with CLR (the CPU's output
//      port bit 1) high the four data lines read low; otherwise SEL (bit 0) high gives
//      Up, Right, Down, Left on bits 0-3 and SEL low gives I, II, Select, Run. The lines
//      are active low (a pressed button reads 0).
//  Date:        2026-12-04
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_controller_port
(   //------------------------------------------//---------------------------------------
    // Signals                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [7:0]    i_buttons,            // Pressed = 1: Run Sel II I Left Down Right Up
    input  wire           i_sel,                // Output port bit 0
    input  wire           i_clr,                // Output port bit 1
    output wire  [3:0]    o_data_n              // Input port bits 3:0
);
    assign o_data_n = i_clr ? 4'b0000 : i_sel ? ~i_buttons[3:0] : ~i_buttons[7:4];
endmodule
`default_nettype wire
