// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module huc_6280_peripherals_tb;
    logic clk;
    logic rst_n;
    logic gpio_cs;
    logic gpio_write;
    logic [7:0] write_data;
    logic [7:0] gpi;
    logic [7:0] gpio_read_data;
    logic [7:0] gpo;
    logic psg_cs;
    logic psg_write;
    logic [3:0] psg_addr;
    logic [7:0] psg_read_data;
    logic [9:0] audio;

    huc_6280_gpio gpio_dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_cs(gpio_cs), .i_write(gpio_write),
        .i_wdata(write_data), .i_gpi(gpi), .o_rdata(gpio_read_data), .o_gpo(gpo)
    );

    huc_6280_psg psg_dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_cs(psg_cs), .i_write(psg_write),
        .i_addr(psg_addr), .i_wdata(write_data), .o_rdata(psg_read_data),
        .o_audio(audio)
    );

    always #5 clk = ~clk;

    task automatic psg_register_write(input logic [3:0] register_addr,
                                      input logic [7:0] value);
        begin
            @(negedge clk);
            psg_cs = 1'b1;
            psg_write = 1'b1;
            psg_addr = register_addr;
            write_data = value;
            @(posedge clk);
            @(negedge clk);
            psg_cs = 1'b0;
            psg_write = 1'b0;
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        gpio_cs = 1'b0;
        gpio_write = 1'b0;
        write_data = 8'h00;
        gpi = 8'h3C;
        psg_cs = 1'b0;
        psg_write = 1'b0;
        psg_addr = 4'h0;
        repeat (2) @(posedge clk);
        rst_n = 1'b1;
        #1;

        if (gpo !== 8'hFF)
            $fatal(1, "GPIO output did not reset high");
        gpio_cs = 1'b1;
        #1;
        if (gpio_read_data !== 8'h3C)
            $fatal(1, "GPIO input read failed");
        gpio_write = 1'b1;
        write_data = 8'hA5;
        @(posedge clk);
        #1;
        if (gpo !== 8'hA5)
            $fatal(1, "GPIO output write failed");
        gpio_cs = 1'b0;
        gpio_write = 1'b0;

        psg_cs = 1'b1;
        #1;
        if (psg_read_data !== 8'hFF)
            $fatal(1, "write-only PSG read did not return open-bus high");
        psg_cs = 1'b0;

        psg_register_write(4'h0, 8'h00);
        psg_register_write(4'h4, 8'hC0);
        psg_register_write(4'h6, 8'h05);
        #1;
        if (audio !== 10'd5)
            $fatal(1, "PSG channel 0 DDA output failed");

        psg_register_write(4'h0, 8'h05);
        psg_register_write(4'h4, 8'hC0);
        psg_register_write(4'h6, 8'h1A);
        #1;
        if (audio !== 10'd31)
            $fatal(1, "PSG six-channel selection or DDA mixing failed");

        psg_register_write(4'h0, 8'h06);
        #1;
        if (audio !== 10'd31)
            $fatal(1, "invalid PSG channel selection changed state");

        $display("[PASS] huc_6280_peripherals_tb");
        $finish;
    end
endmodule : huc_6280_peripherals_tb
`default_nettype wire
