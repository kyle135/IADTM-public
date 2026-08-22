`default_nettype none
`timescale 1ns/1ps
//-----------------------------------------------------------------------------
// simple_dual_port_memory_tb - directed self-checking TB.
// DUT1 (u_dut):        SYNC_READ=1, RESET_RDAT=0 — registered read, no reset.
// DUT2 (u_dut_comb):   SYNC_READ=0                — combinational read.
// DUT3 (u_dut_rst):    SYNC_READ=1, RESET_RDAT=1 — registered read with sync reset.
// DUT4 (u_dut_init):   SYNC_READ=1, MEM_INIT_FILE — preloaded via $readmemh.
// Clock: 100 MHz (10 ns period). Drive signals at negedge to avoid races.
//
// Tests:
//   T1: Write 8 entries; read each back (SYNC_READ=1).
//   T2: Overwrite 3 entries and verify new values (SYNC_READ=1).
//   T3: Read-enable=0 holds output (SYNC_READ=1).
//   T4: Single write-then-read at a different address (SYNC_READ=1).
//   T5: Write then read combinationally (SYNC_READ=0).
//   T6: SYNC_READ=0 address change reflected immediately.
//   T7: Byte-enable write merges only the strobed lanes (i_wstrb < all-ones).
//   T8: RESET_RDAT=1, i_rst_n=0 clears o_rdat to zero synchronously.
//   T9: MEM_INIT_FILE preloads memory contents at elaboration.
//-----------------------------------------------------------------------------
module simple_dual_port_memory_tb;

    localparam integer D  = 32;
    localparam integer N  = 1024;
    localparam integer AW = 10;   // $clog2(1024) = 10
    localparam integer B  = (D + 7) / 8;

    reg             clk     = 1'b0;
    reg             rst_n    = 1'b1;
    reg  [AW-1:0]   i_wadr  = {AW{1'b0}};
    reg             i_wena  = 1'b0;
    reg  [B-1:0]    i_wstrb = {B{1'b1}};
    reg  [D-1:0]    i_wdat  = {D{1'b0}};
    reg  [AW-1:0]   i_radr  = {AW{1'b0}};
    reg             i_rena  = 1'b0;
    wire [D-1:0]    o_rdat;

    // ---- DUT 2: SYNC_READ=0 (combinational read) ----
    reg  [AW-1:0]   i_wadr_c  = {AW{1'b0}};
    reg             i_wena_c  = 1'b0;
    reg  [B-1:0]    i_wstrb_c = {B{1'b1}};
    reg  [D-1:0]    i_wdat_c  = {D{1'b0}};
    reg  [AW-1:0]   i_radr_c  = {AW{1'b0}};
    wire [D-1:0]    o_rdat_c;

    // ---- DUT 3: RESET_RDAT=1 (registered read with sync reset) ----
    reg             rst_n_r    = 1'b1;
    reg  [AW-1:0]   i_wadr_r  = {AW{1'b0}};
    reg             i_wena_r  = 1'b0;
    reg  [B-1:0]    i_wstrb_r = {B{1'b1}};
    reg  [D-1:0]    i_wdat_r  = {D{1'b0}};
    reg  [AW-1:0]   i_radr_r  = {AW{1'b0}};
    reg             i_rena_r  = 1'b0;
    wire [D-1:0]    o_rdat_r;

    // ---- DUT 4: MEM_INIT_FILE preloaded ----
    reg  [AW-1:0]   i_radr_i  = {AW{1'b0}};
    reg             i_rena_i  = 1'b0;
    wire [D-1:0]    o_rdat_i;

    simple_dual_port_memory #(
        .D(D), .N(N), .REGISTERED(0)
    ) u_dut_comb (
        .i_clk   ( clk      ),
        .i_rst_n  ( 1'b1     ),     // unused (SYNC_READ=0 ignores it)
        .i_wadr  ( i_wadr_c ),
        .i_wena  ( i_wena_c ),
        .i_wstrb ( i_wstrb_c),
        .i_wdat  ( i_wdat_c ),
        .i_radr  ( i_radr_c ),
        .i_rena  ( 1'b0     ),
        .o_rdat  ( o_rdat_c )
    );

    simple_dual_port_memory #(
        .D(D), .N(N), .REGISTERED(1)
    ) u_dut (
        .i_clk   ( clk    ),
        .i_rst_n  ( 1'b1   ),       // unused (RESET_RDAT=0 default)
        .i_wadr  ( i_wadr ),
        .i_wena  ( i_wena ),
        .i_wstrb ( i_wstrb),
        .i_wdat  ( i_wdat ),
        .i_radr  ( i_radr ),
        .i_rena  ( i_rena ),
        .o_rdat  ( o_rdat )
    );

    simple_dual_port_memory #(
        .D(D), .N(N), .REGISTERED(1), .RESET_RDAT(1)
    ) u_dut_rst (
        .i_clk   ( clk      ),
        .i_rst_n  ( rst_n_r   ),
        .i_wadr  ( i_wadr_r ),
        .i_wena  ( i_wena_r ),
        .i_wstrb ( i_wstrb_r),
        .i_wdat  ( i_wdat_r ),
        .i_radr  ( i_radr_r ),
        .i_rena  ( i_rena_r ),
        .o_rdat  ( o_rdat_r )
    );

    simple_dual_port_memory #(
        .D(D), .N(N), .REGISTERED(1),
        .MEM_INIT_FILE("hvl/simple_dual_port_memory_init.hex")
    ) u_dut_init (
        .i_clk   ( clk      ),
        .i_rst_n  ( 1'b1     ),
        .i_wadr  ( {AW{1'b0}}),
        .i_wena  ( 1'b0     ),     // no writes — read-only verification of init
        .i_wstrb ( {B{1'b0}}),
        .i_wdat  ( {D{1'b0}}),
        .i_radr  ( i_radr_i ),
        .i_rena  ( i_rena_i ),
        .o_rdat  ( o_rdat_i )
    );

    integer pass_count = 0;
    integer fail_count = 0;

    initial forever #5 clk = ~clk;

    initial begin
        repeat(500) @(posedge clk);
        $display("[TIMEOUT] @%0t", $realtime);
        $finish;
    end

    task check_eq;
        input [63:0] tnum;
        input [D-1:0] got;
        input [D-1:0] exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] T%0d: got=0x%08h  exp=0x%08h", tnum, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] T%0d: 0x%08h", tnum, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    // Drive at negedge so signals are stable well before the next posedge
    task drive_write;
        input [AW-1:0] addr;
        input [D-1:0]  data;
        input [B-1:0]  strb;
        begin
            @(negedge clk);
            i_wadr  = addr;
            i_wdat  = data;
            i_wstrb = strb;
            i_wena  = 1'b1;
            @(posedge clk);  // DUT captures on this posedge
        end
    endtask

    task drive_read;
        input [AW-1:0] addr;
        begin
            @(negedge clk);
            i_radr = addr;
            i_rena = 1'b1;
            @(posedge clk);  // DUT captures on this posedge, o_rdat NBA fires
            @(negedge clk);
            i_rena = 1'b0;
            @(posedge clk);  // o_rdat is now valid in active region
        end
    endtask

    integer j;
    integer addr_base;

    initial begin : STIMULUS
        // Allow some initial settling
        repeat(2) @(posedge clk);

        // --- T1: Write 8 entries, read back ---
        $display("--- T1: Write 8 entries and read back ---");
        addr_base = 'h010;
        for (j = 0; j < 8; j = j + 1) begin
            drive_write(addr_base + j, 32'hA000_0000 | j, {B{1'b1}});
        end
        @(negedge clk);
        i_wena = 1'b0;
        for (j = 0; j < 8; j = j + 1) begin
            drive_read(addr_base + j);
            check_eq(1, o_rdat, 32'hA000_0000 | j);
        end

        // --- T2: Overwrite 3 entries ---
        $display("--- T2: Overwrite 3 entries ---");
        for (j = 0; j < 3; j = j + 1) begin
            drive_write(addr_base + j, 32'hB000_0000 | (j * 3), {B{1'b1}});
        end
        @(negedge clk);
        i_wena = 1'b0;
        for (j = 0; j < 3; j = j + 1) begin
            drive_read(addr_base + j);
            check_eq(2, o_rdat, 32'hB000_0000 | (j * 3));
        end

        // --- T3: Read-enable=0: output holds ---
        $display("--- T3: rena=0 holds output ---");
        @(negedge clk);
        i_radr = addr_base + 5;
        i_rena = 1'b0;
        @(posedge clk);
        @(posedge clk);
        check_eq(3, o_rdat, 32'hB000_0006);

        // --- T4: Single write-then-read ---
        $display("--- T4: Write address 0x100, read back ---");
        drive_write(10'h100, 32'hDEAD_BEEF, {B{1'b1}});
        @(negedge clk);
        i_wena = 1'b0;
        drive_read(10'h100);
        check_eq(4, o_rdat, 32'hDEAD_BEEF);

        // --- T5: SYNC_READ=0 — combinational read ---
        $display("--- T5: SYNC_READ=0 combinational read ---");
        @(negedge clk);
        i_wadr_c  = 10'h200;
        i_wdat_c  = 32'hBEEF_CAFE;
        i_wstrb_c = {B{1'b1}};
        i_wena_c  = 1'b1;
        i_radr_c  = 10'h200;
        @(posedge clk);
        @(negedge clk);
        i_wena_c = 1'b0;
        check_eq(5, o_rdat_c, 32'hBEEF_CAFE);

        // --- T6: SYNC_READ=0 — address switch is reflected immediately ---
        $display("--- T6: SYNC_READ=0 address switch ---");
        @(negedge clk);
        i_wadr_c  = 10'h201;
        i_wdat_c  = 32'hDEAD_C0DE;
        i_wstrb_c = {B{1'b1}};
        i_wena_c  = 1'b1;
        @(posedge clk);
        @(negedge clk);
        i_wena_c = 1'b0;
        i_radr_c = 10'h200;
        #1;
        check_eq(6, o_rdat_c, 32'hBEEF_CAFE);
        i_radr_c = 10'h201;
        #1;
        check_eq(6, o_rdat_c, 32'hDEAD_C0DE);

        // --- T7: Byte-enable write merges only the strobed lanes ---
        $display("--- T7: Byte-enable strobe write ---");
        // Pre-load address with a known value
        drive_write(10'h300, 32'hAABB_CCDD, {B{1'b1}});
        @(negedge clk);
        i_wena = 1'b0;
        drive_read(10'h300);
        check_eq(7, o_rdat, 32'hAABB_CCDD);
        // Update only byte 0 (LSB) and byte 2 — leave bytes 1 and 3 intact
        drive_write(10'h300, 32'h0011_2233, 4'b0101);
        @(negedge clk);
        i_wena = 1'b0;
        drive_read(10'h300);
        // bytes:    3      2      1      0
        // before: AA     BB     CC     DD
        // strobe   0      1      0      1
        // wdata   00     11     22     33
        // expect: AA     11     CC     33
        check_eq(7, o_rdat, 32'hAA11_CC33);

        // --- T8: RESET_RDAT=1 — i_rst_n=0 clears o_rdat ---
        $display("--- T8: RESET_RDAT clears o_rdat ---");
        // Load a value through the reset-capable DUT
        @(negedge clk);
        rst_n_r    = 1'b1;
        i_wadr_r  = 10'h050;
        i_wdat_r  = 32'hCAFE_F00D;
        i_wstrb_r = {B{1'b1}};
        i_wena_r  = 1'b1;
        @(posedge clk);
        @(negedge clk);
        i_wena_r = 1'b0;
        i_radr_r = 10'h050;
        i_rena_r = 1'b1;
        @(posedge clk);
        @(negedge clk);
        i_rena_r = 1'b0;
        @(posedge clk);
        check_eq(8, o_rdat_r, 32'hCAFE_F00D);   // pre-reset: loaded value
        // Pulse reset low for one cycle
        @(negedge clk);
        rst_n_r = 1'b0;
        @(posedge clk);
        @(negedge clk);
        rst_n_r = 1'b1;
        @(posedge clk);
        check_eq(8, o_rdat_r, 32'h0000_0000);   // post-reset: zero

        // --- T9: MEM_INIT_FILE preloads memory ---
        $display("--- T9: MEM_INIT_FILE preload ---");
        // The init file (simple_dual_port_memory_init.hex) preloads
        // addresses 0..3 with 0x11111111, 0x22222222, 0x33333333, 0x44444444.
        for (j = 0; j < 4; j = j + 1) begin
            @(negedge clk);
            i_radr_i = j[AW-1:0];
            i_rena_i = 1'b1;
            @(posedge clk);
            @(negedge clk);
            i_rena_i = 1'b0;
            @(posedge clk);
            check_eq(9, o_rdat_i, 32'h11111111 * (j + 1));
        end

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : simple_dual_port_memory_tb
`default_nettype wire
