//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
//
// Module Name:     mips32_1_r3000_tb
// Description:     mips32_1 as the SGI IRIS 4D's CPU, with every option that needs on at
//                  once: R3000A, BIG_ENDIAN, TLB_ENABLE, FPU_ENABLE and R3K_CACHES, with
//                  r3000_caches (64 KB and 32 KB). It runs r3000/r3000_test.S, which checks
//                  itself, against memory with random wait states, bus errors and random
//                  interrupts. It also runs the programs of r3000/r2010_random.py. +HEX=<file> +SEED=n +WAIT=<max wait states>
//                  (make verilator_r3000_check).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module mips32_1_r3000_tb
#(  parameter bit FPA_R2010 = 1'b1,         // The 4D/70's FPA; 0: the R3010
    parameter bit FP_CMP_STAGE = 1'b1,      // ...with its compares in two clocks
    parameter bit ISOLATE_UNCACHED = 1'b1); // The caches'; the program is built with the same value
    logic clk = 0, rst_n = 0;
    always #20 clk = ~clk;                      // 25 MHz

    logic        c_isel, c_irdy, c_ierr; logic [1:0] c_itr; logic [3:0] c_ipr; logic [31:0] c_ia, c_ird;
    logic        c_dsel, c_dwr, c_drdy, c_derr; logic [1:0] c_dtr; logic [2:0] c_dsz; logic [3:0] c_dpr, c_dst;
    logic [31:0] c_da, c_dwd, c_drd;
    logic        lreq, lcac, lhit; logic [31:0] la; logic [127:0] ld;
    logic        iso, swp, pz, cm_we, cm, perr;
    logic        misel, mirdy, mierr; logic [1:0] mitr; logic [31:0] mia, mird;
    logic        mdsel, mdwr, mdrdy, mderr; logic [1:0] mdtr; logic [2:0] mdsz; logic [3:0] mdst; logic [31:0] mda, mdwd, mdrd;
    logic        irq = 0;

    mips32_1 #(.R3000A(1'b1), .TLB_ENABLE(1'b1), .FPU_ENABLE(1'b1), .BIG_ENDIAN(1'b1), .LINE_PORT(1'b1),
               .WRITE_STROBES(1'b1), .R3K_CACHES(1'b1), .FPA_R2010(FPA_R2010),
               .FP_CMP_STAGE(FP_CMP_STAGE), .BC0_ENABLE(1'b1)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(c_isel), .i_HWRITE(), .i_HTRANS(c_itr), .i_HSIZE(), .i_HPROT(c_ipr), .i_HADDR(c_ia), .i_HWDATA(),
        .i_HRDATA(c_ird), .i_HREADY(c_irdy), .i_HRESP(c_ierr),
        .d_HSEL(c_dsel), .d_HWRITE(c_dwr), .d_HTRANS(c_dtr), .d_HSIZE(c_dsz), .d_HPROT(c_dpr), .d_HADDR(c_da),
        .d_HWDATA(c_dwd), .d_HWSTRB(c_dst), .d_HRDATA(c_drd), .d_HREADY(c_drdy), .d_HRESP(c_derr),
        .hw_irq({5'd0, irq}), .perf_ext(4'd0), .nmi(1'b0), .soft_reset(1'b0), .dint(1'b0), .eic_ss(4'd0),
        .eic_local(), .eic_ack(), .o_store_pending(), .o_icache_invalidate(), .o_dcache_invalidate(),
        .o_iline_req(lreq), .o_iline_addr(la), .o_iline_cacheable(lcac), .i_iline_hit(lhit), .i_iline_data(ld),
        .o_cop2_reg_adr(), .o_cop2_cn(), .o_cop2_wr(), .o_cop2_rd(), .o_cop2_wdat(), .i_cop2_rdat(32'd0),
        .o_cop2_cmd(), .o_cop2_cmd_valid(), .i_cop2_busy(1'b0), .i_cop2_cond(8'd0),
        .o_isc_store(), .o_isc_addr(), .o_sleep(),
        .o_cache_isolate(iso), .o_cache_swap(swp), .o_cache_pz(pz),
        .i_cache_cm_we(cm_we), .i_cache_cm(cm), .i_cache_perr(perr),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    r3000_caches #(.R2000(1'b1), .ISOLATE_UNCACHED(ISOLATE_UNCACHED)) u_caches (
        .i_clk(clk), .i_rst_n(rst_n), .i_isolate(iso), .i_swap(swp), .i_pz(pz), .o_cm_we(cm_we), .o_cm(cm), .o_perr(perr),
        .i_iline_req(lreq), .i_iline_addr(la), .i_iline_cacheable(lcac), .o_iline_hit(lhit), .o_iline_data(ld),
        .i_i_hsel(c_isel), .i_i_htrans(c_itr), .i_i_hprot(c_ipr), .i_i_haddr(c_ia),
        .o_i_hrdata(c_ird), .o_i_hready(c_irdy), .o_i_hresp(c_ierr),
        .i_d_hsel(c_dsel), .i_d_hwrite(c_dwr), .i_d_htrans(c_dtr), .i_d_hsize(c_dsz), .i_d_hprot(c_dpr), .i_d_haddr(c_da),
        .i_d_hwdata(c_dwd), .i_d_hwstrb(c_dst), .o_d_hrdata(c_drd), .o_d_hready(c_drdy), .o_d_hresp(c_derr),
        .o_mi_hsel(misel), .o_mi_htrans(mitr), .o_mi_hsize(), .o_mi_hprot(), .o_mi_haddr(mia),
        .i_mi_hrdata(mird), .i_mi_hready(mirdy), .i_mi_hresp(mierr),
        .o_md_hsel(mdsel), .o_md_hwrite(mdwr), .o_md_htrans(mdtr), .o_md_hsize(mdsz), .o_md_hprot(), .o_md_haddr(mda),
        .o_md_hwdata(mdwd), .o_md_hwstrb(mdst), .i_md_hrdata(mdrd), .i_md_hready(mdrdy), .i_md_hresp(mderr));

    // Memory: 4 MB at 0, the program at 0x1FC00000, bench registers at 0x1F000000, and a
    // region at 0x1E000000 that answers or gives a bus error
    logic [31:0] ram [0:(1<<20)-1];
    logic [31:0] rom [0:65535];
    logic irq_on = 0, berr = 0; int dreads = 0;
    int   wait_max = 3, n_ibe = 0, n_dbe = 0, n_irq = 0, next_irq = 50;
    function automatic logic [31:0] rd(input logic [31:0] a);
        case (a[28:24])
            5'h1F:   return (a[23:22] == 2'b11) ? rom[a[17:2]] : (a[3:2] == 2'd3) ? 32'(dreads) : 32'd0;
            5'h1E:   return (a[15:2] == 0) ? 32'h03E0_0008 : {16'h2403, a[15:2], 2'b00};
            default: return ram[a[21:2]];
        endcase
    endfunction
    logic ib = 0, db = 0, dw_q; logic [31:0] iad, dad; int iw = 0, dw = 0;
    assign mirdy = !ib || (iw == 0);
    assign mdrdy = !db || (dw == 0);
    assign mierr = ib && berr && (iad[28:24] == 5'h1E);     // AHB's two-cycle error: HRESP leads HREADY
    assign mderr = db && berr && (dad[28:24] == 5'h1E);
    assign mird  = (ib && mirdy && !mierr) ? rd(iad) : 32'hBAD1_BAD1;
    assign mdrd  = (db && mdrdy && !mderr) ? rd(dad) : 32'hBAD2_BAD2;
    always @(posedge clk) begin
        if (ib) begin if (iw == 0) begin ib <= 0; n_ibe <= n_ibe + int'(mierr); end else iw <= iw - 1; end
        if (misel && mitr[1] && mirdy) begin ib <= 1; iad <= mia; iw <= $urandom_range(0, wait_max); end
        if (db) begin
            if (dw != 0) dw <= dw - 1;
            else begin
                db <= 0; n_dbe <= n_dbe + int'(mderr);
                if (!dw_q) dreads <= dreads + 1;
                else if (!mderr)
                    case (dad[28:24])
                        5'h1F: case (dad[3:2])
                            2'd0: irq_on <= mdwd[0];
                            2'd1: irq    <= 0;
                            2'd2: berr   <= mdwd[0];
                            default: ;
                        endcase
                        5'h1E: ;
                        default: for (int b = 0; b < 4; b++) if (mdst[b]) ram[dad[21:2]][8*b +: 8] <= mdwd[8*b +: 8];
                    endcase
            end
        end
        if (mdsel && mdtr[1] && mdrdy) begin db <= 1; dad <= mda; dw_q <= mdwr; dw <= $urandom_range(0, wait_max); end
        if (irq_on && !irq) begin
            if (next_irq == 0) begin irq <= 1; n_irq++; next_irq = $urandom_range(20, 400); end
            else next_irq--;
        end
    end

    string hex;
    initial begin
        automatic int seed = 1, n = 0;
        void'($value$plusargs("SEED=%d", seed));
        void'($value$plusargs("WAIT=%d", wait_max));
        void'($urandom(seed));
        if (!$value$plusargs("HEX=%s", hex)) $fatal(1, "+HEX=<file> needed");
        foreach (ram[i]) ram[i] = 32'd0;
        foreach (rom[i]) rom[i] = 32'd0;
        $readmemh(hex, rom);
        repeat (5) @(posedge clk);
        rst_n <= 1;
        while ((ram[32'h700/4] == 0) && (n < 2_000_000)) begin @(posedge clk); n++; end
        repeat (10) @(posedge clk);
        if (ram[32'h700/4] == 32'h600D_600D)
            $display("SIMULATION PASS: seed %0d, wait states 0-%0d, %0d clocks, %0d interrupts, %0d IBE and %0d DBE answers",
                     seed, wait_max, n, n_irq, n_ibe, n_dbe);
        else
            $display("SIMULATION FAIL: seed %0d, result %h (check %0d, pass %0d), %0d clocks, count %h cause %h epc %h",
                     seed, ram[32'h700/4], ram[32'h700/4][11:0], ram[32'h700/4][15:12], n, ram[32'h710/4], ram[32'h714/4], ram[32'h718/4]);
        $finish;
    end
endmodule
