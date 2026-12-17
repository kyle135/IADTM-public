// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module huc_6280_regs_tb;
    logic        clk;
    logic        rst_n;
    logic [4:0]  reg_we;
    logic        pc_load;
    logic        pc_inc;
    logic [7:0]  a_d;
    logic [7:0]  x_d;
    logic [7:0]  y_d;
    logic [7:0]  s_d;
    logic [7:0]  p_d;
    logic [15:0] pc_d;
    logic [7:0]  a_q;
    logic [7:0]  x_q;
    logic [7:0]  y_q;
    logic [7:0]  s_q;
    logic [7:0]  p_q;
    logic [15:0] pc_q;
    integer      fails;

    huc_6280_regs dut (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_we_a(reg_we[0]), .i_we_x(reg_we[1]), .i_we_y(reg_we[2]),
        .i_we_s(reg_we[3]), .i_we_p(reg_we[4]),
        .i_pc_load(pc_load), .i_pc_inc(pc_inc),
        .i_a(a_d), .i_x(x_d), .i_y(y_d), .i_s(s_d), .i_p(p_d), .i_pc(pc_d),
        .o_a(a_q), .o_x(x_q), .o_y(y_q), .o_s(s_q), .o_p(p_q), .o_pc(pc_q)
    );

    always #5 clk = ~clk;

    task automatic check(input logic condition, input string description);
        if (!condition) begin
            fails = fails + 1;
            $display("FAIL: %s", description);
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        reg_we = '0;
        pc_load = 1'b0;
        pc_inc = 1'b0;
        a_d = '0;
        x_d = '0;
        y_d = '0;
        s_d = '0;
        p_d = '0;
        pc_d = '0;
        fails = 0;

        @(posedge clk);
        #1;
        check({a_q, x_q, y_q, s_q} == 32'h000000FD, "register reset values");
        check(p_q == 8'h04, "status reset has I set and T/D clear");
        check(pc_q == 16'h0000, "PC reset value");

        rst_n = 1'b1;
        reg_we = 5'b11111;
        a_d = 8'h12;
        x_d = 8'h34;
        y_d = 8'h56;
        s_d = 8'h78;
        p_d = 8'hFF;
        pc_load = 1'b1;
        pc_d = 16'hBEEF;
        @(posedge clk);
        #1;
        check({a_q, x_q, y_q, s_q} == 32'h12345678, "architectural writes");
        check(p_q == 8'hFF && p_q[5], "PLP restores the T flag");
        check(pc_q == 16'hBEEF, "PC load");

        reg_we = '0;
        pc_load = 1'b0;
        pc_inc = 1'b1;
        @(posedge clk);
        #1;
        check(pc_q == 16'hBEF0, "PC increment");

        p_d = p_q;
        reg_we[4] = 1'b1;
        pc_inc = 1'b0;
        @(posedge clk);
        #1;
        check(p_q == 8'hFF, "PHP/PLP status round-trip preserves NVTBDIZC");

        rst_n = 1'b0;
        @(posedge clk);
        #1;
        check(p_q == 8'h04 && pc_q == 16'h0000, "synchronous reset");

        if (fails == 0)
            $display("[PASS] huc_6280_regs_tb");
        else
            $fatal(1, "[FAIL] huc_6280_regs_tb: %0d failures", fails);

        $finish;
    end
endmodule : huc_6280_regs_tb

`default_nettype wire