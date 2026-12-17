// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_mapper3_tb;
    logic clk;
    logic rst_n;
    logic [14:0] cpu_prg_adr;
    logic cpu_wr;
    logic [7:0] cpu_wdat;
    wire [7:0] cpu_prg_rdat;
    wire [4:0] chr_bank;
    wire mapper3_active;

    nes_mapper3 #(.PRG_BANKS(2), .ADDR_WIDTH(15)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_cpu_prg_adr(cpu_prg_adr),
        .i_cpu_wr(cpu_wr), .i_cpu_wdat(cpu_wdat),
        .o_cpu_prg_rdat(cpu_prg_rdat), .o_chr_bank(chr_bank),
        .o_mapper3_active(mapper3_active)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic check(input logic condition, input string message);
        if (!condition)
            $fatal(1, "FAIL [%0s] adr=%04h data=%02h chr=%0d active=%0d",
                   message, cpu_prg_adr, cpu_prg_rdat, chr_bank, mapper3_active);
    endtask

    task automatic mapper_write(input logic [7:0] value);
        begin
            cpu_prg_adr = 15'h0100;
            cpu_wdat = value;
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
        @(negedge clk);
        rst_n = 1'b1;
        dut.u_prg_banks.r_mem[16'h0000] = 8'h10;
        dut.u_prg_banks.r_mem[16'h4000] = 8'h20;
        dut.u_prg_banks.r_mem[16'h0100] = 8'hFF;
        cpu_prg_adr = 15'h0000;
        #1;
        check(cpu_prg_rdat == 8'h10 && mapper3_active && chr_bank == 0,
              "reset selects NROM PRG and CHR bank zero");
        mapper_write(8'h03);
        check(chr_bank == 5'd3, "CNROM write selects CHR bank");
        dut.u_prg_banks.r_mem[16'h0100] = 8'h01;
        mapper_write(8'h06);
        check(chr_bank == 5'd0, "ROM bus conflict masks CNROM bank write");
        cpu_prg_adr = 15'h4000;
        #1;
        check(cpu_prg_rdat == 8'h20, "CNROM keeps fixed upper PRG window");
        $display("PASS: nes_mapper3 CNROM PRG and CHR bank checks");
        $finish;
    end
endmodule
`default_nettype wire