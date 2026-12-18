// Author: Kyle D. Gilsdorf
// ═══════════════════════════════════════════════════════════════════════════════════════
// ml505_ejtag_tunnel_tb: OpenOCD -> ejtag_bridge.py -> USER3 -> mips32_1x1's TAP (FEAT-086)
//
// The ML505's path from a JTAG probe to the CPU, in Verilator: scan_server.cpp takes DR
// scans from host/ejtag_bridge.py on the TCP port given by +port=N and plays each through
// the BSCAN_VIRTEX5 model into ml505_ejtag_tunnel, as the FPGA's TAP would with USER3
// selected (TCK 6 MHz). The tunnel drives mips32_1x1 (EJTAG = 1) at 25 MHz, as on the
// board. The bridge serves OpenOCD's remote_bitbang, and OpenOCD runs the same
// mips32_1 checks as the core's own bench (hvl/ocd/ocd_check.tcl in mips32_1).
// SRST from OpenOCD resets the CPU, as in fpga_top.
//
// Memory: ROM at 0x1FC0_0000 (64 words, a loop counting the word at 0xA000_0100 up),
// RAM at 0x0000_0000 (1 KB, byte lanes from HSIZE and HADDR).
// ═══════════════════════════════════════════════════════════════════════════════════════
`timescale 1ns/1ps
module ml505_ejtag_tunnel_tb #(parameter int HALF = 12);   // HALF: the tunnel's TCK half period in core clocks (-GHALF=N)
    import "DPI-C" function int  scan_open(input int port);
    import "DPI-C" function int  scan_poll();
    import "DPI-C" function int  scan_bit_in(input int i);
    import "DPI-C" function void scan_bit_out(input int i, input int b);
    import "DPI-C" function void scan_reply();

    logic clk = 1'b0, por_n = 1'b0;
    always #20 clk = ~clk;                      // 25 MHz, the ML505 system clock
    wire  tck, tms, tdi, trst_n, srst, tdo, tdo_oe;
    wire  rst_n = por_n && !srst;

    logic        i_HSEL, i_HWRITE, d_HSEL, d_HWRITE;
    logic [1:0]  i_HTRANS, d_HTRANS;
    logic [2:0]  i_HSIZE, d_HSIZE;
    logic [3:0]  i_HPROT, d_HPROT;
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

    ml505_ejtag_tunnel #(.HALF(HALF)) u_tunnel (
        .i_clk(clk), .i_rst_n(por_n),
        .o_tck(tck), .o_tms(tms), .o_tdi(tdi), .o_trst_n(trst_n), .o_srst(srst),
        .i_tdo(tdo), .i_tdo_oe(tdo_oe));

    mips32_1x1 #(.ADDR_BITS(32), .DATA_BITS(32), .EJTAG(1'b1)) u_cpu (
        .clk(clk), .rst_n(rst_n),
        .i_HSEL(i_HSEL), .i_HADDR(i_HADDR), .i_HWRITE(i_HWRITE), .i_HSIZE(i_HSIZE),
        .i_HTRANS(i_HTRANS), .i_HPROT(i_HPROT), .i_HWDATA(i_HWDATA), .i_HRDATA(i_HRDATA),
        .i_HREADY(1'b1), .i_HRESP(2'b00),
        .d_HSEL(d_HSEL), .d_HADDR(d_HADDR), .d_HWRITE(d_HWRITE), .d_HSIZE(d_HSIZE),
        .d_HTRANS(d_HTRANS), .d_HPROT(d_HPROT), .d_HWDATA(d_HWDATA), .d_HRDATA(d_HRDATA),
        .d_HREADY(1'b1), .d_HRESP(2'b00),
        .hw_irq(6'h0), .nmi(1'b0), .soft_reset(1'b0), .dint(1'b0), .eic_ss(4'h0),
        .eic_local(), .eic_ack(),
        .ej_tck(tck), .ej_tms(tms), .ej_tdi(tdi), .ej_trst_n(trst_n),
        .ej_tdo(tdo), .ej_tdo_oe(tdo_oe), .ej_prrst(), .ej_perrst());

    function automatic logic [31:0] it(input int op, input int rs, input int rt, input int imm);
        return {6'(op), 5'(rs), 5'(rt), 16'(imm)};
    endfunction

    // One DR scan through the user register, the FPGA's TCK at 6 MHz
    localparam realtime TH = 83.0;
    task automatic dr_scan(input int n);
        bscan_sim_pkg::sel = 1'b1;
        bscan_sim_pkg::capture = 1'b1;
        #TH bscan_sim_pkg::drck = 1'b1;
        #TH bscan_sim_pkg::drck = 1'b0;
        bscan_sim_pkg::capture = 1'b0;
        bscan_sim_pkg::shift = 1'b1;
        for (int i = 0; i < n; i++) begin
            scan_bit_out(i, int'(bscan_sim_pkg::tdo));
            bscan_sim_pkg::tdi = 1'(scan_bit_in(i));
            #TH bscan_sim_pkg::drck = 1'b1;
            #TH bscan_sim_pkg::drck = 1'b0;
        end
        bscan_sim_pkg::shift = 1'b0;
        #TH bscan_sim_pkg::update = 1'b1;       // Exit1-DR, then Update-DR
        #TH bscan_sim_pkg::update = 1'b0;       // Run-Test/Idle
        #TH;
    endtask

    initial begin
        int port, n, scans;
        if (!$value$plusargs("port=%d", port)) port = 44860;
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
        scans = 0;
        if (scan_open(port) != 0) $fatal(1, "no bridge");
        #200 por_n = 1'b1;
        forever begin
            repeat (16) @(posedge clk);
            n = scan_poll();
            if (n < 0) begin
                $display("[ml505_ejtag_tunnel_tb] bridge quit at %0t after %0d scans; RAM[0x100] = %0d",
                         $time, scans, ram[64]);
                $finish;
            end
            if (n > 0) begin
                dr_scan(n);
                scan_reply();
                scans++;
            end
        end
    end
endmodule
