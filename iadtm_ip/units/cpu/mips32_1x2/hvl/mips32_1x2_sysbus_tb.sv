// Author: Kyle D. Gilsdorf
`timescale 1ns / 1ps
//=======================================================================================
// Module:      mips32_1x2_sysbus_tb
// Description: mips32_1x2 with SYSTEM_BUS = 1 and DCACHE_WRITE_THROUGH = 1, as the A-E4GX75
//              uses it. The bench is the system: it decodes i_* and d_* itself, with random
//              wait states on each, and serves
//                  0x0000_0000 - 0x0FFF_FFFF  RAM (the only cacheable region)
//                  0x1000_0000 - 0x1000_01FF  result and handshake registers
//                  0x1FC0_0000 - 0x1FC0_FFFF  boot ROM (hvl/mips32_1x2_sysbus_boot.hex)
//                  0x1FFE_00C0                CORE_RUN: bit n = 1 lets core n run (reset 1)
//              With SYSBUS_IRQ = 1 the complex has its interrupt controller (IRQ_CTRL = 1,
//              CORE_RUN_RESET = 2'b01), which serves 0x1FFE_0000-0x1FFE_00FF itself, so the
//              bench's CORE_RUN goes unused and core_enable is all ones. The bench tells the
//              program (word 0x1000_0108 = 1), raises hw_irq[2] at handshake 4 and drops it
//              when the program writes 0x1000_010C, and also checks the program's interrupt
//              results and that nothing in the controller's window reaches d_*.
//              Both cores run hvl/mips32_1x2_sysbus_boot.S. Besides its results, the bench
//              checks that only RAM is ever marked cacheable and that everything else goes
//              around the caches, that the caches' own transfers are words, that memory holds
//              core 0's kseg0 stores when it asks (write-through), and that core 1 stays in
//              reset until CORE_RUN lets it run.
//              Plusargs: +SEED=n, +WAITS=n (most wait states per transfer, default 3).
//=======================================================================================
`default_nettype none
module mips32_1x2_sysbus_tb;
`ifdef SYSBUS_LINES
    localparam int LINES = `SYSBUS_LINES;
`else
    localparam int LINES = 4;
`endif
`ifdef SYSBUS_IRQ
    localparam bit IRQ = `SYSBUS_IRQ;
