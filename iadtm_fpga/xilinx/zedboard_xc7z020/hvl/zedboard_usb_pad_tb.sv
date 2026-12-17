// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
//---------------------------------------------------------------------------------------
// zedboard_usb_pad (../hdl) against the behavioural USB device of iCESugar_usbhost, a
// low-speed one in each socket: both set up; each button's report (as recorded from the
// real controller) gives its one bit on the right pad and no other; a diagonal; a report
// that is not this controller's is ignored; unplugging releases the buttons and clears
// o_present without touching the other pad. Runs in xsim (strengths on the bus).
//---------------------------------------------------------------------------------------
module zedboard_usb_pad_tb;
    localparam int MS = 24_000;                 // Clocks per (shortened) millisecond
    logic clk48 = 0, clk = 0;
    always #(1000.0 / 96.0) clk48 = !clk48;
    always #23.28 clk = !clk;                   // 21.477 MHz console

    wire  p1, n1, p2, n2;
    logic at1 = 0, at2 = 0;
    wire  [11:0] pad1, pad2;
    wire  [1:0]  present;
    wire  [11:0] pp1, pp2;                      // By player
    wire         two;
    assign (highz1, weak0) p1 = 1'b0;           // Pad pull-downs
    assign (highz1, weak0) n1 = 1'b0;
    assign (highz1, weak0) p2 = 1'b0;
    assign (highz1, weak0) n2 = 1'b0;

    zedboard_usb_pad #(.MS_CYCLES(MS), .CONNECT_MS(2), .RESET_MS(2), .RECOVER_MS(2), .POLL_MAX_MS(2)) dut (
        .i_clk_100(clk48), .i_clk(clk), .io_usb1_dp(p1), .io_usb1_dn(n1),
        .io_usb2_dp(p2), .io_usb2_dn(n2), .o_pad1(pad1), .o_pad2(pad2), .o_present(present),
        .o_p1(pp1), .o_p2(pp2), .o_two(two));
    usb_hid_dev_model #(.LS(1'b1), .HID_PROTOCOL(0), .STALL_SETPROTO(1'b1)) dev1 (.i_attach(at1), .dp(p1), .dn(n1));
    usb_hid_dev_model #(.LS(1'b1), .HID_PROTOCOL(0), .STALL_SETPROTO(1'b1)) dev2 (.i_attach(at2), .dp(p2), .dn(n2));

    int pass_count = 0, fail_count = 0;
    task automatic check(input bit ok, input string what);
        if (ok) pass_count++; else begin fail_count++; $display("FAIL: %s", what); end
    endtask
    task automatic ms(input int n); repeat (n * MS) @(posedge clk48); endtask
    // Bytes in the order they go over the wire
    function automatic logic [63:0] rpt(input logic [7:0] x, y, b5, b6);
        return {8'h00, b6, b5, 8'h80, 8'h80, 8'h00, y, x};
    endfunction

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
        for (int t = 0; t < 60 && present != 2'b10; t++) ms(1);
        ms(4); dev2.queue_report(r[11]); ms(8);
        check(!two && pp1 == 12'(1 << 11) && pp2 == 0, $sformatf("bottom pad alone is player 1 (%b %b)", present, pp1));
        $display("zedboard_usb_pad_tb: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count == 0) $display("SIMULATION PASS"); else $display("SIMULATION FAIL");
        $finish;
    end
endmodule
`default_nettype wire
