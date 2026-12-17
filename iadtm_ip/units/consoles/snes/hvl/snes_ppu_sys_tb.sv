// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// System check: a ROM on the real 5A22 core programs snes_ppu through the external B-bus
// of `snes`, from the CPU and from DMA in both directions, and reads the results back.
module snes_ppu_sys_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic [7:0] rom [0:32767];
    wire [23:0] cart_adr;
    wire [7:0] bbus_adr, wdat, ppu_dat;
    wire bbus_rd_stb, bbus_wr_stb, ppu_hit, vblank, hblank;
    int pc;
    int loop_pc;
    int prog_end;
    int pass_pc_hits = 0;
    int wr_count [0:255];
    int rd_count [0:255];

    always #5 clk = ~clk;

    snes dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_port1(2'b00), .i_port2(2'b00), .i_overscan(1'b0), .i_interlace(1'b0), .o_field(),
        .i_cart_dat(rom[cart_adr[14:0]]), .i_cart_rdy(1'b1), .i_bbus_dat(ppu_hit ? ppu_dat : 8'h00),
        .i_abort_n(1'b1), .i_apu_from(32'd0),
        .o_cart_adr(cart_adr), .o_cart_rd(), .o_cart_wr(), .o_bbus_adr(bbus_adr),
        .o_bbus_rd(), .o_bbus_wr(), .o_bbus_rd_stb(bbus_rd_stb), .o_bbus_wr_stb(bbus_wr_stb),
        .o_wdat(wdat), .o_joy_latch(), .o_joy_clk1(), .o_joy_clk2(), .o_dot_tick(), .o_h(),
        .o_v(), .o_vblank(vblank), .o_hblank(hblank), .o_apu_to(), .o_apu_wr()
    );

    snes_ppu ppu (
        .i_clk(clk), .i_rst_n(rst_n), .i_adr(bbus_adr), .i_dat(wdat),
        .i_wr_stb(bbus_wr_stb), .i_rd_stb(bbus_rd_stb), .o_dat(ppu_dat), .o_hit(ppu_hit),
        .i_vblank(vblank), .i_hblank(hblank), .i_h(9'd100), .i_v(9'd0), .i_dot_tick(1'b0), .i_field(1'b0),
        .o_regs(), .o_pix_valid(), .o_x(), .o_y(), .o_main(), .o_sub(), .o_overrun()
    );

    always @(posedge clk) if (rst_n) begin
        if (bbus_wr_stb) wr_count[bbus_adr] <= wr_count[bbus_adr] + 1;
        if (bbus_rd_stb) rd_count[bbus_adr] <= rd_count[bbus_adr] + 1;
        if (dut.w_rdy && dut.w_vpa && dut.w_adr == 24'(loop_pc)) pass_pc_hits <= pass_pc_hits + 1;
    end

    int pass_count = 0;
    int fail_count = 0;

    task automatic check(input string name, input int got, input int expected);
        if (got == expected) pass_count++;
        else begin
            fail_count++;
            $display("FAIL %s: got %0h expected %0h", name, got, expected);
        end
    endtask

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

    // DMA channel ch: control, B-bus register, 16-bit bank-0 A-bus address and count, go.
    task automatic dma(input logic [3:0] ch, input logic [7:0] ctl, input logic [7:0] b,
                       input logic [15:0] a, input logic [7:0] n);
        logic [15:0] base = {8'h43, ch, 4'h0};
        sta_imm(base + 16'd0, ctl); sta_imm(base + 16'd1, b);
        sta_imm(base + 16'd2, a[7:0]); sta_imm(base + 16'd3, a[15:8]);
        sta_imm(base + 16'd4, 8'h00);
        sta_imm(base + 16'd5, n); sta_imm(base + 16'd6, 8'h00);
        sta_imm(16'h420B, 8'(1 << ch));
    endtask

    function automatic int w(input int a);
        return int'(dut.r_wram[a]);
    endfunction

    initial begin
        for (int i = 0; i < 32768; i++) rom[i] = 8'hEA;
        for (int i = 0; i < 256; i++) begin
            wr_count[i] = 0;
            rd_count[i] = 0;
        end

        pc = 32'h8000;
        sta_imm(16'h2100, 8'h80);              // forced blank
        sta_imm(16'h2105, 8'h09);              // a register kept for a future renderer
        // VRAM by DMA, step on the high byte: words $2211 $4433 $6655 $8877 at $1000
        sta_imm(16'h2115, 8'h80);
        sta_imm(16'h2116, 8'h00); sta_imm(16'h2117, 8'h10);
        dma(4'd0, 8'h01, 8'h18, 16'h8800, 8'd8);
        // Back to WRAM $0200 by DMA from $2139/$213A: W0 W0 W1 W2, the prefetch order
        sta_imm(16'h2116, 8'h00); sta_imm(16'h2117, 8'h10);
        dma(4'd1, 8'h81, 8'h39, 16'h0200, 8'd8);
        // OAM by DMA, CPU read back
        sta_imm(16'h2102, 8'h00); sta_imm(16'h2103, 8'h00);
        dma(4'd2, 8'h00, 8'h04, 16'h8810, 8'd4);
        sta_imm(16'h2102, 8'h00);
        lda_sta(16'h2138, 8'h40); lda_sta(16'h2138, 8'h41);
        lda_sta(16'h2138, 8'h42); lda_sta(16'h2138, 8'h43);
        // OAM high table from the CPU
        sta_imm(16'h2102, 8'h00); sta_imm(16'h2103, 8'h01);
        sta_imm(16'h2104, 8'h5A);
        sta_imm(16'h2102, 8'h00);
        lda_sta(16'h2138, 8'h44);
        // CGRAM from the CPU
        sta_imm(16'h2121, 8'h10);
        sta_imm(16'h2122, 8'h34); sta_imm(16'h2122, 8'h92);
        sta_imm(16'h2121, 8'h10);
        lda_sta(16'h213B, 8'h45); lda_sta(16'h213B, 8'h46);
        // Mode 7 multiply and STAT77
        sta_imm(16'h211B, 8'h34); sta_imm(16'h211B, 8'h12);
        sta_imm(16'h211C, 8'hFF); sta_imm(16'h211C, 8'hFE);
        lda_sta(16'h2134, 8'h47); lda_sta(16'h2135, 8'h48); lda_sta(16'h2136, 8'h49);
        lda_sta(16'h213E, 8'h4A);
        // VRAM writes are dropped in active display
        sta_imm(16'h2100, 8'h0F);
        sta_imm(16'h2116, 8'h00); sta_imm(16'h2117, 8'h20);
        sta_imm(16'h2118, 8'hAA); sta_imm(16'h2119, 8'h55);
        sta_imm(16'h2100, 8'h8F);
        sta_imm(16'h2116, 8'h00); sta_imm(16'h2117, 8'h20);
        lda_sta(16'h2139, 8'h4B); lda_sta(16'h213A, 8'h4C);
        // ... and land in V-blank: poll $4212 bit 7 with the display on
        sta_imm(16'h2100, 8'h0F);
        emit(8'h2C); emit(8'h12); emit(8'h42);  // BIT $4212
        emit(8'h10); emit(8'hFB);               // BPL back to the BIT
        sta_imm(16'h2116, 8'h00); sta_imm(16'h2117, 8'h21);
        sta_imm(16'h2118, 8'hC1); sta_imm(16'h2119, 8'hC2);
        sta_imm(16'h2100, 8'h8F);
        sta_imm(16'h2116, 8'h00); sta_imm(16'h2117, 8'h21);
        lda_sta(16'h2139, 8'h4D); lda_sta(16'h213A, 8'h4E);
        // B-bus devices inside `snes`: these accesses must stay off the external strobes
        sta_imm(16'h2140, 8'h01); sta_imm(16'h2180, 8'h02);
        lda_sta(16'h2140, 8'h4F); lda_sta(16'h2180, 8'h50); lda_sta(16'h213C, 8'h51);
        prog_end = pc;
        loop_pc = pc;
        emit(8'h4C); emit(loop_pc[7:0]); emit(loop_pc[15:8]);

        pc = 32'h8800;
        emit(8'h11); emit(8'h22); emit(8'h33); emit(8'h44);
        emit(8'h55); emit(8'h66); emit(8'h77); emit(8'h88);
        pc = 32'h8810;
        emit(8'hA0); emit(8'hA1); emit(8'hA2); emit(8'hA3);
        rom[32'hFFFC - 32'h8000] = 8'h00; rom[32'hFFFD - 32'h8000] = 8'h80;

        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        repeat (340000) @(negedge clk);

        check("program fits below data", (prog_end < 32'h8800) ? 1 : 0, 1);
        check("pass PC reached", (pass_pc_hits >= 1) ? 1 : 0, 1);
        check("register export", int'(ppu.r_regs[8'h05*8 +: 8]), 8'h09);

        // VRAM DMA write
        check("vram word 0", int'(ppu.r_vram_lo[16'h1000]) | (int'(ppu.r_vram_hi[16'h1000]) << 8), 16'h2211);
        check("vram word 1", int'(ppu.r_vram_lo[16'h1001]) | (int'(ppu.r_vram_hi[16'h1001]) << 8), 16'h4433);
        check("vram word 2", int'(ppu.r_vram_lo[16'h1002]) | (int'(ppu.r_vram_hi[16'h1002]) << 8), 16'h6655);
        check("vram word 3", int'(ppu.r_vram_lo[16'h1003]) | (int'(ppu.r_vram_hi[16'h1003]) << 8), 16'h8877);
        // VRAM DMA read: one strobe per byte, or the address would run ahead
        check("dma read 0", w(16'h0200), 8'h11); check("dma read 1", w(16'h0201), 8'h22);
        check("dma read 2", w(16'h0202), 8'h11); check("dma read 3", w(16'h0203), 8'h22);
        check("dma read 4", w(16'h0204), 8'h33); check("dma read 5", w(16'h0205), 8'h44);
        check("dma read 6", w(16'h0206), 8'h55); check("dma read 7", w(16'h0207), 8'h66);
        // OAM
        for (int i = 0; i < 4; i++)
            check($sformatf("oam read %0d", i), w(8'h40 + i), 8'hA0 + i);
        check("oam high read", w(8'h44), 8'h5A);
        // CGRAM
        check("cgram low", w(8'h45), 8'h34);
        check("cgram high, bit 15 dropped", w(8'h46), 8'h12);
        // Multiply and STAT77: the $FF from MPYH leaves bit 4 set
        check("mpy low", w(8'h47), 8'h98);
        check("mpy mid", w(8'h48), 8'hDB);
        check("mpy high", w(8'h49), 8'hFF);
        check("stat77", w(8'h4A), 8'h11);
        // Access windows
        check("active write dropped low", w(8'h4B), 8'h00);
        check("active write dropped high", w(8'h4C), 8'h00);
        check("vblank write low", w(8'h4D), 8'hC1);
        check("vblank write high", w(8'h4E), 8'hC2);

        // Exactly one strobe per access. Counts include the dropped writes.
        check("$2118 strobes", wr_count[8'h18], 4 + 2);
        check("$2119 strobes", wr_count[8'h19], 4 + 2);
        check("$2139 strobes", rd_count[8'h39], 4 + 2);
        check("$213A strobes", rd_count[8'h3A], 4 + 2);
        check("$2122 strobes", wr_count[8'h22], 2);
        check("$213B strobes", rd_count[8'h3B], 2);
        check("$2104 strobes", wr_count[8'h04], 4 + 1);
        check("$2138 strobes", rd_count[8'h38], 4 + 1);
        // Internal B-bus devices stay off the external strobes
        check("no APU write strobes", wr_count[8'h40], 0);
        check("no WRAM port write strobes", wr_count[8'h80], 0);
        check("no APU read strobes", rd_count[8'h40], 0);
        check("no WRAM port read strobes", rd_count[8'h80], 0);
        check("no counter read strobes", rd_count[8'h3C], 0);

        $display("snes_ppu_sys_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "snes_ppu_sys_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
