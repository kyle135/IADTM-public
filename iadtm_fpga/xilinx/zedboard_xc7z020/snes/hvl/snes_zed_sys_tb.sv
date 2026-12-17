// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// The ZedBoard's SNES with a cartridge in the PS DDR: snes_board (as snes_zedboard_top sets it
// up) + snes_ddr_cart + axi3_ddr_model, the ROM placed straight into the model (the SD path
// has its own bench). Runs to a frame and writes the picture in hvl/snes_rom_tb.sv's format
// (sw/ppu_frame.py reads it), so a run through the cache can be compared with one where the
// ROM always answers at once.
// Plusargs: +ROM=<path> (required; LoROM, or +HIROM), +FRAME_OUT=<file> +FRAME_AT=<n>
// [+FRAME_EVERY=<k>], +SEED=<n>. Reports the line fills and the clocks the core waited.
module snes_zed_sys_tb #(parameter int CACHE_ADR = 16);
    localparam int ROM_MAX = 4194304;
    localparam logic [31:0] BASE = 32'h1000_0000;

    logic clk = 1'b0, clk2 = 1'b0, rst_n = 1'b0;
    always #11.64 clk2 = ~clk2;
    always @(posedge clk2) clk <= ~clk;

    wire  [31:0] araddr, awaddr;
    wire  [3:0]  arlen;
    wire  [63:0] rdata, wdata;
    wire  [1:0]  rresp, bresp;
    wire         arvalid, arready, rlast, rvalid, rready, awvalid, awready, wvalid, wready;
    wire         bvalid, bready, cart_busy, cart_err, ext_rd, ext_rdy;
    wire  [21:0] ext_adr;
    wire  [7:0]  ext_dat;
    int          errors, reads, writes;
    logic        hirom = 1'b0, sram_en = 1'b0;
    logic [21:0] rom_mask = '0;
    logic [16:0] sram_mask = '0;

    snes_ddr_cart #(.CACHE_ADR(CACHE_ADR), .BASE(BASE)) cart (
        .i_clk(clk), .i_rst_n(rst_n), .i_we(1'b0), .i_wadr('0), .i_wdat(8'h00), .o_busy(cart_busy),
        .i_rd(ext_rd), .i_adr(ext_adr), .o_dat(ext_dat), .o_rdy(ext_rdy), .o_err(cart_err), .o_fill(),
        .o_araddr(araddr), .o_arvalid(arvalid), .i_arready(arready), .o_arlen(arlen),
        .i_rdata(rdata), .i_rresp(rresp), .i_rlast(rlast), .i_rvalid(rvalid), .o_rready(rready),
        .o_awaddr(awaddr), .o_awvalid(awvalid), .i_awready(awready), .o_wdata(wdata),
        .o_wvalid(wvalid), .i_wready(wready), .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready));

    axi3_ddr_model #(.MEM_BYTES(ROM_MAX), .BASE(BASE)) ddr (
        .i_clk(clk), .i_dead(1'b0), .i_araddr(araddr), .i_arlen(arlen), .i_arvalid(arvalid),
        .o_arready(arready), .o_rdata(rdata), .o_rresp(rresp), .o_rlast(rlast), .o_rvalid(rvalid),
        .i_rready(rready), .i_awaddr(awaddr), .i_awvalid(awvalid), .o_awready(awready),
        .i_wdata(wdata), .i_wlast(1'b1), .i_wvalid(wvalid), .o_wready(wready), .o_bresp(bresp),
        .o_bvalid(bvalid), .i_bready(bready), .o_errors(errors), .o_reads(reads), .o_writes(writes));

    snes_board #(.DEMO_ADR(15), .SRAM_ADR(15)) dut (
        .i_clk(clk), .i_clk2(clk2), .i_rst_n(rst_n && !cart_busy),
        .o_hsync(), .o_vsync(), .o_r(), .o_g(), .o_b(), .o_audio_l(), .o_audio_r(), .o_sample_l(), .o_sample_r(),
        .o_joy_latch(), .o_joy_clk1(), .o_joy_clk2(), .i_joy_d1_n(1'b1), .i_joy_d2_n(1'b1),
        .o_frame(), .o_overrun(), .o_loading(),
        .i_rom_we(1'b0), .i_rom_wadr('0), .i_rom_wdat(8'h00), .i_rom_hirom(1'b0),
        .i_ext_en(1'b1), .i_ext_hirom(hirom), .i_ext_rom_mask(rom_mask), .i_ext_sram_en(sram_en),
        .i_ext_sram_mask(sram_mask), .o_ext_rd(ext_rd), .o_ext_adr(ext_adr), .i_ext_dat(ext_dat),
        .i_ext_rdy(ext_rdy),
        .i_rxd(1'b1), .o_txd(), .o_sd_clk(), .o_sd_cke(), .o_sd_cs_n(), .o_sd_ras_n(), .o_sd_cas_n(),
        .o_sd_we_n(), .o_sd_dqm(), .o_sd_ba(), .o_sd_a(), .o_sd_dq(), .o_sd_dq_oe(), .i_sd_dq(16'h0000));

    // The picture, as snes_rom_tb collects it
    logic [14:0] frame_main [0:240*256-1];
    logic [14:0] frame_sub  [0:240*256-1];
    wire        pix_valid = dut.w_pix_valid;
    wire [7:0]  pix_x     = dut.w_pix_x;
    wire [7:0]  pix_y     = dut.u_ppu.o_y;
    wire [8:0]  v         = dut.w_v;
    always @(posedge clk) if (pix_valid && pix_y >= 8'd1 && pix_y <= 8'd239) begin
        frame_main[(int'(pix_y) - 1) * 256 + int'(pix_x)] <= dut.w_pix_main;
        frame_sub[(int'(pix_y) - 1) * 256 + int'(pix_x)]  <= dut.w_pix_sub;
    end

    // Clocks the core was actually held by the cartridge: a CPU cycle's last clock stretched,
    // or a DMA slot held at its latch (the wait signal itself is also high early in a cycle,
    // before a hit is known, where it changes nothing)
    longint waits = 0;
    always @(posedge clk) if ((dut.u_snes.u_io.u_clk.w_end && dut.u_snes.u_io.u_clk.i_wait
                               && !dut.u_snes.u_io.u_clk.i_hold) || dut.u_snes.u_dma.w_hold) waits++;

    task automatic write_frame(input string out_path);
        int fd;
        fd = $fopen(out_path, "w");
        if (fd == 0) $fatal(1, "cannot open %s", out_path);
        for (int i = 0; i < 224 * 256; i++) $fdisplay(fd, "%04x %04x", frame_main[i], frame_sub[i]);
        $fclose(fd);
    endtask

    initial begin
        string path, frame_out;
        int fd, n, skip, frame_at, frame_every, seed;
        logic [7:0] b;
        int size, code;
        if (!$value$plusargs("ROM=%s", path)) $fatal(1, "usage: +ROM=<path>");
        if (!$value$plusargs("FRAME_OUT=%s", frame_out) || !$value$plusargs("FRAME_AT=%d", frame_at))
            $fatal(1, "need +FRAME_OUT= and +FRAME_AT=");
        if (!$value$plusargs("FRAME_EVERY=%d", frame_every)) frame_every = 0;
        if ($value$plusargs("SEED=%d", seed)) void'($urandom(seed));
        hirom = $test$plusargs("HIROM");
        fd = $fopen(path, "rb");
        if (fd == 0) $fatal(1, "cannot open %s", path);
        n = 0;
        while ($fread(b, fd) == 1 && n < ROM_MAX + 512) begin
            if (n < ROM_MAX) ddr.mem[n] = b;
            n++;
        end
        $fclose(fd);
        skip = (n % 1024 == 512) ? 512 : 0;
        if (skip != 0) for (int i = 0; i < n - 512; i++) ddr.mem[i] = ddr.mem[i + 512];
        n -= skip;
        size = 32768; while (size < n) size *= 2;
        if (size != n) $fatal(1, "a %0d-byte ROM: this bench takes powers of two", n);
        rom_mask = 22'(size - 1);
        code = int'(ddr.mem[(hirom ? 32'hFFD8 : 32'h7FD8)]);
        sram_en = (code != 0 && code <= 7);
        sram_mask = sram_en ? 17'((1024 << code) - 1) : '0;
        $display("snes_zed_sys_tb: %s, %0d bytes, %s, SRAM %0d bytes, cache %0d KB", path, n,
                 hirom ? "HiROM" : "LoROM", sram_en ? (1024 << code) : 0, (1 << CACHE_ADR) / 1024);

        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        for (int i = 1; i <= frame_at; i++) begin
            @(posedge v[0]);
            wait (v == 9'd230);
            wait (v == 9'd0);
            if (frame_every != 0 && (i % frame_every) == 0) write_frame($sformatf("%s.%0d", frame_out, i));
        end
        write_frame(frame_out);
        $display("snes_zed_sys_tb: frame %0d written; %0d line fills, %0d clocks held (%0.3f%%), cart error %0d, AXI faults %0d",
                 frame_at, reads, waits, 100.0 * real'(waits) / real'($time / 46.56), cart_err, errors);
        if (cart_err || errors != 0) $fatal(1, "snes_zed_sys_tb: DDR error");
        $finish;
    end
endmodule
`default_nettype wire
