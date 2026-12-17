// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
// Gate 12 system bench: runs a program image (built by sw/, `make -C sw system`) on
// mot_68000_system -- the core in its 68000-style memory map -- and checks the bring-up
// criteria from the bus, not from inside the core:
//   reset vectors   the first four bus cycles read $000000/2/4/6 in supervisor program
//                   space and return the ROM's SSP and PC words
//   PC progress     the next fetch is at the reset PC, and the program fetches its way to
//                   its final STOP instruction ($4E72 $2700, found in the ROM image)
//   side effects    the console text, the result register, the RAM contents the program
//                   leaves, GPIO writes (and the byte lane they use), /BERR cycles and
//                   interrupt-acknowledge cycles counted at the bus
// Plusargs:
//   +ROM=<file>      program image ($readmemh of 16-bit words)
//   +NAME=<name>     smoke | primes: selects the program-specific checks (default smoke)
//   +EXPECT=<file>   the expected console text
//   +MAX_CYCLES=<n>  bus-state budget (default 5000000)
//   +VERBOSE         print every bus cycle
// Result line: "[PASS] <name> ..." or "[FAIL] <name>: <why>" (the latter also exits
// through $fatal).
module mot_68000_system_tb;
    localparam logic [15:0] RESULT_PASS = 16'h600D;
    localparam logic [15:0] GPIO_PINS   = 16'h1234;

    logic        clk;
    logic        rst_n;
    logic        irq_n;
    logic [15:0] gpio_in, gpio_out;
    logic        con_valid;
    logic [ 7:0] con_byte;
    logic        result_valid;
    logic [15:0] result;
    logic        halted;
    logic        mon_as_n, mon_rd_wr_n, mon_uds_n, mon_lds_n, mon_dtack_n, mon_berr_n;
    logic [23:1] mon_adr;
    logic [ 2:0] mon_fc;
    logic [15:0] mon_dat;

    string       rom_file, test_name, expect_file;
    string       console;
    string       expected;
    int          max_cycles;
    int          cycles;
    logic        verbose;

    mot_68000_system dut (
        .i_clk           ( clk           ), .i_rst_n   ( rst_n   ),
        .i_irq_n         ( irq_n         ), .i_gpio_in ( gpio_in ),
        .o_gpio_out      ( gpio_out      ),
        .o_console_valid ( con_valid     ), .o_console_byte ( con_byte ),
        .o_result_valid  ( result_valid  ), .o_result ( result  ),
        .o_halted        ( halted        ),
        .o_mon_as_n      ( mon_as_n      ), .o_mon_rd_wr_n ( mon_rd_wr_n ),
        .o_mon_uds_n     ( mon_uds_n     ), .o_mon_lds_n   ( mon_lds_n   ),
        .o_mon_adr       ( mon_adr       ), .o_mon_fc      ( mon_fc      ),
        .o_mon_dat       ( mon_dat       ), .o_mon_dtack_n ( mon_dtack_n ),
        .o_mon_berr_n    ( mon_berr_n    )
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic fail(input string why);
        $display("[FAIL] %s: %s (after %0d bus states)", test_name, why, cycles);
        $fatal(1, "[FAIL] %s", test_name);
    endtask

    function automatic string read_text(input string path);
        int    fd, c;
        string s;
        fd = $fopen(path, "r");
        if (fd == 0) begin
            $display("[FAIL] cannot open %s", path);
            $fatal(1, "cannot open %s", path);
        end
        s = "";
        c = $fgetc(fd);
        while (c != -1) begin
            if (c != 13) s = {s, $sformatf("%c", c[7:0])};
            c = $fgetc(fd);
        end
        $fclose(fd);
        return s;
    endfunction

    //-------------------------------------------------------------------------------
    // Bus monitor: one record per bus cycle, completed when /AS negates
    //-------------------------------------------------------------------------------
    logic        as_q;
    logic [23:0] cyc_adr;
    logic [ 2:0] cyc_fc;
    logic        cyc_rd;
    logic        cyc_uds, cyc_lds, cyc_berr;
    logic [15:0] cyc_dat;
    int          n_cyc;
    int          n_berr, n_iack, n_gpio_wr, n_gpio_byte_lane, n_rom_wr_attempts;
    int          n_ram_wr, n_con;
    int          n_fetch_distinct, n_fetch_outside;
    logic        fetched [0:32767];            // ROM words read in program space
    logic [23:0] boot_adr [0:3];
    logic [ 2:0] boot_fc  [0:3];
    logic [15:0] boot_dat [0:3];
    logic [23:0] first_fetch;
    logic        first_fetch_seen;
    logic [23:0] stop_pc;
    logic        stop_found;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            as_q <= 1'b0;
            n_cyc <= 0; n_berr <= 0; n_iack <= 0; n_gpio_wr <= 0; n_gpio_byte_lane <= 0;
            n_rom_wr_attempts <= 0; n_ram_wr <= 0; n_con <= 0; n_fetch_distinct <= 0;
            n_fetch_outside <= 0;
            first_fetch_seen <= 1'b0;
        end else begin
            as_q <= !mon_as_n;
            if (!mon_as_n && !as_q) begin                       // /AS asserted
                cyc_adr  <= {mon_adr, 1'b0};
                cyc_fc   <= mon_fc;
                cyc_rd   <= mon_rd_wr_n;
                cyc_uds  <= 1'b0;
                cyc_lds  <= 1'b0;
                cyc_berr <= 1'b0;
            end
            if (!mon_as_n) begin
                cyc_dat <= mon_dat;
                if (!mon_uds_n) cyc_uds <= 1'b1;
                if (!mon_lds_n) cyc_lds <= 1'b1;
                if (!mon_berr_n) cyc_berr <= 1'b1;
            end
            if (mon_as_n && as_q) begin                         // The cycle just ended
                if (verbose)
                    $display("  %0d: FC=%b %s $%h %s%s data=%h%s", cycles, cyc_fc, cyc_rd ? "R" : "W", cyc_adr,
                             cyc_uds ? "U" : "-", cyc_lds ? "L" : "-", cyc_dat, cyc_berr ? " BERR" : "");
                if (n_cyc < 4) begin
                    boot_adr[n_cyc] <= cyc_adr;
                    boot_fc[n_cyc]  <= cyc_fc;
                    boot_dat[n_cyc] <= cyc_dat;
                end else if (!first_fetch_seen && cyc_rd && cyc_fc == 3'b110) begin
                    first_fetch      <= cyc_adr;
                    first_fetch_seen <= 1'b1;
                end
                n_cyc <= n_cyc + 1;
                if (cyc_berr) n_berr <= n_berr + 1;
                if (cyc_fc == 3'b111) n_iack <= n_iack + 1;
                if (cyc_rd && cyc_fc[1:0] == 2'b10) begin
                    if (cyc_adr[23:16] != 8'h00) begin
                        n_fetch_outside <= n_fetch_outside + 1;
                    end else if (!fetched[cyc_adr[15:1]]) begin
                        fetched[cyc_adr[15:1]] = 1'b1;
                        n_fetch_distinct <= n_fetch_distinct + 1;
                    end
                end
                if (!cyc_rd && cyc_fc[1:0] == 2'b01) begin
                    if (cyc_adr < 24'h010000) n_rom_wr_attempts <= n_rom_wr_attempts + 1;
                    if (cyc_adr[23:16] == 8'h10 && !cyc_berr) n_ram_wr <= n_ram_wr + 1;
                    if (cyc_adr == 24'hF00004) begin
                        n_gpio_wr <= n_gpio_wr + 1;
                        if (!cyc_uds && cyc_lds) n_gpio_byte_lane <= n_gpio_byte_lane + 1;
                    end
                end
            end
        end
    end

    always @(posedge clk) begin
        if (rst_n && con_valid) begin
            console = {console, $sformatf("%c", con_byte)};
            n_con   = n_con + 1;
        end
    end

    always @(posedge clk) begin
        if (rst_n) begin
            cycles <= cycles + 1;
            if (cycles >= max_cycles) fail("cycle budget exhausted");
            if (halted) fail("CPU halted (double bus fault)");
            if (result_valid && result != RESULT_PASS)
                fail($sformatf("program reported failure code $%h", result));
        end
    end

    //-------------------------------------------------------------------------------
    // Checks, made when the program has written its pass code
    //-------------------------------------------------------------------------------
    function automatic logic [7:0] ram_byte(input int offset);
        logic [15:0] w;
        w = dut.r_ram[offset >> 1];
        return offset[0] ? w[7:0] : w[15:8];
    endfunction

    task automatic check_common();
        logic [31:0] ssp, pc;
        int          i;
        for (i = 0; i < 4; i = i + 1) begin
            if (boot_adr[i] !== 24'(2 * i)) fail($sformatf("reset vector read %0d at $%h, not $%h", i, boot_adr[i], 2 * i));
            if (boot_fc[i]  !== 3'b110)     fail($sformatf("reset vector read %0d with FC=%b, not supervisor program", i, boot_fc[i]));
            if (boot_dat[i] !== dut.r_rom[i]) fail($sformatf("reset vector read %0d returned $%h, ROM holds $%h", i, boot_dat[i], dut.r_rom[i]));
        end
        ssp = {dut.r_rom[0], dut.r_rom[1]};
        pc  = {dut.r_rom[2], dut.r_rom[3]};
        if (ssp != 32'h00110000) fail($sformatf("reset SSP is $%h", ssp));
        if (!first_fetch_seen || first_fetch != pc[23:0])
            fail($sformatf("first fetch at $%h, reset PC is $%h", first_fetch, pc));
        if (!fetched[stop_pc[15:1]]) fail($sformatf("the program never reached its STOP at $%h", stop_pc));
        if (n_fetch_outside != 0) fail($sformatf("%0d program fetches outside the ROM", n_fetch_outside));
        if (n_fetch_distinct < 40) fail($sformatf("only %0d distinct fetch addresses", n_fetch_distinct));
        if (console != expected) fail($sformatf("console text differs: got \"%s\"", console));
        if (gpio_out != 16'h0000 && test_name == "primes") fail("GPIO written by a program that should not");
    endtask

    task automatic check_smoke();
        if (dut.r_ram[0] !== 16'h0123 || dut.r_ram[1] !== 16'h4567 || dut.r_ram[2] !== 16'h89AB ||
            dut.r_ram[3] !== 16'hCDEF || dut.r_ram[4] !== 16'hFEDC || dut.r_ram[5] !== 16'hBA98 ||
            dut.r_ram[6] !== 16'h7654 || dut.r_ram[7] !== 16'h3210)
            fail("RAM copy of the ROM table is wrong");
        if (dut.r_ram[16] !== 16'hFFFC) fail($sformatf("RAM checksum is $%h", dut.r_ram[16]));
        if (dut.r_ram[24] !== 16'd2) fail($sformatf("the program counted %0d bus errors, expected 2", dut.r_ram[24]));
        if (dut.r_ram[25] < 16'd3) fail($sformatf("the program counted %0d timer interrupts", dut.r_ram[25]));
        if (gpio_out !== 16'hA55A) fail($sformatf("GPIO output is $%h, expected $A55A", gpio_out));
        if (n_gpio_wr != 2 || n_gpio_byte_lane != 1) fail($sformatf("GPIO writes: %0d (byte lane: %0d)", n_gpio_wr, n_gpio_byte_lane));
        if (n_berr != 2) fail($sformatf("%0d /BERR cycles at the bus, expected 2", n_berr));
        if (n_rom_wr_attempts < 1) fail("the ROM write was never attempted");
        if (n_iack < 3) fail($sformatf("%0d interrupt-acknowledge cycles, expected at least 3", n_iack));
        if (n_ram_wr < 8 + 1 + 2) fail($sformatf("only %0d RAM write cycles", n_ram_wr));
    endtask

    task automatic check_primes();
        int i, j;
        logic composite [0:100];
        for (i = 0; i <= 100; i = i + 1) composite[i] = 1'b0;
        for (i = 2; i * i <= 100; i = i + 1)
            if (!composite[i]) for (j = i * i; j <= 100; j = j + i) composite[j] = 1'b1;
        for (i = 0; i <= 100; i = i + 1)
            if (ram_byte(32'h100 + i) !== {7'd0, composite[i]})
                fail($sformatf("sieve byte %0d is $%h, expected %0d", i, ram_byte(32'h100 + i), composite[i]));
        if (n_berr != 0) fail($sformatf("%0d /BERR cycles", n_berr));
        if (n_iack != 0) fail($sformatf("%0d interrupt-acknowledge cycles", n_iack));
    endtask

    // The pass code is written just before the final STOP; give the CPU a few hundred
    // states to fetch it, then run the checks.
    int settle;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) settle <= 0;
        else if (result_valid && result == RESULT_PASS) settle <= settle + 1;
    end

    always @(posedge clk) begin
        if (rst_n && result_valid && result == RESULT_PASS && (fetched[stop_pc[15:1]] || settle >= 400)) begin
            #1;
            check_common();
            if (test_name == "primes") check_primes(); else check_smoke();
            $display("[PASS] %s (%0d bus states = %0d CPU clocks, %0d bus cycles, %0d console bytes)",
                     test_name, cycles, cycles / 2, n_cyc, n_con);
            $finish;
        end
    end

    //-------------------------------------------------------------------------------
    // Setup
    //-------------------------------------------------------------------------------
    initial begin
        int i;
        if (!$value$plusargs("ROM=%s", rom_file)) $fatal(1, "no +ROM=<file> given");
        if (!$value$plusargs("NAME=%s", test_name)) test_name = "smoke";
        if (!$value$plusargs("MAX_CYCLES=%d", max_cycles)) max_cycles = 5000000;
        verbose = $test$plusargs("VERBOSE");
        if (!$value$plusargs("EXPECT=%s", expect_file)) $fatal(1, "no +EXPECT=<file> given");
        expected = read_text(expect_file);
        console  = "";
        cycles   = 0;
        for (i = 0; i < 32768; i = i + 1) begin
            dut.r_rom[i] = 16'h4AFC;                            // ILLEGAL: a runaway program traps
            dut.r_ram[i] = 16'h0000;
            fetched[i]   = 1'b0;
        end
        $readmemh(rom_file, dut.r_rom);
        stop_found = 1'b0;
        stop_pc    = 24'd0;
        for (i = 0; i < 32767; i = i + 1)
            if (dut.r_rom[i] == 16'h4E72 && dut.r_rom[i + 1] == 16'h2700) begin
                stop_pc    = 24'(2 * i);
                stop_found = 1'b1;
            end
        if (!stop_found) $fatal(1, "no STOP #$2700 in the ROM image");
        irq_n   = 1'b1;
        gpio_in = GPIO_PINS;
        rst_n   = 1'b0;
        repeat (8) @(posedge clk);
        rst_n   = 1'b1;
    end
endmodule : mot_68000_system_tb
`default_nettype wire
