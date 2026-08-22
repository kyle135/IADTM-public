`timescale 1ns/1ps
`default_nettype none

module nes_joypad_tb;
    logic clk;
    logic rst_n;
    logic strobe;
    logic read_pulse;
    logic [7:0] buttons;
    logic serial_data;

    nes_joypad dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_strobe(strobe),
        .i_read_pulse(read_pulse),
        .i_buttons(buttons),
        .o_serial_data(serial_data)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic check_eq1(input logic got, input logic exp, input [255:0] msg);
        begin
            if (got !== exp) begin
                $fatal(1, "FAIL: %0s got=%0d exp=%0d", msg, got, exp);
            end
        end
    endtask

    task automatic pulse_read_and_check(input logic exp, input [255:0] msg);
        begin
            read_pulse = 1'b1;
            @(posedge clk);
            #1;
            check_eq1(serial_data, exp, msg);
            read_pulse = 1'b0;
            @(posedge clk);
            #1;
        end
    endtask

    initial begin
        rst_n = 1'b0;
        strobe = 1'b0;
        read_pulse = 1'b0;
        buttons = 8'h00;

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
        #1;

        // Button pattern in NES bit order: A B Select Start Up Down Left Right
        // 1    0   1      0     1  0    1    0
        buttons = 8'b0101_0101;

        // While strobe is high, output must always reflect A (buttons[0]).
        strobe = 1'b1;
        @(posedge clk);
        #1;
        check_eq1(serial_data, buttons[0], "strobe high presents A");

        buttons = 8'b0101_0100;
        @(posedge clk);
        #1;
        check_eq1(serial_data, buttons[0], "strobe high tracks live A");

        // Prepare stable pattern for latched serial readout.
        buttons = 8'b0101_0101;
        @(posedge clk);
        #1;

        // Falling edge of strobe latches i_buttons into shift register.
        strobe = 1'b0;
        @(posedge clk);
        #1;

        // Verify serial bit order A, B, Select, Start, Up, Down, Left, Right.
        pulse_read_and_check(1'b1, "bit0 A");
        pulse_read_and_check(1'b0, "bit1 B");
        pulse_read_and_check(1'b1, "bit2 Select");
        pulse_read_and_check(1'b0, "bit3 Start");
        pulse_read_and_check(1'b1, "bit4 Up");
        pulse_read_and_check(1'b0, "bit5 Down");
        pulse_read_and_check(1'b1, "bit6 Left");
        pulse_read_and_check(1'b0, "bit7 Right");

        // After 8 shifts, controller should return 1s on subsequent reads.
        pulse_read_and_check(1'b1, "post-shift read #1 returns 1");
        pulse_read_and_check(1'b1, "post-shift read #2 returns 1");

        // Rising strobe should immediately force output back to current A.
        buttons = 8'b0000_0000;
        strobe = 1'b1;
        @(posedge clk);
        #1;
        check_eq1(serial_data, 1'b0, "strobe reassert shows current A");

        $display("PASS: nes_joypad directed serial behavior checks");
        $finish;
    end

endmodule
