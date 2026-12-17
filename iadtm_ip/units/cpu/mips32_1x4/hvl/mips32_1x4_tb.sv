// Author: Kyle D. Gilsdorf
`default_nettype none
`timescale 1ns/1ps

module mips32_1x4_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic i_HREADY = 1'b1;
    logic d_HREADY = 1'b1;
    logic [5:0] hw_irq = 6'b0;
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

    always #5ns clk = ~clk;

    mips32_1x4 u_dut (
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
        .d_HSEL(d_HSEL),
        .d_HADDR(d_HADDR),
        .d_HWRITE(d_HWRITE),
        .d_HSIZE(d_HSIZE),
        .d_HTRANS(d_HTRANS),
        .d_HPROT(d_HPROT),
        .d_HWDATA(d_HWDATA),
        .d_HRDATA(32'b0),
        .d_HREADY(d_HREADY),
        .hw_irq(hw_irq), .nmi('0), .soft_reset('0), .dint('0),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst()
    );

    initial begin
        logic [3:0] serviced = 4'b0;
        logic [31:0] stalled_addr;
        logic [1:0] stalled_grant;

        repeat (8) @(posedge clk);
        if ($isunknown({i_HSEL, i_HWRITE, i_HTRANS, d_HSEL, d_HWRITE, d_HTRANS}))
            $fatal(1, "unknown AHB control output during reset");

        rst_n = 1'b1;
        repeat (2000) begin
            @(posedge clk);
            if (i_HSEL && i_HREADY && i_HTRANS[1])
                serviced[u_dut.u_i_arbiter.grant] = 1'b1;
            if (&serviced)
                break;
        end
        if (serviced != 4'b1111)
            $fatal(1, "not all instruction clients were serviced: %b", serviced);

        // Wait states: HREADY changes on the falling edge, and the bench looks at the bus
        // on falling edges, so no rising edge races the bench. (HREADY set low just after
        // a rising edge let the arbiter see it high or low at that edge depending on the
        // order the simulator ran the processes; Questa moved the grant there.)
        @(negedge clk iff i_HSEL && i_HTRANS[1]);
        i_HREADY = 1'b0;
        #1ns;
        stalled_addr = i_HADDR;
        stalled_grant = u_dut.u_i_arbiter.grant;
        repeat (4) begin
            @(negedge clk);
            if (i_HADDR !== stalled_addr)
                $fatal(1, "instruction address changed while stalled");
            if (u_dut.u_i_arbiter.grant !== stalled_grant)
                $fatal(1, "instruction grant changed while stalled");
        end
        i_HREADY = 1'b1;

        $display("PASS: mips32_1x4 four-client fairness and wait-state smoke");
        $finish;
    end

    initial begin
        #100us;
        $fatal(1, "mips32_1x4 timeout");
    end
endmodule

`default_nettype wire
