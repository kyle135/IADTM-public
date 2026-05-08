`default_nettype none
`timescale 1ns/1ps
//-----------------------------------------------------------------------------
// true_dual_port_memory_tb - directed self-checking TB.
// DUT1 (u_dut):      SYNC_READ=1 — registered read, 1-cycle rclk latency.
// DUT2 (u_dut_comb): SYNC_READ=0 — combinational read, no rclk latency.
// Both clocks run at 100 MHz (10 ns period) for deterministic timing.
//
// Tests:
//   T1: Write 8 entries on wclk; read them back on rclk (SYNC_READ=1).
//   T2: Overwrite 3 entries and verify (SYNC_READ=1).
//   T3: Read-enable=0 holds output (SYNC_READ=1).
//   T4: Single write-then-read (SYNC_READ=1).
//   T5: Write then read combinationally (SYNC_READ=0, no rclk needed).
//   T6: SYNC_READ=0 address change reflected immediately.
//-----------------------------------------------------------------------------
module true_dual_port_memory_tb;

    localparam integer D  = 32;
    localparam integer N  = 1024;
    localparam integer AW = 10;   // $clog2(1024) = 10

    reg             wclk  = 1'b0;
    reg             rclk  = 1'b0;
    reg  [AW-1:0]   i_wadr = {AW{1'b0}};
    reg             i_wena = 1'b0;
    reg  [D-1:0]    i_wdat = {D{1'b0}};
    reg  [AW-1:0]   i_radr = {AW{1'b0}};
    reg             i_rena = 1'b0;
    wire [D-1:0]    o_rdat;

    // ---- DUT 2: SYNC_READ=0 (combinational read, rclk / rena unused) ----
    reg  [AW-1:0]   i_wadr_c = {AW{1'b0}};
    reg             i_wena_c = 1'b0;
    reg  [D-1:0]    i_wdat_c = {D{1'b0}};
    reg  [AW-1:0]   i_radr_c = {AW{1'b0}};
    wire [D-1:0]    o_rdat_c;

    true_dual_port_memory #(
        .D(D), .N(N), .SYNC_READ(0)
    ) u_dut_comb (
        .i_wclk ( wclk    ),
        .i_wadr ( i_wadr_c),
        .i_wena ( i_wena_c),
        .i_wdat ( i_wdat_c),
        .i_rclk ( rclk    ),
        .i_radr ( i_radr_c),
        .i_rena ( 1'b0    ),
        .o_rdat ( o_rdat_c)
    );

    // ---- DUT 1: SYNC_READ=1 (registered read) ----
    true_dual_port_memory #(
        .D(D), .N(N), .SYNC_READ(1)
    ) u_dut (
        .i_wclk ( wclk   ),
        .i_wadr ( i_wadr ),
        .i_wena ( i_wena ),
        .i_wdat ( i_wdat ),
        .i_rclk ( rclk   ),
        .i_radr ( i_radr ),
        .i_rena ( i_rena ),
        .o_rdat ( o_rdat )
    );

    integer pass_count = 0;
    integer fail_count = 0;

    // Use same clock (wclk=rclk) to simplify timing analysis
    initial forever #5 wclk = ~wclk;
    initial forever #5 rclk = ~rclk;

    initial begin
        repeat(500) @(posedge wclk);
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

    task drive_write;
        input [AW-1:0] addr;
        input [D-1:0]  data;
        begin
            @(negedge wclk);
            i_wadr = addr;
            i_wdat = data;
            i_wena = 1'b1;
            @(posedge wclk);  // DUT writes on this wclk edge
        end
    endtask

    task drive_read;
        input [AW-1:0] addr;
        begin
            @(negedge rclk);
            i_radr = addr;
            i_rena = 1'b1;
            @(posedge rclk);  // DUT captures; o_rdat NBA fires
            @(negedge rclk);
            i_rena = 1'b0;
            @(posedge rclk);  // o_rdat now valid
        end
    endtask

    integer j;
    integer addr_base;

    initial begin : STIMULUS
        repeat(2) @(posedge wclk);

        // T1: Write 8 entries, read back
        $display("--- T1: Write 8 entries and read back ---");
        addr_base = 'h020;
        for (j = 0; j < 8; j = j + 1) begin
            drive_write(addr_base + j, 32'hA000_0000 | j);
        end
        @(negedge wclk);
        i_wena = 1'b0;
        for (j = 0; j < 8; j = j + 1) begin
            drive_read(addr_base + j);
            check_eq(1, o_rdat, 32'hA000_0000 | j);
        end

        // T2: Overwrite 3 entries
        $display("--- T2: Overwrite 3 entries ---");
        for (j = 0; j < 3; j = j + 1) begin
            drive_write(addr_base + j, 32'hC000_0000 | (j * 7));
        end
        @(negedge wclk);
        i_wena = 1'b0;
        for (j = 0; j < 3; j = j + 1) begin
            drive_read(addr_base + j);
            check_eq(2, o_rdat, 32'hC000_0000 | (j * 7));
        end

        // T3: Read-enable=0 holds output
        $display("--- T3: rena=0 holds output ---");
        @(negedge rclk);
        i_radr = addr_base + 5;
        i_rena = 1'b0;
        @(posedge rclk);
        @(posedge rclk);
        check_eq(3, o_rdat, 32'hC000_000E);  // last read value (j=2, j*7=14=0xE)

        // T4: Single write-then-read at new address
        $display("--- T4: Write 0x200, read back ---");
        drive_write(10'h200, 32'hDEAD_BEEF);
        @(negedge wclk);
        i_wena = 1'b0;
        drive_read(10'h200);
        check_eq(4, o_rdat, 32'hDEAD_BEEF);

        // T5: SYNC_READ=0 — output follows mem[] combinationally after write commits
        $display("--- T5: SYNC_READ=0 combinational read ---");
        @(negedge wclk);
        i_wadr_c = 10'h300;
        i_wdat_c = 32'hFACE_CAFE;
        i_wena_c = 1'b1;
        i_radr_c = 10'h300;      // read address already pointing at write target
        @(posedge wclk);          // write commits (NBA update of mem[])
        @(negedge wclk);
        i_wena_c = 1'b0;
        check_eq(5, o_rdat_c, 32'hFACE_CAFE);

        // T6: SYNC_READ=0 — switching read address is reflected immediately
        $display("--- T6: SYNC_READ=0 address switch ---");
        @(negedge wclk);
        i_wadr_c = 10'h301;
        i_wdat_c = 32'h1234_5678;
        i_wena_c = 1'b1;
        @(posedge wclk);
        @(negedge wclk);
        i_wena_c = 1'b0;
        i_radr_c = 10'h300;   // still points at T5 word
        #1;
        check_eq(6, o_rdat_c, 32'hFACE_CAFE);  // T5 word unchanged
        i_radr_c = 10'h301;   // switch to T6 word
        #1;
        check_eq(6, o_rdat_c, 32'h1234_5678);  // immediate update

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : true_dual_port_memory_tb
`default_nettype wire
