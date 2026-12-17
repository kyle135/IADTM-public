// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_mapper2_tb;

    logic        clk;
    logic        rst_n;
    logic [14:0] cpu_prg_adr;
    logic        cpu_wr;
    logic [7:0]  cpu_wdat;
    wire  [7:0]  cpu_prg_rdat;

    nes_mapper2 #(
        .PRG_BANKS(4),
        .ADDR_WIDTH(16)
    ) dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_cpu_prg_adr(cpu_prg_adr),
        .i_cpu_wr(cpu_wr),
        .i_cpu_wdat(cpu_wdat),
        .o_cpu_prg_rdat(cpu_prg_rdat)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic check_eq8(input [7:0] got, input [7:0] exp, input string msg);
        if (got !== exp)
            $fatal(1, "FAIL: %s got=%02h exp=%02h", msg, got, exp);
    endtask

    task automatic mapper_write(input [7:0] bank);
        begin
            cpu_prg_adr = 15'h0100;
            cpu_wdat = bank;
            cpu_wr = 1'b1;
            @(posedge clk);
            #1;
            cpu_wr = 1'b0;
        end
    endtask

    initial begin
        rst_n = 1'b0;
        cpu_prg_adr = 15'h0000;
        cpu_wr = 1'b0;
        cpu_wdat = 8'h00;

        repeat (2) @(posedge clk);
        rst_n = 1'b1;
        #1;

        // Seed one identifying byte per 16KB PRG bank.
        dut.u_prg_banks.r_mem[16'h0000] = 8'h10;
        dut.u_prg_banks.r_mem[16'h4000] = 8'h20;
        dut.u_prg_banks.r_mem[16'h8000] = 8'h30;
        dut.u_prg_banks.r_mem[16'hC000] = 8'h40;
        dut.u_prg_banks.r_mem[16'hFFFF] = 8'h4F;
        dut.u_prg_banks.r_mem[16'h0100] = 8'hFF;
        dut.u_prg_banks.r_mem[16'h8100] = 8'hFF;

        cpu_prg_adr = 15'h0000;
        #1;
        check_eq8(cpu_prg_rdat, 8'h10, "reset selects bank 0 at $8000-$BFFF");

        cpu_prg_adr = 15'h4000;
        #1;
        check_eq8(cpu_prg_rdat, 8'h40, "upper window fixes last bank at $C000");

        cpu_prg_adr = 15'h7FFF;
        #1;
        check_eq8(cpu_prg_rdat, 8'h4F, "upper window reaches final byte of fixed bank");

        mapper_write(8'h02);
        cpu_prg_adr = 15'h0000;
        #1;
        check_eq8(cpu_prg_rdat, 8'h30, "mapper write selects bank 2 at $8000");

        mapper_write(8'h05);
        cpu_prg_adr = 15'h0000;
        #1;
        check_eq8(cpu_prg_rdat, 8'h20, "bank select wraps by available bank mask");

        dut.u_prg_banks.r_mem[16'h4100] = 8'h02;
        mapper_write(8'h03);
        cpu_prg_adr = 15'h0000;
        #1;
        check_eq8(cpu_prg_rdat, 8'h30, "ROM bus conflict masks UxROM bank write");

        $display("PASS: nes_mapper2 directed bank-switch checks");
        $finish;
    end

endmodule

`default_nettype wire