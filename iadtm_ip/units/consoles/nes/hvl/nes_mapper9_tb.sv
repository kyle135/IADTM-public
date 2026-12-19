// Author: Kyle D. Gilsdorf
// nes_mapper9 (MMC2), the CPU side: the 8 KB PRG window, the three fixed banks, the four
// CHR bank registers, mirroring, writes that must do nothing, and no bus conflicts.
`timescale 1ns/1ps
`default_nettype none
`include "nes_mmc2.svh"

module nes_mapper9_tb;
    logic        clk = 1'b0;
    logic        rst_n;
    logic [14:0] adr;
    logic        wr;
    logic [7:0]  wdat;
    wire  [7:0]  rdat;
    wire  [1:0]  mirror;
    wire  [`NES_MMC2_W-1:0] mmc2;
    int          checks = 0;

    // 128 KB, as Punch-Out!!: sixteen 8 KB banks, each filled with its own number
    nes_mapper9 #(.PRG_BANKS(8), .ADDR_WIDTH(17)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_cpu_prg_adr(adr), .i_cpu_wr(wr), .i_cpu_wdat(wdat),
        .o_cpu_prg_rdat(rdat), .o_mirror_mode(mirror), .o_mmc2(mmc2));

    always #5 clk = ~clk;

    task automatic check(input logic ok, input string what);
        checks++;
        if (!ok)
            $fatal(1, "FAIL [%0s] adr=%04h rdat=%02h mirror=%0d mmc2=%06h", what, {1'b1, adr}, rdat, mirror, mmc2);
    endtask

    task automatic cpu_write(input logic [15:0] a, input logic [7:0] d);
        @(negedge clk);
        adr = a[14:0]; wdat = d; wr = 1'b1;
        @(negedge clk);
        wr = 1'b0;
    endtask

    task automatic check_prg(input logic [3:0] bank, input string what);
        // First and last byte of each of the four windows
        for (int w = 0; w < 4; w++)
            for (int e = 0; e < 2; e++) begin
                adr = {2'(w), {13{1'(e)}}};
                #1;
                check(rdat == ((w == 0) ? {4'h0, bank} : 8'(12 + w)), what);
            end
    endtask

    logic [4:0] fd0, fe0, fd1, fe1;
    task automatic check_chr(input string what);
        check(mmc2[`NES_MMC2_ACTIVE] && (mmc2[`NES_MMC2_FD0] == fd0) && (mmc2[`NES_MMC2_FE0] == fe0) &&
              (mmc2[`NES_MMC2_FD1] == fd1) && (mmc2[`NES_MMC2_FE1] == fe1), what);
    endtask

    initial begin
        rst_n = 1'b0; adr = '0; wr = 1'b0; wdat = '0;
        fd0 = 0; fe0 = 0; fd1 = 0; fe1 = 0;
        #1;
        for (int b = 0; b < 16; b++)
            for (int i = 0; i < 8192; i++)
                dut.u_prg_banks.r_mem[b * 8192 + i] = 8'(b);
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        check_prg(4'd0, "after reset");
        check_chr("after reset");
        check(mirror == 2'd2, "vertical mirroring after reset");

        // Every bank, written anywhere in $A000-$AFFF. The ROM byte there is $0D: a bus
        // conflict would show as a lost bit.
        for (int b = 0; b < 16; b++) begin
            cpu_write(16'hA000 | 16'($urandom_range(0, 4095)), 8'(b) | 8'hF0);
            check_prg(4'(b), "PRG bank");
            check_chr("a PRG write leaves CHR");
        end
        // $8000-$9FFF does nothing
        cpu_write(16'h8000, 8'h03);
        cpu_write(16'h9FFF, 8'h05);
        check_prg(4'd15, "a write to $8000-$9FFF");

        for (int i = 0; i < 200; i++) begin
            automatic int reg_sel = $urandom_range(0, 3);
            automatic int value   = $urandom_range(0, 255);
            cpu_write({4'(11 + reg_sel), 12'($urandom_range(0, 4095))}, 8'(value));
            case (reg_sel)
                0: fd0 = 5'(value);
                1: fe0 = 5'(value);
                2: fd1 = 5'(value);
                default: fe1 = 5'(value);
            endcase
            check_chr("CHR bank registers");
        end
        check_prg(4'd15, "CHR writes leave PRG");
        cpu_write(16'hF123, 8'hFF);
        check(mirror == 2'd3, "horizontal mirroring");
        cpu_write(16'hFFFF, 8'hFE);
        check(mirror == 2'd2, "vertical mirroring");
        check_chr("mirroring writes leave CHR");

        $display("PASS: nes_mapper9 MMC2 PRG, CHR registers and mirroring (%0d checks)", checks);
        $finish;
    end
endmodule
`default_nettype wire