`else
    localparam bit IRQ = 1'b0;
`endif

    logic cpu_clk = 1'b0, cpu_rst_n = 1'b0;
    always #5 cpu_clk = ~cpu_clk;

    // Port 0 = i_*, port 1 = d_*
    wire  [1:0]  w_sel, w_write;
    wire  [1:0]  w_trans [2];
    wire  [2:0]  w_size  [2];
    wire  [3:0]  w_prot  [2];
    wire  [31:0] w_addr  [2];
    wire  [31:0] w_wdata [2];
    logic [31:0] r_rdata [2];
    logic [1:0]  r_ready = 2'b11;
    wire         p_HSEL, p_HWRITE;
    wire  [1:0]  p_HTRANS;
    wire  [31:0] p_HADDR, p_HWDATA;
    logic [1:0]  r_core_run = 2'b01;
    logic [5:0]  r_irq = '0;                    // hw_irq

    mips32_1x2 #( .SYSTEM_BUS ( 1'b1 ), .DCACHE_WRITE_THROUGH ( 1'b1 ), .CACHE_LINES ( LINES ),
                  .FPU_ENABLE ( 2'b01 ), .IRQ_CTRL ( IRQ ), .CORE_RUN_RESET ( 2'b01 ) ) u_dut (
        .cpu_clk ( cpu_clk ), .cpu_rst_n ( cpu_rst_n ), .core_enable ( IRQ ? 2'b11 : r_core_run ),
        .i_HSEL ( w_sel[0] ), .i_HWRITE ( w_write[0] ), .i_HTRANS ( w_trans[0] ), .i_HSIZE ( w_size[0] ),
        .i_HPROT ( w_prot[0] ), .i_HADDR ( w_addr[0] ), .i_HWDATA ( w_wdata[0] ),
        .i_HRDATA ( r_rdata[0] ), .i_HREADY ( r_ready[0] ),
        .d_HSEL ( w_sel[1] ), .d_HWRITE ( w_write[1] ), .d_HTRANS ( w_trans[1] ), .d_HSIZE ( w_size[1] ),
        .d_HPROT ( w_prot[1] ), .d_HADDR ( w_addr[1] ), .d_HWDATA ( w_wdata[1] ),
        .d_HRDATA ( r_rdata[1] ), .d_HREADY ( r_ready[1] ),
        .p_HSEL ( p_HSEL ), .p_HWRITE ( p_HWRITE ), .p_HTRANS ( p_HTRANS ), .p_HSIZE (),
        .p_HADDR ( p_HADDR ), .p_HWDATA ( p_HWDATA ), .p_HRDATA ( 32'h0 ), .p_HREADY ( 1'b1 ),
        .hw_irq ( r_irq ), .nmi ( '0 ), .soft_reset ( '0 ), .dint ( '0 ),
        .ej_tck ( 1'b0 ), .ej_tms ( 1'b0 ), .ej_tdi ( 1'b0 ), .ej_trst_n ( 1'b0 ),
        .ej_tdo (), .ej_tdo_oe (), .ej_prrst (), .ej_perrst ()
    );

    //-----------------------------------------------------------------------------------
    // The system
    //-----------------------------------------------------------------------------------
    logic [31:0] rom [0:16383];
    logic [31:0] mem [logic [29:0]];            // RAM by word address; unwritten reads a marker
    logic [31:0] regs [0:127];                  // 0x1000_0000 + 4n
    int          bad_cached = 0;                // Cacheable transfers outside RAM
    int          bad_uncached = 0;              // Uncached transfers to RAM (the program makes none)
    int          bad_size = 0;                  // Cacheable transfers that are not words
    int          bad_addr = 0;                  // Transfers to nothing
    int          p_used = 0;                    // Transfers on p_*
    int          core1_early = 0;               // Fetches by core 1 before CORE_RUN
    int          window_out = 0;                // Controller-window transfers on d_* (IRQ)
    wire         w_run1 = IRQ ? u_dut.w_core_run[1] : r_core_run[1];
    int          host_errors = 0;               // R0: core 0's stores missing from RAM
    int          waits = 3;
    int          cnt [2];
    logic        wr  [2];
    logic [31:0] adr [2];
    logic [2:0]  siz [2];

    localparam logic [31:0] ROUTINE_OLD = 32'h3402_1234;   // ori $v0, $zero, 0x1234
    localparam logic [31:0] ROUTINE_NEW = 32'h3402_BEEF;   // ori $v0, $zero, 0xBEEF
    localparam logic [31:0] REC [9] = '{32'h400C, 32'h5000, 32'h5004, 32'h5008, 32'h500C,
                                        32'h5100, 32'h5104, 32'h5108, 32'h510C};

    function automatic bit is_ram (input logic [31:0] a); return a[31:28] == 4'h0;            endfunction
    function automatic bit is_reg (input logic [31:0] a); return a[31:9]  == 23'h08_0000;     endfunction
    function automatic bit is_rom (input logic [31:0] a); return a[31:16] == 16'h1FC0;        endfunction
    function automatic bit is_run (input logic [31:0] a); return a        == 32'h1FFE_00C0;   endfunction

    // The bench's side of a handshake: n arrives at 0x1000_0100
    task automatic host_act(input logic [31:0] n);
        regs[65] = 32'd0;
        if (n == 1)
            for (int i = 0; i < 64; i++) begin
                automatic logic [29:0] w = 30'(32'h1000 / 4 + i);
                if (!mem.exists(w) || mem[w] !== 32'hC0DE_0000 + 32'(i * 32'h11)) regs[65]++;
            end
        if (n == 2) mem[30'(32'h2000 / 4)] = 32'h600D_DA7A;
        if (n == 3) mem[30'(32'h3004 / 4)] = ROUTINE_NEW;
        if (n == 4) r_irq[2] = 1'b1;
        regs[64] = n | 32'h8000_0000;
    endtask

    always @(posedge cpu_clk) begin
        for (int p = 0; p < 2; p++) begin
            if (!r_ready[p]) begin
                if (cnt[p] != 0) cnt[p]--;
                else begin
                    automatic logic [31:0] word;
                    if      (is_rom(adr[p])) word = rom[adr[p][15:2]];
                    else if (is_reg(adr[p])) word = regs[adr[p][8:2]];
                    else if (is_run(adr[p])) word = {30'd0, r_core_run};
                    else word = mem.exists(adr[p][31:2]) ? mem[adr[p][31:2]] : 32'hBAD0_BAD0;
                    if (wr[p]) begin
                        for (int b = 0; b < 4; b++)
                            if (b >= int'(adr[p][1:0]) && b < int'(adr[p][1:0]) + (1 << siz[p]))
                                word[8*b +: 8] = w_wdata[p][8*b +: 8];
                        if (is_ram(adr[p])) mem[adr[p][31:2]] = word;
                        else if (is_run(adr[p])) r_core_run <= word[1:0];
                        else if (is_reg(adr[p])) begin
                            regs[adr[p][8:2]] = word;
                            if (adr[p][8:2] == 7'd64) host_act(word);
                            if (adr[p][8:2] == 7'd67) r_irq = '0;
                        end
                    end
                    r_rdata[p] <= word;
                    r_ready[p] <= 1'b1;
                end
            end else if (cpu_rst_n && w_sel[p] && w_trans[p][1]) begin
                wr[p] = w_write[p]; adr[p] = w_addr[p]; siz[p] = w_size[p];
                cnt[p] = $urandom_range(0, waits);
                r_ready[p] <= 1'b0;
                if (w_prot[p][3] && !is_ram(w_addr[p])) begin
                    bad_cached++;
                    $display("[FAIL] port %0d: cacheable transfer outside RAM, 0x%08h", p, w_addr[p]);
                end
                if (!w_prot[p][3] && is_ram(w_addr[p])) begin
                    bad_uncached++;
                    $display("[FAIL] port %0d: uncached transfer to RAM, 0x%08h", p, w_addr[p]);
                end
                if (w_prot[p][3] && w_size[p] != 3'd2) bad_size++;
                if (IRQ && w_addr[p][31:8] == 24'h1FFE00) begin
                    window_out++;
                    $display("[FAIL] port %0d: controller window on the bus, 0x%08h", p, w_addr[p]);
                end
                if (!(is_ram(w_addr[p]) || is_reg(w_addr[p]) || is_rom(w_addr[p]) || is_run(w_addr[p]))) begin
                    bad_addr++;
                    $display("[FAIL] port %0d: transfer to nothing, 0x%08h", p, w_addr[p]);
                end
            end
        end
        if (cpu_rst_n && p_HSEL && p_HTRANS[1]) p_used++;
        // Core 1 fetches nothing until CORE_RUN lets it run
        if (cpu_rst_n && !w_run1 && u_dut.w_ci_HSEL[1] && u_dut.w_ci_HTRANS[3]) core1_early++;
    end

    int pass_count = 0, fail_count = 0;
    task automatic check(input string lbl, input logic [31:0] got, input logic [31:0] want);
        if (got === want) begin pass_count++; $display("[PASS] %s 0x%08h", lbl, got); end
        else begin fail_count++; $display("[FAIL] %s 0x%08h, expected 0x%08h", lbl, got, want); end
    endtask

    initial begin
        int seed;
        if ($value$plusargs("SEED=%d", seed)) void'($urandom(seed));
        void'($value$plusargs("WAITS=%d", waits));
        for (int i = 0; i < 16384; i++) rom[i] = 32'h0;
        $readmemh("hvl/mips32_1x2_sysbus_boot.hex", rom);
        for (int i = 0; i < 128; i++) regs[i] = 32'h0;
        regs[6] = 32'hFFFF_FFFF;                         // R6 unwritten
        for (int i = 7; i < 18; i++) if (i != 15) regs[i] = 32'hFFFF_FFFF;
        regs[66] = 32'(IRQ);                             // the program: controller there
        foreach (REC[k]) mem[30'(REC[k] / 4)] = 32'h0;   // flags and interrupt records
        mem[30'(32'h2000 / 4)] = 32'h0BAD_0BAD;
        mem[30'(32'h3000 / 4)] = 32'h03E0_0008;          // jr $ra
        mem[30'(32'h3004 / 4)] = ROUTINE_OLD;            //  (delay slot) the value
        mem[30'(32'h4000 / 4)] = 32'h0;                  // counter
        mem[30'(32'h4004 / 4)] = 32'h0;                  // core 1 done
        mem[30'(32'h4008 / 4)] = 32'hFFFF_FFFF;          // core 1 CPUNum
        repeat (10) @(posedge cpu_clk);
        cpu_rst_n = 1'b1;
        for (int i = 0; i < 600000 && regs[15] != 32'd1; i++) @(posedge cpu_clk);
        repeat (20) @(posedge cpu_clk);
        check("R0 kseg0 stores in RAM at the handshake: missing", regs[0], 32'd0);
        check("R1 kseg0 stores read back: mismatches",            regs[1], 32'd0);
        check("R2 word changed behind the D-cache, after CACHE",  regs[2], 32'h600D_DA7A);
        check("R3 routine in RAM through kseg0",                  regs[3], 32'h0000_1234);
        check("R4 routine rewritten, after CACHE I-invalidate",   regs[4], 32'h0000_BEEF);
        check("R5 LL/SC counter after 2 x 200",                   regs[5], 32'd400);
        check("R6 core 1 CPUNum",                                 regs[6], 32'd1);
        check("cacheable transfers outside RAM",                  bad_cached, 0);
        check("uncached transfers to RAM",                        bad_uncached, 0);
        check("cacheable transfers that are not words",           bad_size, 0);
        check("transfers to nothing",                             bad_addr, 0);
        check("transfers on p_*",                                 p_used, 0);
        check("core 1 fetches before CORE_RUN",                   core1_early, 0);
        check("R15 program done",                                 regs[15], 32'd1);
        if (IRQ) begin
            check("R7 IPIs core 1 took",                          regs[7],  32'h05);
            check("R8 IPIs core 0 took",                          regs[8],  32'h80);
            check("R9 hw_irq lines core 1 took",                  regs[9],  32'h04);
            check("R10 hw_irq interrupts core 0 took (masked)",   regs[10], 32'd0);
            check("R11 IPI_PENDING at the end",                   regs[11], 32'd0);
            check("R12 core 0 IRQ_MASK read back",                regs[12], 32'h3B);
            check("R13 CORE_RUN read back",                       regs[13], 32'h3);
            check("R14 hw_irq interrupts core 1 took",            regs[14], 32'd1);
            check("R16 Cause.IP core 0 saw (IP6 only)",           regs[16], 32'h4000);
            check("R17 Cause.IP core 1 saw (IP4, IP6)",           regs[17], 32'h5000);
            check("controller-window transfers on the bus",       window_out, 0);
        end
        $display("[mips32_1x2_sysbus_tb] CACHE_LINES %0d, IRQ_CTRL %0d, waits 0-%0d: %0d passed, %0d failed",
                 LINES, IRQ, waits, pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "[mips32_1x2_sysbus_tb] SIMULATION FAIL");
        $display("[mips32_1x2_sysbus_tb] PASS");
        $finish;
    end
endmodule
`default_nettype wire
