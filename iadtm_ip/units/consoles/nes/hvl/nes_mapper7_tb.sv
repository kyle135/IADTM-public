// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_mapper7_tb;
    logic clk;
    logic rst_n;
    logic [14:0] cpu_prg_adr;
    logic cpu_wr;
    logic [7:0] cpu_wdat;
    wire [7:0] cpu_prg_rdat;
    wire [1:0] mirror_mode;
    wire mapper7_active;

    nes_mapper7 #(.PRG_BANKS(4), .ADDR_WIDTH(16)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_cpu_prg_adr(cpu_prg_adr),
        .i_cpu_wr(cpu_wr), .i_cpu_wdat(cpu_wdat),
        .o_cpu_prg_rdat(cpu_prg_rdat), .o_mirror_mode(mirror_mode),
        .o_mapper7_active(mapper7_active)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic check(input logic condition, input string message);
        if (!condition)
            $fatal(1, "FAIL [%0s] adr=%04h data=%02h mirror=%0d active=%0d",
                   message, cpu_prg_adr, cpu_prg_rdat, mirror_mode, mapper7_active);
    endtask

    task automatic mapper_write(input logic [7:0] value);
        begin
            cpu_prg_adr = 15'h0100;
            cpu_wdat = value;
            cpu_wr = 1'b1;
            @(posedge clk);
            #1;
            cpu_wr = 1'b0;
            cpu_prg_adr = 15'h0000;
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
        dut.u_prg_banks.r_mem[16'h8000] = 8'h20;
        dut.u_prg_banks.r_mem[16'h0100] = 8'hFF;
        dut.u_prg_banks.r_mem[16'h8100] = 8'hFF;

        #1;
        check(cpu_prg_rdat == 8'h10 && mirror_mode == 2'b00 && mapper7_active,
              "reset selects PRG bank zero and lower one-screen mirroring");
        mapper_write(8'h01);
        #1;
        check(cpu_prg_rdat == 8'h20 && mirror_mode == 2'b00,
              "AxROM write selects 32 KB PRG bank one");
          mapper_write(8'h10);
        #1;
        check(cpu_prg_rdat == 8'h10 && mirror_mode == 2'b01,
              "mirroring bit selects upper one-screen page");

                dut.u_prg_banks.r_mem[16'h0100] = 8'h01;
                mapper_write(8'h13);
                cpu_prg_adr = 15'h0000;
                #1;
                check(cpu_prg_rdat == 8'h20 && mirror_mode == 2'b00,
              "ROM bus conflict masks AxROM bank and mirroring write");

        $display("PASS: nes_mapper7 AxROM PRG and mirroring checks");
        $finish;
    end
endmodule
`default_nettype wire