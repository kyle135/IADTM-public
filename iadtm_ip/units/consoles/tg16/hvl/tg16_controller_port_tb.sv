`timescale 1ns/1ps
`default_nettype none
module tg16_controller_port_tb;
    logic clk;
    logic rst_n;
    logic sel;
    logic clr;
    logic [1:0] mode;
    logic [7:0] pad1_buttons;
    logic [11:0] pad1_six_buttons;
    logic [7:0] tap1_buttons;
    logic [7:0] tap2_buttons;
    logic [7:0] tap3_buttons;
    logic [7:0] tap4_buttons;
    logic [7:0] tap5_buttons;
    wire [3:0] data_n;

    tg16_controller_port dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_sel(sel),
        .i_clr(clr),
        .i_mode(mode),
        .i_pad1_buttons(pad1_buttons),
        .i_pad1_six_buttons(pad1_six_buttons),
        .i_tap1_buttons(tap1_buttons),
        .i_tap2_buttons(tap2_buttons),
        .i_tap3_buttons(tap3_buttons),
        .i_tap4_buttons(tap4_buttons),
        .i_tap5_buttons(tap5_buttons),
        .o_data_n(data_n)
    );

    always #5 clk = ~clk;

    task automatic pulse_sel_fall;
        begin
            sel = 1'b1;
            @(posedge clk);
            sel = 1'b0;
            @(posedge clk);
        end
    endtask

    task automatic expect_nibble(input [3:0] expected, input string tag);
        begin
            if (data_n !== expected)
                $fatal(1, "%s expected=%h got=%h", tag, expected, data_n);
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        sel = 1'b1;
        clr = 1'b1;
        mode = 2'd0;
        pad1_buttons = 8'hA5;
        pad1_six_buttons = 12'h5A5;
        tap1_buttons = 8'h12;
        tap2_buttons = 8'h34;
        tap3_buttons = 8'h56;
        tap4_buttons = 8'h78;
        tap5_buttons = 8'h9A;

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);

        // 2-button mode: face then dpad alternating on SEL falling edges.
        mode = 2'd0;
        clr = 1'b0;
        @(posedge clk);
        clr = 1'b1;
        @(posedge clk);
        expect_nibble(4'hA, "2btn_face_0");
        pulse_sel_fall();
        expect_nibble(4'h5, "2btn_dpad_1");
        pulse_sel_fall();
        expect_nibble(4'hA, "2btn_face_wrap");

        // 6-button mode: face, dpad, extra, id(0000), then wrap.
        mode = 2'd1;
        clr = 1'b0;
        @(posedge clk);
        clr = 1'b1;
        @(posedge clk);
        expect_nibble(4'hA, "6btn_face_0");
        pulse_sel_fall();
        expect_nibble(4'h5, "6btn_dpad_1");
        pulse_sel_fall();
        expect_nibble(4'hA, "6btn_extra_2");
        pulse_sel_fall();
        expect_nibble(4'h0, "6btn_id_3");
        pulse_sel_fall();
        expect_nibble(4'hA, "6btn_face_wrap");

        // Multitap mode: five pads, face+dpad per pad.
        mode = 2'd2;
        clr = 1'b0;
        @(posedge clk);
        clr = 1'b1;
        @(posedge clk);
        expect_nibble(4'hD, "tap_p1_face");
        pulse_sel_fall();
        expect_nibble(4'hE, "tap_p1_dpad");
        pulse_sel_fall();
        expect_nibble(4'hB, "tap_p2_face");
        pulse_sel_fall();
        expect_nibble(4'hC, "tap_p2_dpad");
        pulse_sel_fall();
        expect_nibble(4'h9, "tap_p3_face");
        pulse_sel_fall();
        expect_nibble(4'hA, "tap_p3_dpad");
        pulse_sel_fall();
        expect_nibble(4'h7, "tap_p4_face");
        pulse_sel_fall();
        expect_nibble(4'h8, "tap_p4_dpad");
        pulse_sel_fall();
        expect_nibble(4'h5, "tap_p5_face");
        pulse_sel_fall();
        expect_nibble(4'h6, "tap_p5_dpad");

        // CLR low re-arms sequence to pad1 face.
        clr = 1'b0;
        @(posedge clk);
        clr = 1'b1;
        @(posedge clk);
        expect_nibble(4'hD, "tap_reset_to_p1_face");

        $display("[PASS] tg16_controller_port_tb");
        $finish;
    end
endmodule : tg16_controller_port_tb
`default_nettype wire
