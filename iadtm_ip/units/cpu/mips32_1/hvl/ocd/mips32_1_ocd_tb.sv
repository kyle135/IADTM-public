// Author: Kyle D. Gilsdorf
// ═══════════════════════════════════════════════════════════════════════════════════════
// mips32_1_ocd_tb: mips32_1 with EJTAG under OpenOCD (FEAT-086 11d)
//
// The core's TAP pins come from remote_bitbang.cpp, an OpenOCD remote_bitbang server on
// the TCP port given by +port=N. OpenOCD's own mips_m4k target then halts, reads and
// writes memory and registers, steps, sets hardware breakpoints and resumes the core
// (scripts: ocd_check.tcl, run_ocd_check.sh). SRST from OpenOCD resets the core.
//
// Memory: ROM at 0x1FC0_0000 (64 words, the loop below), RAM at 0x0000_0000 (1 KB,
// byte lanes from HSIZE and HADDR). The loop counts the word at 0xA000_0100 up.
// ═══════════════════════════════════════════════════════════════════════════════════════
`timescale 1ns/1ps
module mips32_1_ocd_tb #(parameter bit BE = 1'b0);   // BE: a BIG_ENDIAN core (-GBE=1)
    import "DPI-C" function int ocd_open(input int port);
    import "DPI-C" function int ocd_step(input int tdo);

    logic clk = 1'b0, por_n = 1'b0;
    always #5 clk = ~clk;
    logic tck = 1'b0, tms = 1'b0, tdi = 1'b0, trst_n = 1'b1, srst_n = 1'b1;
    wire  rst_n = por_n && srst_n;
    wire  tdo, tdo_oe, prrst, perrst;

    logic        i_HSEL, i_HWRITE, d_HSEL, d_HWRITE;
    logic [1:0]  i_HTRANS, d_HTRANS;
    logic [2:0]  i_HSIZE, d_HSIZE;
    logic [3:0]  i_HPROT, d_HPROT, d_HWSTRB;
    logic [31:0] i_HADDR, i_HWDATA, d_HADDR, d_HWDATA;
    logic [31:0] rom [0:63];
    logic [31:0] ram [0:255];
    logic        iph = 1'b0, dph = 1'b0, dwr = 1'b0;
    logic [31:0] iadr = '0, dadr = '0;
    logic [2:0]  dsz = '0;
    wire  [31:0] i_HRDATA = !iph ? 32'h0 : (iadr[31:20] == 12'h1FC) ? rom[iadr[7:2]] : ram[iadr[9:2]];
    wire  [31:0] d_HRDATA = !dph ? 32'h0 : (dadr[31:20] == 12'h1FC) ? rom[dadr[7:2]] : ram[dadr[9:2]];
    always @(posedge clk) begin
        iph <= i_HSEL && i_HTRANS[1]; iadr <= i_HADDR;
        dph <= d_HSEL && d_HTRANS[1]; dadr <= d_HADDR; dwr <= d_HWRITE; dsz <= d_HSIZE;
        if (dph && dwr && (dadr[31:10] == 22'd0))
            for (int l = 0; l < 4; l++)
                if ((dsz == 3'd2) || (dsz == 3'd1 && (l >> 1) == dadr[1]) || (dsz == 3'd0 && l == dadr[1:0]))
                    ram[dadr[9:2]][8*l +: 8] <= d_HWDATA[8*l +: 8];
    end

    mips32_1 #(.A(32), .D(32), .O(5), .BIG_ENDIAN(BE), .EJTAG(1'b1)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(i_HSEL), .i_HWRITE(i_HWRITE), .i_HTRANS(i_HTRANS), .i_HSIZE(i_HSIZE),
        .i_HPROT(i_HPROT), .i_HADDR(i_HADDR), .i_HWDATA(i_HWDATA), .i_HRDATA(i_HRDATA),
        .i_HREADY(1'b1), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA), .d_HWSTRB(d_HWSTRB),
        .d_HRDATA(d_HRDATA), .d_HREADY(1'b1), .d_HRESP(1'b0), .nmi(1'b0), .soft_reset(1'b0), .dint(1'b0),
        .eic_ss(4'h0), .eic_local(), .eic_ack(), .perf_ext(4'h0), .hw_irq(6'h0), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .o_icache_invalidate(), .o_dcache_invalidate(),
        .o_iline_req(), .o_iline_addr(), .o_iline_cacheable(), .i_iline_hit(1'b0), .i_iline_data('0),
        .o_cop2_reg_adr(), .o_cop2_cn(), .o_cop2_wr(), .o_cop2_rd(), .o_cop2_wdat(),
        .i_cop2_rdat(32'h0), .o_cop2_cmd(), .o_cop2_cmd_valid(), .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),
        .o_isc_store(), .o_isc_addr(), .o_sleep(),
        .ej_tck(tck), .ej_tms(tms), .ej_tdi(tdi), .ej_trst_n(trst_n),
        .ej_tdo(tdo), .ej_tdo_oe(tdo_oe), .ej_prrst(prrst), .ej_perrst(perrst));

    function automatic logic [31:0] it(input int op, input int rs, input int rt, input int imm);
        return {6'(op), 5'(rs), 5'(rt), 16'(imm)};
    endfunction

    initial begin
        int port, r, div;
        if (!$value$plusargs("port=%d", port)) port = 44853;
        // Core clocks per remote_bitbang pin change (+div=N): 12 gives a TCK period of about
        // 24 core clocks, as a 1 MHz TCK with a core near 25 MHz
        if (!$value$plusargs("div=%d", div)) div = 12;
        foreach (rom[i]) rom[i] = 32'h0;
        foreach (ram[i]) ram[i] = 32'h0;
        rom[0] = it('h0F, 0, 1, 'hA000);       // lui   $1, 0xA000
        rom[1] = it('h0F, 0, 2, 'h1234);       // lui   $2, 0x1234
        rom[2] = it('h0D, 2, 2, 'h5678);       // ori   $2, $2, 0x5678
        rom[3] = it('h23, 1, 3, 'h100);        // loop: lw $3, 0x100($1)
        rom[4] = it('h09, 3, 3, 1);            //       addiu $3, $3, 1
        rom[5] = it('h2B, 1, 3, 'h100);        //       sw $3, 0x100($1)
        rom[6] = it('h04, 0, 0, 'hFFFC);       //       b loop
        rom[7] = 32'h0;                        //       nop
        if (ocd_open(port) != 0) $fatal(1, "no OpenOCD");
        #100 por_n = 1'b1;
        forever begin
            repeat (div) @(posedge clk);
            r = ocd_step({31'd0, tdo});
            {srst_n, trst_n, tck, tms, tdi} = r[4:0];
            if (r[8]) begin
                $display("[mips32_1_ocd_tb] OpenOCD quit at %0t; RAM[0x100] = %0d", $time, ram[64]);
                $finish;
            end
        end
    end
endmodule
