// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module uart_serial_to_parallel_tb;
    localparam int D = 8;

    logic         clk = 1'b0;
    logic         rst_n = 1'b0;
    logic         serial_in_valid = 1'b0;
    logic         serial_in = 1'b0;
    logic         parallel_out_ready = 1'b0;
    wire          serial_in_ready;
    wire          parallel_out_valid;
    wire [D-1:0]  parallel_out;

    always #5 clk = ~clk;

    uart_serial_to_parallel #(.D(D)) u_dut (
        .clk,
        .rst_n,
        .serial_in_ready,
        .serial_in_valid,
        .serial_in,
        .parallel_out_ready,
        .parallel_out_valid,
        .parallel_out
    );

    task automatic send_byte(input logic [D-1:0] value);
        for (int bit_index = D-1; bit_index >= 0; bit_index--) begin
            @(negedge clk);
            if (!serial_in_ready) $fatal(1, "serial input not ready at bit %0d", bit_index);
            serial_in = value[bit_index];
            serial_in_valid = 1'b1;
            @(posedge clk);
        end
        @(negedge clk);
        serial_in_valid = 1'b0;
    endtask

    initial begin
        repeat (2) @(posedge clk);
        rst_n = 1'b1;

        send_byte(8'hA5);
        wait (parallel_out_valid);
        if (parallel_out !== 8'hA5) begin
            $fatal(1, "parallel output mismatch: expected A5, got %02h", parallel_out);
        end

        repeat (2) @(posedge clk);
        if (!parallel_out_valid) $fatal(1, "parallel output valid did not hold");

        parallel_out_ready = 1'b1;
        @(posedge clk);
        #1;
        parallel_out_ready = 1'b0;
        @(posedge clk);
        #1;
        if (parallel_out_valid) $fatal(1, "parallel output valid did not clear");
        if (!serial_in_ready) $fatal(1, "serial input did not return ready");

        $display("PASS: UART serial-to-parallel byte and handshake");
        $finish;
    end
endmodule

`default_nettype wire
