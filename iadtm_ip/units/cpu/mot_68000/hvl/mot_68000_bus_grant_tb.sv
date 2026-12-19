// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
// Gate 9 unit regression for mot_68000_bus_grant (three-wire /BR, /BG, /BGACK
// arbitration), one i_clk per bus state:
//   /BG asserts 3 bus states (1.5 clocks) after /BR is seen, and the processor holds
//   off new cycles from then on; the bus is released only once its own cycle ends
//   /BGACK during our cycle does not take the bus until the cycle ends; /BG negates 3
//   states (1.5 clocks) after it does
//   /BR may drop once /BGACK is asserted; /BGACK negated with /BR idle returns the bus in
//   3 states
//   /BR still asserted when /BGACK negates re-grants the bus, also in 3 states, and the
//   processor gets no cycle in between
//   /BR withdrawn before /BGACK: /BG negates and the processor carries on
module mot_68000_bus_grant_tb;
    logic clk, rst_n;
    logic br_n, bgack_n, cycle_act;
    logic bg_n, hold, release_x;

    mot_68000_bus_grant dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_ce       ( 1'b1          ),
        .i_br_n ( br_n ), .i_bgack_n ( bgack_n ), .o_bg_n ( bg_n ),
        .i_cycle_act ( cycle_act ), .o_hold ( hold ), .o_release ( release_x )
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic tick;
        @(posedge clk);
        #1;
    endtask

    task automatic expect_pins(input string name, input logic bg, input logic h, input logic r);
        if (bg_n !== bg || hold !== h || release_x !== r)
            $fatal(1, "%s: /BG %b hold %b release %b, expected %b %b %b",
                   name, bg_n, hold, release_x, bg, h, r);
    endtask

    // Assert /BR and check /BG follows exactly 3 bus states later.
    task automatic request(input string name);
        br_n = 1'b0;
        for (int i = 0; i < 3; i++) begin
            expect_pins({name, " (synchronising)"}, 1'b1, 1'b0, 1'b0);
            tick;
        end
        if (bg_n !== 1'b0) $fatal(1, "%s: /BG not asserted 3 bus states after /BR", name);
    endtask

    // /BGACK is asserted with no cycle of ours running: /BG negates exactly 3 states later.
    task automatic acknowledge(input string name);
        bgack_n = 1'b0;
        repeat (2) begin
            tick;
            expect_pins({name, " (/BG still asserted)"}, 1'b0, 1'b1, 1'b1);
        end
        tick;
        expect_pins(name, 1'b1, 1'b1, 1'b1);
    endtask

    // Negate /BGACK: the bus stays floated for 2 states and changes hands in the third.
    task automatic give_back(input string name);
        bgack_n = 1'b1;
        repeat (2) begin
            tick;
            expect_pins({name, " (released)"}, 1'b1, 1'b1, 1'b1);
        end
        tick;
    endtask

    initial begin
        rst_n = 1'b0; br_n = 1'b1; bgack_n = 1'b1; cycle_act = 1'b0;
        tick;
        rst_n = 1'b1;
        tick;
        expect_pins("idle", 1'b1, 1'b0, 1'b0);

        // Grant while our own cycle is in progress: hold at once, release only after it.
        cycle_act = 1'b1;
        request("grant during a cycle");
        expect_pins("granted, cycle running", 1'b0, 1'b1, 1'b0);
        bgack_n = 1'b0;                          // premature /BGACK: ignored until our cycle ends
        repeat (3) begin
            tick;
            expect_pins("/BGACK during our cycle", 1'b0, 1'b1, 1'b0);
        end
        cycle_act = 1'b0;
        #1 expect_pins("cycle ended", 1'b0, 1'b1, 1'b1);
        acknowledge("device owns the bus");
        br_n = 1'b1;                             // device drops /BR once it has /BGACK
        repeat (4) begin
            tick;
            expect_pins("device still owns the bus", 1'b1, 1'b1, 1'b1);
        end
        give_back("bus returned");
        expect_pins("bus returned", 1'b1, 1'b0, 1'b0);

        // /BR still asserted when /BGACK negates: re-grant.
        request("second grant");
        expect_pins("granted, idle", 1'b0, 1'b1, 1'b1);
        acknowledge("device owns the bus again");
        tick;
        give_back("/BR still asserted");         // never leaves hold: no cycle of ours
        expect_pins("re-granted", 1'b0, 1'b1, 1'b1);
        acknowledge("device owns the bus a third time");
        br_n = 1'b1;
        give_back("bus returned after the re-grant");
        expect_pins("bus returned after the re-grant", 1'b1, 1'b0, 1'b0);

        // Spurious request: /BR withdrawn before /BGACK.
        request("spurious request");
        br_n = 1'b1;
        tick;
        expect_pins("request withdrawn", 1'b1, 1'b0, 1'b0);

        // /BR pulse shorter than the synchronisation delay never grants.
        br_n = 1'b0;
        tick;
        br_n = 1'b1;
        repeat (4) begin
            tick;
            expect_pins("short /BR pulse", 1'b1, 1'b0, 1'b0);
        end

        $display("[mot_68000_bus_grant_tb] PASS: /BR -> /BG in 1.5 clocks, release after our cycle, /BGACK -> /BG negated and bus returned in 1.5 clocks, re-grant without a cycle of ours, spurious and short requests");
        $finish;
    end
endmodule : mot_68000_bus_grant_tb
`default_nettype wire
