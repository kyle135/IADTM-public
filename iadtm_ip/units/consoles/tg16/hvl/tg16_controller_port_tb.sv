`timescale 1ns/1ps
`default_nettype none

// tg16_controller_port: every button pattern under SEL high, SEL low and CLR high.
module tg16_controller_port_tb;
    logic [7:0] buttons;
    logic       sel, clr;
    wire  [3:0] data_n;
    int pass_count = 0, fail_count = 0;

    tg16_controller_port dut (.i_buttons(buttons), .i_sel(sel), .i_clr(clr), .o_data_n(data_n));

    initial begin
        for (int i = 0; i < 256; i++) begin
            buttons = 8'(i);
            sel = 1'b1; clr = 1'b0; #1;                      // Up Right Down Left
            if (data_n === ~buttons[3:0]) pass_count++; else begin
                fail_count++; $display("FAIL: SEL high, buttons %02h: %b", buttons, data_n); end
            sel = 1'b0; #1;                                  // I II Select Run
            if (data_n === ~buttons[7:4]) pass_count++; else begin
                fail_count++; $display("FAIL: SEL low, buttons %02h: %b", buttons, data_n); end
            clr = 1'b1; #1;
            if (data_n === 4'b0000) pass_count++; else begin
                fail_count++; $display("FAIL: CLR high, buttons %02h: %b", buttons, data_n); end
            sel = 1'b1; #1;
            if (data_n === 4'b0000) pass_count++; else begin
                fail_count++; $display("FAIL: CLR and SEL high, buttons %02h: %b", buttons, data_n); end
        end
        $display("tg16_controller_port_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "tg16_controller_port_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
