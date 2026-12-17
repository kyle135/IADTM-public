// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// snes_uart_loader on its own, at CPB clocks a bit: noise and a bad header (answered "E", nothing
// changes), then a 32 KB LoROM and a 64 KB HiROM with SRAM, each word written once and in place,
// answered "K" and the sum, with the new settings taken only at the end. A ROM that stops halfway
// times out and leaves the SNES held. Writes are acknowledged a few clocks late, as the SDRAM does.
// At 16 clocks a bit or more, loads also arrive a clock a bit slow and fast.
module snes_uart_loader_tb #(parameter int CPB = 23);
    localparam int TIMEOUT = 20000;

    logic clk = 1'b0, rst_n = 1'b0, rxd = 1'b1;
    wire txd, wr_tgl, loading, loaded, hirom, sram_en;
    wire [21:1] wr_word;
    wire [15:0] wr_dat;
    wire [21:0] rom_mask;
    wire [16:0] sram_mask;
    logic wr_ack = 1'b0;
    logic [15:0] mem [int];
    int writes = 0, errors = 0, checks = 0;
    logic [7:0] reply [$];
    int tx_cpb = CPB;                           // The PC's bit time, which may be off

    always #5 clk = !clk;

    snes_uart_loader #(.CLKS_PER_BIT(CPB), .TIMEOUT_CLOCKS(TIMEOUT)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_rxd(rxd), .o_txd(txd), .o_wr_tgl(wr_tgl), .o_wr_word(wr_word),
        .o_wr_dat(wr_dat), .i_wr_ack(wr_ack), .o_loading(loading), .o_loaded(loaded), .o_hirom(hirom),
        .o_rom_mask(rom_mask), .o_sram_en(sram_en), .o_sram_mask(sram_mask)
    );

    // The SDRAM side: take each write a few clocks after it is asked for
    always @(posedge clk) begin
        if (wr_tgl != wr_ack) begin
            repeat (5) @(posedge clk);
            if (mem.exists(int'(wr_word))) begin
                errors++;
                $display("FAIL word %06x written twice", wr_word);
            end
            mem[int'(wr_word)] = wr_dat;
            writes++;
            wr_ack <= wr_tgl;
        end
    end

    initial forever begin
        logic [7:0] v;
        @(negedge txd);
        repeat (CPB / 2) @(posedge clk);
        for (int i = 0; i < 8; i++) begin
            repeat (CPB) @(posedge clk);
            v[i] = txd;
        end
        repeat (CPB) @(posedge clk);
        if (txd) reply.push_back(v);
    end

    task automatic check(input bit ok, input string what);
        checks++;
        if (!ok) begin
            errors++;
            $display("FAIL %s", what);
        end
    endtask

    task automatic send(input logic [7:0] v);
        logic [9:0] bits = {1'b1, v, 1'b0};
        for (int i = 0; i < 10; i++) begin
            rxd = bits[i];
            repeat (tx_cpb) @(posedge clk);
        end
    endtask

    task automatic send_str(input string t);
        for (int i = 0; i < t.len(); i++) send(t[i]);
    endtask

    function automatic logic [7:0] rom_byte(input int i, input int seed);
        return 8'((i * 13) ^ (i >> 8) ^ seed);
    endfunction

    // A whole load; stop_at < bytes cuts it short
    task automatic load(input logic hi, input int log2, input int sram, input int seed, input int stop_at);
        int bytes = 1 << log2;
        logic [7:0] sum = 8'h00;
        reply.delete();
        mem.delete();
        writes = 0;
        @(negedge clk);                         // Half a clock off the receiver's edges
        send_str("SNES");
        send(8'(hi)); send(8'(log2)); send(8'(sram));
        repeat (4) @(posedge clk);
        check(loading, "loading after a good header");
        for (int i = 0; i < bytes && i < stop_at; i++) begin
            send(rom_byte(i, seed));
            sum += rom_byte(i, seed);
        end
        if (stop_at < bytes) return;
        repeat (30 * CPB) @(posedge clk);
        check(reply.size() == 2 && reply[0] == "K" && reply[1] == sum,
              $sformatf("reply K %02x, got %0d bytes %02x %02x", sum, reply.size(),
                        reply.size() > 0 ? reply[0] : 8'h00, reply.size() > 1 ? reply[1] : 8'h00));
        check(!loading && loaded, "loading ends, loaded");
        check(writes == bytes / 2, $sformatf("%0d writes, want %0d", writes, bytes / 2));
        begin
            int bad = 0;
            for (int w = 0; w < bytes / 2; w++)
                if (!mem.exists(w) || mem[w] != {rom_byte(2 * w + 1, seed), rom_byte(2 * w, seed)}) bad++;
            check(bad == 0, $sformatf("%0d words wrong or missing", bad));
        end
        check(hirom == hi && rom_mask == 22'(bytes - 1), $sformatf("settings HiROM %0d mask %06x", hirom, rom_mask));
        check(sram_en == (sram != 0) && (sram == 0 || sram_mask == 17'((1024 << sram) - 1)),
              $sformatf("SRAM %0d mask %05x", sram_en, sram_mask));
    endtask

    initial begin
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (10) @(posedge clk);

        // Noise, then a header with a size it cannot take
        send_str("NOISE SNE");
        send_str("SNES");
        send(8'd0); send(8'd23); send(8'd0);
        repeat (30 * CPB) @(posedge clk);
        check(reply.size() == 1 && reply[0] == "E", "a 8 MB header gets E");
        check(!loading && !loaded && writes == 0, "and changes nothing");
        // SRAM code too big
        reply.delete();
        send_str("SNES");
        send(8'd0); send(8'd15); send(8'd8);
        repeat (30 * CPB) @(posedge clk);
        check(reply.size() == 1 && reply[0] == "E", "SRAM code 8 gets E");

        load(1'b0, 15, 0, 8'h11, 1 << 30);
        load(1'b1, 16, 3, 8'h5C, 1 << 30);

        // Half a ROM, then silence: back to looking for the magic, the SNES still held,
        // the old settings kept
        load(1'b0, 15, 1, 8'h77, 1000);
        repeat (TIMEOUT + 100) @(posedge clk);
        check(loading && dut.r_state == 3'd0, "a ROM that stops times out, SNES held");
        check(hirom == 1'b1 && rom_mask == 22'hFFFF, "the last good settings stay");
        load(1'b0, 15, 1, 8'h77, 1 << 30);

        // A PC whose bit time is a clock off: 4.3 % at 23 clocks a bit
        if (CPB >= 16) begin
            tx_cpb = CPB - 1;
            load(1'b0, 15, 0, 8'h21, 1 << 30);
            tx_cpb = CPB + 1;
            load(1'b1, 16, 0, 8'h42, 1 << 30);
            tx_cpb = CPB;
        end

        if (errors != 0) $fatal(1, "snes_uart_loader_tb: %0d of %0d checks failed", errors, checks);
        $display("PASS snes_uart_loader_tb CPB=%0d: %0d checks", CPB, checks);
        $finish;
    end
endmodule
`default_nettype wire
