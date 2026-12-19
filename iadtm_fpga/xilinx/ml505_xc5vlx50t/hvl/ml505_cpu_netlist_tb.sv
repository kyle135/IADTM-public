// Author: Kyle D. Gilsdorf
// ═══════════════════════════════════════════════════════════════════════════════════════
// ml505_cpu_netlist_tb: the same probe and bus for mips32_1x1's RTL and Yosys's netlist
// (BUG-090). `make netlist_check` builds it twice, the second time with NETLIST defined,
// and compares the two bus logs cycle by cycle.
//
// The bench is the probe, TCK made from the core clock (+half=N clocks per half period).
// It breaks into debug mode, serves the fetches of a short program that jumps to a copy
// loop in RAM (the loop OpenOCD uses for bulk writes), and streams +n=N words through
// FASTDATA with no wait between scans. It counts the scans that found no access waiting
// (SPrAcc 0) and the words that are wrong in RAM. Every bus address phase and every write
// goes to bus.log with its cycle number.
// ═══════════════════════════════════════════════════════════════════════════════════════
`timescale 1ns/1ps
module ml505_cpu_netlist_tb;
    logic clk = 0, rst_n = 0; always #20 clk = ~clk;
    int half = 12, nw = 64, cyc = 0, fl;
    always @(posedge clk) cyc <= cyc + 1;
    logic i_HSEL, i_HWRITE, d_HSEL, d_HWRITE; logic [1:0] i_HTRANS, d_HTRANS;
    logic [2:0] i_HSIZE, d_HSIZE; logic [3:0] i_HPROT, d_HPROT;
    logic [31:0] i_HADDR, i_HWDATA, d_HADDR, d_HWDATA;
    logic [31:0] rom [0:63], ram [0:255];
    logic iph = 0, dph = 0, dwr = 0; logic [31:0] iadr = 0, dadr = 0;
    wire [31:0] i_HRDATA = !iph ? 0 : (iadr[31:20] == 12'h1FC) ? rom[iadr[7:2]] : ram[iadr[9:2]];
    wire [31:0] d_HRDATA = !dph ? 0 : (dadr[31:20] == 12'h1FC) ? rom[dadr[7:2]] : ram[dadr[9:2]];
    always @(posedge clk) begin
        iph <= i_HSEL && i_HTRANS[1]; iadr <= i_HADDR;
        dph <= d_HSEL && d_HTRANS[1]; dadr <= d_HADDR; dwr <= d_HWRITE;
        if (dph && dwr && dadr[31:10] == 0) ram[dadr[9:2]] <= d_HWDATA;
        if (rst_n && i_HSEL && i_HTRANS[1]) $fdisplay(fl, "%0d I %08x", cyc, i_HADDR);
        if (rst_n && d_HSEL && d_HTRANS[1]) $fdisplay(fl, "%0d D %08x %b", cyc, d_HADDR, d_HWRITE);
        if (dph && dwr) $fdisplay(fl, "%0d W %08x", cyc, d_HWDATA);
    end
    logic tck = 0, tms = 1, tdi = 0, trst_n = 0; wire tdo, tdo_oe;
`ifdef NETLIST
    mips32_1x1 u_cpu (
`else
    mips32_1x1 #(.ADDR_BITS(32), .DATA_BITS(32), .EJTAG(1'b1), .FPU_ENABLE(1'b0)) u_cpu (
`endif
        .clk(clk), .rst_n(rst_n), .i_HSEL(i_HSEL), .i_HADDR(i_HADDR), .i_HWRITE(i_HWRITE), .i_HSIZE(i_HSIZE),
        .i_HTRANS(i_HTRANS), .i_HPROT(i_HPROT), .i_HWDATA(i_HWDATA), .i_HRDATA(i_HRDATA), .i_HREADY(1'b1), .i_HRESP(2'b00),
        .d_HSEL(d_HSEL), .d_HADDR(d_HADDR), .d_HWRITE(d_HWRITE), .d_HSIZE(d_HSIZE), .d_HTRANS(d_HTRANS), .d_HPROT(d_HPROT),
        .d_HWDATA(d_HWDATA), .d_HRDATA(d_HRDATA), .d_HREADY(1'b1), .d_HRESP(2'b00),
        .hw_irq(6'h0), .nmi(1'b0), .soft_reset(1'b0), .dint(1'b0), .eic_ss(4'h0), .eic_local(), .eic_ack(),
        .ej_tck(tck), .ej_tms(tms), .ej_tdi(tdi), .ej_trst_n(trst_n), .ej_tdo(tdo), .ej_tdo_oe(tdo_oe), .ej_prrst(), .ej_perrst());
    function automatic logic [31:0] it(input int op, rs, rt, imm); return {6'(op), 5'(rs), 5'(rt), 16'(imm)}; endfunction
    task automatic t(input bit ms, input bit di, output bit q);
        tms <= ms; tdi <= di; repeat (half) @(posedge clk); q = tdo; tck <= 1; repeat (half) @(posedge clk); tck <= 0;
    endtask
    task automatic t0(input bit ms); bit q; t(ms, 0, q); endtask
    task automatic ir(input logic [4:0] v); bit q;
        t0(1); t0(1); t0(0); t0(0); for (int i = 0; i < 5; i++) t(i == 4, v[i], q); t0(1); t0(0);
    endtask
    task automatic dr(input int n, input logic [32:0] v, output logic [32:0] o); bit q; o = 0;
        t0(1); t0(0); t0(0); for (int i = 0; i < n; i++) begin t(i == n-1, v[i], q); o[i] = q; end t0(1); t0(0);
    endtask
    task automatic d32(input logic [4:0] r, input logic [31:0] v, output logic [31:0] o); logic [32:0] w; ir(r); dr(32, {1'b0, v}, w); o = w[31:0]; endtask
    logic [31:0] prog [0:15], q, a; logic [32:0] w; int bad, miss, served;
    initial begin
        void'($value$plusargs("half=%d", half)); void'($value$plusargs("n=%d", nw));
        fl = $fopen("bus.log", "w");
        foreach (rom[i]) rom[i] = 0; foreach (ram[i]) ram[i] = 0; foreach (prog[i]) prog[i] = 0;
        rom[0] = it('h04, 0, 0, 'hFFFF);                // b .
        prog[0] = it('h0F, 0, 8, 'hFF20);               // lui t0, 0xFF20 (fastdata)
        prog[1] = it('h0F, 0, 9, 'hA000);               // lui t1, 0xA000 (destination)
        prog[2] = it('h0D, 9, 10, 4*(nw-1));            // ori t2, t1, last
        prog[3] = it('h0D, 9, 15, 'h300);               // ori t7, t1, 0x300
        prog[4] = 32'h01E0_0008;                        // jr t7
        ram[192] = it('h23, 8, 11, 0);                  // lw t3, 0(t0)
        ram[193] = it('h2B, 9, 11, 0);                  // sw t3, 0(t1)
        ram[194] = it('h05, 9, 10, 'hFFFD);             // bne t2, t1, loop
        ram[195] = it('h08, 9, 9, 4);                   // addi t1, t1, 4
        ram[196] = it('h04, 0, 0, 'hFFFF);              // b .
        repeat (5) @(posedge clk); trst_n <= 1; repeat (5) @(posedge clk); rst_n <= 1; t0(0);
        d32(5'h0A, 32'h0004_C000, q); d32(5'h0A, 32'h0004_C000, q); d32(5'h0A, 32'h0004_D000, q);
        served = 0;
        for (int k = 0; k < 200; k++) begin
            d32(5'h0A, 32'h0004_C000, q); if (!q[18]) continue;
            d32(5'h08, 0, a);
            if (a[31:4] == 28'hFF20000) break;
            d32(5'h09, prog[a[5:2]], q); d32(5'h0A, 32'h0000_C000, q); served++;
        end
        $display("served %0d, PA %08x", served, a);
        ir(5'h0E); miss = 0;
        for (int k = 0; k < nw; k++) begin
            dr(33, {32'h1000_0000 + 32'(k) * 32'h0101_0101, 1'b0}, w); if (!w[0]) miss++;
        end
        repeat (400) @(posedge clk); bad = 0;
        for (int k = 0; k < nw; k++) if (ram[k] !== 32'h1000_0000 + 32'(k) * 32'h0101_0101) bad++;
        $display("half %0d: %0d words, SPrAcc 0 on %0d, wrong in RAM %0d", half, nw, miss, bad);
        $display("%s", (miss == 0 && bad == 0) ? "[PASS] ml505_cpu_netlist_tb" : "[FAIL] ml505_cpu_netlist_tb");
        $finish;
    end
endmodule
