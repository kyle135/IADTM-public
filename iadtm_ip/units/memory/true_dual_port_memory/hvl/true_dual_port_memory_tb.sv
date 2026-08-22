`default_nettype none
`timescale 1ns/1ps
//-----------------------------------------------------------------------------
// true_dual_port_memory_tb - directed self-checking TB for the symmetric
// true-dual-port memory. Every test exercises Port A and Port B together so
// the round-trips between the two ports are real, not single-port shadow plays.
//
// DUT1 (u_dut):      RESET_RDAT=0 — default, no read-port reset.
// DUT2 (u_dut_rst):  RESET_RDAT=1 — sync reset of o_ardat / o_brdat.
// DUT3 (u_dut_init): MEM_INIT_FILE preloaded from a hex file.
//
// Clocks: i_aclk = 100 MHz, i_bclk = ~71 MHz (different periods so the read on
// one port and write on the other don't share an edge by construction).
//
// Tests:
//   T1: A writes 8 entries; B reads each back; verify (READ_FIRST).
//   T2: B writes 3 entries; A reads them back; verify Port B can also write.
//   T3: i_aena=0 holds o_ardat across multiple i_aclk edges.
//   T4: i_bena=0 holds o_brdat across multiple i_bclk edges.
//   T5: A read with i_awena=1 same cycle => o_ardat == OLD mem (READ_FIRST proof).
//   T6: Byte-strobe write on Port A — only strobed lanes update.
//   T7: Byte-strobe write on Port B — only strobed lanes update (symmetry).
//   T8: RESET_RDAT=1 — pulse i_arst_n=0, i_brst_n=0 and verify o_*rdat → 0.
//   T9: MEM_INIT_FILE — read addresses 0..3 on both ports, verify preload.
//-----------------------------------------------------------------------------
module true_dual_port_memory_tb;

    localparam integer D  = 32;
    localparam integer N  = 1024;
    localparam integer AW = 10;
    localparam integer B  = (D + 7) / 8;

    // ---- DUT 1: RESET_RDAT=0 (default), no reset on read registers ----
    reg              aclk = 1'b0;
    reg              bclk = 1'b0;
    reg              arst_n = 1'b1;
    reg              brst_n = 1'b1;

    reg  [AW-1:0]    i_aadr  = {AW{1'b0}};
    reg              i_aena  = 1'b0;
    reg              i_awena = 1'b0;
    reg  [B-1:0]     i_awstrb = {B{1'b1}};
    reg  [D-1:0]     i_awdat = {D{1'b0}};
    wire [D-1:0]     o_ardat;

    reg  [AW-1:0]    i_badr  = {AW{1'b0}};
    reg              i_bena  = 1'b0;
    reg              i_bwena = 1'b0;
    reg  [B-1:0]     i_bwstrb = {B{1'b1}};
    reg  [D-1:0]     i_bwdat = {D{1'b0}};
    wire [D-1:0]     o_brdat;

    // ---- DUT 2: RESET_RDAT=1 ----
    reg              arst_n_r = 1'b1;
    reg              brst_n_r = 1'b1;
    reg  [AW-1:0]    i_aadr_r  = {AW{1'b0}};
    reg              i_aena_r  = 1'b0;
    reg              i_awena_r = 1'b0;
    reg  [B-1:0]     i_awstrb_r = {B{1'b1}};
    reg  [D-1:0]     i_awdat_r = {D{1'b0}};
    wire [D-1:0]     o_ardat_r;
    reg  [AW-1:0]    i_badr_r  = {AW{1'b0}};
    reg              i_bena_r  = 1'b0;
    wire [D-1:0]     o_brdat_r;

    // ---- DUT 3: MEM_INIT_FILE ----
    reg  [AW-1:0]    i_aadr_i = {AW{1'b0}};
    reg              i_aena_i = 1'b0;
    wire [D-1:0]     o_ardat_i;
    reg  [AW-1:0]    i_badr_i = {AW{1'b0}};
    reg              i_bena_i = 1'b0;
    wire [D-1:0]     o_brdat_i;

    true_dual_port_memory #(
        .D(D), .N(N)
    ) u_dut (
        .i_aclk   ( aclk     ),
        .i_arst_n  ( 1'b1     ),
        .i_aadr   ( i_aadr   ),
        .i_aena   ( i_aena   ),
        .i_awena  ( i_awena  ),
        .i_awstrb ( i_awstrb ),
        .i_awdat  ( i_awdat  ),
        .o_ardat  ( o_ardat  ),
        .i_bclk   ( bclk     ),
        .i_brst_n  ( 1'b1     ),
        .i_badr   ( i_badr   ),
        .i_bena   ( i_bena   ),
        .i_bwena  ( i_bwena  ),
        .i_bwstrb ( i_bwstrb ),
        .i_bwdat  ( i_bwdat  ),
        .o_brdat  ( o_brdat  )
    );

    true_dual_port_memory #(
        .D(D), .N(N), .RESET_RDAT(1)
    ) u_dut_rst (
        .i_aclk   ( aclk      ),
        .i_arst_n  ( arst_n_r   ),
        .i_aadr   ( i_aadr_r  ),
        .i_aena   ( i_aena_r  ),
        .i_awena  ( i_awena_r ),
        .i_awstrb ( i_awstrb_r),
        .i_awdat  ( i_awdat_r ),
        .o_ardat  ( o_ardat_r ),
        .i_bclk   ( bclk      ),
        .i_brst_n  ( brst_n_r   ),
        .i_badr   ( i_badr_r  ),
        .i_bena   ( i_bena_r  ),
        .i_bwena  ( 1'b0      ),
        .i_bwstrb ( {B{1'b0}} ),
        .i_bwdat  ( {D{1'b0}} ),
        .o_brdat  ( o_brdat_r )
    );

    true_dual_port_memory #(
        .D(D), .N(N),
        .MEM_INIT_FILE("hvl/true_dual_port_memory_init.hex")
    ) u_dut_init (
        .i_aclk   ( aclk      ),
        .i_arst_n  ( 1'b1      ),
        .i_aadr   ( i_aadr_i  ),
        .i_aena   ( i_aena_i  ),
        .i_awena  ( 1'b0      ),
        .i_awstrb ( {B{1'b0}} ),
        .i_awdat  ( {D{1'b0}} ),
        .o_ardat  ( o_ardat_i ),
        .i_bclk   ( bclk      ),
        .i_brst_n  ( 1'b1      ),
        .i_badr   ( i_badr_i  ),
        .i_bena   ( i_bena_i  ),
        .i_bwena  ( 1'b0      ),
        .i_bwstrb ( {B{1'b0}} ),
        .i_bwdat  ( {D{1'b0}} ),
        .o_brdat  ( o_brdat_i )
    );

    integer pass_count = 0;
    integer fail_count = 0;

    initial forever #5  aclk = ~aclk;    // 100 MHz
    initial forever #7  bclk = ~bclk;    //  ~71 MHz

    initial begin
        repeat(1000) @(posedge aclk);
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

    // Drive a port-A write: i_aena=1, i_awena=1 for one i_aclk edge.
    task a_write;
        input [AW-1:0] addr;
        input [D-1:0]  data;
        input [B-1:0]  strb;
        begin
            @(negedge aclk);
            i_aadr   = addr;
            i_awdat  = data;
            i_awstrb = strb;
            i_aena   = 1'b1;
            i_awena  = 1'b1;
            @(posedge aclk);
            @(negedge aclk);
            i_aena   = 1'b0;
            i_awena  = 1'b0;
        end
    endtask

    // Drive a port-B read: i_bena=1 for one i_bclk edge; sample o_brdat on the
    // following negedge.
    task b_read;
        input [AW-1:0] addr;
        output [D-1:0] data;
        begin
            @(negedge bclk);
            i_badr  = addr;
            i_bena  = 1'b1;
            @(posedge bclk);            // mem[addr] captured into o_brdat
            @(negedge bclk);
            i_bena  = 1'b0;
            data    = o_brdat;          // sample after NBA settles
        end
    endtask

    task b_write;
        input [AW-1:0] addr;
        input [D-1:0]  data;
        input [B-1:0]  strb;
        begin
            @(negedge bclk);
            i_badr   = addr;
            i_bwdat  = data;
            i_bwstrb = strb;
            i_bena   = 1'b1;
            i_bwena  = 1'b1;
            @(posedge bclk);
            @(negedge bclk);
            i_bena   = 1'b0;
            i_bwena  = 1'b0;
        end
    endtask

    task a_read;
        input [AW-1:0] addr;
        output [D-1:0] data;
        begin
            @(negedge aclk);
            i_aadr  = addr;
            i_aena  = 1'b1;
            @(posedge aclk);
            @(negedge aclk);
            i_aena  = 1'b0;
            data    = o_ardat;
        end
    endtask

    integer j;
    reg [D-1:0] tmp;

    initial begin : STIMULUS
        repeat(4) @(posedge aclk);

        // T1: A writes 8 entries; B reads each back
        $display("--- T1: Port A writes 8 entries, Port B reads back ---");
        for (j = 0; j < 8; j = j + 1)
            a_write('h100 + j, 32'hA000_0000 | j, {B{1'b1}});
        for (j = 0; j < 8; j = j + 1) begin
            b_read('h100 + j, tmp);
            check_eq(1, tmp, 32'hA000_0000 | j);
        end

        // T2: B writes 3 entries; A reads back
        $display("--- T2: Port B writes 3 entries, Port A reads back ---");
        for (j = 0; j < 3; j = j + 1)
            b_write('h200 + j, 32'hB000_0000 | (j*5), {B{1'b1}});
        for (j = 0; j < 3; j = j + 1) begin
            a_read('h200 + j, tmp);
            check_eq(2, tmp, 32'hB000_0000 | (j*5));
        end

        // T3: i_aena=0 holds o_ardat
        $display("--- T3: i_aena=0 holds o_ardat ---");
        a_read('h100, tmp);
        check_eq(3, o_ardat, 32'hA000_0000);
        @(negedge aclk);
        i_aadr = 'h101;          // different address
        i_aena = 1'b0;
        @(posedge aclk);
        @(posedge aclk);
        check_eq(3, o_ardat, 32'hA000_0000);  // still the T1 value

        // T4: i_bena=0 holds o_brdat
        $display("--- T4: i_bena=0 holds o_brdat ---");
        b_read('h200, tmp);
        check_eq(4, o_brdat, 32'hB000_0000);
        @(negedge bclk);
        i_badr = 'h201;
        i_bena = 1'b0;
        @(posedge bclk);
        @(posedge bclk);
        check_eq(4, o_brdat, 32'hB000_0000);

        // T5: READ_FIRST proof — writing and reading the same address on Port A
        // in one cycle returns the OLD mem[] value on o_ardat.
        $display("--- T5: READ_FIRST on Port A self-overlap ---");
        a_write('h300, 32'hDEAD_BEEF, {B{1'b1}});   // seed
        // Now write a NEW value at 'h300 AND read 'h300 in the same cycle.
        @(negedge aclk);
        i_aadr   = 'h300;
        i_awdat  = 32'h0000_1111;
        i_awstrb = {B{1'b1}};
        i_aena   = 1'b1;
        i_awena  = 1'b1;
        @(posedge aclk);                // single edge: mem updates AND o_ardat captures old
        @(negedge aclk);
        i_aena   = 1'b0;
        i_awena  = 1'b0;
        check_eq(5, o_ardat, 32'hDEAD_BEEF);  // READ_FIRST: still old
        // Follow-up read confirms new value committed
        a_read('h300, tmp);
        check_eq(5, tmp, 32'h0000_1111);

        // T6: Port-A byte-strobe write
        $display("--- T6: Port A byte-strobe ---");
        a_write('h400, 32'hAABB_CCDD, {B{1'b1}});
        a_read ('h400, tmp);
        check_eq(6, tmp, 32'hAABB_CCDD);
        a_write('h400, 32'h0011_2233, 4'b0101);  // bytes 0,2 only
        a_read ('h400, tmp);
        check_eq(6, tmp, 32'hAA11_CC33);

        // T7: Port-B byte-strobe write (symmetry)
        $display("--- T7: Port B byte-strobe ---");
        b_write('h500, 32'h1122_3344, {B{1'b1}});
        b_read ('h500, tmp);
        check_eq(7, tmp, 32'h1122_3344);
        b_write('h500, 32'h0099_0077, 4'b1010);  // bytes 1,3 only
        b_read ('h500, tmp);
        check_eq(7, tmp, 32'h0022_0044);

        // T8: RESET_RDAT — pulse i_arst_n / i_brst_n low
        $display("--- T8: RESET_RDAT clears o_ardat / o_brdat ---");
        // Load both read registers via the reset-capable DUT
        @(negedge aclk);
        i_awena_r = 1'b1; i_aena_r = 1'b1;
        i_aadr_r = 'h050; i_awdat_r = 32'hCAFE_F00D; i_awstrb_r = {B{1'b1}};
        @(posedge aclk);
        @(negedge aclk);
        i_awena_r = 1'b0;
        // Read on Port A
        i_aadr_r = 'h050;
        @(posedge aclk);
        @(negedge aclk);
        i_aena_r = 1'b0;
        check_eq(8, o_ardat_r, 32'hCAFE_F00D);
        // Drive Port B read of the same address
        @(negedge bclk);
        i_badr_r = 'h050; i_bena_r = 1'b1;
        @(posedge bclk);
        @(negedge bclk);
        i_bena_r = 1'b0;
        check_eq(8, o_brdat_r, 32'hCAFE_F00D);
        // Pulse resets low
        @(negedge aclk);
        arst_n_r = 1'b0;
        @(posedge aclk);
        @(negedge aclk);
        arst_n_r = 1'b1;
        @(posedge aclk);
        check_eq(8, o_ardat_r, 32'h0000_0000);
        @(negedge bclk);
        brst_n_r = 1'b0;
        @(posedge bclk);
        @(negedge bclk);
        brst_n_r = 1'b1;
        @(posedge bclk);
        check_eq(8, o_brdat_r, 32'h0000_0000);

        // T9: MEM_INIT_FILE — preload visible on both ports
        $display("--- T9: MEM_INIT_FILE preload ---");
        for (j = 0; j < 4; j = j + 1) begin
            @(negedge aclk);
            i_aadr_i = j[AW-1:0];
            i_aena_i = 1'b1;
            @(posedge aclk);
            @(negedge aclk);
            i_aena_i = 1'b0;
            check_eq(9, o_ardat_i, 32'hAAAA_AAAA + (32'h1111_1111 * j));
        end
        for (j = 0; j < 4; j = j + 1) begin
            @(negedge bclk);
            i_badr_i = j[AW-1:0];
            i_bena_i = 1'b1;
            @(posedge bclk);
            @(negedge bclk);
            i_bena_i = 1'b0;
            check_eq(9, o_brdat_i, 32'hAAAA_AAAA + (32'h1111_1111 * j));
        end

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : true_dual_port_memory_tb
`default_nettype wire
