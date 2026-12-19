// Author: Kyle D. Gilsdorf
`default_nettype none
`timescale 1ns/1ps

module mips32_1x1_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic i_HREADY = 1'b1;
    logic d_HREADY = 1'b1;
    wire i_HSEL;
    wire [31:0] i_HADDR;
    wire i_HWRITE;
    wire [2:0] i_HSIZE;
    wire [1:0] i_HTRANS;
    wire [3:0] i_HPROT;
    wire [31:0] i_HWDATA;
    wire d_HSEL;
    wire [31:0] d_HADDR;
    wire d_HWRITE;
    wire [2:0] d_HSIZE;
    wire [1:0] d_HTRANS;
    wire [3:0] d_HPROT;
    wire [31:0] d_HWDATA;
    logic nmi = 1'b0;
    logic soft_reset = 1'b0;
    wire [3:0] eic_local;
    wire eic_ack;

    always #5ns clk = ~clk;

    // Every FEAT-051 option on, so each one at least elaborates through the wrapper
    mips32_1x1 #(.SHADOW_SETS(4), .EIC_ENABLE(1'b1), .BIG_ENDIAN(1'b1), .EJTAG(1'b1), .MIPS16(1'b1), .SMALL_PAGES(1'b1), .TLB_ENTRIES(32)) u_dut (
        .clk(clk),
        .rst_n(rst_n),
        .i_HSEL(i_HSEL),
        .i_HADDR(i_HADDR),
        .i_HWRITE(i_HWRITE),
        .i_HSIZE(i_HSIZE),
        .i_HTRANS(i_HTRANS),
        .i_HPROT(i_HPROT),
        .i_HWDATA(i_HWDATA),
        .i_HRDATA(32'b0),
        .i_HREADY(i_HREADY),
        .i_HRESP(2'b0),
        .d_HSEL(d_HSEL),
        .d_HADDR(d_HADDR),
        .d_HWRITE(d_HWRITE),
        .d_HSIZE(d_HSIZE),
        .d_HTRANS(d_HTRANS),
        .d_HPROT(d_HPROT),
        .d_HWDATA(d_HWDATA),
        .d_HRDATA(32'b0),
        .d_HREADY(d_HREADY),
        .d_HRESP(2'b0),
        .hw_irq(6'b0),
        .nmi(nmi),
        .soft_reset(soft_reset),
        .dint(1'b0),
        .eic_ss(4'd0),
        .eic_local(eic_local),
        .eic_ack(eic_ack),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst()
    );

    // A rising edge on `request` must send fetch back to the reset vector: the program is
    // all NOPs, so the fetch address otherwise only climbs.
    task automatic expect_restart(ref logic request, input logic [31:0] reset_addr, input string name);
        bit seen = 1'b0;
        repeat (40) @(posedge clk);
        if (i_HADDR == reset_addr)
            $fatal(1, "%s: fetch had not left the reset vector", name);
        request = 1'b1;
        repeat (60) begin
            @(posedge clk);
            if (i_HSEL && i_HTRANS[1] && i_HADDR == reset_addr) seen = 1'b1;
        end
        request = 1'b0;
        if (!seen)
            $fatal(1, "%s: no fetch from the reset vector", name);
    endtask

    initial begin
        logic [31:0] stalled_addr;
        logic [31:0] reset_addr;
        bit fetch_seen = 1'b0;
        repeat (5) @(posedge clk);
        rst_n = 1'b1;

        repeat (100) begin
            @(posedge clk);
            if (i_HSEL && i_HTRANS[1]) begin
                fetch_seen = 1'b1;
                stalled_addr = i_HADDR;
                reset_addr = i_HADDR;
                i_HREADY = 1'b0;
                repeat (4) begin
                    @(posedge clk);
                    if (i_HADDR !== stalled_addr)
                        $fatal(1, "instruction address changed while stalled");
                end
                i_HREADY = 1'b1;
                break;
            end
        end

        if (!fetch_seen)
            $fatal(1, "instruction fetch did not begin");

        expect_restart(nmi, reset_addr, "nmi");
        expect_restart(soft_reset, reset_addr, "soft_reset");
        if ($isunknown({eic_local, eic_ack}))
            $fatal(1, "EIC outputs not driven through the wrapper (%h %b)", eic_local, eic_ack);

        $display("PASS: mips32_1x1 reset, fetch, wait-state, NMI and soft-reset smoke");
        $finish;
    end

    initial begin
        #20us;
        $fatal(1, "mips32_1x1 timeout");
    end
endmodule
`default_nettype wire
