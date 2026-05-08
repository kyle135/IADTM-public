`default_nettype none
`timescale 1ns/1ps
//-----------------------------------------------------------------------------
// simple_dual_port_memory_tb - directed self-checking TB.
// DUT1 (u_dut):      SYNC_READ=1 — registered read, 1-cycle latency.
// DUT2 (u_dut_comb): SYNC_READ=0 — combinational read, no latency.
// Clock: 100 MHz (10 ns period). Drive signals at negedge to avoid races.
//
// Tests:
//   T1: Write 8 entries; read each back (SYNC_READ=1).
//   T2: Overwrite 3 entries and verify new values (SYNC_READ=1).
//   T3: Read-enable=0 holds output (SYNC_READ=1).
//   T4: Single write-then-read at a different address (SYNC_READ=1).
//   T5: Write then read combinationally (SYNC_READ=0, no clock edge needed).
//   T6: SYNC_READ=0 address change reflected immediately.
//-----------------------------------------------------------------------------
module simple_dual_port_memory_tb;

    localparam integer D  = 32;
    localparam integer N  = 1024;
    localparam integer AW = 10;   // $clog2(1024) = 10

    reg             clk   = 1'b0;
    reg  [AW-1:0]   i_wadr = {AW{1'b0}};
    reg             i_wena = 1'b0;
    reg  [D-1:0]    i_wdat = {D{1'b0}};
    reg  [AW-1:0]   i_radr = {AW{1'b0}};
    reg             i_rena = 1'b0;
    wire [D-1:0]    o_rdat;

    // ---- DUT 2: SYNC_READ=0 (combinational read, rena unused) ----
    reg  [AW-1:0]   i_wadr_c = {AW{1'b0}};
    reg             i_wena_c = 1'b0;
    reg  [D-1:0]    i_wdat_c = {D{1'b0}};
    reg  [AW-1:0]   i_radr_c = {AW{1'b0}};
    wire [D-1:0]    o_rdat_c;

    simple_dual_port_memory #(
        .D(D), .N(N), .SYNC_READ(0)
    ) u_dut_comb (
        .i_clk  ( clk     ),
        .i_wadr ( i_wadr_c),
        .i_wena ( i_wena_c),
        .i_wdat ( i_wdat_c),
        .i_radr ( i_radr_c),
        .i_rena ( 1'b0    ),
        .o_rdat ( o_rdat_c)
    );

    // ---- DUT 1: SYNC_READ=1 (registered read) ----
    simple_dual_port_memory #(
        .D(D), .N(N), .SYNC_READ(1)
    ) u_dut (
        .i_clk  ( clk    ),
        .i_wadr ( i_wadr ),
        .i_wena ( i_wena ),
        .i_wdat ( i_wdat ),
        .i_radr ( i_radr ),
        .i_rena ( i_rena ),
        .o_rdat ( o_rdat )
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
        begin
            @(negedge clk);
            i_wadr = addr;
            i_wdat = data;
            i_wena = 1'b1;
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
            drive_write(addr_base + j, 32'hA000_0000 | j);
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
            drive_write(addr_base + j, 32'hB000_0000 | (j * 3));
        end
        @(negedge clk);
        i_wena = 1'b0;
        for (j = 0; j < 3; j = j + 1) begin
            drive_read(addr_base + j);
            check_eq(2, o_rdat, 32'hB000_0000 | (j * 3));
        end

        // --- T3: Read-enable=0: output holds ---
        $display("--- T3: rena=0 holds output ---");
        // Last read was at addr+2, o_rdat should be 0xB0000006
        @(negedge clk);
        i_radr = addr_base + 5;  // different address
        i_rena = 1'b0;           // rena=0: DUT should not update output
        @(posedge clk);
        @(posedge clk);
        check_eq(3, o_rdat, 32'hB000_0006);  // still last read value

        // --- T4: Single write-then-read ---
        $display("--- T4: Write address 0x100, read back ---");
        drive_write(10'h100, 32'hDEAD_BEEF);
        @(negedge clk);
        i_wena = 1'b0;
        drive_read(10'h100);
        check_eq(4, o_rdat, 32'hDEAD_BEEF);

        // --- T5: SYNC_READ=0 — combinational read, valid the negedge after write commit ---
        $display("--- T5: SYNC_READ=0 combinational read ---");
        @(negedge clk);
        i_wadr_c = 10'h200;
        i_wdat_c = 32'hBEEF_CAFE;
        i_wena_c = 1'b1;
        i_radr_c = 10'h200;     // point read at the write target
        @(posedge clk);          // mem[] updated (NBA)
        @(negedge clk);
        i_wena_c = 1'b0;
        check_eq(5, o_rdat_c, 32'hBEEF_CAFE);

        // --- T6: SYNC_READ=0 — address switch is reflected immediately ---
        $display("--- T6: SYNC_READ=0 address switch ---");
        @(negedge clk);
        i_wadr_c = 10'h201;
        i_wdat_c = 32'hDEAD_C0DE;
        i_wena_c = 1'b1;
        @(posedge clk);
        @(negedge clk);
        i_wena_c = 1'b0;
        i_radr_c = 10'h200;   // T5 word
        #1;
        check_eq(6, o_rdat_c, 32'hBEEF_CAFE);   // unchanged
        i_radr_c = 10'h201;   // switch to T6 word
        #1;
        check_eq(6, o_rdat_c, 32'hDEAD_C0DE);   // immediate update

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : simple_dual_port_memory_tb
`default_nettype wire
