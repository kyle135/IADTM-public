// Author: Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
//
// nes_dmc_dma_tb: DMC DMA through nes_cpu_map, one CPU bus cycle per clock, against the
// 2A03's rules (nesdev "DMA"):
//   - a load DMA ($4015 enabling the DMC with its buffer empty) halts on the first get
//     cycle at least three cycles after the write and takes 3 cycles (halt, dummy, get);
//   - a reload DMA (the output unit emptied the buffer) halts on a put cycle and takes
//     4 (halt, dummy, alignment, get);
//   - the halt takes only on a CPU read: while the CPU writes it waits, and the first
//     read cycle after is the halt, whatever its parity;
//   - in the halt, dummy and alignment cycles the halted CPU's read stays on the bus and
//     repeats its side effects: a $2007 read increments v on each, and a $4016 read
//     clocks the controller once for the run, so the CPU's own read sees the next bit;
//   - only the get cycle drives the sample address.
// Get cycles are the ones OAM DMA reads on (nes_cpu_map r_cpu_cycle_odd low).
`timescale 1ns/1ps
`default_nettype none

module nes_dmc_dma_tb;
    logic clk;
    logic rst_n;
    logic [15:0] cpu_addr;
    logic cpu_rd_wr_n;
    logic [7:0] cpu_wdata;
    logic [7:0] cpu_rdata;
    logic cpu_ready_n;
    logic [7:0] read_data;
    logic [7:0] buttons1;

    nes_cpu_map dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_cpu_adr(cpu_addr),
        .i_cpu_rd_wr_n(cpu_rd_wr_n),
        .i_cpu_wdat(cpu_wdata),
        .o_cpu_rdat(cpu_rdata),
        .o_cpu_rdy_n(cpu_ready_n),
        .i_joypad1_buttons(buttons1),
        .i_joypad2_buttons(8'h00),
        .i_ppu_vblank(1'b0),
        .i_ppu_vbl_first_dot(1'b0),
        .i_ppu_vblend_first_dot(1'b0), .i_ppu_scroll_ev(5'd0),
        .i_ppu_sprite0_hit(1'b0),
        .i_ppu_sprite_overflow(1'b0),
        .i_ppu_dat_in(8'h00),
        .i_ppu_dat_underlay(8'h00),
        .o_cpu_nmi_n(),
        .o_cpu_irq_n(),
        .o_ppu_ctrl(),
        .o_ppu_mask(),
        .o_ppu_scroll_x(),
        .o_ppu_scroll_y(),
        .o_ppu_adr_hi(),
        .o_ppu_adr_lo(),
        .o_ppu_dat_out(),
        .o_ppu_dat_wr(),
        .o_ppu_oam_wr(),
        .o_ppu_oam_adr(),
        .o_ppu_oam_dat(),
        .o_apu_beep(),
        .o_apu_level()
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // The stall of the last access: its length, and per stalled cycle the bus address
    // and whether that cycle was a get.
    int          last_stall;
    logic [15:0] stall_adr [0:7];
    logic        stall_get [0:7];

    function automatic logic get_cycle();
        return !dut.r_cpu_cycle_odd;
    endfunction

    // One CPU write cycle. A DMC DMA never halts a write: ready must stay high.
    task automatic cpu_write(input logic [15:0] addr, input logic [7:0] data);
        begin
            cpu_addr = addr;
            cpu_wdata = data;
            cpu_rd_wr_n = 1'b0;
            #1;
            if (cpu_ready_n !== 1'b1)
                $fatal(1, "FAIL: DMC DMA halted the CPU on a write cycle (adr %04h)", addr);
            @(posedge clk);
            #1;
            cpu_rd_wr_n = 1'b1;
        end
    endtask

    // One CPU read, repeated while the CPU is halted, as a 6502 holds its read.
    task automatic cpu_read(input logic [15:0] addr, output logic [7:0] data);
        begin
            cpu_addr = addr;
            cpu_rd_wr_n = 1'b1;
            last_stall = 0;
            #1;
            while (!cpu_ready_n) begin
                if (last_stall < 8) begin
                    stall_adr[last_stall] = dut.w_bus_adr;
                    stall_get[last_stall] = get_cycle();
                end
                last_stall = last_stall + 1;
                @(posedge clk);
                #1;
            end
            data = cpu_rdata;
            @(posedge clk);
            #1;
        end
    endtask

    // Check the last stall: its length, the halted CPU's address on every cycle but the
    // last, the sample address on the last (a get), and the halt's parity.
    task automatic check_stall(input int expected, input logic [15:0] cpu_adr,
                               input logic [15:0] sample_adr, input logic halt_on_get,
                               input string what);
        begin
            if (last_stall != expected)
                $fatal(1, "FAIL: %0s: stall of %0d cycles, expected %0d", what, last_stall, expected);
            for (int i = 0; i < expected - 1; i++)
                if (stall_adr[i] !== cpu_adr)
                    $fatal(1, "FAIL: %0s: stalled cycle %0d bus %04h, expected the CPU's %04h",
                           what, i, stall_adr[i], cpu_adr);
            if (stall_adr[expected - 1] !== sample_adr)
                $fatal(1, "FAIL: %0s: get cycle bus %04h, expected %04h", what,
                       stall_adr[expected - 1], sample_adr);
            if (!stall_get[expected - 1])
                $fatal(1, "FAIL: %0s: the sample read is not on a get cycle", what);
            if (stall_get[0] !== halt_on_get)
                $fatal(1, "FAIL: %0s: halt on a %0s cycle, expected a %0s", what,
                       stall_get[0] ? "get" : "put", halt_on_get ? "get" : "put");
        end
    endtask

    // Read $8000 until a DMC DMA stalls a read (at most `limit` reads).
    task automatic read_until_stall(input int limit, input string what);
        int n;
        begin
            n = 0;
            do begin
                cpu_read(16'h8000, read_data);
                n = n + 1;
            end while ((last_stall == 0) && (n < limit));
            if (last_stall == 0)
                $fatal(1, "FAIL: %0s: no DMC DMA within %0d reads", what, limit);
        end
    endtask

    initial begin
        logic [7:0] expected_sample;
        int         w_get;
        logic [7:0]  bits [0:7];

        rst_n = 1'b0;
        cpu_addr = 16'h0000;
        cpu_rd_wr_n = 1'b1;
        cpu_wdata = 8'h00;
        buttons1 = 8'h00;

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
        #1;

        // Open bus: an unmapped read returns the last value on the bus.
        cpu_write(16'h5000, 8'hA5);
        cpu_read(16'h5000, read_data);
        if (read_data !== 8'hA5)
            $fatal(1, "FAIL: unmapped read did not retain CPU write data");
        cpu_read(16'hC040, expected_sample);
        cpu_read(16'h5000, read_data);
        if (read_data !== expected_sample)
            $fatal(1, "FAIL: unmapped read did not retain mapped read data");

        // ---- Load DMA: 3 cycles, halt on the first get at least 3 cycles after the write
        cpu_write(16'h4010, 8'h4F);         // rate 15 (54 CPU cycles a bit), loop, no IRQ
        cpu_write(16'h4012, 8'h01);         // sample at $C040
        cpu_write(16'h4013, 8'h01);         // 17 bytes
        w_get = get_cycle();                // parity of the $4015 write cycle
        cpu_write(16'h4015, 8'h10);
        cpu_read(16'h8000, read_data);      // W+1: no halt yet
        if (last_stall != 0) $fatal(1, "FAIL: load DMA halted one cycle after $4015");
        cpu_read(16'h8000, read_data);      // W+2: no halt yet
        if (last_stall != 0) $fatal(1, "FAIL: load DMA halted two cycles after $4015");
        cpu_read(16'h8000, read_data);      // W+3 (a get when W was a put), else W+4
        if (w_get && (last_stall == 0))
            cpu_read(16'h8000, read_data);
        check_stall(3, 16'h8000, 16'hC040, 1'b1, "load DMA");
        if (!dut.u_nes_apu.r_dmc_buffer_full || (dut.u_nes_apu.r_dmc_buffer !== expected_sample))
            $fatal(1, "FAIL: DMC fetched buffer got=%02h exp=%02h",
                   dut.u_nes_apu.r_dmc_buffer, expected_sample);
        if (dut.u_nes_apu.r_dmc_cur_adr !== 16'hC041)
            $fatal(1, "FAIL: DMC next address got=%04h exp=C041", dut.u_nes_apu.r_dmc_cur_adr);
        if (dut.u_nes_apu.r_dmc_len !== 12'd16)
            $fatal(1, "FAIL: DMC remaining bytes got=%0d exp=16", dut.u_nes_apu.r_dmc_len);

        // The output unit takes the byte, and the emptied buffer asks for a reload.
        repeat (64) begin
            cpu_read(16'h8000, read_data);
            if (!dut.u_nes_apu.r_dmc_buffer_full) break;
        end
        if (dut.u_nes_apu.r_dmc_shift !== expected_sample)
            $fatal(1, "FAIL: DMC output unit did not load fetched byte");

        // ---- Reload DMA: 4 cycles, halt on a put
        read_until_stall(16, "reload DMA");
        check_stall(4, 16'h8000, 16'hC041, 1'b0, "reload DMA");

        // ---- A halt waits for a read: the CPU writes through the request, then reads
        // Writes until the next reload is due (the buffer empties after 8 x 54 cycles).
        repeat (600) begin
            cpu_write(16'h0010, 8'h55);
            if (!dut.u_nes_apu.r_dmc_buffer_full && dut.u_nes_apu.o_dmc_dma_req) break;
        end
        if (dut.u_nes_apu.r_dmc_buffer_full)
            $fatal(1, "FAIL: no reload request while the CPU wrote");
        cpu_write(16'h0011, 8'h55);         // a put and a get both pass with no halt
        cpu_write(16'h0012, 8'h55);
        w_get = get_cycle();                // the first read: the halt, whatever its parity
        cpu_read(16'h8000, read_data);
        if ((last_stall != 3) && (last_stall != 4))
            $fatal(1, "FAIL: halt after writes: stall %0d", last_stall);
        if (stall_get[0] !== w_get)
            $fatal(1, "FAIL: halt after writes was not on the first read cycle");
        check_stall(last_stall, 16'h8000, 16'hC042, w_get, "halt after writes");
        if (last_stall != (w_get ? 3 : 4))
            $fatal(1, "FAIL: halt after writes on a %0s: stall %0d", w_get ? "get" : "put", last_stall);

        // ---- $2007: the halted read repeats, and each repeat increments v. One $2007
        // read met by a DMA moves v by the stall's length: the halt, dummy and alignment
        // repeats and the read itself (3 for a load, 4 for a reload).
        cpu_write(16'h2000, 8'h00);         // +1 increments
        cpu_write(16'h2006, 8'h21);
        cpu_write(16'h2006, 8'h00);
        cpu_read(16'h8000, read_data);
        begin
            logic [13:0] v0;
            int          hit_stall;
            hit_stall = 0;
            for (int n = 0; (n < 2000) && (hit_stall == 0); n++) begin
                v0 = dut.u_nes_ppu_regs.r_ppu_adr;
                cpu_read(16'h2007, read_data);
                hit_stall = last_stall;
                if (hit_stall != 0)
                    check_stall(hit_stall, 16'h2007, stall_adr[hit_stall - 1],
                                stall_get[0], "$2007 read");
                cpu_read(16'h8000, read_data);  // the last increment lands a cycle later
                if (last_stall != 0) hit_stall = 0;
                cpu_read(16'h8000, read_data);
                if (last_stall != 0) hit_stall = 0;
                if ((hit_stall == 0) && (dut.u_nes_ppu_regs.r_ppu_adr - v0 != 14'd1))
                    $fatal(1, "FAIL: a $2007 read alone moved v by %0d",
                           dut.u_nes_ppu_regs.r_ppu_adr - v0);
            end
            if (hit_stall == 0)
                $fatal(1, "FAIL: no DMC DMA met a $2007 read");
            if (int'(dut.u_nes_ppu_regs.r_ppu_adr - v0) != hit_stall)
                $fatal(1, "FAIL: a $2007 read met by a %0d-cycle DMC DMA moved v by %0d",
                       hit_stall, dut.u_nes_ppu_regs.r_ppu_adr - v0);
            $display("INFO: $2007 read met by a %0d-cycle DMC DMA: v +%0d", hit_stall, hit_stall);
        end

        // ---- $4016: the halted read and its repeats clock the pad once; the CPU's own
        // read after the get clocks it again, so one bit is lost (DMC bit deletion).
        buttons1 = 8'b0101_1010;
        begin
            logic deleted;
            deleted = 1'b0;
            for (int attempt = 0; (attempt < 2000) && !deleted; attempt++) begin
                logic hit, spoilt;
                int   k;
                cpu_write(16'h4016, 8'h01);
                cpu_write(16'h4016, 8'h00);
                hit = 1'b0; spoilt = 1'b0; k = 0;
                for (int i = 0; i < 8; i++) begin
                    cpu_read(16'h4016, read_data);
                    bits[i] = read_data;
                    if (last_stall != 0) begin
                        if (hit) spoilt = 1'b1;
                        hit = 1'b1;
                        k = i;
                    end
                    cpu_read(16'h8000, read_data);
                    if (last_stall != 0) spoilt = 1'b1;
                end
                if (spoilt) continue;
                for (int i = 0; i < 8; i++) begin
                    int src;
                    src = (!hit || (i < k)) ? i : i + 1;
                    if (bits[i][0] !== ((src < 8) ? buttons1[src] : 1'b1))
                        $fatal(1, "FAIL: $4016 read %0d (%0s) got %0b, expected button bit %0d",
                               i, hit ? $sformatf("DMC halt at read %0d", k) : "no DMC", bits[i][0], src);
                end
                if (hit) begin
                    $display("INFO: a DMC DMA halted $4016 read %0d: button bit %0d deleted", k, k);
                    deleted = 1'b1;
                end
            end
            if (!deleted)
                $fatal(1, "FAIL: no DMC DMA met a $4016 read");
        end

        cpu_write(16'h4015, 8'h00);
        $display("PASS: nes_dmc_dma Level M checks (load 3, reload 4, halt on reads, $2007 and $4016 repeats)");
        $finish;
    end
endmodule

`default_nettype wire
