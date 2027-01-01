// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
//---------------------------------------------------------------------------------------
// zedboard_usb_pad (../hdl) against the behavioural USB device of iCESugar_usbhost, a
// low-speed one in each socket: both set up; each button's report (as recorded from the
// real controller) gives its one bit on the right pad and no other; a diagonal; a report
// that is not this controller's is ignored; unplugging releases the buttons and clears
// o_present without touching the other pad. Then a full-speed XInput pad (the AD-T408's
// descriptors) in the bottom socket: each button by position, and its other report
// kinds ignored. Then the GameCube-style controller's reports (as recorded from it): each way of
// its D-pad alone and with a button, its buttons, both sticks, and a keyboard's empty report. Runs in xsim (strengths on the bus).
//---------------------------------------------------------------------------------------
module zedboard_usb_pad_tb;
    localparam int MS = 24_000;                 // Clocks per (shortened) millisecond
    logic clk48 = 0, clk = 0;
    always #(1000.0 / 96.0) clk48 = !clk48;
    always #23.28 clk = !clk;                   // 21.477 MHz console

    wire  p1, n1, p2, n2;
    logic at1 = 0, at2 = 0;
    logic xin = 0;                              // The bottom socket holds the XInput pad
    wire  [11:0] pad1, pad2;
    wire  [1:0]  present;
    wire  [11:0] pp1, pp2;                      // By player
    wire         two;
    wire  [31:0] sticks;
    assign (highz1, weak0) p1 = 1'b0;           // Pad pull-downs
    assign (highz1, weak0) n1 = 1'b0;
    assign (highz1, weak0) p2 = 1'b0;
    assign (highz1, weak0) n2 = 1'b0;

    zedboard_usb_pad #(.MS_CYCLES(MS), .CONNECT_MS(2), .RESET_MS(2), .RECOVER_MS(2), .POLL_MAX_MS(2)) dut (
        .i_clk_100(clk48), .i_clk(clk), .io_usb1_dp(p1), .io_usb1_dn(n1),
        .io_usb2_dp(p2), .io_usb2_dn(n2), .o_pad1(pad1), .o_pad2(pad2), .o_present(present),
        .o_p1(pp1), .o_p2(pp2), .o_two(two), .o_sticks(sticks));
    usb_hid_dev_model #(.LS(1'b1), .HID_PROTOCOL(0), .STALL_SETPROTO(1'b1)) dev1 (.i_attach(at1), .dp(p1), .dn(n1));
    usb_hid_dev_model #(.LS(1'b1), .HID_PROTOCOL(0), .STALL_SETPROTO(1'b1)) dev2 (.i_attach(at2 && !xin), .dp(p2), .dn(n2));
    usb_hid_dev_model #(.LS(1'b0), .MPS0(8), .HID_EP(1), .RPT_LEN(20), .XINPUT(1'b1)) dev3 (.i_attach(at2 && xin), .dp(p2), .dn(n2));
    // XInput report: 00 14, buttons (bytes 2-3), then triggers and sticks at rest
    function automatic logic [255:0] xrpt(input logic [15:0] b);
        return {96'h0, 64'h0000_0000_0000_0000, b, 16'h1400};
    endfunction
    // Each SNES-order bit's XInput button: Up Down Left Right, A(B) B(A) X(Y) Y(X), LB RB Back Start
    logic [15:0] xb [0:11] = '{16'h0001, 16'h0002, 16'h0004, 16'h0008,
                               16'h1000, 16'h2000, 16'h4000, 16'h8000,
                               16'h0100, 16'h0200, 16'h0020, 16'h0010};

    int pass_count = 0, fail_count = 0;
    task automatic check(input bit ok, input string what);
        if (ok) pass_count++; else begin fail_count++; $display("FAIL: %s", what); end
    endtask
    task automatic ms(input int n); repeat (n * MS) @(posedge clk48); endtask
    // Bytes in the order they go over the wire
    function automatic logic [63:0] rpt(input logic [7:0] x, y, b5, b6);
        return {8'h00, b6, b5, 8'h80, 8'h80, 8'h00, y, x};
    endfunction

    function automatic logic [63:0] gc(input logic [7:0] x, y, cx, cy, b5, b6);
        return {8'h00, b6, b5, cy, cx, 8'h00, y, x};
    endfunction
    // A D-pad's eight ways from Up, clockwise: {Right, Left, Down, Up}; A B X Y L R Z Start in the report, and the bit of each
    logic [3:0]  way [0:7]  = '{4'b0001, 4'b1001, 4'b1000, 4'b1010, 4'b0010, 4'b0110, 4'b0100, 4'b0101};
    logic [15:0] gb [0:7]   = '{16'h0040, 16'h0080, 16'h0020, 16'h0010, 16'h0100, 16'h0200, 16'h0400, 16'h2000};
    int          gbit [0:7] = '{4, 6, 5, 7, 8, 9, 10, 11};
    bit          torn = 0;                      // The sticks' bytes never come apart: in the last part all four are alike
    bit          alike = 0;
    always @(posedge clk) if (alike && sticks !== {4{sticks[7:0]}}) torn = 1;

    logic [63:0] r [0:11];
    string       name [0:11] = '{"Up","Down","Left","Right","B","A","Y","X","L","R","Select","Start"};
    initial begin
        r[0] = rpt(8'h7F, 8'h00, 8'h0F, 8'h00);  r[1]  = rpt(8'h7F, 8'hFF, 8'h0F, 8'h00);
        r[2] = rpt(8'h00, 8'h7F, 8'h0F, 8'h00);  r[3]  = rpt(8'hFF, 8'h7F, 8'h0F, 8'h00);
        r[4] = rpt(8'h7F, 8'h7F, 8'h4F, 8'h00);  r[5]  = rpt(8'h7F, 8'h7F, 8'h2F, 8'h00);
        r[6] = rpt(8'h7F, 8'h7F, 8'h8F, 8'h00);  r[7]  = rpt(8'h7F, 8'h7F, 8'h1F, 8'h00);
        r[8] = rpt(8'h7F, 8'h7F, 8'h0F, 8'h01);  r[9]  = rpt(8'h7F, 8'h7F, 8'h0F, 8'h02);
        r[10] = rpt(8'h7F, 8'h7F, 8'h0F, 8'h10); r[11] = rpt(8'h7F, 8'h7F, 8'h0F, 8'h20);
        ms(1);
        check(present == 0 && pad1 == 0 && pad2 == 0, "nothing plugged in, nothing pressed");
        at1 = 1; at2 = 1;
        for (int t = 0; t < 60 && present != 2'b11; t++) ms(1);
        check(present == 2'b11, $sformatf("both set up (%b)", present));
        ms(4);
        check(pad1 == 0 && pad2 == 0, "nothing pressed before the first report");
        for (int k = 0; k < 12; k++) begin
            dev1.queue_report(r[k]); ms(8);
            check(pad1 == 12'(1 << k), $sformatf("%s: top pad %b", name[k], pad1));
            check(pad2 == 0, $sformatf("%s: bottom pad quiet (%b)", name[k], pad2));
        end
        dev1.queue_report(rpt(8'h7F, 8'h7F, 8'h0F, 8'h00)); ms(8);
        check(pad1 == 0, "released");
        dev2.queue_report(rpt(8'h00, 8'hFF, 8'h6F, 8'h00)); ms(8);
        check(pad2 == 12'b0000_0011_0110 && pad1 == 0, $sformatf("bottom: Left Down A B (%b)", pad2));
        check(two && pp1 == 0 && pp2 == pad2, "two pads: the bottom one is player 2");
        dev2.queue_report(64'h0000_0000_0005_0000); ms(8);
        check(pad2 == 12'b0000_0011_0110, "a keyboard's report is ignored");
        dev1.queue_report(r[5]); ms(8);
        at2 = 0; ms(2);
        check(present == 2'b01 && pad2 == 0, $sformatf("bottom unplugged: released (%b %b)", present, pad2));
        check(pad1 == 12'(1 << 5), "top pad still holds A");
        check(!two && pp1 == pad1 && pp2 == 0, "top pad alone is player 1");
        at1 = 0; at2 = 1;
        for (int t = 0; t < 200 && present != 2'b10; t++) ms(1);   // A PC's start, twice (CHANGELOG 7.89)
        ms(4); dev2.queue_report(r[11]); ms(8);
        check(!two && pp1 == 12'(1 << 11) && pp2 == 0, $sformatf("bottom pad alone is player 1 (%b %b)", present, pp1));
        // The XInput pad in the bottom socket
        at2 = 0; ms(2);
        check(present == 2'b00, "bottom unplugged");
        xin = 1; at2 = 1;
        for (int t = 0; t < 200 && present != 2'b10; t++) ms(1);   // A PC's start, twice (CHANGELOG 7.89)
        check(present == 2'b10, $sformatf("XInput pad set up (%b)", present));
        check(dev3.xinit == 1, "XInput start request sent once");
        ms(4);
        check(pad2 == 0, "XInput: nothing pressed before the first report");
        for (int k = 0; k < 12; k++) begin
            dev3.queue_report(xrpt(xb[k])); ms(8);
            check(pad2 == 12'(1 << k), $sformatf("XInput %s: bottom pad %b", name[k], pad2));
        end
        dev3.queue_report(xrpt(16'h00C0)); ms(8);
        check(pad2 == 0, $sformatf("XInput: L3, R3 map to nothing (%b)", pad2));
        dev3.queue_report(xrpt(16'h1005)); ms(8);
        check(pad2 == 12'b0000_0001_0101, $sformatf("XInput: Up Left B together (%b)", pad2));
        dev3.queue_report(256'h00_0000_0003_0301); ms(8);   // LED status report (01 03 ...)
        check(pad2 == 12'b0000_0001_0101, "XInput: an LED report is ignored");
        dev3.queue_report({96'h0, 64'h0000_0000_0000_FFFF, 16'h0000, 16'h1400}); ms(8);
        check(pad2 == 0, "XInput: triggers alone press nothing");
        check(!two && pp1 == pad2, "XInput pad alone is player 1");
        check(sticks == 0, "XInput pad: no sticks");
        // The GameCube-style one in the top socket
        at2 = 0; ms(2); at1 = 1;
        for (int t = 0; t < 200 && present != 2'b01; t++) ms(1);
        ms(4);
        dev1.queue_report(64'h0); ms(8);
        check(pad1 == 0 && sticks == 0, $sformatf("a keyboard at rest is ignored (%b %h)", pad1, sticks));
        dev1.queue_report(gc(8'h80, 8'h80, 8'h80, 8'h80, 8'h0F, 8'h00)); ms(8);
        check(pad1 == 0 && sticks == 0, $sformatf("GameCube style: at rest (%b %h)", pad1, sticks));
        for (int k = 0; k < 8; k++) begin
            dev1.queue_report(gc(8'h80, 8'h80, 8'h80, 8'h80, 8'(k), 8'h00)); ms(8);
            check(pad1 == {8'd0, way[k]}, $sformatf("D-pad %0d: %b", k, pad1));
            dev1.queue_report(gc(8'h80, 8'h80, 8'h80, 8'h80, 8'(k) | gb[k][7:0], gb[k][15:8])); ms(8);
            check(pad1 == ({8'd0, way[k]} | 12'(1 << gbit[k])), $sformatf("D-pad %0d with button %0d: %b", k, k, pad1));
            dev1.queue_report(gc(8'h80, 8'h80, 8'h80, 8'h80, 8'h0F | gb[k][7:0], gb[k][15:8])); ms(8);
            check(pad1 == 12'(1 << gbit[k]), $sformatf("button %0d alone: %b", k, pad1));
        end
        dev1.queue_report(gc(8'hFF, 8'h00, 8'h80, 8'h80, 8'h0F, 8'h00)); ms(8);
        check(pad1 == 12'b1001 && sticks == 32'h0000_807F, $sformatf("left stick up and right (%b %h)", pad1, sticks));
        dev1.queue_report(gc(8'h80, 8'h80, 8'h00, 8'hFF, 8'h0F, 8'h00)); ms(8);
        check(pad1 == 0 && sticks == 32'h7F80_0000, $sformatf("right stick down and left presses nothing (%b %h)", pad1, sticks));
        dev1.queue_report(gc(8'h80, 8'h80, 8'h80, 8'h80, 8'h0F, 8'h00)); ms(8); alike = 1;
        for (int k = 0; k < 24; k++) begin automatic logic [7:0] v = 8'($urandom); dev1.queue_report(gc(v, v, v, v, 8'h0F, 8'h00)); ms(3); end
        ms(8); check(!torn && sticks == {4{sticks[7:0]}}, "the four bytes of a reading stay together"); alike = 0;
        at1 = 0; ms(2);
        check(pad1 == 0 && sticks == 0 && present == 0, $sformatf("unplugged: the sticks are in the middle (%h)", sticks));
        $display("zedboard_usb_pad_tb: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count == 0) $display("SIMULATION PASS"); else $display("SIMULATION FAIL");
        $finish;
    end
endmodule
`default_nettype wire
