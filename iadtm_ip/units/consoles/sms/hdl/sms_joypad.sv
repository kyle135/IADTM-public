//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sms_joypad.sv
//  Module:      sms_joypad
//  Description:
//      The two SMS control pads, packed into the bytes the Z80 reads at I/O ports $DC
//      and $DD. An SMS pad is six switches on a DE-9 with no logic in it, so this is
//      wiring only: no clock, no state.
//
//      Each pad comes in with pressed = 1:
//          [0] Up  [1] Down  [2] Left  [3] Right  [4] Button 1  [5] Button 2
//
//      The ports read 0 for a pressed switch, as on the console:
//          $DC: [0] P1 Up    [1] P1 Down  [2] P1 Left  [3] P1 Right
//               [4] P1 Btn 1 [5] P1 Btn 2 [6] P2 Up    [7] P2 Down
//          $DD: [0] P2 Left  [1] P2 Right [2] P2 Btn 1 [3] P2 Btn 2
//               [4] Reset button, [5] unused, [6] TH-A, [7] TH-B: all read 1 (no reset
//               button, no light gun)
//
//      Pause is not a pad switch on the SMS (it is on the console and drives NMI), so
//      it does not pass through here.
//  Date:        2026-12-18
//---------------------------------------------------------------------------------------
`default_nettype none
module sms_joypad
(   //------------------------------------------//---------------------------------------
    // Pads (pressed = 1)                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [5:0]   i_pad1,                 // Player 1: {B2, B1, Right, Left, Down, Up}
    input  wire [5:0]   i_pad2,                 // Player 2: {B2, B1, Right, Left, Down, Up}
    //------------------------------------------//---------------------------------------
    // Port bytes (0 = pressed)                 // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [7:0]   o_port_dc,              // I/O port $DC
    output wire [7:0]   o_port_dd               // I/O port $DD
);

    assign o_port_dc = ~{i_pad2[1:0], i_pad1[5:0]};
    assign o_port_dd = {4'b1111, ~i_pad2[5:2]};

endmodule : sms_joypad
`default_nettype wire
