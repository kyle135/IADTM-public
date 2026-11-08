// ============================================================================
// File:    mips32_1_exception_tb.sv
// Module:  mips32_1_exception_tb
// Directed end-to-end exception checks (FEAT-001) for the full core running from an
// AHB-Lite instruction ROM at the boot vector (Status.BEV = 1 at reset):
//   FETCH_MISS : jump to an unmapped useg address -> instruction-fetch TLB miss; the
//                refill vector (BFC0_0200) runs with EPC = BadVAddr = faulting fetch PC.
//   SYSCALL    : SYSCALL at the boot PC -> general vector (BFC0_0380), EPC = SYSCALL PC.
//   SYSCALL_BD : SYSCALL in a branch delay slot -> EPC = branch PC, Cause.BD = 1.
// The handlers copy EPC / BadVAddr / Cause into t1 / t2 / t3 and spin.
// ============================================================================
`timescale 1ns/1ps
`default_nettype none

module mips32_1_exception_env #(parameter int TEST = 0) (
    output logic done,
    output int   pass_count,
    output int   fail_count
);
    localparam logic [31:0] ROM_BASE  = 32'h1FC0_0000;
    localparam int          ROM_WORDS = 1024;

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    logic        i_HSEL, i_HWRITE, i_HREADY;
    logic [1:0]  i_HTRANS;
    logic [2:0]  i_HSIZE;
    logic [3:0]  i_HPROT;
    logic [31:0] i_HADDR, i_HWDATA, i_HRDATA;
    logic        d_HSEL, d_HWRITE;
    logic [1:0]  d_HTRANS;
    logic [2:0]  d_HSIZE;
    logic [3:0]  d_HPROT;
    logic [31:0] d_HADDR, d_HWDATA;

    logic [31:0] rom [0:ROM_WORDS-1];

    logic        dph = 1'b0;
    logic [31:0] dph_addr = '0;
    assign i_HREADY = 1'b1;
    assign i_HRDATA = dph ? rom[((dph_addr - ROM_BASE) >> 2) % ROM_WORDS] : 32'h0;
    always @(posedge clk) begin
        dph      <= i_HSEL && i_HTRANS[1];
        dph_addr <= i_HADDR;
    end

    mips32_1 #(.A(32), .D(32), .O(5)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(i_HSEL), .i_HWRITE(i_HWRITE), .i_HTRANS(i_HTRANS), .i_HSIZE(i_HSIZE),
        .i_HPROT(i_HPROT), .i_HADDR(i_HADDR), .i_HWDATA(i_HWDATA), .i_HRDATA(i_HRDATA),
        .i_HREADY(i_HREADY),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA),
        .d_HRDATA(32'h0), .d_HREADY(1'b1), .hw_irq(6'b0),
        .i_iline_hit(1'b0), .i_iline_data('0));

    task automatic check(input bit cond, input string name);
        if (cond) begin
            pass_count++;
            $display("[PASS] T%0d %s", TEST, name);
        end else begin
            fail_count++;
            $display("[FAIL] T%0d %s", TEST, name);
        end
    endtask

    function automatic logic [31:0] gpr(input int r);
        return u_dut.u_registers.gpr[r];
    endfunction

    task automatic load_handler(input int word_index);
        rom[word_index + 0] = 32'h4009_7000;   // mfc0 t1, EPC
        rom[word_index + 1] = 32'h400A_4000;   // mfc0 t2, BadVAddr
        rom[word_index + 2] = 32'h400B_6800;   // mfc0 t3, Cause
        rom[word_index + 3] = 32'h1000_FFFF;   // b .
        rom[word_index + 4] = 32'h0000_0000;   // nop
    endtask

    initial begin
        done = 0; pass_count = 0; fail_count = 0;
        foreach (rom[i]) rom[i] = 32'h0000_0000;
        case (TEST)
            0: begin
                // Placed so the fetch PC is mid-line while the jr is in RD: a jump in RD
                // while the PC is held for a line refill is not taken (separate issue).
                rom[3] = 32'h3C08_0040;        // lui t0, 0x0040
                rom[4] = 32'h0100_0008;        // jr  t0
                rom[5] = 32'h0000_0000;        //  nop (delay slot)
                load_handler(128);             // BFC0_0200 refill vector
            end
            1: begin
                rom[0] = 32'h0000_000C;        // syscall
                load_handler(224);             // BFC0_0380 general vector
            end
            default: begin
                rom[0] = 32'h1000_0001;        // b .+8
                rom[1] = 32'h0000_000C;        //  syscall (delay slot)
                load_handler(224);
            end
        endcase
        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        repeat (600) @(posedge clk);
        case (TEST)
            0: begin
                check(gpr(9)  == 32'h0040_0000, $sformatf("fetch miss: EPC = faulting PC (%08h)", gpr(9)));
                check(gpr(10) == 32'h0040_0000, $sformatf("fetch miss: BadVAddr = faulting PC (%08h)", gpr(10)));
                check(gpr(11)[6:2] == 5'd2,     $sformatf("fetch miss: ExcCode = TLBL (%0d)", gpr(11)[6:2]));
                check(gpr(11)[31] == 1'b0,      "fetch miss: Cause.BD = 0");
            end
            1: begin
                check(gpr(9)  == 32'hBFC0_0000, $sformatf("syscall: EPC = SYSCALL PC (%08h)", gpr(9)));
                check(gpr(11)[6:2] == 5'd8,     $sformatf("syscall: ExcCode = Sys (%0d)", gpr(11)[6:2]));
                check(gpr(11)[31] == 1'b0,      "syscall: Cause.BD = 0");
            end
            default: begin
                check(gpr(9)  == 32'hBFC0_0000, $sformatf("syscall in delay slot: EPC = branch PC (%08h)", gpr(9)));
                check(gpr(11)[6:2] == 5'd8,     $sformatf("syscall in delay slot: ExcCode = Sys (%0d)", gpr(11)[6:2]));
                check(gpr(11)[31] == 1'b1,      "syscall in delay slot: Cause.BD = 1");
            end
        endcase
        done = 1;
    end
endmodule

module mips32_1_exception_tb;
    logic done0, done1, done2;
    int   pass0, fail0, pass1, fail1, pass2, fail2;
    mips32_1_exception_env #(.TEST(0)) u_env_fetch_miss (done0, pass0, fail0);
    mips32_1_exception_env #(.TEST(1)) u_env_syscall    (done1, pass1, fail1);
    mips32_1_exception_env #(.TEST(2)) u_env_syscall_bd (done2, pass2, fail2);

    initial begin
        wait (done0 && done1 && done2);
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass0 + pass1 + pass2, fail0 + fail1 + fail2);
        if ((fail0 + fail1 + fail2) == 0) $display("[TEST] PASSED");
        else $fatal(1, "mips32_1_exception_tb: checks failed");
        $finish;
    end
endmodule
`default_nettype wire
