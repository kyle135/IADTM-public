// Author: Kyle D. Gilsdorf
// ============================================================================
// File:    mips32_1_options_tb.sv
// Module:  mips32_1_options_tb
// The option settings no other bench builds (FEAT-051 step 14): SHADOW_SETS = 2, and
// EJTAG with no hardware breakpoints (EJTAG_IBRK = EJTAG_DBRK = 0). BRK = 1 builds the
// same program with breakpoints, where they must fire.
//   O1  SRSCtl and SRSMap fields are one bit wide: HSS = 1, ESS, PSS and SSVn stop at 1
//   O2  WRPGPR and RDPGPR reach set 1 and leave set 0 alone
//   O3  SYSCALL with ESS = 1 runs its handler in set 1; ERET returns to set 0
//   O4  DCR.IB and DCR.DB, IBS and DBS say what is built
//   O5  an instruction and a data breakpoint, written in debug mode, then reached: with
//       BRK = 0 nothing happens, with BRK = 1 each enters debug mode
// Run with make verilator_options_check.
// ============================================================================
`timescale 1ns/1ps
`default_nettype none

module mips32_1_options_tb #(parameter bit BRK = 1'b0,
                             parameter bit ADDRESS_PIPE = 1'b0); // loads and stores register their translation
    localparam int ROM_WORDS = 512;              // the ROM repeats through the address space
    localparam int ZERO = 0, T0 = 8, T1 = 9, T2 = 10, S7 = 23, K0 = 26, K1 = 27;

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;
    int pass_count = 0, fail_count = 0;

    logic        i_HSEL, i_HWRITE, d_HSEL, d_HWRITE;
    logic [1:0]  i_HTRANS, d_HTRANS;
    logic [2:0]  i_HSIZE, d_HSIZE;
    logic [3:0]  i_HPROT, d_HPROT;
    logic [31:0] i_HADDR, i_HWDATA, i_HRDATA, d_HADDR, d_HWDATA, d_HRDATA;

    logic [31:0] rom  [0:ROM_WORDS-1];
    logic [31:0] dmem [0:255];
    logic [31:0] iaddr = '0, daddr = '0;
    logic        dph_w = 1'b0;
    int          dm_entries = 0;
    assign i_HRDATA = rom[(iaddr >> 2) % ROM_WORDS];
    assign d_HRDATA = dmem[daddr[9:2]];
    always @(posedge clk) begin
        iaddr <= i_HADDR;
        if (dph_w) dmem[daddr[9:2]] <= d_HWDATA;
        daddr <= d_HADDR;
        dph_w <= d_HSEL && d_HTRANS[1] && d_HWRITE;
    end

    mips32_1 #(.A(32), .D(32), .O(5), .ADDRESS_PIPE(ADDRESS_PIPE), .SHADOW_SETS(2), .EJTAG(1'b1),
               .EJTAG_IBRK(BRK ? 4 : 0), .EJTAG_DBRK(BRK ? 2 : 0)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(i_HSEL), .i_HWRITE(i_HWRITE), .i_HTRANS(i_HTRANS), .i_HSIZE(i_HSIZE),
        .i_HPROT(i_HPROT), .i_HADDR(i_HADDR), .i_HWDATA(i_HWDATA), .i_HRDATA(i_HRDATA),
        .i_HREADY(1'b1), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA),
        .d_HRDATA(d_HRDATA), .d_HREADY(1'b1), .d_HRESP(1'b0), .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(), .perf_ext(4'h0), .hw_irq(6'd0), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .o_icache_invalidate(), .o_dcache_invalidate(),
        .o_iline_req(), .o_iline_addr(), .o_iline_cacheable(),
        .i_iline_hit(1'b0), .i_iline_data('0),
        .o_cop2_reg_adr(), .o_cop2_cn(), .o_cop2_wr(),
        .o_cop2_rd(), .o_cop2_wdat(), .i_cop2_rdat(32'h0),
        .o_cop2_cmd(), .o_cop2_cmd_valid(),
        .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),
        .o_isc_store(), .o_isc_addr(), .o_sleep(),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0),
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    //-------------------------------------------------------------------------
    // A small assembler
    //-------------------------------------------------------------------------
    localparam logic [31:0] EHB = 32'h0000_00C0, ERET = 32'h4200_0018, DERET = 32'h4200_001F;
    localparam logic [31:0] SDBBP = 32'h7000_003F, SYSCALL = 32'h0000_000C;
    int pc;
    task automatic emit(input logic [31:0] w);
        rom[pc / 4] = w;
        pc += 4;
    endtask
    task automatic li(input int rt, input logic [31:0] v);
        emit({6'h0F, 5'd0, rt[4:0], v[31:16]});
        emit({6'h0D, rt[4:0], rt[4:0], v[15:0]});
    endtask
    task automatic lw(input int rt, base, input logic [15:0] off);
        emit({6'h23, base[4:0], rt[4:0], off});
    endtask
    task automatic sw(input int rt, base, input logic [15:0] off);
        emit({6'h2B, base[4:0], rt[4:0], off});
    endtask
    task automatic addiu(input int rt, rs, input logic [15:0] imm);
        emit({6'h09, rs[4:0], rt[4:0], imm});
    endtask
    task automatic mfc0(input int rt, rd, sel);
        emit({6'h10, 5'h00, rt[4:0], rd[4:0], 8'd0, sel[2:0]});
    endtask
    task automatic mtc0(input int rt, rd, sel);
        emit({6'h10, 5'h04, rt[4:0], rd[4:0], 8'd0, sel[2:0]});
        emit(EHB);
    endtask
    task automatic rdpgpr(input int rd, rt);
        emit({6'h10, 5'h0A, rt[4:0], rd[4:0], 11'd0});
    endtask
    task automatic wrpgpr(input int rd, rt);
        emit({6'h10, 5'h0E, rt[4:0], rd[4:0], 11'd0});
    endtask
    task automatic check(input bit cond, input string name);
        if (cond) pass_count++; else fail_count++;
        $display("[%s] %s", cond ? "PASS" : "FAIL", name);
    endtask

    int pc_ib, pc_db, pc_sdbbp;
    initial begin
        foreach (rom[i])  rom[i]  = 32'h0;
        foreach (dmem[i]) dmem[i] = 32'h0;

        // General vector (BEV = 0: 0x8000_0180), in set ESS: log SRSCtl and step over
        pc = 32'h180;
        li(S7, 32'hA000_0000);
        li(T0, 32'h0000_0BAD);                             // set 1's t0, not main's
        mfc0(K0, 12, 2);  sw(K0, S7, 16'h20);
        mfc0(K0, 14, 0);  addiu(K0, K0, 16'd4);  mtc0(K0, 14, 0);
        emit(ERET);

        // Main, from the reset vector; EBase keeps its reset value, 0x8000_0000
        pc = 0;
        emit({6'h04, 5'd0, 5'd0, 16'(('h200 >> 2) - 1)});  // b 0x200
        emit(32'h0);
        pc = 32'h200;
        li(S7, 32'hA000_0000);
        li(T0, 32'h0000_0000);  mtc0(T0, 12, 0);           // Status: BEV, ERL clear
        // O1
        li(T0, 32'hFFFF_FFFF);
        mtc0(T0, 12, 2);  mfc0(T1, 12, 2);  sw(T1, S7, 16'h00);
        mtc0(T0, 12, 3);  mfc0(T1, 12, 3);  sw(T1, S7, 16'h04);
        // O2: PSS = 1 from O1
        li(T1, 32'h1111_0000);  li(T2, 32'h2222_0000);
        wrpgpr(T1, T2);                                    // set 1's t1 = 0x2222_0000
        sw(T1, S7, 16'h08);                                // set 0's t1 unchanged
        rdpgpr(T2, T1);  sw(T2, S7, 16'h0C);
        mtc0(ZERO, 12, 2);                                 // PSS = 0
        rdpgpr(T2, T1);  sw(T2, S7, 16'h10);
        // O3: ESS = 1
        li(T0, 32'h0000_1000);  mtc0(T0, 12, 2);
        li(T0, 32'h0000_600D);
        emit(SYSCALL);
        sw(T0, S7, 16'h24);
        mfc0(T1, 12, 2);  sw(T1, S7, 16'h28);
        // O4, O5: the debug handler sets the breakpoints at the first entry
        pc_sdbbp = pc;
        emit(SDBBP);
        emit(32'h0);  emit(32'h0);  emit(32'h0);  emit(32'h0);
        pc_ib = pc;
        emit(32'h0);                                       // instruction breakpoint here
        pc_db = pc;
        lw(T1, S7, 16'h80);                                // data breakpoint on this load
        emit(32'h0);
        li(T0, 32'h0000_D0D0);  sw(T0, S7, 16'hFC);
        emit(32'h1000_FFFF);  emit(32'h0);
        if (pc > 32'h480) $fatal(1, "program overlaps the debug vector");

        // Debug vector 0xBFC0_0480: log Debug and DEPC, set breakpoints, step over
        pc = 32'h480;
        li(K1, 32'hA000_0000);
        lw(K0, K1, 16'h3C);  addiu(K0, K0, 16'd1);  sw(K0, K1, 16'h3C);   // entries
        emit({6'h00, 5'd0, 5'd26, 5'd26, 5'd3, 6'h00});                  // sll k0, k0, 3
        emit({6'h00, 5'd27, 5'd26, 5'd27, 5'd0, 6'h21});                 // addu k1, k1, k0
        mfc0(K0, 23, 0);  sw(K0, K1, 16'h40);
        mfc0(K0, 24, 0);  sw(K0, K1, 16'h44);
        addiu(K0, K0, 16'd4);  mtc0(K0, 24, 0);
        li(K1, 32'hFF30_0000);                                           // drseg
        lw(T2, K1, 16'h0000);  sw(T2, S7, 16'h30);                       // DCR
        lw(T2, K1, 16'h1000);  sw(T2, S7, 16'h34);                       // IBS
        lw(T2, K1, 16'h2000);  sw(T2, S7, 16'h38);                       // DBS
        li(T2, 32'hBFC0_0000 + 32'(pc_ib));  sw(T2, K1, 16'h1100);       // IBA0
        sw(ZERO, K1, 16'h1108);                                          // IBM0: compare all
        addiu(T2, ZERO, 16'h0001);  sw(T2, K1, 16'h1118);                // IBC0.BE
        li(T2, 32'hA000_0080);  sw(T2, K1, 16'h2100);                    // DBA0
        sw(ZERO, K1, 16'h2108);                                          // DBM0
        addiu(T2, ZERO, 16'h00F1);  sw(T2, K1, 16'h2118);                // DBC0: no value, BE
        emit(DERET);  emit(32'h0);
    end

    always @(posedge clk) if (rst_n && u_dut.exception_req) dm_entries <= dm_entries + 1;

    initial begin
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        for (int c = 0; (c < 20000) && (dmem[63] != 32'hD0D0); c++) @(posedge clk);
        repeat (5) @(posedge clk);
        check(dmem[63] == 32'hD0D0, "program reached its end");
        check(dmem[0] == 32'h0400_1040, $sformatf("O1 SRSCtl: HSS 1, ESS 1, PSS 1, CSS 0 (%08h)", dmem[0]));
        check(dmem[1] == 32'h1111_1111, $sformatf("O1 SRSMap: one bit per vector (%08h)", dmem[1]));
        check(dmem[2] == 32'h1111_0000, $sformatf("O2 WRPGPR left set 0 alone (%08h)", dmem[2]));
        check(dmem[3] == 32'h2222_0000, $sformatf("O2 RDPGPR from set 1 (%08h)", dmem[3]));
        check(dmem[4] == 32'h1111_0000, $sformatf("O2 RDPGPR with PSS = 0 (%08h)", dmem[4]));
        check(dmem[8] == 32'h0400_1001, $sformatf("O3 in the handler: ESS 1, PSS 0, CSS 1 (%08h)", dmem[8]));
        check(dmem[9] == 32'h0000_600D, $sformatf("O3 set 0 intact after ERET (%08h)", dmem[9]));
        check(dmem[10] == 32'h0400_1000, $sformatf("O3 back in set 0 (%08h)", dmem[10]));
        check(dmem[12][17:16] == {BRK, BRK}, $sformatf("O4 DCR.DB = DCR.IB = %0d (%08h)", BRK, dmem[12]));
        if (!BRK) begin
            check((dmem[13] == 0) && (dmem[14] == 0), $sformatf("O4 IBS and DBS read 0 (%08h, %08h)", dmem[13], dmem[14]));
            check(dmem[15] == 1, $sformatf("O5 only the SDBBP entered debug mode (%0d entries)", dmem[15]));
        end else begin
            check((dmem[13][27:24] == 4'd4) && (dmem[14][27:24] == 4'd2), $sformatf("O4 IBS.BCN 4, DBS.BCN 2 (%08h, %08h)", dmem[13], dmem[14]));
            check(dmem[15] == 3, $sformatf("O5 the SDBBP and both breakpoints entered debug mode (%0d entries)", dmem[15]));
            check((dmem[20][5:0] == 6'h10) && (dmem[21] == 32'hBFC0_0000 + 32'(pc_ib)), $sformatf("O5 DIB at the instruction (%08h, %08h)", dmem[20], dmem[21]));
            check((dmem[22][5:0] == 6'h04) && (dmem[23] == 32'hBFC0_0000 + 32'(pc_db)), $sformatf("O5 DDBL at the load (%08h, %08h)", dmem[22], dmem[23]));
        end
        check((dmem[18][5:0] == 6'h02) && (dmem[19] == 32'hBFC0_0000 + 32'(pc_sdbbp)), $sformatf("O5 DBp at the SDBBP (%08h, %08h)", dmem[18], dmem[19]));
        check(dm_entries == (BRK ? 4 : 2), $sformatf("exceptions taken: %0d", dm_entries));

        $display("[mips32_1_options_tb] %0d passed, %0d failed", pass_count, fail_count);
        $display("[mips32_1_options_tb] SIMULATION %s", (fail_count == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
`default_nettype wire
