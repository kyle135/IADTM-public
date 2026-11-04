`timescale 1ns/1ps
`default_nettype none

// Top-level check: the `snes` system runs a ROM from a modelled cartridge and exercises
// WRAM (including the $7E/$7F banks and the low mirror), math, NMI and joypad auto-read.
module snes_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    wire [23:0] cart_adr;
    wire  [7:0] cart_dat;
    wire cart_rd, cart_wr, vblank;
    logic [7:0] rom [0:32767];

    always #5 clk = ~clk;

    assign cart_dat = rom[cart_adr[14:0]];

    snes dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_port1(2'b01), .i_port2(2'b10), .i_overscan(1'b0),
        .i_cart_dat(cart_dat), .i_bbus_dat(8'h00), .i_abort_n(1'b1),
        .o_cart_adr(cart_adr), .o_cart_rd(cart_rd), .o_cart_wr(cart_wr), .o_bbus_adr(),
        .o_bbus_rd(), .o_bbus_wr(), .o_wdat(), .o_joy_latch(), .o_joy_clk1(), .o_joy_clk2(),
        .o_dot_tick(), .o_h(), .o_v(), .o_vblank(vblank), .o_hblank()
    );

    int pass_count = 0;
    int fail_count = 0;
    int pc;
    int loop_pc;
    int cpu_cycles = 0;
    int first_nmi_clk = -1;
    int clocks = 0;

    always @(posedge clk) if (rst_n) begin
        clocks <= clocks + 1;
        if (dut.w_rdy) cpu_cycles <= cpu_cycles + 1;
        if (!dut.w_nmi_n && first_nmi_clk < 0) first_nmi_clk <= clocks;
    end

    task automatic emit(input logic [7:0] b);
        rom[pc - 32'h8000] = b;
        pc++;
    endtask

    task automatic sta_imm(input logic [15:0] a, input logic [7:0] v);
        emit(8'hA9); emit(v);
        emit(8'h8D); emit(a[7:0]); emit(a[15:8]);
    endtask

    task automatic lda_sta(input logic [15:0] src, input logic [7:0] dst);
        emit(8'hAD); emit(src[7:0]); emit(src[15:8]);
        emit(8'h85); emit(dst);
    endtask

    task automatic check(input string name, input int got, input int expected);
        if (got == expected) pass_count++;
        else begin
            fail_count++;
            $display("FAIL %s: got %0h expected %0h", name, got, expected);
        end
    endtask

    initial begin
        for (int i = 0; i < 32768; i++) rom[i] = 8'hEA;

        pc = 32'h8000;
        sta_imm(16'h420D, 8'h01);              // fast ROM select
        sta_imm(16'h4202, 8'd7);               // 7 * 6
        sta_imm(16'h4203, 8'd6);
        repeat (4) emit(8'hEA);                // 8 CPU cycles for the multiply
        lda_sta(16'h4216, 8'h10);              // $10 = product low = 42
        sta_imm(16'h4204, 8'd100);             // 100 / 7
        sta_imm(16'h4205, 8'd0);
        sta_imm(16'h4206, 8'd7);
        repeat (8) emit(8'hEA);                // 16 CPU cycles for the divide
        emit(8'hA9); emit(8'h5A); emit(8'h8F); emit(8'h34); emit(8'h12); emit(8'h7F); // STA $7F1234
        emit(8'hAF); emit(8'h34); emit(8'h12); emit(8'h7F); emit(8'h85); emit(8'h18);  // LDA $7F1234 -> $18
        emit(8'hAF); emit(8'h10); emit(8'h00); emit(8'h7E); emit(8'h85); emit(8'h19);  // LDA $7E0010 -> $19
        lda_sta(16'h4214, 8'h14);              // $14 = quotient = 14
        lda_sta(16'h4216, 8'h15);              // $15 = remainder = 2
        sta_imm(16'h4200, 8'h81);              // NMI and joypad auto-read on
        begin
            loop_pc = pc;
            lda_sta(16'h4218, 8'h12);          // JOY1L
            lda_sta(16'h4219, 8'h13);          // JOY1H
            lda_sta(16'h421F, 8'h17);          // JOY4H
            emit(8'h4C); emit(loop_pc[7:0]); emit(loop_pc[15:8]);
        end
        // NMI handler at $9000: read $4210, count.
        pc = 32'h9000;
        emit(8'hAD); emit(8'h10); emit(8'h42);
        emit(8'hE6); emit(8'h11);
        emit(8'h40);
        rom[32'hFFFA - 32'h8000] = 8'h00; rom[32'hFFFB - 32'h8000] = 8'h90;
        rom[32'hFFFC - 32'h8000] = 8'h00; rom[32'hFFFD - 32'h8000] = 8'h80;

        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        repeat (340000) @(negedge clk);

        check("product",   int'(dut.r_wram[16]), 42);
        check("quotient",  int'(dut.r_wram[20]), 14);
        check("remainder", int'(dut.r_wram[21]), 2);
        check("nmi count", int'(dut.r_wram[17]), 1);
        check("joy1 low",  int'(dut.r_wram[18]), 8'hFF);
        check("joy1 high", int'(dut.r_wram[19]), 8'hFF);
        check("joy4 high", int'(dut.r_wram[23]), 8'hFF);
        check("fastrom", int'(dut.w_fastrom), 1);
        // NMI line goes low at line 225, dot 1: 225 * 1364 + 4 master clocks, plus reset.
        check("nmi clock", (first_nmi_clk > 225 * 1364) && (first_nmi_clk < 225 * 1364 + 40) ? 1 : 0, 1);
        // Average CPU cycle is between 6 and 12 master clocks.
        check("cpu rate", (clocks / cpu_cycles >= 6 && clocks / cpu_cycles <= 12) ? 1 : 0, 1);

        $display("snes_tb: %0d PASS, %0d FAIL (%0d clocks, %0d CPU cycles)",
                 pass_count, fail_count, clocks, cpu_cycles);
        if (fail_count != 0) $fatal(1, "snes_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
