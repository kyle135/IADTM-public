// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module huc_6280_timer_tb;
    logic clk;
    logic rst_n;
    logic cs;
    logic write_enable;
    logic addr;
    logic [7:0] write_data;
    logic irq_ack;
    logic [7:0] read_data;
    logic tiq_n;

    huc_6280_timer #(.PRESCALE_CYCLES(4)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_cs(cs), .i_write(write_enable),
        .i_addr(addr), .i_wdata(write_data), .i_irq_ack(irq_ack),
        .o_rdata(read_data), .o_tiq_n(tiq_n)
    );

    always #5 clk = ~clk;

    task automatic timer_write(input logic register_addr, input logic [7:0] value);
        begin
            @(negedge clk);
            cs = 1'b1;
            write_enable = 1'b1;
            addr = register_addr;
            write_data = value;
            @(posedge clk);
            @(negedge clk);
            cs = 1'b0;
            write_enable = 1'b0;
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        cs = 1'b0;
        write_enable = 1'b0;
        addr = 1'b0;
        write_data = 8'h00;
        irq_ack = 1'b0;
        repeat (2) @(posedge clk);
        rst_n = 1'b1;

        timer_write(1'b0, 8'h82);
        timer_write(1'b1, 8'h01);
        cs = 1'b1;
        addr = 1'b0;
        #1;
        if (read_data !== 8'h02)
            $fatal(1, "timer did not load the 7-bit reload value");

        repeat (11) @(posedge clk);
        #1;
        if (!tiq_n)
            $fatal(1, "timer interrupt asserted before borrow");
        @(posedge clk);
        #1;
        if (tiq_n || read_data !== 8'h02)
            $fatal(1, "timer borrow did not assert TIQ and reload");

        irq_ack = 1'b1;
        @(posedge clk);
        #1;
        irq_ack = 1'b0;
        if (!tiq_n)
            $fatal(1, "timer interrupt acknowledge failed");

        timer_write(1'b1, 8'h00);
        cs = 1'b1;
        addr = 1'b0;
        repeat (6) @(posedge clk);
        if (read_data !== 8'h02 || !tiq_n)
            $fatal(1, "stopped timer changed state");

        timer_write(1'b0, 8'h05);
        timer_write(1'b1, 8'h01);
        cs = 1'b1;
        addr = 1'b0;
        #1;
        if (read_data !== 8'h05)
            $fatal(1, "timer restart did not load updated reload value");

        $display("[PASS] huc_6280_timer_tb");
        $finish;
    end
endmodule : huc_6280_timer_tb
`default_nettype wire
