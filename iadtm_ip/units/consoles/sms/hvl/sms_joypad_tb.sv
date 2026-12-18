//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sms_joypad_tb.sv
//  Module:      sms_joypad_tb
//  Description:
//      Every combination of the two pads' twelve switches (4,096) through sms_joypad.
//      Each port bit is checked one at a time against the SMS's port table, written out
//      switch by switch here rather than as a packed vector, so a swapped or shifted
//      bit cannot pass by matching the module's own packing.
//  Date:        2026-12-18
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module sms_joypad_tb;

    logic [5:0] pad1, pad2;
    wire  [7:0] port_dc, port_dd;
    int         failures = 0;

    sms_joypad dut (
        .i_pad1    ( pad1    ),
        .i_pad2    ( pad2    ),
        .o_port_dc ( port_dc ),
        .o_port_dd ( port_dd ));

    // Pad bits (pressed = 1)
    localparam int UP = 0, DOWN = 1, LEFT = 2, RIGHT = 3, B1 = 4, B2 = 5;

    task automatic check(input string name, input logic got, input logic pressed);
        if (got !== !pressed) begin                 // A port bit reads 0 when pressed
            failures++;
            if (failures <= 10)
                $display("FAIL: pad1=%b pad2=%b: %s read %b", pad1, pad2, name, got);
        end
    endtask

    initial begin
        for (int i = 0; i < 4096; i++) begin
            {pad2, pad1} = 12'(i);
            #1;
            check("$DC[0] P1 Up",    port_dc[0], pad1[UP]);
            check("$DC[1] P1 Down",  port_dc[1], pad1[DOWN]);
            check("$DC[2] P1 Left",  port_dc[2], pad1[LEFT]);
            check("$DC[3] P1 Right", port_dc[3], pad1[RIGHT]);
            check("$DC[4] P1 B1",    port_dc[4], pad1[B1]);
            check("$DC[5] P1 B2",    port_dc[5], pad1[B2]);
            check("$DC[6] P2 Up",    port_dc[6], pad2[UP]);
            check("$DC[7] P2 Down",  port_dc[7], pad2[DOWN]);
            check("$DD[0] P2 Left",  port_dd[0], pad2[LEFT]);
            check("$DD[1] P2 Right", port_dd[1], pad2[RIGHT]);
            check("$DD[2] P2 B1",    port_dd[2], pad2[B1]);
            check("$DD[3] P2 B2",    port_dd[3], pad2[B2]);
            check("$DD[4] Reset",    port_dd[4], 1'b0);
            check("$DD[5] unused",   port_dd[5], 1'b0);
            check("$DD[6] TH-A",     port_dd[6], 1'b0);
            check("$DD[7] TH-B",     port_dd[7], 1'b0);
        end
        if (failures == 0)
            $display("PASS: sms_joypad_tb: 4096 pad combinations, 16 port bits each");
        else
            $fatal(1, "FAIL: sms_joypad_tb: %0d bad port bits", failures);
        $finish;
    end

endmodule : sms_joypad_tb
`default_nettype wire
