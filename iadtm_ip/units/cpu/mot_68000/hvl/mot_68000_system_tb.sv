`timescale 1ns/1ps
`default_nettype none
// Gate 12 system bring-up bench: runs a real (not self-checking-harness) 68000 program
// on a realistic ROM/RAM/peripheral memory map, exercising reset-vector boot
// (SSP/PC loaded from vectors 0/1, Gate 8), a read-only ROM region, writable RAM, and a
// memory-mapped UART, as opposed to hvl/mot_68000_program_tb.sv's TRAP #0/#1 directed-test
// convention. See sw/system/monitor.s and README.md's Gate 12 section.
//
// Memory map:
//   $000000-$00FFFF  ROM (64 KB, read-only; vector table + monitor code, +ROM_TOP moves it)
//   $010000-$01FFFF  RAM (64 KB, read/write; +RAM_TOP moves the end)
//   $F00000          UART status  (R, bit0 = TX ready; always 1, no modeled backpressure)
//   $F00002          UART tx data (W; low byte transmitted -- printed to the sim console)
//   anything else    unmapped: answers /BERR
// A write to ROM, or any access above +RAM_TOP, is a bring-up bug: it answers /BERR, and
// an unexpected /BERR fails the run (the monitor itself makes none).
//
// Pass/fail: the bench captures every byte written to the UART tx register into a
// string. When the monitor writes ETX ($03), the bench compares the captured text
// (not including the ETX) against the expected banner and reports PASS or FAIL.
//
// Plusargs:
//   +HEX=<file>        program image (required; sw/mkhex.py's $readmemh format)
//   +MAX_CYCLES=<n>    bus-state budget (default 200000)
//   +CLK_HALF=<ns>     half-period of i_clk (default 5, i.e. 10 ns)
//   +WAITS=<n>         /DTACK wait clocks on every mapped cycle (default 0)
//   +ROM_TOP=<hex>     end of the read-only window (default 10000)
//   +RAM_TOP=<hex>     end of mapped memory (default 20000)
module mot_68000_system_tb;
    string                 EXPECTED_BANNER = "IADTM MOT_68000 Gate 12 bring-up OK";
    localparam logic [7:0] ETX = 8'h03;

    logic        clk;
    logic        rst_n;
    logic        dtack_n;
    logic [ 2:0] ipl_n;
    logic        berr_n;
    logic        br_n;
    logic        bgack_n;
    logic        vpa_n;
    logic        as_n;
    logic        rd_wr_n;
    logic        uds_n;
    logic        lds_n;
    logic [23:1] adr;
    tri   [15:0] dat;
    logic [ 2:0] fc;
    logic        bg_n;
    logic        e;
    logic        vma_n;
    tri1         halt_n;                        // /HALT pull-up
    logic        cpu_clk;
    logic        bus_oe_n;
    logic        rst_out_n;

    localparam int MEM_WORDS = 131072;          // 256 KB, enough for 128 KB of ROM+RAM
    logic [15:0] mem [0:MEM_WORDS-1];

    string       hex_file;
    int          max_cycles;
    int          waits;
    int          cycles;
    logic        r_as_prev;
    logic        w_mapped;
    logic        w_rom;
    logic [23:0] w_badr;
    logic [23:0] rom_top;
    logic [23:0] ram_top;
    logic        w_io;
    logic [15:0] w_io_rdat;
    int          as_states;
    string       captured;
    logic        done;
    logic [ 7:0] w_byte;
    logic        w_strobe;
    logic        r_strobe_prev;

    assign br_n    = 1'b1;                      // No other bus master in this bench
    assign bgack_n = 1'b1;
    assign vpa_n   = 1'b1;                      // No M6800 peripherals modeled
    assign ipl_n   = 3'b111;                    // No interrupts in this bench

    assign w_badr   = {adr, 1'b0};
    assign w_mapped = ({1'b0, w_badr} < ram_top);
    assign w_rom    = (w_badr < rom_top);
    assign w_io     = (w_badr[23:4] == 20'hF0000);
    assign berr_n   = !(!as_n && (!w_mapped && !w_io || (w_rom && !rd_wr_n)));
    assign dtack_n  = !(!as_n && berr_n && (as_states >= 2 + 2*waits));
    assign w_io_rdat = 16'h0001;                 // UART status: TX always ready
    assign dat = (!as_n && rd_wr_n)
               ? (w_io ? w_io_rdat : (w_mapped ? mem[adr[16:1]] : 16'hzzzz)) : 16'hzzzz;

    mot_68000 dut (
        .i_clk      ( clk      ), .i_rst_n    ( rst_n    ),
        .o_as_n     ( as_n     ), .o_rd_wr_n  ( rd_wr_n  ),
        .o_uds_n    ( uds_n    ), .o_lds_n    ( lds_n    ),
        .i_dtack_n  ( dtack_n  ), .o_adr      ( adr      ), .t_dat ( dat ),
        .o_fc       ( fc       ), .i_ipl_n    ( ipl_n    ),
        .i_berr_n   ( berr_n   ), .t_halt_n   ( halt_n   ),
        .i_br_n     ( br_n     ), .o_bg_n     ( bg_n     ), .i_bgack_n ( bgack_n ),
        .o_e        ( e        ), .o_vma_n    ( vma_n    ), .i_vpa_n   ( vpa_n   ),
        .o_clk      ( cpu_clk  ), .o_bus_oe_n ( bus_oe_n ), .o_rst_n   ( rst_out_n )
    );

    always_ff @(posedge clk) begin
        if (!as_n && !rd_wr_n && w_mapped && !w_rom) begin
            if (!uds_n) mem[adr[16:1]][15:8] <= dat[15:8];
            if (!lds_n) mem[adr[16:1]][ 7:0] <= dat[ 7:0];
        end
    end

    // UART tx register: a byte write prints and captures the character. TXDATA is at an
    // even byte address, so a byte write lands on /UDS (D15-D8), not /LDS. Captured once
    // per cycle, on the strobe's rising edge (it stays asserted for several clk periods).
    // w_byte is a plain reg: Icarus can't string-cast a tri-net bit-select directly.
    assign w_strobe = !as_n && !rd_wr_n && w_io && adr[3:1] == 3'd1 && (!uds_n || !lds_n);
    always @(posedge clk) begin
        w_byte = !uds_n ? dat[15:8] : dat[7:0];
        r_strobe_prev <= w_strobe;
        if (!done && w_strobe && !r_strobe_prev) begin
            if (w_byte == ETX) begin
                done <= 1'b1;
                $display();
                if (captured == EXPECTED_BANNER) begin
                    $display("[PASS] gate12_system (%0d bus states = %0d CPU clocks): %s",
                             cycles, cycles / 2, captured);
                    $finish;
                end else begin
                    $display("captured: %s", captured);
                    $display("expected: %s", EXPECTED_BANNER);
                    $fatal(1, "[FAIL] gate12_system: banner mismatch");
                end
            end else begin
                $write("%c", w_byte);
                captured = {captured, string'(w_byte)};
            end
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)    as_states <= 0;
        else if (as_n) as_states <= 0;
        else           as_states <= as_states + 1;
    end

    int clk_half;
    initial begin
        if (!$value$plusargs("CLK_HALF=%d", clk_half)) clk_half = 5;
        clk = 1'b0;
        forever #(clk_half) clk = ~clk;
    end

    task automatic finish_fail(input string why);
        $display("[FAIL] gate12_system: %s (after %0d bus states; PC=%h)",
                 why, cycles, dut.u_program_counter.o_pc);
        $fatal(1, "[FAIL] gate12_system");
    endtask

    always @(posedge clk) begin
        if (rst_n) begin
            cycles <= cycles + 1;
            if (cycles >= max_cycles) finish_fail("cycle budget exhausted");
            if (halt_n === 1'b0) finish_fail("CPU halted (double bus fault)");
        end
        r_as_prev <= !as_n;
        if (rst_n && !as_n && !r_as_prev && !berr_n) finish_fail("unexpected /BERR");
    end

    initial begin
        if (!$value$plusargs("HEX=%s", hex_file)) begin
            $fatal(1, "+HEX=<file> is required");
        end
        if (!$value$plusargs("MAX_CYCLES=%d", max_cycles)) max_cycles = 200000;
        if (!$value$plusargs("WAITS=%d", waits)) waits = 0;
        if (!$value$plusargs("ROM_TOP=%h", rom_top)) rom_top = 24'h010000;
        if (!$value$plusargs("RAM_TOP=%h", ram_top)) ram_top = 24'h020000;
        for (int i = 0; i < MEM_WORDS; i++) mem[i] = 16'h4AFC;  // ILLEGAL
        $readmemh(hex_file, mem);
        captured = "";
        done     = 1'b0;
        rst_n    = 1'b0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
    end
endmodule
`default_nettype wire
