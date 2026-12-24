//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        md_cart_tb.sv
//  Module:      md_cart_tb
//  Description:
//      Self-checking testbench for md_cart. The bench is the ROM (a pattern with a header
//      in it, answering after 0-11 clocks and with a wrong word until then) and keeps its
//      own copy of the RAM as bytes. It resets the cartridge with each of a table of
//      headers. Named checks:
//        cart_header  for every header: RAM found or not as the table says; the six words
//                     are read once each in order, each held for 8 clocks and until ready,
//                     with o_rom_rd low between them; o_ready then, and not before
//        cart_reset   RAM is mapped at reset only when it starts past the end of the ROM, and
//                     is then writable, though the register protected it before
//        cart_reg     $A130F1 D0 maps and unmaps; its even byte and every other /TIME
//                     address do nothing
//        cart_map     the words around the first and last address, and random ones, come
//                     from RAM inside the range and ROM outside, with the ROM not read for
//                     a RAM word and its address masked to its size
//        cart_ram     random byte and word writes and reads against the bench's copy;
//                     missing bytes read $FF; RAM is ready at once
//        cart_prot    D1 stops writes and not reads
//        cart_wait    a ROM word is ready when the ROM says so, and is the ROM's
//        cart_bat     the battery port reads what md wrote and writes what md reads; the
//                     RAM survives a reset
//        cart_dirty   set by writes that reach the RAM only, cleared by i_bat_clean
//        cart_eep     an EEPROM header (NBA Jam TE's wiring): I2C page writes and their
//                     ACK polling, random, sequential and current-address reads, a wrong
//                     device code, against the bench's bytes; the line reads back at once
//                     without the ROM; the battery port holds the bytes in order
//      Failures accumulate; a nonzero count ends with $fatal.
//
//  Date:        2026-12-09
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_cart_tb;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        ready;
    logic        rd = 1'b0, wr = 1'b0, time_wr = 1'b0;
    logic [21:1] adr = '0;
    logic [ 1:0] be = 2'b00;
    logic [15:0] wdat = '0;
    logic [15:0] dat;
    logic        dat_ready;
    logic [ 7:1] time_adr = '0;
    logic [21:1] rom_mask = '1;
    logic        rom_rd;
    logic [21:1] rom_adr;
    logic [15:0] rom_dat;
    logic        rom_ready;
    logic        present, dirty;
    logic [15:1] bat_adr = '0;
    logic        bat_wr = 1'b0, bat_clean = 1'b0;
    logic [15:0] bat_wdat = '0, bat_dat;

    always #9.312 clk = ~clk;

    md_cart dut (
        .i_clk         ( clk       ), .i_rst_n     ( rst_n     ), .o_ready     ( ready    ),
        .i_rd          ( rd        ), .i_wr        ( wr        ), .i_adr       ( adr      ),
        .i_be          ( be        ), .i_dat       ( wdat      ), .o_dat       ( dat      ),
        .o_dat_ready   ( dat_ready ), .i_time_wr   ( time_wr   ), .i_time_adr  ( time_adr ),
        .i_rom_mask    ( rom_mask  ), .o_rom_rd    ( rom_rd    ), .o_rom_adr   ( rom_adr  ),
        .i_rom_dat     ( rom_dat   ), .i_rom_ready ( rom_ready ), .o_bat_present ( present ),
        .i_bat_adr     ( bat_adr   ), .i_bat_wr    ( bat_wr    ), .i_bat_dat   ( bat_wdat ),
        .o_bat_dat     ( bat_dat   ), .o_bat_dirty ( dirty     ), .i_bat_clean ( bat_clean ));

    int failures = 0;

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_cart_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Headers
    //-----------------------------------------------------------------------------------
    typedef struct {
        logic [15:0] id;                        // $1B0
        logic [15:0] kind;                      // $1B2
        logic [31:0] first;
        logic [31:0] last;
        int          rom_kib;
        bit          present;                   // What md_cart must make of it
        logic [ 1:0] lanes;
        bit          eep;                       // An EEPROM, not RAM
    } header_t;

    localparam int N_HDR = 21;
    header_t hdrs [N_HDR] = '{
        '{16'h5241, 16'hF820, 32'h200001, 32'h2003FF, 2048, 1, 2'b01, 0},  // 512 odd bytes
        '{16'h5241, 16'hF820, 32'h200001, 32'h203FFF, 4096, 1, 2'b01, 0},  // Under a 4 MiB ROM
        '{16'h5241, 16'hF020, 32'h200000, 32'h203FFE, 1024, 1, 2'b10, 0},  // Even bytes
        '{16'h5241, 16'hE020, 32'h200000, 32'h20FFFF,  512, 1, 2'b11, 0},  // All 64 KiB
        '{16'h5241, 16'hA020, 32'h200000, 32'h2007FF,  256, 1, 2'b11, 0},  // Not battery backed
        '{16'h5241, 16'hB820, 32'h3FC001, 32'h3FFFFF, 4096, 1, 2'b01, 0},  // To the last byte
        '{16'h5241, 16'hF820, 32'h100001, 32'h1000FF, 1024, 1, 2'b01, 0},  // Just past the ROM
        '{16'h5241, 16'hF820, 32'h0FFF01, 32'h0FFFFF, 1024, 1, 2'b01, 0},  // Just under its end
        '{16'h5242, 16'hF820, 32'h200001, 32'h2003FF, 1024, 0, 2'b00, 0},  // Not "RA"
        '{16'h2020, 16'h2020, 32'h20202020, 32'h20202020, 1024, 0, 2'b00, 0}, // Blank
        '{16'h5241, 16'hE840, 32'h200001, 32'h200001, 1024, 0, 2'b00, 0},  // EEPROM, one address
        '{16'h5241, 16'hE840, 32'h200000, 32'h200001, 4096, 1, 2'b00, 1},  // NBA Jam TE's EEPROM
        '{16'h5241, 16'hF840, 32'h3FFFFE, 32'h3FFFFF, 1024, 1, 2'b00, 1},  // At the last word
        '{16'h5241, 16'hE840, 32'h200000, 32'h200003, 1024, 0, 2'b00, 0},  // Two words
        '{16'h5241, 16'hF840, 32'h200001, 32'h2003FF, 1024, 0, 2'b00, 0},  // EEPROM, RAM's lanes
        '{16'h5241, 16'hFA20, 32'h200001, 32'h2003FF, 1024, 0, 2'b00, 0},  // A bit that must be 0
        '{16'h5241, 16'hE820, 32'h200001, 32'h2003FF, 1024, 0, 2'b00, 0},  // yy = 01
        '{16'h5241, 16'h7820, 32'h200001, 32'h2003FF, 1024, 0, 2'b00, 0},  // Bit 15 clear
        '{16'h5241, 16'hD820, 32'h200001, 32'h2003FF, 1024, 0, 2'b00, 0},  // Bit 13 clear
        '{16'h5241, 16'hF820, 32'h2003FF, 32'h200001, 1024, 0, 2'b00, 0},  // Last before first
        '{16'h5241, 16'hF820, 32'h600001, 32'h6003FF, 1024, 0, 2'b00, 0}}; // Past the cartridge
    header_t h;

    //-----------------------------------------------------------------------------------
    // ROM
    //-----------------------------------------------------------------------------------
    int          latency = 0;                   // Clocks to ready
    int          rom_t = 0;
    logic [21:1] rom_q = '0;

    function automatic logic [15:0] rom_word(input logic [21:1] a);
        case ({a, 1'b0})
            22'h1B0: return h.id;
            22'h1B2: return h.kind;
            22'h1B4: return h.first[31:16];
            22'h1B6: return h.first[15:0];
            22'h1B8: return h.last[31:16];
            22'h1BA: return h.last[15:0];
            default: return a[16:1] ^ {a[21:17], 11'h2A5};
        endcase
    endfunction

    always @(posedge clk) begin : ROM
        rom_q <= rom_adr;
        rom_t <= (!rom_rd || rom_adr != rom_q) ? 0 : rom_t + 1;
    end : ROM
    assign rom_ready = rom_rd && (rom_adr == rom_q) && (rom_t >= latency);
    assign rom_dat   = rom_ready ? rom_word(rom_q) : 16'hBAD0;

    //-----------------------------------------------------------------------------------
    // Reference
    //-----------------------------------------------------------------------------------
    logic [7:0] ram [0:65535];                  // By address bits 15-0
    bit         map = 0, prot = 0, exp_dirty = 0;
    bit         e_sda = 1;                      // The SDA md last wrote

    function automatic bit in_eep(input logic [21:1] a);
        return h.present && h.eep && (a == h.first[21:1]);
    endfunction

    function automatic bit in_ram(input logic [21:1] a);
        return h.present && !h.eep && map && (32'({a, 1'b1}) >= h.first) && (32'({a, 1'b0}) <= h.last);
    endfunction

    function automatic logic [15:0] ram_word(input logic [15:1] a);
        return {h.lanes[1] ? ram[{a, 1'b0}] : 8'hFF, h.lanes[0] ? ram[{a, 1'b1}] : 8'hFF};
    endfunction

    //-----------------------------------------------------------------------------------
    // Accesses
    //-----------------------------------------------------------------------------------
    task automatic time_write(input logic [7:0] a, input logic [1:0] lanes, input logic [15:0] d);
        @(negedge clk);
        time_adr = a[7:1]; be = lanes; wdat = d; time_wr = 1'b1;
        @(negedge clk);
        time_wr = 1'b0;
    endtask

    task automatic reg_write(input logic [1:0] v);
        time_write(8'hF0, 2'b01, {14'h2A80 | 14'h0003, v});
        map = v[0]; prot = v[1];
    endtask

    task automatic write(input logic [21:1] a, input logic [1:0] lanes, input logic [15:0] d);
        @(negedge clk);
        adr = a; be = lanes; wdat = d; wr = 1'b1;
        if (in_eep(a) && lanes[0]) e_sda = d[0];
        if (in_ram(a) && !prot) begin
            if (lanes[1] && h.lanes[1]) begin ram[{a[15:1], 1'b0}] = d[15:8]; exp_dirty = 1; end
            if (lanes[0] && h.lanes[0]) begin ram[{a[15:1], 1'b1}] = d[7:0];  exp_dirty = 1; end
        end
        @(negedge clk);
        wr = 1'b0;
        check(dirty == exp_dirty, "cart_dirty", $sformatf("%0d after a write at %06h", dirty, {a, 1'b0}));
    endtask

    task automatic read(input logic [21:1] a, input string name);
        automatic int t = 0;
        automatic bit ram_hit = in_ram(a) || in_eep(a);
        automatic logic [15:0] want = in_eep(a) ? {7'd0, e_sda, 7'd0, e_sda}
                                    : ram_hit ? ram_word(a[15:1]) : rom_word(a & rom_mask);
        @(negedge clk);
        adr = a; rd = 1'b1;
        #1;
        check(rom_rd == !ram_hit, name, $sformatf("ROM read %0d at %06h", rom_rd, {a, 1'b0}));
        if (!ram_hit)
            check(rom_adr == (a & rom_mask), name, $sformatf("ROM address %06h for %06h", {rom_adr, 1'b0}, {a, 1'b0}));
        do begin
            @(negedge clk);
            t++;
            check(dat_ready == (ram_hit || rom_ready), "cart_wait", $sformatf("ready %0d at %06h", dat_ready, {a, 1'b0}));
        end while (!dat_ready && t < 20);
        if (ram_hit) check(t == 1, "cart_ram", "RAM not ready");
        check(dat == want, name, $sformatf("%06h reads %04h, want %04h", {a, 1'b0}, dat, want));
        rd = 1'b0;
    endtask

    task automatic battery(input logic [15:1] a, input bit w, input logic [15:0] d);
        @(negedge clk);
        bat_adr = a; bat_wr = w; bat_wdat = d;
        @(negedge clk);
        bat_wr = 1'b0;
        if (w) begin
            ram[{a, 1'b0}] = d[15:8]; ram[{a, 1'b1}] = d[7:0];
        end
        else check(bat_dat == {ram[{a, 1'b0}], ram[{a, 1'b1}]}, "cart_bat",
                   $sformatf("word %04h holds %04h", {a, 1'b0}, bat_dat));
    endtask

    //-----------------------------------------------------------------------------------
    // Reset with header h; watch the header reads
    //-----------------------------------------------------------------------------------
    task automatic restart;
        automatic int t = 0, n = 0, held = 0;
        automatic bit seen = 0;
        @(negedge clk);
        rst_n = 1'b0;
        rom_mask = 21'((h.rom_kib * 512) - 1);
        repeat (3) @(negedge clk);
        check(!ready, "cart_header", "ready in reset");
        rst_n = 1'b1;
        while (!ready && t < 400) begin
            if (rom_rd) begin
                held++;
                seen |= rom_ready;
                check(rom_adr == 21'h0D8 + 21'(n), "cart_header", $sformatf("read %0d at %06h", n, {rom_adr, 1'b0}));
            end
            else if (held > 0) begin
                check(held >= 8 && seen, "cart_header", $sformatf("word %0d held %0d clocks, ready %0d", n, held, seen));
                n++; held = 0; seen = 0;
            end
            @(negedge clk);
            t++;
        end
        check(ready && n == 5 && held >= 8 && seen, "cart_header",
              $sformatf("ready %0d after %0d words, the last held %0d clocks", ready, n, held));
        check(present == h.present, "cart_header", $sformatf("RAM present %0d, want %0d, type %04h", present, h.present, h.kind));
        map = h.present && !h.eep && (h.first >= 32'(h.rom_kib * 1024));
        e_sda = 1;
        prot = 0; exp_dirty = 0;
        check(!dirty, "cart_dirty", "set by a reset");
    endtask

    // An address near the RAM, mostly; else anywhere.
    function automatic logic [21:1] pick;
        automatic int span = int'(h.last - h.first) / 2 + 1;
        automatic logic [21:1] a;
        if (h.eep) begin
            do a = 21'($urandom_range(7) == 0 ? $urandom : h.first[21:1] + 21'($urandom_range(16)) - 21'd8);
            while (a == h.first[21:1]);
            return a;
        end
        if ($urandom_range(7) == 0 || !h.present) return 21'($urandom);
        return 21'(h.first[21:1] + 21'($urandom_range(span + 8)) - 21'd4);
    endfunction

    task automatic edges(input string name);
        for (int d = -2; d <= 2; d++) begin
            read(21'(int'(h.first[21:1]) + d), name);
            read(21'(int'(h.last[21:1]) + d), name);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // The EEPROM, as NBA Jam TE drives it: SCL is the even byte's D0, SDA the odd byte's
    //-----------------------------------------------------------------------------------
    task automatic eline(input bit scl, input bit v);
        @(negedge clk);
        adr = h.first[21:1]; be = scl ? 2'b10 : 2'b01; wdat = scl ? {7'h55, v, 8'hAA} : {8'h55, 7'h2A, v};
        wr = 1'b1;
        if (!scl) e_sda = v;
        @(negedge clk);
        wr = 1'b0;
        repeat (2) @(negedge clk);
    endtask

    task automatic eget(output bit v);
        @(negedge clk);
        adr = h.first[21:1]; rd = 1'b1;
        #1;
        check(!rom_rd, "cart_eep", "the ROM read for the EEPROM");
        @(negedge clk);
        check(dat_ready && dat[15:9] == 0 && dat[7:1] == 0 && dat[8] == dat[0], "cart_eep",
              $sformatf("ready %0d, word %04h", dat_ready, dat));
        v = dat[0];
        rd = 1'b0;
    endtask

    task automatic estart;                      // From SCL low or high
        eline(0, 1); eline(1, 1); eline(0, 0); eline(1, 0);
    endtask

    task automatic estop;
        eline(0, 0); eline(1, 1); eline(0, 1);
    endtask

    task automatic esend(input logic [7:0] b, output bit ack);
        automatic bit v;
        for (int i = 7; i >= 0; i--) begin eline(0, b[i]); eline(1, 1); eline(1, 0); end
        eline(0, 1); eline(1, 1); eget(v); eline(1, 0);
        ack = !v;
    endtask

    task automatic erecv(input bit more, output logic [7:0] b);
        automatic bit v;
        eline(0, 1);
        for (int i = 7; i >= 0; i--) begin eline(1, 1); eget(v); b[i] = v; eline(1, 0); end
        eline(0, !more); eline(1, 1); eline(1, 0); eline(0, 1);
    endtask

    task automatic eeprom;
        automatic logic [10:0] cur = 0, a;
        automatic bit have_cur = 0;
        automatic logic [7:0] b;
        automatic bit ack;
        automatic int n, writes = 0, reads = 0;
        for (int k = 0; k < 120; k++) begin
            automatic int op = $urandom_range(3);
            a = 11'($urandom);
            if (op == 0 || !have_cur) begin   // Page write, then poll
                n = $urandom_range(1, 6);
                estart();
                esend({4'hA, a[10:8], 1'b0}, ack); check(ack, "cart_eep", "no ACK for the device byte");
                esend(a[7:0], ack);               check(ack, "cart_eep", "no ACK for the address");
                for (int i = 0; i < n; i++) begin
                    b = 8'($urandom);
                    esend(b, ack); check(ack, "cart_eep", "no ACK for a data byte");
                    ram[16'({a[10:2], 2'(a[1:0] + i)})] = b;
                    exp_dirty = 1;
                end
                estop();
                cur = {a[10:2], 2'(a[1:0] + n)};
                have_cur = 1;
                estart(); esend(8'hA0, ack); check(ack, "cart_eep", "no ACK to the poll"); estop();
                writes += n;
            end
            else begin                          // Random or current-address read
                if (op != 3) begin
                    estart();
                    esend({4'hA, a[10:8], 1'b0}, ack); check(ack, "cart_eep", "no ACK for the device byte");
                    esend(a[7:0], ack);               check(ack, "cart_eep", "no ACK for the address");
                    cur = a;
                end
                n = $urandom_range(1, 9);
                estart();
                esend({4'hA, 3'($urandom), 1'b1}, ack); check(ack, "cart_eep", "no ACK for the read");
                for (int i = 0; i < n; i++) begin
                    erecv(i != n - 1, b);
                    check(b == ram[16'(cur)], "cart_eep", $sformatf("byte %03h reads %02h, want %02h", cur, b, ram[16'(cur)]));
                    cur++;
                end
                estop();
                reads += n;
            end
            check(dirty == exp_dirty, "cart_dirty", $sformatf("%0d after an EEPROM transfer", dirty));
            if (k % 16 == 15) begin               // Another device code: ignored to the stop
                estart();
                esend({4'h5, 4'($urandom)}, ack); check(!ack, "cart_eep", "an ACK for device 5");
                esend(8'($urandom), ack);         check(!ack, "cart_eep", "an ACK after device 5");
                estop();
                @(negedge clk); bat_clean = 1'b1; @(negedge clk); bat_clean = 1'b0; exp_dirty = 0;
            end
        end
        for (int i = 0; i < 1024; i++) battery(15'(i), 0, 0);
        $display("[md_cart_tb] check cart_eep: %0d bytes written, %0d read, header %04h at %06h",
                 writes, reads, h.kind, h.first);
    endtask

    initial begin : RUN
        automatic logic [21:1] a;
        automatic logic [15:0] keep;
        // The whole RAM through the battery port first, so that both copies are known.
        h = hdrs[0];
        restart();
        for (int i = 0; i < 32768; i++) battery(15'(i), 1, 16'($urandom));
        for (int i = 0; i < 32768; i += 97) battery(15'(i), 0, 0);
        check(!dirty, "cart_dirty", "set by the battery port");

        for (int k = 0; k < N_HDR; k++) begin
            h = hdrs[k];
            latency = (k % 6 == 5) ? 11 : k % 6;
            restart();
            // As reset leaves it
            edges("cart_reset");
            write(h.first[21:1], 2'b11, 16'h5AC3);
            read(h.first[21:1], "cart_reset");
            // Only $A130F1's odd byte counts
            for (int i = 0; i < 256; i += 2)
                if (i != 'hF0) time_write(8'(i), 2'b11, {15'h0002, !map});
            time_write(8'hF0, 2'b10, {7'd0, !map, 7'd1, !map});
            edges("cart_reg");
            for (int pass = 0; pass < 6; pass++) begin
                reg_write(pass == 5 ? 2'b11 : 2'(pass));
                edges(prot ? "cart_prot" : "cart_reg");
                for (int i = 0; i < 300; i++) begin
                    a = pick();
                    if ($urandom_range(1) == 0) write(a, 2'($urandom_range(3)), 16'($urandom));
                    if ($urandom_range(3) == 0) a = pick();
                    read(a, in_ram(a) ? (prot ? "cart_prot" : "cart_ram") : "cart_map");
                    if ($urandom_range(15) == 0) battery(a[15:1], $urandom_range(1) == 0, 16'($urandom));
                    if ($urandom_range(31) == 0) begin
                        @(negedge clk); bat_clean = 1'b1;
                        @(negedge clk); bat_clean = 1'b0;
                        exp_dirty = 0;
                        check(!dirty, "cart_dirty", "not cleared");
                    end
                end
            end
            if (h.eep) eeprom();
            if (h.present && !h.eep) begin
                // A write in the clock of the clean wins
                reg_write(2'b01);
                @(negedge clk); bat_clean = 1'b1;
                write(h.first[21:1] + 21'd1, 2'b11, 16'h1234);
                exp_dirty = 1;
                bat_clean = 1'b0;
                check(dirty, "cart_dirty", "a write lost to a clean");
            end
            reg_write(2'b11);                   // The next reset must clear both bits
        end
        $display("[md_cart_tb] check cart_header, cart_reset, cart_reg: %0d headers", N_HDR);

        // Every byte the cartridges wrote, through the battery port and after a reset
        restart();
        for (int i = 0; i < 32768; i++) battery(15'(i), 0, 0);
        $display("[md_cart_tb] check cart_bat: 32768 words after a reset");

        if (failures != 0) $fatal(1, "[md_cart_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_cart_tb] PASS: cart_header, cart_reset, cart_reg, cart_map, cart_ram, cart_prot, cart_wait, cart_bat, cart_dirty, cart_eep");
        $finish;
    end : RUN

endmodule : md_cart_tb
`default_nettype wire
