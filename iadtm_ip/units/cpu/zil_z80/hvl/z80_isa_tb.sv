//------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  z80_isa_tb
// Description:
//   Self-checking test of every documented Z80 instruction family. Each case
//   loads a small program, runs it to HALT from reset, and checks registers,
//   flags, memory and I/O cycles against values from the Z80 CPU User Manual.
//   Flag checks ignore the undocumented bits 5 and 3.
//
//   CE_DIV sets the clock-enable rate: 1 holds i_ce high, and 6 runs the core on
//   one clock in six, as the Neo Geo does. Every case must give the same result.
//
//   WAIT_MAX > 0 makes the memory and I/O slow: each bus cycle (opcode fetch,
//   memory, I/O, interrupt acknowledge) holds /WAIT low for 0 to WAIT_MAX enabled
//   clocks from its start, chosen at random. Until then a read returns a garbage
//   byte and a write is not done; the address, and a write's data, must not change
//   during the cycle (wait_errors). Every case must still give the same result, so
//   the core takes data only after /WAIT and holds the bus while it waits.
//
//   Not covered: undocumented opcodes and T-state counts.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
`default_nettype wire
module z80_isa_tb;

    parameter int CE_DIV   = 1;
    parameter int WAIT_MAX = 0;                 // 0: no wait states
    localparam int SLOW    = WAIT_MAX + 1;      // Run-time scale for waits

    localparam int TIMEOUT_CYCLES = 8000;
    localparam int IO_LOG_DEPTH   = 8;
    localparam logic [7:0] IO_READ_VALUE = 8'h5A;
    localparam logic [7:0] DOC_FLAGS     = 8'hD7;

    logic        clk = 1'b0;
    logic        ce = 1'b1;
    logic        rst_n = 1'b0;
    logic        int_n = 1'b1;
    logic        nmi_n = 1'b1;
    logic [7:0]  int_vector = 8'hFF;
    // IM 0: the bytes after the first, which the device supplies in the M1 and memory reads
    // that follow its acknowledge (the PC is not advanced, so the address says nothing).
    logic [7:0]  im0_dev [0:3];
    int          im0_n = 0, im0_idx = 0;
    logic        im0_arm = 1'b0, im0_rd_q = 1'b0;
    logic [7:0]  mem [0:65535];
    wire  [7:0]  dat_i;
    wire  [7:0]  dat_o;
    wire  [15:0] adr;
    wire         m1_n, mreq_n, iorq_n, rd_n, wr_n, rfsh_n, halt_n, busak_n;

    logic [15:0] io_adr [0:IO_LOG_DEPTH-1];
    logic [7:0]  io_dat [0:IO_LOG_DEPTH-1];
    logic        io_rd  [0:IO_LOG_DEPTH-1];
    int          io_count = 0;
    logic        io_active_q = 1'b0;

    string       test_name;
    int          test_errors;
    int          tests_passed = 0;
    int          tests_failed = 0;
    int          ce_count = 0;

    always #5 clk = ~clk;

    // The enable changes away from the rising edge that uses it.
    always @(negedge clk) begin
        ce_count = (ce_count == CE_DIV - 1) ? 0 : ce_count + 1;
        ce       = (ce_count == 0);
    end

    //--------------------------------------------------------------------------
    // Slow memory (WAIT_MAX > 0): /WAIT from the start of each bus cycle until it
    // is ready; garbage before that; the cycle's address and write data held, and
    // no cycle may end at an enable that saw /WAIT low. State changes are
    // nonblocking, so the Z80 samples /WAIT as it was before the edge.
    //--------------------------------------------------------------------------
    logic        wait_n;
    logic        cyc_q = 1'b0;                  // A bus cycle was active at the last enable
    int          cyc_age = 0;                   // Enabled clocks since it started
    int          cyc_need = 0;                  // ... it needs before it is ready
    logic [15:0] cyc_adr;
    logic [7:0]  cyc_wdat, garbage = 8'h00;
    logic        cyc_wait_n_q = 1'b1;           // /WAIT at the cycle's last enable
    int          wait_errors = 0, wait_ticks = 0, wait_cycles = 0;
    wire         cyc_now = (!mreq_n && (!rd_n || !wr_n)) || (!iorq_n && (!rd_n || !wr_n || !m1_n));
    wire         ready   = (WAIT_MAX == 0) || (cyc_q && cyc_age >= cyc_need);

    assign wait_n = !(cyc_now && !ready);

    always @(posedge clk) begin : SLOW_MEMORY
        if (!rst_n) begin
            cyc_q        <= 1'b0;
            cyc_wait_n_q <= 1'b1;
        end else if (ce) begin
            if (cyc_q && !cyc_now && !cyc_wait_n_q) begin
                wait_errors++;
                if (wait_errors < 10) $display("  FAIL %s: the cycle at %04x ended while /WAIT was low",
                                               test_name, cyc_adr);
            end
            if (cyc_now && !cyc_q) begin            // A new cycle
                int need;
                need      = (WAIT_MAX == 0) ? 0 : $urandom_range(0, WAIT_MAX);
                cyc_need <= need;
                cyc_age  <= 1;
                cyc_adr  <= adr;
                cyc_wdat <= dat_o;
                garbage  <= $urandom_range(0, 255);
                if (need > 0) wait_cycles++;
            end else if (cyc_now) begin
                if (adr !== cyc_adr) begin
                    wait_errors++;
                    if (wait_errors < 10) $display("  FAIL %s: address %04x changed to %04x in a cycle",
                                                   test_name, cyc_adr, adr);
                end
                if (!wr_n && dat_o !== cyc_wdat) begin
                    wait_errors++;
                    if (wait_errors < 10) $display("  FAIL %s: write data %02x changed to %02x at %04x",
                                                   test_name, cyc_wdat, dat_o, adr);
                end
            end
            if (cyc_now) begin
                if (cyc_q) cyc_age <= cyc_age + 1;
                cyc_wait_n_q <= wait_n;
                if (!wait_n) wait_ticks++;
            end
            cyc_q <= cyc_now;
        end
    end : SLOW_MEMORY

    wire im0_rd = im0_arm && (im0_idx < im0_n) && !mreq_n && !rd_n;
    always @(posedge clk) if (ce) begin
        if (!rst_n) im0_arm <= 1'b0;                        // armed only by this case's acknowledge
        else if (!iorq_n && !m1_n) begin im0_arm <= (im0_n > 0); im0_idx <= 0; end
        else if (im0_rd_q && !im0_rd) im0_idx <= im0_idx + 1;   // a device read ended
        im0_rd_q <= im0_rd;
    end
    assign dat_i = !ready              ? garbage :
                   (!iorq_n && !m1_n) ? int_vector :
                   im0_rd             ? im0_dev[im0_idx] :
                   (!iorq_n)          ? IO_READ_VALUE :
                                        mem[adr];

    always @(posedge clk) begin
        if (ce && !mreq_n && !wr_n && ready)
            mem[adr] = dat_o;
        if (ce) begin
            if (!iorq_n && (!rd_n || !wr_n)) begin
                if (!io_active_q && (io_count < IO_LOG_DEPTH)) begin
                    io_adr[io_count] = adr;
                    io_dat[io_count] = dat_o;
                    io_rd[io_count]  = !rd_n;
                    io_count         = io_count + 1;
                end
                io_active_q = 1'b1;
            end else begin
                io_active_q = 1'b0;
            end
        end
    end

    z80 #(
        .A ( 16 ),
        .D ( 8  )
    ) dut (
        .i_clk     ( clk     ),
        .i_rst_n   ( rst_n   ),
        .i_ce      ( ce      ),
        .i_wait_n  ( wait_n  ),
        .i_int_n   ( int_n   ),
        .i_nmi_n   ( nmi_n   ),
        .i_busrq_n ( 1'b1    ),
        .i_dat     ( dat_i   ),
        .o_dat     ( dat_o   ),
        .o_adr     ( adr     ),
        .o_m1_n    ( m1_n    ),
        .o_mreq_n  ( mreq_n  ),
        .o_iorq_n  ( iorq_n  ),
        .o_rd_n    ( rd_n    ),
        .o_wr_n    ( wr_n    ),
        .o_rfsh_n  ( rfsh_n  ),
        .o_halt_n  ( halt_n  ),
        .o_busak_n ( busak_n )
    );

    // UM0080 timing: the core pads an instruction that ends early up to its total
    // (S_PAD) but cannot shorten one, so an instruction whose datapath runs past its
    // total would be long. Count every one that does.
    integer timing_overruns = 0;
    always @(posedge clk) begin
        if (rst_n && dut.w_ce_core && (dut.r_state_next == S_FETCH) &&
            (dut.r_state_q != S_FETCH) && (dut.r_state_q != S_PAD) && (dut.r_state_q != S_HALT) &&
            ({2'b0, dut.r_tcnt_q} + 8'd1 > {2'b0, dut.w_tgt})) begin
            if (timing_overruns < 10)
                $display("  FAIL: timing overrun: prefix/opcode at %h exec %0d took %0d T, UM0080 %0d",
                         dut.r_pc_q, dut.r_exec_q, dut.r_tcnt_q + 1, dut.w_tgt);
            timing_overruns = timing_overruns + 1;
        end
    end

    wire [7:0]  a  = dut.u_register_file.r_a_q;
    wire [7:0]  f  = dut.u_register_file.r_f_q;
    wire [7:0]  b  = dut.u_register_file.r_b_q;
    wire [15:0] bc = {dut.u_register_file.r_b_q, dut.u_register_file.r_c_q};
    wire [15:0] de = {dut.u_register_file.r_d_q, dut.u_register_file.r_e_q};
    wire [15:0] hl = {dut.u_register_file.r_h_q, dut.u_register_file.r_l_q};
    wire [15:0] sp = dut.u_register_file.r_sp_q;
    wire [15:0] ix = dut.u_register_file.r_ix_q;
    wire [15:0] iy = dut.u_register_file.r_iy_q;
    wire [15:0] wz = dut.r_wz_q;                // MEMPTR

    //--------------------------------------------------------------------------
    // Test helpers
    //--------------------------------------------------------------------------
    function automatic int hex_digit(input byte c);
        if ((c >= "0") && (c <= "9")) return int'(c - "0");
        if ((c >= "A") && (c <= "F")) return int'(c - "A") + 10;
        if ((c >= "a") && (c <= "f")) return int'(c - "a") + 10;
        return -1;
    endfunction

    task automatic start(input string name);
        test_name   = name;
        test_errors = 0;
        rst_n       = 1'b0;
        int_n       = 1'b1;
        nmi_n       = 1'b1;
        int_vector  = 8'hFF;
        im0_n       = 0;
        foreach (mem[i]) mem[i] = 8'h00;
    endtask

    // Loads space-separated hex bytes starting at addr.
    task automatic load(input logic [15:0] addr, input string bytes);
        logic [15:0] next_addr = addr;
        int          value = 0;
        int          digits = 0;
        for (int i = 0; i <= bytes.len(); i++) begin
            int nibble = (i < bytes.len()) ? hex_digit(bytes.getc(i)) : -1;
            if (nibble >= 0) begin
                value  = (value * 16) + nibble;
                digits = digits + 1;
            end else if (digits > 0) begin
                mem[next_addr] = value[7:0];
                next_addr      = next_addr + 16'd1;
                value          = 0;
                digits         = 0;
            end
        end
    endtask

    task automatic release_reset();
        repeat (4 * CE_DIV) @(negedge clk);
        io_count = 0;
        rst_n    = 1'b1;
    endtask

    // Runs to HALT. A program that never halts fails its case.
    task automatic run();
        int cycles = 0;
        release_reset();
        while (halt_n && (cycles < TIMEOUT_CYCLES * CE_DIV * SLOW)) begin
            @(negedge clk);
            cycles = cycles + 1;
        end
        if (halt_n) begin
            $display("  FAIL %s: no HALT within %0d cycles (PC=%04x)",
                     test_name, TIMEOUT_CYCLES, dut.r_pc_q);
            test_errors = test_errors + 1;
        end
        repeat (8 * CE_DIV) @(negedge clk);
    endtask

    task automatic run_cycles(input int cycles);
        repeat (cycles * CE_DIV * SLOW) @(negedge clk);
    endtask

    task automatic ck8(input string label, input logic [7:0] actual, input logic [7:0] expected);
        if (actual !== expected) begin
            $display("  FAIL %s: %s = %02x, expected %02x", test_name, label, actual, expected);
            test_errors = test_errors + 1;
        end
    endtask

    task automatic ck16(input string label, input logic [15:0] actual, input logic [15:0] expected);
        if (actual !== expected) begin
            $display("  FAIL %s: %s = %04x, expected %04x", test_name, label, actual, expected);
            test_errors = test_errors + 1;
        end
    endtask

    task automatic ckf(input logic [7:0] expected, input logic [7:0] mask = DOC_FLAGS);
        if ((f & mask) !== (expected & mask)) begin
            $display("  FAIL %s: F = %02x, expected %02x under mask %02x",
                     test_name, f, expected, mask);
            test_errors = test_errors + 1;
        end
    endtask

    task automatic ckm(input logic [15:0] addr, input logic [7:0] expected);
        if (mem[addr] !== expected) begin
            $display("  FAIL %s: mem[%04x] = %02x, expected %02x",
                     test_name, addr, mem[addr], expected);
            test_errors = test_errors + 1;
        end
    endtask

    task automatic ckio(input int index, input logic is_read, input logic [15:0] addr,
                        input logic [7:0] data = 8'h00);
        if (index >= io_count) begin
            $display("  FAIL %s: I/O cycle %0d missing (%0d seen)", test_name, index, io_count);
            test_errors = test_errors + 1;
        end else if ((io_rd[index] !== is_read) || (io_adr[index] !== addr) ||
                     (!is_read && (io_dat[index] !== data))) begin
            $display("  FAIL %s: I/O %0d is rd=%b adr=%04x dat=%02x, expected rd=%b adr=%04x dat=%02x",
                     test_name, index, io_rd[index], io_adr[index], io_dat[index],
                     is_read, addr, data);
            test_errors = test_errors + 1;
        end
    endtask

    task automatic ckio_count(input int expected);
        if (io_count != expected) begin
            $display("  FAIL %s: %0d I/O cycles, expected %0d", test_name, io_count, expected);
            test_errors = test_errors + 1;
        end
    endtask

    // Interrupts at random master-clock phases while the program runs a loop of memory,
    // I/O and fetch cycles: `shots` requests, each 150-300 Z80 clocks (times the wait
    // scale) after the last. An NMI is a short low pulse; /INT is held low until the
    // Z80 acknowledges it. The program halts once its handler has counted them all.
    task automatic irq_shots(input bit nmi, input int shots);
        int cycles = 0;
        release_reset();
        for (int k = 0; k < shots; k++) begin
            repeat ($urandom_range(150 * CE_DIV * SLOW, 300 * CE_DIV * SLOW)) @(negedge clk);
            if (nmi) begin
                nmi_n = 1'b0;
                repeat (2 * CE_DIV) @(negedge clk);
                nmi_n = 1'b1;
            end else begin
                int wait_ack;
                wait_ack = 0;
                int_n = 1'b0;
                while ((iorq_n || m1_n) && wait_ack < TIMEOUT_CYCLES * CE_DIV * SLOW) begin
                    @(negedge clk);
                    wait_ack++;
                end
                int_n = 1'b1;
                if (wait_ack >= TIMEOUT_CYCLES * CE_DIV * SLOW) begin
                    $display("  FAIL %s: interrupt %0d never acknowledged", test_name, k);
                    test_errors = test_errors + 1;
                    break;
                end
            end
        end
        while (halt_n && (cycles < TIMEOUT_CYCLES * CE_DIV * SLOW)) begin
            @(negedge clk);
            cycles = cycles + 1;
        end
        if (halt_n) begin
            $display("  FAIL %s: no HALT within %0d cycles of the last request (PC=%04x)",
                     test_name, TIMEOUT_CYCLES, dut.r_pc_q);
            test_errors = test_errors + 1;
        end
        repeat (8 * CE_DIV) @(negedge clk);
    endtask

    // MEMPTR (WZ) after a program that ends in HALT, against memptr_eng.txt (boo_boo,
    // Vladimir Kladov). The stack at 3FFE holds 1234 and 1234, 0018 and 0028 hold HALT.
    task automatic mp_case(input string name, input string prog, input logic [15:0] expected);
        start({"MEMPTR: ", name});
        load(16'h0000, prog);
        load(16'h3FFE, "34 12");
        mem[16'h1234] = 8'h76;
        mem[16'h0018] = 8'h76;
        run();
        ck16("MEMPTR", wz, expected);
        finish_test();
    endtask

    // MEMPTR after an interrupt that jumps to a HALT.
    task automatic mp_int_case(input string name, input string prog, input logic [15:0] handler,
                               input logic [7:0] vector, input bit nmi, input logic [15:0] expected);
        start({"MEMPTR: ", name});
        load(16'h0000, prog);
        load(16'h1234, "00 30");                // IM 2 table entry for I = 12, vector 34
        mem[handler] = 8'h76;
        int_vector = vector;
        release_reset();
        run_cycles(100);
        if (nmi) nmi_n = 1'b0; else int_n = 1'b0;
        run_cycles(300);
        ck8("HALT", 8'(!halt_n), 8'h01);
        ck16("MEMPTR", wz, expected);
        finish_test();
    endtask

    task automatic finish_test();
        test_errors = test_errors + wait_errors;
        wait_errors = 0;
        if (test_errors == 0) tests_passed = tests_passed + 1;
        else                  tests_failed = tests_failed + 1;
    endtask

    //--------------------------------------------------------------------------
    // Cases that repeat across a register or address form
    //--------------------------------------------------------------------------
    // Sets F and A with POP AF so SP ends at 4002, then runs code from address 4.
    task automatic load_flags(input logic [7:0] flags);
        load(16'h0000, "31 00 40 F1");
        mem[16'h4000] = flags;
        mem[16'h4001] = 8'h00;
    endtask

    task automatic cond_cases();
        string names [8] = '{"NZ", "Z", "NC", "C", "PO", "PE", "P", "M"};
        logic [7:0] bits [4] = '{8'h40, 8'h01, 8'h04, 8'h80};
        for (int cc = 0; cc < 8; cc++) begin
            logic [7:0] set_flags = bits[cc / 2];
            logic [7:0] true_f    = (cc % 2 == 1) ? set_flags : 8'h00;
            logic [7:0] false_f   = (cc % 2 == 1) ? 8'h00 : set_flags;
            logic [7:0] code_sel  = 8'(cc << 3);
            for (int taken = 0; taken < 2; taken++) begin
                logic [7:0] flags = (taken == 1) ? true_f : false_f;

                start($sformatf("RET %s taken=%0d", names[cc], taken));
                load_flags(flags);
                load(16'h0004, $sformatf("%02X 3E 11 76", 8'hC0 | code_sel));
                load(16'h4002, "00 20");
                load(16'h2000, "3E 55 76");
                run();
                ck8("A", a, (taken == 1) ? 8'h55 : 8'h11);
                ck16("SP", sp, (taken == 1) ? 16'h4004 : 16'h4002);
                finish_test();

                start($sformatf("JP %s taken=%0d", names[cc], taken));
                load_flags(flags);
                load(16'h0004, $sformatf("%02X 00 20 3E 11 76", 8'hC2 | code_sel));
                load(16'h2000, "3E 55 76");
                run();
                ck8("A", a, (taken == 1) ? 8'h55 : 8'h11);
                finish_test();

                start($sformatf("CALL %s taken=%0d", names[cc], taken));
                load_flags(flags);
                load(16'h0004, $sformatf("%02X 00 20 3E 11 76", 8'hC4 | code_sel));
                load(16'h2000, "3E 55 76");
                run();
                ck8("A", a, (taken == 1) ? 8'h55 : 8'h11);
                ck16("SP", sp, (taken == 1) ? 16'h4000 : 16'h4002);
                if (taken == 1) begin
                    ckm(16'h4000, 8'h07);
                    ckm(16'h4001, 8'h00);
                end
                finish_test();

                if (cc < 4) begin
                    start($sformatf("JR %s taken=%0d", names[cc], taken));
                    load_flags(flags);
                    load(16'h0004, $sformatf("%02X 03 3E 11 76 3E 55 76", 8'h20 | code_sel));
                    run();
                    ck8("A", a, (taken == 1) ? 8'h55 : 8'h11);
                    finish_test();
                end
            end
        end
    endtask

    // Runs one CB operation on B, on (HL), and on (IX+d) and (IY+d).
    task automatic cb_case(input string name, input logic [7:0] op, input logic [7:0] value,
                           input logic [7:0] result, input logic [7:0] flags,
                           input logic [7:0] mask, input logic writes);
        start({name, " B"});
        load(16'h0000, $sformatf("06 %02X CB %02X 76", value, op));
        run();
        ck8("B", b, writes ? result : value);
        ckf(flags, mask);
        finish_test();

        start({name, " (HL)"});
        load(16'h0000, $sformatf("21 00 40 CB %02X 76", op | 8'h06));
        mem[16'h4000] = value;
        run();
        ckm(16'h4000, writes ? result : value);
        ckf(flags, mask);
        finish_test();

        start({name, " (IX+d)"});
        load(16'h0000, $sformatf("DD 21 00 40 DD CB 01 %02X 76", op | 8'h06));
        mem[16'h4001] = value;
        run();
        ckm(16'h4001, writes ? result : value);
        ckf(flags, mask);
        finish_test();

        start({name, " (IY+d)"});
        load(16'h0000, $sformatf("FD 21 00 40 FD CB 01 %02X 76", op | 8'h06));
        mem[16'h4001] = value;
        run();
        ckm(16'h4001, writes ? result : value);
        ckf(flags, mask);
        finish_test();

        // Undocumented DD CB d op with a register in op[2:0]: the operation is on (IX+d),
        // and its result is also copied to that register (BIT only tests).
        start({name, " (IX+d) copied to B"});
        load(16'h0000, $sformatf("06 77 DD 21 00 40 DD CB 01 %02X 76", op & 8'hF8));
        mem[16'h4001] = value;
        run();
        ckm(16'h4001, writes ? result : value);
        ck8("B", b, writes ? result : 8'h77);
        ckf(flags, mask);
        finish_test();

        start({name, " (IY+d) copied to H"});
        load(16'h0000, $sformatf("26 77 FD 21 00 40 FD CB 01 %02X 76", (op & 8'hF8) | 8'h04));
        mem[16'h4001] = value;
        run();
        ckm(16'h4001, writes ? result : value);
        ck8("H", hl[15:8], writes ? result : 8'h77);
        ck8("IYH", iy[15:8], 8'h40);
        finish_test();
    endtask

    // Runs one DD or FD form; hex code uses the prefix given.
    task automatic index_cases(input string reg_name, input string prefix);
        start({"LD ", reg_name, ",nn and LD (", reg_name, "+d),r"});
        load(16'h0000, {prefix, " 21 00 40 3E 5A ", prefix, " 77 01 76"});
        run();
        ckm(16'h4001, 8'h5A);
        finish_test();

        start({"LD (", reg_name, "-d),r"});
        load(16'h0000, {prefix, " 21 01 40 3E 5A ", prefix, " 77 FF 76"});
        run();
        ckm(16'h4000, 8'h5A);
        finish_test();

        start({"LD A,(", reg_name, "+d)"});
        load(16'h0000, {prefix, " 21 00 40 ", prefix, " 7E 01 76"});
        mem[16'h4001] = 8'h77;
        run();
        ck8("A", a, 8'h77);
        finish_test();

        start({"LD (", reg_name, "+d),n"});
        load(16'h0000, {prefix, " 21 00 40 ", prefix, " 36 01 5A 76"});
        run();
        ckm(16'h4001, 8'h5A);
        finish_test();

        start({"INC (", reg_name, "+d)"});
        load(16'h0000, {prefix, " 21 00 40 ", prefix, " 34 01 76"});
        mem[16'h4001] = 8'h7F;
        run();
        ckm(16'h4001, 8'h80);
        ckf(8'h94);
        finish_test();

        start({"DEC (", reg_name, "+d)"});
        load(16'h0000, {prefix, " 21 00 40 ", prefix, " 35 01 76"});
        mem[16'h4001] = 8'h00;
        run();
        ckm(16'h4001, 8'hFF);
        ckf(8'h92);
        finish_test();

        start({"ADD A,(", reg_name, "+d)"});
        load(16'h0000, {"3E 10 ", prefix, " 21 00 40 ", prefix, " 86 01 76"});
        mem[16'h4001] = 8'h20;
        run();
        ck8("A", a, 8'h30);
        finish_test();

        start({"ADC A,(", reg_name, "+d)"});
        load(16'h0000, {"3E FF C6 01 3E 10 ", prefix, " 21 00 40 ", prefix, " 8E 01 76"});
        mem[16'h4001] = 8'h20;
        run();
        ck8("A", a, 8'h31);
        finish_test();

        start({"SBC A,(", reg_name, "+d)"});
        load(16'h0000, {"3E FF C6 01 3E 30 ", prefix, " 21 00 40 ", prefix, " 9E 01 76"});
        mem[16'h4001] = 8'h10;
        run();
        ck8("A", a, 8'h1F);
        finish_test();

        start({"CP (", reg_name, "+d)"});
        load(16'h0000, {"3E 10 ", prefix, " 21 00 40 ", prefix, " BE 01 76"});
        mem[16'h4001] = 8'h20;
        run();
        ck8("A", a, 8'h10);
        ckf(8'h83);
        finish_test();

        start({"ADD ", reg_name, ",BC"});
        load(16'h0000, {prefix, " 21 00 10 01 34 12 ", prefix, " 09 76"});
        run();
        ck16(reg_name, (prefix == "DD") ? ix : iy, 16'h2234);
        finish_test();

        start({"INC and DEC ", reg_name});
        load(16'h0000, {prefix, " 21 FF 00 ", prefix, " 23 ", prefix, " 23 ", prefix, " 2B 76"});
        run();
        ck16(reg_name, (prefix == "DD") ? ix : iy, 16'h0100);
        finish_test();

        start({"PUSH and POP ", reg_name});
        load(16'h0000, {"31 00 40 ", prefix, " 21 34 12 ", prefix, " E5 D1 D5 ",
                        prefix, " 21 00 00 ", prefix, " E1 76"});
        run();
        ck16("DE", de, 16'h1234);
        ck16(reg_name, (prefix == "DD") ? ix : iy, 16'h1234);
        ck16("SP", sp, 16'h4000);
        finish_test();

        start({"JP (", reg_name, ")"});
        load(16'h0000, {prefix, " 21 00 20 ", prefix, " E9 3E 11 76"});
        load(16'h2000, "3E 55 76");
        run();
        ck8("A", a, 8'h55);
        finish_test();

        start({"LD SP,", reg_name});
        load(16'h0000, {prefix, " 21 34 12 ", prefix, " F9 76"});
        run();
        ck16("SP", sp, 16'h1234);
        finish_test();

        start({"LD (nn),", reg_name, " and LD ", reg_name, ",(nn)"});
        load(16'h0000, {prefix, " 21 34 12 ", prefix, " 22 00 40 ", prefix, " 21 00 00 ",
                        prefix, " 2A 00 40 76"});
        run();
        ckm(16'h4000, 8'h34);
        ckm(16'h4001, 8'h12);
        ck16(reg_name, (prefix == "DD") ? ix : iy, 16'h1234);
        finish_test();

        start({"EX (SP),", reg_name});
        load(16'h0000, {prefix, " 21 34 12 31 00 40 ", prefix, " E3 76"});
        load(16'h4000, "CD AB");
        run();
        ck16(reg_name, (prefix == "DD") ? ix : iy, 16'hABCD);
        ckm(16'h4000, 8'h34);
        ckm(16'h4001, 8'h12);
        ck16("SP", sp, 16'h4000);
        finish_test();
    endtask

    //--------------------------------------------------------------------------
    // Test sequence
    //--------------------------------------------------------------------------
    initial begin
        void'($urandom(32'h5A80_0000 + WAIT_MAX));
        foreach (mem[i]) mem[i] = 8'h00;

        //----------------------------------------------------------------------
        // 8-bit load
        //----------------------------------------------------------------------
        start("LD r,n and LD r,r");
        load(16'h0000, "06 12 48 51 5A 63 6C 7D 76");
        run();
        ck8("A", a, 8'h12);
        ck16("BC", bc, 16'h1212);
        ck16("DE", de, 16'h1212);
        ck16("HL", hl, 16'h1212);
        finish_test();

        start("LD r,(HL)");
        load(16'h0000, "21 00 40 7E 76");
        mem[16'h4000] = 8'h77;
        run();
        ck8("A", a, 8'h77);
        finish_test();

        start("LD (HL),r");
        load(16'h0000, "21 00 40 3E 5A 77 76");
        run();
        ckm(16'h4000, 8'h5A);
        finish_test();

        start("LD (HL),n");
        load(16'h0000, "21 00 40 36 5A 76");
        run();
        ckm(16'h4000, 8'h5A);
        finish_test();

        start("LD A,(BC)");
        load(16'h0000, "01 00 40 0A 76");
        mem[16'h4000] = 8'h77;
        run();
        ck8("A", a, 8'h77);
        finish_test();

        start("LD A,(DE)");
        load(16'h0000, "11 00 40 1A 76");
        mem[16'h4000] = 8'h77;
        run();
        ck8("A", a, 8'h77);
        finish_test();

        start("LD (BC),A");
        load(16'h0000, "01 00 40 3E 5A 02 76");
        run();
        ckm(16'h4000, 8'h5A);
        finish_test();

        start("LD (DE),A");
        load(16'h0000, "11 00 40 3E 5A 12 76");
        run();
        ckm(16'h4000, 8'h5A);
        finish_test();

        start("LD A,(nn)");
        load(16'h0000, "3A 00 40 76");
        mem[16'h4000] = 8'h77;
        run();
        ck8("A", a, 8'h77);
        finish_test();

        start("LD (nn),A");
        load(16'h0000, "3E 5A 32 00 40 76");
        run();
        ckm(16'h4000, 8'h5A);
        finish_test();

        start("LD I,A and LD A,I");
        load(16'h0000, "3E 40 ED 47 3E 00 ED 57 76");
        run();
        ck8("A", a, 8'h40);
        finish_test();

        start("LD R,A and LD A,R");
        load(16'h0000, "3E 40 ED 4F ED 5F 76");
        run();
        ck8("A", a, 8'h42);
        finish_test();

        //----------------------------------------------------------------------
        // 16-bit load and stack
        //----------------------------------------------------------------------
        start("LD (nn),HL and LD HL,(nn)");
        load(16'h0000, "21 34 12 22 00 40 21 00 00 2A 00 40 76");
        run();
        ckm(16'h4000, 8'h34);
        ckm(16'h4001, 8'h12);
        ck16("HL", hl, 16'h1234);
        finish_test();

        start("LD (nn),BC and LD DE,(nn)");
        load(16'h0000, "01 34 12 ED 43 00 40 ED 5B 00 40 76");
        run();
        ckm(16'h4000, 8'h34);
        ckm(16'h4001, 8'h12);
        ck16("DE", de, 16'h1234);
        finish_test();

        start("LD SP,HL");
        load(16'h0000, "21 34 12 F9 76");
        run();
        ck16("SP", sp, 16'h1234);
        finish_test();

        start("PUSH and POP");
        load(16'h0000, "31 00 40 01 34 12 C5 D1 76");
        run();
        ck16("DE", de, 16'h1234);
        ck16("SP", sp, 16'h4000);
        finish_test();

        start("PUSH AF and POP BC");
        load(16'h0000, "31 00 40 3E 12 AF 3E 12 F5 C1 76");
        run();
        ck16("BC", bc, 16'h1244);
        finish_test();

        //----------------------------------------------------------------------
        // Exchange
        //----------------------------------------------------------------------
        start("EX DE,HL");
        load(16'h0000, "11 34 12 21 78 56 EB 76");
        run();
        ck16("DE", de, 16'h5678);
        ck16("HL", hl, 16'h1234);
        finish_test();

        start("EX AF,AF'");
        load(16'h0000, "3E 11 08 3E 22 08 76");
        run();
        ck8("A", a, 8'h11);
        finish_test();

        start("EXX");
        load(16'h0000, "01 11 11 11 22 22 21 33 33 D9 01 00 00 11 00 00 21 00 00 D9 76");
        run();
        ck16("BC", bc, 16'h1111);
        ck16("DE", de, 16'h2222);
        ck16("HL", hl, 16'h3333);
        finish_test();

        start("EX (SP),HL");
        load(16'h0000, "31 00 40 21 34 12 E3 76");
        load(16'h4000, "CD AB");
        run();
        ck16("HL", hl, 16'hABCD);
        ckm(16'h4000, 8'h34);
        ckm(16'h4001, 8'h12);
        ck16("SP", sp, 16'h4000);
        finish_test();

        //----------------------------------------------------------------------
        // 8-bit arithmetic and logic
        //----------------------------------------------------------------------
        start("ADD A,r");
        load(16'h0000, "3E 7F 06 01 80 76");
        run();
        ck8("A", a, 8'h80);
        ckf(8'h94);
        finish_test();

        start("ADD A,(HL)");
        load(16'h0000, "21 00 40 3E 10 86 76");
        mem[16'h4000] = 8'h20;
        run();
        ck8("A", a, 8'h30);
        finish_test();

        start("ADC A,r");
        load(16'h0000, "3E FF C6 01 3E 10 06 20 88 76");
        run();
        ck8("A", a, 8'h31);
        ckf(8'h00);
        finish_test();

        start("ADC A,(HL)");
        load(16'h0000, "3E FF C6 01 21 00 40 3E 10 8E 76");
        mem[16'h4000] = 8'h20;
        run();
        ck8("A", a, 8'h31);
        finish_test();

        start("ADC A,n");
        load(16'h0000, "3E FF C6 01 3E 10 CE 20 76");
        run();
        ck8("A", a, 8'h31);
        finish_test();

        start("SUB r");
        load(16'h0000, "3E 10 06 01 90 76");
        run();
        ck8("A", a, 8'h0F);
        ckf(8'h12);
        finish_test();

        start("SUB n");
        load(16'h0000, "3E 10 D6 01 76");
        run();
        ck8("A", a, 8'h0F);
        ckf(8'h12);
        finish_test();

        start("SBC A,r");
        load(16'h0000, "3E FF C6 01 3E 30 06 10 98 76");
        run();
        ck8("A", a, 8'h1F);
        ckf(8'h12);
        finish_test();

        start("SBC A,(HL)");
        load(16'h0000, "3E FF C6 01 21 00 40 3E 30 9E 76");
        mem[16'h4000] = 8'h10;
        run();
        ck8("A", a, 8'h1F);
        finish_test();

        start("SBC A,n");
        load(16'h0000, "3E FF C6 01 3E 30 DE 10 76");
        run();
        ck8("A", a, 8'h1F);
        finish_test();

        start("AND n");
        load(16'h0000, "3E F0 E6 3C 76");
        run();
        ck8("A", a, 8'h30);
        ckf(8'h14);
        finish_test();

        start("AND r");
        load(16'h0000, "3E F0 06 3C A0 76");
        run();
        ck8("A", a, 8'h30);
        ckf(8'h14);
        finish_test();

        start("OR n");
        load(16'h0000, "3E F0 F6 0F 76");
        run();
        ck8("A", a, 8'hFF);
        ckf(8'h84);
        finish_test();

        start("OR r");
        load(16'h0000, "3E F0 06 0F B0 76");
        run();
        ck8("A", a, 8'hFF);
        ckf(8'h84);
        finish_test();

        start("XOR n");
        load(16'h0000, "3E 0F EE FF 76");
        run();
        ck8("A", a, 8'hF0);
        ckf(8'h84);
        finish_test();

        start("XOR r");
        load(16'h0000, "3E 0F 06 FF A8 76");
        run();
        ck8("A", a, 8'hF0);
        ckf(8'h84);
        finish_test();

        start("CP n");
        load(16'h0000, "3E 10 FE 20 76");
        run();
        ck8("A", a, 8'h10);
        ckf(8'h83);
        finish_test();

        start("CP r");
        load(16'h0000, "3E 10 06 20 B8 76");
        run();
        ck8("A", a, 8'h10);
        ckf(8'h83);
        finish_test();

        start("CP (HL)");
        load(16'h0000, "21 00 40 3E 10 BE 76");
        mem[16'h4000] = 8'h20;
        run();
        ck8("A", a, 8'h10);
        ckf(8'h83);
        finish_test();

        start("INC r");
        load(16'h0000, "3E 7F 3C 76");
        run();
        ck8("A", a, 8'h80);
        ckf(8'h94);
        finish_test();

        start("DEC r");
        load(16'h0000, "3E 00 3D 76");
        run();
        ck8("A", a, 8'hFF);
        ckf(8'h92);
        finish_test();

        start("INC (HL)");
        load(16'h0000, "21 00 40 34 76");
        mem[16'h4000] = 8'h7F;
        run();
        ckm(16'h4000, 8'h80);
        ckf(8'h94);
        finish_test();

        start("DEC (HL)");
        load(16'h0000, "21 00 40 35 76");
        mem[16'h4000] = 8'h00;
        run();
        ckm(16'h4000, 8'hFF);
        ckf(8'h92);
        finish_test();

        //----------------------------------------------------------------------
        // General-purpose arithmetic and CPU control
        //----------------------------------------------------------------------
        start("DAA after ADD");
        load(16'h0000, "3E 15 C6 27 27 76");
        run();
        ck8("A", a, 8'h42);
        ckf(8'h14);
        finish_test();

        start("DAA after SUB");
        load(16'h0000, "3E 42 D6 15 27 76");
        run();
        ck8("A", a, 8'h27);
        ckf(8'h06);
        finish_test();

        start("CPL");
        load(16'h0000, "3E 35 2F 76");
        run();
        ck8("A", a, 8'hCA);
        ckf(8'h12, 8'h12);
        finish_test();

        start("NEG");
        load(16'h0000, "3E 01 ED 44 76");
        run();
        ck8("A", a, 8'hFF);
        ckf(8'h93);
        finish_test();

        start("SCF");
        load(16'h0000, "AF 37 76");
        run();
        ckf(8'h45);
        finish_test();

        start("CCF");
        load(16'h0000, "AF 37 3F 76");
        run();
        ckf(8'h54);
        finish_test();

        start("IM 1");
        load(16'h0000, "ED 56 76");
        run();
        ck8("IM", 8'(dut.u_register_file.r_im_q), 8'h01);
        finish_test();

        start("IM 2");
        load(16'h0000, "ED 5E 76");
        run();
        ck8("IM", 8'(dut.u_register_file.r_im_q), 8'h02);
        finish_test();

        //----------------------------------------------------------------------
        // 16-bit arithmetic
        //----------------------------------------------------------------------
        start("ADD HL,rr");
        load(16'h0000, "21 00 10 01 34 12 09 76");
        run();
        ck16("HL", hl, 16'h2234);
        ckf(8'h00, 8'h13);
        finish_test();

        start("ADC HL,rr");
        load(16'h0000, "3E FF C6 01 21 00 10 01 34 12 ED 4A 76");
        run();
        ck16("HL", hl, 16'h2235);
        ckf(8'h00, 8'h13);
        finish_test();

        start("SBC HL,rr");
        load(16'h0000, "3E FF C6 01 21 00 10 01 01 00 ED 42 76");
        run();
        ck16("HL", hl, 16'h0FFE);
        ckf(8'h12, 8'h13);
        finish_test();

        start("INC rr and DEC rr");
        load(16'h0000, "01 FF 00 03 03 0B 76");
        run();
        ck16("BC", bc, 16'h0100);
        finish_test();

        //----------------------------------------------------------------------
        // Rotates and bit operations
        //----------------------------------------------------------------------
        start("RLCA");
        load(16'h0000, "3E 81 07 76");
        run();
        ck8("A", a, 8'h03);
        ckf(8'h01, 8'h13);
        finish_test();

        start("RRCA");
        load(16'h0000, "3E 81 0F 76");
        run();
        ck8("A", a, 8'hC0);
        ckf(8'h01, 8'h13);
        finish_test();

        start("RLA");
        load(16'h0000, "3E 81 17 76");
        run();
        ck8("A", a, 8'h02);
        ckf(8'h01, 8'h13);
        finish_test();

        start("RRA");
        load(16'h0000, "3E 81 1F 76");
        run();
        ck8("A", a, 8'h40);
        ckf(8'h01, 8'h13);
        finish_test();

        //      name       op     in     result flags  mask   writes
        cb_case("RLC",     8'h00, 8'h81, 8'h03, 8'h05, 8'hD7, 1'b1);
        cb_case("RRC",     8'h08, 8'h81, 8'hC0, 8'h85, 8'hD7, 1'b1);
        cb_case("RL",      8'h10, 8'h81, 8'h02, 8'h01, 8'hD7, 1'b1);
        cb_case("RR",      8'h18, 8'h81, 8'h40, 8'h01, 8'hD7, 1'b1);
        cb_case("SLA",     8'h20, 8'h81, 8'h02, 8'h01, 8'hD7, 1'b1);
        cb_case("SRA",     8'h28, 8'h81, 8'hC0, 8'h85, 8'hD7, 1'b1);
        cb_case("SRL",     8'h38, 8'h81, 8'h40, 8'h01, 8'hD7, 1'b1);
        cb_case("BIT 7",   8'h78, 8'h80, 8'h80, 8'h10, 8'h52, 1'b0);
        cb_case("BIT 0",   8'h40, 8'h80, 8'h80, 8'h50, 8'h52, 1'b0);
        cb_case("SET 0",   8'hC0, 8'h80, 8'h81, 8'h00, 8'h00, 1'b1);
        cb_case("RES 7",   8'hB8, 8'h80, 8'h00, 8'h00, 8'h00, 1'b1);

        start("RLD");
        load(16'h0000, "21 00 40 3E 7A ED 6F 76");
        mem[16'h4000] = 8'h31;
        run();
        ck8("A", a, 8'h73);
        ckm(16'h4000, 8'h1A);
        finish_test();

        start("RRD");
        load(16'h0000, "21 00 40 3E 84 ED 67 76");
        mem[16'h4000] = 8'h20;
        run();
        ck8("A", a, 8'h80);
        ckm(16'h4000, 8'h42);
        finish_test();

        //----------------------------------------------------------------------
        // Jumps, calls and returns
        //----------------------------------------------------------------------
        start("JP nn");
        load(16'h0000, "C3 00 20 3E 11 76");
        load(16'h2000, "3E 55 76");
        run();
        ck8("A", a, 8'h55);
        finish_test();

        start("JP (HL)");
        load(16'h0000, "21 00 20 E9 3E 11 76");
        load(16'h2000, "3E 55 76");
        run();
        ck8("A", a, 8'h55);
        finish_test();

        start("JR e");
        load(16'h0000, "18 03 3E 11 76 3E 55 76");
        run();
        ck8("A", a, 8'h55);
        finish_test();

        start("JR backward");
        load(16'h0000, "18 03 3E 55 76 18 FB 3E 11 76");
        run();
        ck8("A", a, 8'h55);
        finish_test();

        start("DJNZ");
        load(16'h0000, "06 03 3C 10 FD 76");
        run();
        ck8("A", a, 8'h03);
        ck8("B", b, 8'h00);
        finish_test();

        start("CALL and RET");
        load(16'h0000, "31 00 40 CD 00 20 76");
        load(16'h2000, "3E 55 C9");
        run();
        ck8("A", a, 8'h55);
        ck16("SP", sp, 16'h4000);
        ckm(16'h3FFE, 8'h06);
        ckm(16'h3FFF, 8'h00);
        finish_test();

        start("RST");
        load(16'h0000, "31 00 40 DF 76");
        load(16'h0018, "3E 66 C9");
        run();
        ck8("A", a, 8'h66);
        ck16("SP", sp, 16'h4000);
        ckm(16'h3FFE, 8'h04);
        ckm(16'h3FFF, 8'h00);
        finish_test();

        cond_cases();

        //----------------------------------------------------------------------
        // Block move and search
        //----------------------------------------------------------------------
        start("LDI");
        load(16'h0000, "21 00 40 11 00 50 01 02 00 ED A0 76");
        mem[16'h4000] = 8'h77;
        run();
        ckm(16'h5000, 8'h77);
        ck16("HL", hl, 16'h4001);
        ck16("DE", de, 16'h5001);
        ck16("BC", bc, 16'h0001);
        ckf(8'h04, 8'h16);
        finish_test();

        start("LDD");
        load(16'h0000, "21 00 40 11 00 50 01 01 00 ED A8 76");
        mem[16'h4000] = 8'h77;
        run();
        ckm(16'h5000, 8'h77);
        ck16("HL", hl, 16'h3FFF);
        ck16("DE", de, 16'h4FFF);
        ck16("BC", bc, 16'h0000);
        ckf(8'h00, 8'h16);
        finish_test();

        start("LDIR");
        load(16'h0000, "21 00 40 11 00 50 01 03 00 ED B0 76");
        load(16'h4000, "11 22 33");
        run();
        ckm(16'h5000, 8'h11);
        ckm(16'h5002, 8'h33);
        ck16("HL", hl, 16'h4003);
        ck16("BC", bc, 16'h0000);
        finish_test();

        start("LDDR");
        load(16'h0000, "21 02 40 11 02 50 01 03 00 ED B8 76");
        load(16'h4000, "11 22 33");
        run();
        ckm(16'h5000, 8'h11);
        ckm(16'h5002, 8'h33);
        ck16("HL", hl, 16'h3FFF);
        ck16("BC", bc, 16'h0000);
        finish_test();

        start("CPI");
        load(16'h0000, "21 00 40 01 02 00 3E 55 ED A1 76");
        mem[16'h4000] = 8'h55;
        run();
        ck8("A", a, 8'h55);
        ck16("HL", hl, 16'h4001);
        ck16("BC", bc, 16'h0001);
        ckf(8'h46, 8'h46);
        finish_test();

        start("CPD");
        load(16'h0000, "21 00 40 01 01 00 3E 55 ED A9 76");
        mem[16'h4000] = 8'h11;
        run();
        ck16("HL", hl, 16'h3FFF);
        ck16("BC", bc, 16'h0000);
        ckf(8'h02, 8'h46);
        finish_test();

        start("CPIR");
        load(16'h0000, "21 00 40 01 05 00 3E 55 ED B1 76");
        load(16'h4000, "11 55");
        run();
        ck16("HL", hl, 16'h4002);
        ck16("BC", bc, 16'h0003);
        ckf(8'h46, 8'h46);
        finish_test();

        start("CPDR");
        load(16'h0000, "21 01 40 01 05 00 3E 55 ED B9 76");
        load(16'h4000, "55 11");
        run();
        ck16("HL", hl, 16'h3FFF);
        ck16("BC", bc, 16'h0003);
        ckf(8'h46, 8'h46);
        finish_test();

        //----------------------------------------------------------------------
        // I/O
        //----------------------------------------------------------------------
        start("IN A,(n)");
        load(16'h0000, "3E 25 DB 08 76");
        run();
        ck8("A", a, IO_READ_VALUE);
        ckf(8'h00);
        ckio_count(1);
        ckio(0, 1'b1, 16'h2508);
        finish_test();

        start("OUT (n),A");
        load(16'h0000, "3E 37 D3 05 76");
        run();
        ckio_count(1);
        ckio(0, 1'b0, 16'h3705, 8'h37);
        finish_test();

        start("IN r,(C)");
        load(16'h0000, "01 0B F3 ED 78 76");
        run();
        ck8("A", a, IO_READ_VALUE);
        ckf(8'h04);
        ckio_count(1);
        ckio(0, 1'b1, 16'hF30B);
        finish_test();

        start("OUT (C),r");
        load(16'h0000, "01 10 02 3E 5A ED 79 76");
        run();
        ckio_count(1);
        ckio(0, 1'b0, 16'h0210, 8'h5A);
        finish_test();

        start("INI");
        load(16'h0000, "21 00 40 01 10 02 ED A2 76");
        run();
        ckm(16'h4000, IO_READ_VALUE);
        ck16("HL", hl, 16'h4001);
        ck16("BC", bc, 16'h0110);
        ckf(8'h00, 8'h40);
        ckio_count(1);
        ckio(0, 1'b1, 16'h0210);
        finish_test();

        start("IND");
        load(16'h0000, "21 00 40 01 10 01 ED AA 76");
        run();
        ckm(16'h4000, IO_READ_VALUE);
        ck16("HL", hl, 16'h3FFF);
        ck16("BC", bc, 16'h0010);
        ckf(8'h40, 8'h40);
        ckio_count(1);
        ckio(0, 1'b1, 16'h0110);
        finish_test();

        start("INIR");
        load(16'h0000, "21 00 40 01 10 02 ED B2 76");
        run();
        ckm(16'h4000, IO_READ_VALUE);
        ckm(16'h4001, IO_READ_VALUE);
        ck16("HL", hl, 16'h4002);
        ck16("BC", bc, 16'h0010);
        ckf(8'h40, 8'h40);
        ckio_count(2);
        ckio(0, 1'b1, 16'h0210);
        ckio(1, 1'b1, 16'h0110);
        finish_test();

        start("INDR");
        load(16'h0000, "21 01 40 01 10 02 ED BA 76");
        run();
        ckm(16'h4001, IO_READ_VALUE);
        ckm(16'h4000, IO_READ_VALUE);
        ck16("HL", hl, 16'h3FFF);
        ck16("BC", bc, 16'h0010);
        ckio_count(2);
        finish_test();

        // The output block forms decrement B before it reaches the address bus.
        start("OUTI");
        load(16'h0000, "21 00 40 01 10 02 ED A3 76");
        mem[16'h4000] = 8'hA1;
        run();
        ck16("HL", hl, 16'h4001);
        ck16("BC", bc, 16'h0110);
        ckf(8'h00, 8'h40);
        ckio_count(1);
        ckio(0, 1'b0, 16'h0110, 8'hA1);
        finish_test();

        start("OUTD");
        load(16'h0000, "21 00 40 01 10 01 ED AB 76");
        mem[16'h4000] = 8'hA1;
        run();
        ck16("HL", hl, 16'h3FFF);
        ck16("BC", bc, 16'h0010);
        ckf(8'h40, 8'h40);
        ckio_count(1);
        ckio(0, 1'b0, 16'h0010, 8'hA1);
        finish_test();

        start("OTIR");
        load(16'h0000, "21 00 40 01 10 02 ED B3 76");
        load(16'h4000, "A1 A2");
        run();
        ck16("HL", hl, 16'h4002);
        ck16("BC", bc, 16'h0010);
        ckf(8'h40, 8'h40);
        ckio_count(2);
        ckio(0, 1'b0, 16'h0110, 8'hA1);
        ckio(1, 1'b0, 16'h0010, 8'hA2);
        finish_test();

        start("OTDR");
        load(16'h0000, "21 01 40 01 10 02 ED BB 76");
        load(16'h4000, "A1 A2");
        run();
        ck16("HL", hl, 16'h3FFF);
        ck16("BC", bc, 16'h0010);
        ckio_count(2);
        ckio(0, 1'b0, 16'h0110, 8'hA2);
        ckio(1, 1'b0, 16'h0010, 8'hA1);
        finish_test();

        //----------------------------------------------------------------------
        // Index registers
        //----------------------------------------------------------------------
        index_cases("IX", "DD");
        index_cases("IY", "FD");

        //----------------------------------------------------------------------
        // Interrupts
        //----------------------------------------------------------------------
        start("INT in IM 1, waking HALT");
        load(16'h0000, "31 00 40 ED 56 FB 76");
        load(16'h0038, "3E 77 18 FE");
        int_n = 1'b0;
        release_reset();
        run_cycles(400);
        ck8("A", a, 8'h77);
        ck16("SP", sp, 16'h3FFE);
        ck8("IFF1", 8'(dut.u_register_file.r_iff1_q), 8'h00);
        finish_test();

        start("INT masked by DI");
        load(16'h0000, "31 00 40 3E 11 76");
        load(16'h0038, "3E 77 76");
        int_n = 1'b0;
        release_reset();
        run_cycles(400);
        ck8("A", a, 8'h11);
        finish_test();

        start("INT in IM 2");
        load(16'h0000, "31 00 40 3E 20 ED 47 ED 5E FB 76");
        load(16'h2010, "00 30");
        load(16'h3000, "3E 99 18 FE");
        int_vector = 8'h10;
        int_n = 1'b0;
        release_reset();
        run_cycles(600);
        ck8("A", a, 8'h99);
        ck16("SP", sp, 16'h3FFE);
        finish_test();

        start("INT in IM 0 with RST on the bus");
        load(16'h0000, "31 00 40 ED 46 FB 76");
        load(16'h0028, "3E 88 18 FE");
        int_vector = 8'hEF;
        int_n = 1'b0;
        release_reset();
        run_cycles(400);
        ck8("A", a, 8'h88);
        ck16("SP", sp, 16'h3FFE);
        finish_test();

        start("INT in IM 0 with CALL nn on the bus");
        load(16'h0000, "31 00 40 ED 46 FB 76");
        load(16'h3000, "3E 99 18 FE");
        int_vector = 8'hCD; im0_dev[0] = 8'h00; im0_dev[1] = 8'h30; im0_n = 2;
        int_n = 1'b0;
        release_reset();
        run_cycles(400);
        ck8("A", a, 8'h99);
        ck16("SP", sp, 16'h3FFE);
        ck16("return address", {mem[16'h3FFF], mem[16'h3FFE]}, 16'h0007);
        ck8("IFF1", 8'(dut.u_register_file.r_iff1_q), 8'h00);
        finish_test();

        start("INT in IM 0 with INC A on the bus");
        load(16'h0000, "31 00 40 3E 10 ED 46 FB 76 3C 76");
        int_vector = 8'h3C;
        int_n = 1'b0;
        release_reset();
        run_cycles(400);
        ck8("A", a, 8'h12);                       // INC A from the bus, then the INC A at 0009
        ck16("SP", sp, 16'h4000);
        ck8("IFF1", 8'(dut.u_register_file.r_iff1_q), 8'h00);
        finish_test();

        // IM 0 with a prefixed instruction: the opcode bytes after the prefix come in normal
        // M1 cycles at the interrupted address, then any displacement and operands in memory
        // reads; the device answers all of them. After it, INC A at 0009 and HALT.
        start("INT in IM 0 with ED 44 (NEG) on the bus");
        load(16'h0000, "31 00 40 3E 10 ED 46 FB 76 3C 76");
        int_vector = 8'hED; im0_dev[0] = 8'h44; im0_n = 1;
        int_n = 1'b0;
        release_reset();
        run_cycles(400);
        ck8("A", a, 8'hF1);
        ck16("SP", sp, 16'h4000);
        ck8("device bytes read", 8'(im0_idx), 8'd1);
        ck8("IFF1", 8'(dut.u_register_file.r_iff1_q), 8'h00);
        finish_test();

        start("INT in IM 0 with CB 07 (RLC A) on the bus");
        load(16'h0000, "31 00 40 3E 10 ED 46 FB 76 3C 76");
        int_vector = 8'hCB; im0_dev[0] = 8'h07; im0_n = 1;
        int_n = 1'b0;
        release_reset();
        run_cycles(400);
        ck8("A", a, 8'h21);
        ck16("SP", sp, 16'h4000);
        ck8("device bytes read", 8'(im0_idx), 8'd1);
        finish_test();

        start("INT in IM 0 with DD 21 nn (LD IX,nn) on the bus");
        load(16'h0000, "31 00 40 3E 10 ED 46 FB 76 3C 76");
        int_vector = 8'hDD; im0_dev[0] = 8'h21; im0_dev[1] = 8'h34; im0_dev[2] = 8'h12; im0_n = 3;
        int_n = 1'b0;
        release_reset();
        run_cycles(400);
        ck16("IX", ix, 16'h1234);
        ck8("A", a, 8'h11);
        ck8("device bytes read", 8'(im0_idx), 8'd3);
        finish_test();

        start("INT in IM 0 with DD CB d C6 (SET 0,(IX+d)) on the bus");
        load(16'h0000, "DD 21 00 50 31 00 40 3E 10 ED 46 FB 76 3C 76");
        int_vector = 8'hDD; im0_dev[0] = 8'hCB; im0_dev[1] = 8'h05; im0_dev[2] = 8'hC6; im0_n = 3;
        int_n = 1'b0;
        release_reset();
        run_cycles(500);
        ckm(16'h5005, 8'h01);
        ck8("A", a, 8'h11);
        ck8("device bytes read", 8'(im0_idx), 8'd3);
        finish_test();

        start("INT in IM 0 with ED 4B nn (LD BC,(nn)) on the bus");
        load(16'h0000, "31 00 40 3E 10 ED 46 FB 76 3C 76");
        load(16'h2000, "34 12");
        int_vector = 8'hED; im0_dev[0] = 8'h4B; im0_dev[1] = 8'h00; im0_dev[2] = 8'h20; im0_n = 3;
        int_n = 1'b0;
        release_reset();
        run_cycles(500);
        ck16("BC", bc, 16'h1234);
        ck16("MEMPTR", wz, 16'h2001);
        ck8("A", a, 8'h11);
        ck8("device bytes read", 8'(im0_idx), 8'd3);
        finish_test();

        start("NMI and RETN");
        load(16'h0000, "31 00 40 3E 11 18 FE");
        load(16'h0066, "06 22 ED 45");
        release_reset();
        run_cycles(100);
        nmi_n = 1'b0;
        run_cycles(200);
        ck16("BC high byte", {8'h00, b}, 16'h0022);
        ck16("SP", sp, 16'h4000);
        finish_test();

        // The loop: (2000) and DE count passes; it ends when the handler's count at
        // 2001 (NMI) or 2002 (INT) reaches 40. A request that cut a bus cycle short, was
        // lost, or returned to the wrong place breaks a count or the stack.
        start("NMI at random bus phases");
        load(16'h0000, "31 00 40 11 00 00 3A 00 20 3C 32 00 20 13 D3 10 DB 11 3A 01 20 FE 28 20 ED 76");
        load(16'h0066, "F5 3A 01 20 3C 32 01 20 F1 ED 45");
        irq_shots(1'b1, 40);
        ckm(16'h2001, 8'd40);
        ck8("E", de[7:0], mem[16'h2000]);
        ck16("SP", sp, 16'h4000);
        finish_test();

        start("INT in IM 1 at random bus phases");
        load(16'h0000, "31 00 40 ED 56 FB 11 00 00 3A 00 20 3C 32 00 20 13 D3 10 DB 11 3A 02 20 FE 28 20 ED 76");
        load(16'h0038, "F5 3A 02 20 3C 32 02 20 F1 FB ED 4D");
        irq_shots(1'b0, 40);
        ckm(16'h2002, 8'd40);
        ck8("E", de[7:0], mem[16'h2000]);
        ck16("SP", sp, 16'h4000);
        finish_test();

        //----------------------------------------------------------------------
        // MEMPTR (WZ), FEAT-052. "3A 00 20" (LD A,(2000)) first sets it to 2001 where the
        // instruction under test should leave it unchanged.
        //----------------------------------------------------------------------
        mp_case("LD A,(BC)",        "01 FF 40 0A 76",                         16'h4100);
        mp_case("LD A,(DE)",        "11 34 12 1A 76",                         16'h1235);
        mp_case("LD (BC),A",        "01 FF 40 3E 5A 02 76",                   16'h5A00);
        mp_case("LD (DE),A",        "11 34 12 3E 77 12 76",                   16'h7735);
        mp_case("RET",              "31 FE 3F C9",                            16'h1234);
        mp_case("RET Z taken",      "31 FE 3F AF C8",                         16'h1234);
        mp_case("RET NZ not taken", "3A 00 20 31 FE 3F AF C0 76",             16'h2001);
        mp_case("RETI",             "31 FE 3F ED 4D",                         16'h1234);
        mp_case("RETN",             "31 FE 3F ED 45",                         16'h1234);
        mp_case("RST 18h",          "31 00 40 DF",                            16'h0018);
        mp_case("EX (SP),HL",       "31 FE 3F 21 78 56 E3 76",                16'h1234);
        mp_case("EX (SP),IX",       "31 FE 3F DD E3 76",                      16'h1234);
        mp_case("EX (SP),IY",       "31 FE 3F FD E3 76",                      16'h1234);
        mp_case("JP (HL) keeps it", "3A 00 20 21 07 00 E9 76",                16'h2001);
        mp_case("IN A,(n)",         "3E 12 DB FF 76",                         16'h1300);
        mp_case("OUT (n),A",        "3E 12 D3 FF 76",                         16'h1200);
        mp_case("IN r,(C)",         "01 FF 12 ED 78 76",                      16'h1300);
        mp_case("OUT (C),r",        "01 34 12 ED 79 76",                      16'h1235);
        mp_case("INI",              "21 00 40 01 FF 12 ED A2 76",             16'h1300);
        mp_case("IND",              "21 00 40 01 34 12 ED AA 76",             16'h1233);
        mp_case("OUTI",             "21 00 40 01 34 12 ED A3 76",             16'h1135);
        mp_case("OUTD",             "21 00 40 01 34 12 ED AB 76",             16'h1133);
        mp_case("INIR",             "21 00 40 01 10 02 ED B2 76",             16'h0111);
        mp_case("OTIR",             "21 00 40 01 10 02 ED B3 76",             16'h0011);
        mp_case("LDI keeps it",     "3A 00 20 21 00 40 11 00 50 01 03 00 ED A0 76", 16'h2001);
        mp_case("LDIR, BC=1",       "3A 00 20 21 00 40 11 00 50 01 01 00 ED B0 76", 16'h2001);
        mp_case("LDIR repeats",     "21 00 40 11 00 50 01 03 00 ED B0 76",    16'h000A);
        mp_case("LDDR repeats",     "21 00 40 11 00 50 01 03 00 ED B8 76",    16'h000A);
        mp_case("CPI",              "3A 00 20 21 00 40 01 05 00 ED A1 76",    16'h2002);
        mp_case("CPD",              "3A 00 20 21 00 40 01 05 00 ED A9 76",    16'h2000);
        mp_case("CPIR, no match",   "3A 00 20 21 00 40 01 03 00 3E FF ED B1 76", 16'h000D);
        mp_case("CPDR, no match",   "3A 00 20 21 00 40 01 03 00 3E FF ED B9 76", 16'h000B);
        mp_case("CPIR, first byte", "3A 00 20 21 00 40 01 03 00 ED B1 76",    16'h2002);
        mp_int_case("INT in IM 1",  "31 00 40 ED 56 FB 18 FE",             16'h0038, 8'hFF, 1'b0, 16'h0038);
        mp_int_case("INT in IM 2",  "31 00 40 3E 12 ED 47 ED 5E FB 18 FE", 16'h3000, 8'h34, 1'b0, 16'h3000);
        mp_int_case("INT in IM 0, RST 28h", "31 00 40 ED 46 FB 18 FE",     16'h0028, 8'hEF, 1'b0, 16'h0028);
        mp_int_case("NMI",          "31 00 40 18 FE",                      16'h0066, 8'hFF, 1'b1, 16'h0066);

        // Seen by software: BIT n,(HL) takes flag bits 5 and 3 from MEMPTR bits 13 and 11.
        start("MEMPTR: LD A,(BC) then BIT 0,(HL) shows bits 13 and 11");
        load(16'h0000, "01 FF 27 0A 21 00 40 CB 46 76");     // MEMPTR = 2800: both set
        run();
        ckf(8'h28, 8'h28);
        finish_test();

        $display("[z80_isa_tb] CE_DIV=%0d WAIT_MAX=%0d: %0d passed, %0d failed",
                 CE_DIV, WAIT_MAX, tests_passed, tests_failed);
        if (WAIT_MAX > 0) begin
            $display("[z80_isa_tb] %0d bus cycles waited, %0d wait clocks", wait_cycles, wait_ticks);
            if (wait_cycles < 1000) begin
                $display("  FAIL: too few bus cycles with wait states");
                tests_failed = tests_failed + 1;
            end
        end
        if (timing_overruns != 0) begin
            $display("  FAIL: %0d instructions ran past their UM0080 total", timing_overruns);
            tests_failed = tests_failed + 1;
        end
        if (tests_failed != 0)
            $fatal(1, "[z80_isa_tb] FAIL");
        $display("[z80_isa_tb] PASS");
        $finish;
    end

endmodule
