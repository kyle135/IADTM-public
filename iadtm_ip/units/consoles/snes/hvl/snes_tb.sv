// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// Top-level check: the `snes` system runs a ROM from a modelled cartridge and exercises
// WRAM (including the $7E/$7F banks and the low mirror), math, NMI, joypad auto-read and
// general DMA in both directions (CPU held while the DMA owns the buses), the $2180 WRAM
// port from the CPU and from DMA, and smoke-ROM checks: reset vector fetch, pass PC reached,
// no cartridge writes.
module snes_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    wire [23:0] cart_adr;
    wire  [7:0] cart_dat;
    wire cart_rd, cart_wr, vblank;
    logic [7:0] rom [0:32767];

    wire [7:0] bbus_adr, wdat;
    wire [31:0] apu_to;
    int prog_end;
    wire bbus_rd, bbus_wr;
    logic [7:0] b_log_adr [0:15];
    logic [7:0] b_log_dat [0:15];
    int         nb = 0;

    always #5 clk = ~clk;

    assign cart_dat = rom[cart_adr[14:0]];

    snes dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_port1(2'b01), .i_port2(2'b10), .i_overscan(1'b0), .i_interlace(1'b0), .o_field(),
        .i_cart_dat(cart_dat), .i_cart_rdy(1'b1), .i_bbus_dat(8'hB0 ^ bbus_adr), .i_abort_n(1'b1), .i_apu_from(32'hD4C3B2A1),
        .o_cart_adr(cart_adr), .o_cart_rd(cart_rd), .o_cart_wr(cart_wr), .o_bbus_adr(bbus_adr),
        .o_bbus_rd(bbus_rd), .o_bbus_wr(bbus_wr), .o_bbus_rd_stb(), .o_bbus_wr_stb(), .o_wdat(wdat), .o_joy_latch(), .o_joy_clk1(), .o_joy_clk2(),
        .o_dot_tick(), .o_h(), .o_v(), .o_vblank(vblank), .o_hblank(), .o_apu_to(apu_to), .o_apu_wr()
    );

    int pass_count = 0;
    int fail_count = 0;
    int pc;
    int loop_pc;
    int cpu_cycles = 0;
    int first_nmi_clk = -1;
    int clocks = 0;

    int busy_clocks = 0;
    int vec_lo_reads = 0;
    int vec_hi_reads = 0;
    int cart_writes = 0;
    int pass_pc_hits = 0;
    int rdy_in_busy = 0;
    int adr_moved = 0;
    int dma_runs = 0;
    logic        busy_q = 1'b0;
    logic [23:0] adr_q;

    always @(posedge clk) if (rst_n) begin
        if (cart_rd && cart_adr == 24'h00FFFC) vec_lo_reads <= vec_lo_reads + 1;
        if (cart_rd && cart_adr == 24'h00FFFD) vec_hi_reads <= vec_hi_reads + 1;
        if (cart_wr) cart_writes <= cart_writes + 1;
        if (cart_rd && cart_adr == 24'(loop_pc)) pass_pc_hits <= pass_pc_hits + 1;
        if (bbus_wr && nb < 16) begin
            b_log_adr[nb] <= bbus_adr;
            b_log_dat[nb] <= wdat;
            nb <= nb + 1;
        end
        busy_q <= dut.w_dma_busy;
        adr_q  <= dut.w_adr;
        if (dut.w_dma_busy) begin
            busy_clocks <= busy_clocks + 1;
            if (dut.w_rdy) rdy_in_busy <= rdy_in_busy + 1;
            if (busy_q && dut.w_adr != adr_q) adr_moved <= adr_moved + 1;
        end
        if (dut.w_dma_busy && !busy_q) dma_runs <= dma_runs + 1;
    end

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
        // General DMA: ch0 A->B ($00:8800 -> $2118, 4 bytes), ch1 B->A ($2139 -> $0200, 3 bytes)
        sta_imm(16'h4300, 8'h00); sta_imm(16'h4301, 8'h18);
        sta_imm(16'h4302, 8'h00); sta_imm(16'h4303, 8'h88); sta_imm(16'h4304, 8'h00);
        sta_imm(16'h4305, 8'h04); sta_imm(16'h4306, 8'h00);
        sta_imm(16'h4310, 8'h80); sta_imm(16'h4311, 8'h39);
        sta_imm(16'h4312, 8'h00); sta_imm(16'h4313, 8'h02); sta_imm(16'h4314, 8'h00);
        sta_imm(16'h4315, 8'h03); sta_imm(16'h4316, 8'h00);
        sta_imm(16'h420B, 8'h03);              // start both channels; the CPU stalls here
        sta_imm(16'h001A, 8'h77);              // runs only after the DMA finishes
        // WRAM port from the CPU: write two bytes at $0300, read them back
        sta_imm(16'h2181, 8'h00); sta_imm(16'h2182, 8'h03); sta_imm(16'h2183, 8'h00);
        sta_imm(16'h2180, 8'hC1); sta_imm(16'h2180, 8'hC2);
        sta_imm(16'h2181, 8'h00); sta_imm(16'h2182, 8'h03);
        lda_sta(16'h2180, 8'h1B); lda_sta(16'h2180, 8'h1C);
        // WRAM fill by DMA: ch2 fixed A-bus byte ($00:8800) -> $2180, 8 bytes at $0400
        sta_imm(16'h2181, 8'h00); sta_imm(16'h2182, 8'h04);
        sta_imm(16'h4320, 8'h08); sta_imm(16'h4321, 8'h80);
        sta_imm(16'h4322, 8'h00); sta_imm(16'h4323, 8'h88); sta_imm(16'h4324, 8'h00);
        sta_imm(16'h4325, 8'h08); sta_imm(16'h4326, 8'h00);
        sta_imm(16'h420B, 8'h04);
        // APU ports (with a mirror) and the H/V counter latch
        sta_imm(16'h2140, 8'h5A); sta_imm(16'h2143, 8'hA5); sta_imm(16'h2146, 8'h77);
        lda_sta(16'h2141, 8'h1D); lda_sta(16'h2147, 8'h1E);
        emit(8'hAD); emit(8'h37); emit(8'h21);   // LDA $2137: latch H/V
        lda_sta(16'h213C, 8'h30); lda_sta(16'h213C, 8'h31);
        lda_sta(16'h213D, 8'h32); lda_sta(16'h213D, 8'h33);
        lda_sta(16'h213F, 8'h34);
        prog_end = pc;
        sta_imm(16'h4200, 8'h81);              // NMI and joypad auto-read on
        begin
            loop_pc = pc;
            lda_sta(16'h4218, 8'h12);          // JOY1L
            lda_sta(16'h4219, 8'h13);          // JOY1H
            lda_sta(16'h421F, 8'h17);          // JOY4H
            emit(8'h4C); emit(loop_pc[7:0]); emit(loop_pc[15:8]);
        end
        pc = 32'h8800;
        emit(8'h11); emit(8'h22); emit(8'h33); emit(8'h44);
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
        check("wram $7F1234", int'(dut.r_wram[17'h11234]), 8'h5A);
        check("LDA $7F1234", int'(dut.r_wram[24]), 8'h5A);
        check("LDA $7E0010 mirror", int'(dut.r_wram[25]), 42);
        check("dma runs", dma_runs, 2);
        check("apu ports to APU", int'(apu_to), 32'hA577005A);
        check("apu read port 1", int'(dut.r_wram[29]), 8'hB2);
        check("apu read mirror $2147 -> port 3", int'(dut.r_wram[30]), 8'hD4);
        check("OPHCT low", int'(dut.r_wram[48]), int'(dut.u_bb.r_h_lat[7:0]));
        check("OPHCT high", int'(dut.r_wram[49]), int'(dut.u_bb.r_h_lat[8]));
        check("OPVCT low", int'(dut.r_wram[50]), int'(dut.u_bb.r_v_lat[7:0]));
        check("OPVCT high", int'(dut.r_wram[51]), int'(dut.u_bb.r_v_lat[8]));
        check("latch status", int'(dut.r_wram[52]), 8'h43);
        check("latched counters plausible", (dut.u_bb.r_v_lat > 0 && dut.u_bb.r_v_lat < 30 && dut.u_bb.r_h_lat < 340) ? 1 : 0, 1);
        check("program fits below data", (prog_end < 32'h8800) ? 1 : 0, 1);
        check("wm port write[0]", int'(dut.r_wram[16'h0300]), 8'hC1);
        check("wm port write[1]", int'(dut.r_wram[16'h0301]), 8'hC2);
        check("wm port read[0]", int'(dut.r_wram[27]), 8'hC1);
        check("wm port read[1]", int'(dut.r_wram[28]), 8'hC2);
        for (int i = 0; i < 8; i++) check($sformatf("wm dma fill %0d", i), int'(dut.r_wram[16'h0400 + i]), 8'h11);
        check("wm dma fill end", int'(dut.r_wram[16'h0408]), 8'h00);
        check("wm address after fill", int'(dut.r_wmadd), 17'h0408);
        check("reset vector low read", vec_lo_reads >= 1 ? 1 : 0, 1);
        check("reset vector high read", vec_hi_reads >= 1 ? 1 : 0, 1);
        check("pass PC reached", pass_pc_hits >= 1 ? 1 : 0, 1);
        check("no cart writes", cart_writes, 0);
        check("dma b writes", nb, 4);
        for (int i = 0; i < 4; i++) begin
            check($sformatf("dma b adr %0d", i), int'(b_log_adr[i]), 8'h18);
            check($sformatf("dma b dat %0d", i), int'(b_log_dat[i]), 8'h11 * (i + 1));
        end
        for (int i = 0; i < 3; i++)
            check($sformatf("dma b2a wram %0d", i), int'(dut.r_wram[16'h0200 + i]), 8'hB0 ^ 8'h39);
        check("dma busy clocks", (busy_clocks >= 120 && busy_clocks <= 150) ? 1 : 0, 1);
        check("cpu rdy low in dma", rdy_in_busy, 0);
        check("cpu address frozen in dma", adr_moved, 0);
        check("cpu resumed after dma", int'(dut.r_wram[26]), 8'h77);
        // NMI line goes low at line 225, dot 1: 225 * 1364 + 4 master clocks, plus reset.
        check("nmi clock", (first_nmi_clk > 225 * 1364) && (first_nmi_clk < 225 * 1364 + 40) ? 1 : 0, 1);
        // Average CPU cycle is between 6 and 12 master clocks.
        check("cpu rate", (clocks / cpu_cycles >= 6 && clocks / cpu_cycles <= 12) ? 1 : 0, 1);

        $display("snes_tb: %0d PASS, %0d FAIL (%0d clocks, %0d CPU cycles, DMA busy %0d clocks)",
                 pass_count, fail_count, clocks, cpu_cycles, busy_clocks);
        if (fail_count != 0) $fatal(1, "snes_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
