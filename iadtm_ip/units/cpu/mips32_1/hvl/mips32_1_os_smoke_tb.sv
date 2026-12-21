// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module mips32_1_os_smoke_tb;
    localparam int A = 32;
    localparam int D = 32;
    localparam int O = 5;
    localparam int ROM_WORDS = 16384;
    localparam logic [31:0] ROM_BASE = 32'h1FC0_0000;
    localparam logic [31:0] UART_DATA_PADDR = 32'h0000_0040;
    localparam logic [31:0] UART_STAT_PADDR = 32'h0000_0044;

    logic i_clk = 1'b0;
    logic i_rst_n = 1'b0;

    logic         i_HSEL;
    logic         i_HWRITE;
    logic [1:0]   i_HTRANS;
    logic [2:0]   i_HSIZE;
    logic [3:0]   i_HPROT;
    logic [A-1:0] i_HADDR;
    logic [D-1:0] i_HWDATA;
    logic [D-1:0] i_HRDATA;
    logic         i_HREADY;

    logic         d_HSEL;
    logic         d_HWRITE;
    logic [1:0]   d_HTRANS;
    logic [2:0]   d_HSIZE;
    logic [3:0]   d_HPROT;
    logic [A-1:0] d_HADDR;
    logic [D-1:0] d_HWDATA;
    logic [D-1:0] d_HRDATA;
    logic         d_HREADY;

    logic [5:0] hw_irq;

    logic [31:0] rom [0:ROM_WORDS-1];
    logic [31:0] dmem [0:1023];

    logic        i_pending;
    logic [31:0] i_pending_addr;

    logic        d_pending;
    logic        d_pending_write;
    logic [31:0] d_pending_addr;
    logic [31:0] d_pending_wdata;
    logic        d_have_wdata;

    integer pass_count = 0;
    integer tx_count = 0;
    string  tx_text = "";

    string hex_file;

    always #5 i_clk = ~i_clk;

    initial begin
        hex_file = "hvl/rom/mips32_os_min.hex";
        void'($value$plusargs("HEX_FILE=%s", hex_file));
        $display("[mips32_1_os_smoke_tb] loading HEX_FILE=%s", hex_file);
        $readmemh(hex_file, rom);

        i_HREADY = 1'b1;
        d_HREADY = 1'b1;
        i_HRDATA = 32'h0000_0000;
        d_HRDATA = 32'h0000_0000;
        hw_irq   = 6'b000000;

        i_pending = 1'b0;
        d_pending = 1'b0;
        d_have_wdata = 1'b0;

        repeat (10) @(posedge i_clk);
        i_rst_n = 1'b1;

        repeat (30000) @(posedge i_clk);

        $display("\n[mips32_1_os_smoke_tb] tx_count=%0d", tx_count);
        if (tx_text == "OS\n") begin
            $display("[mips32_1_os_smoke_tb] PASS: firmware emitted UART output");
            pass_count = pass_count + 1;
        end else begin
            $display("[mips32_1_os_smoke_tb] FAIL: UART output was not \"OS\\n\" (%0d bytes)", tx_count);
        end

        if (dmem[0] == 32'h5A5A5A5A) begin
            $display("[mips32_1_os_smoke_tb] PASS: DDR probe pattern observed");
            pass_count = pass_count + 1;
        end else begin
            $display("[mips32_1_os_smoke_tb] FAIL: DDR probe pattern missing (dmem[0]=%08h)", dmem[0]);
        end

        $display("[mips32_1_os_smoke_tb] summary_pass=%0d/2", pass_count);
        // A failed check must fail the run: make only sees the exit status (BUG-079).
        if (pass_count != 2) $fatal(1, "[mips32_1_os_smoke_tb] SIMULATION FAIL");
        $finish;
    end

    always_ff @(posedge i_clk) begin
        if (i_pending) begin
            if ((i_pending_addr >= ROM_BASE) && (i_pending_addr < (ROM_BASE + ROM_WORDS*4)))
                i_HRDATA <= rom[(i_pending_addr - ROM_BASE) >> 2];
            else
                i_HRDATA <= 32'h0000_0000;
            i_pending <= 1'b0;
        end

        if (i_HSEL && i_HTRANS[1] && !i_HWRITE) begin
            i_pending_addr <= i_HADDR;
            i_pending <= 1'b1;
        end
    end

    always_ff @(posedge i_clk) begin
        // AHB: write data is valid in the data phase, the cycle after the address phase.
        // (Until 2026-12-09 this sampled one cycle later, after the core had dropped
        // HWDATA, so every write stored 0: VER-041.)
        if (d_pending && d_pending_write && !d_have_wdata) begin
            d_pending_wdata <= d_HWDATA;
            d_have_wdata <= 1'b1;
        end

        if (d_pending && ((!d_pending_write) || d_have_wdata)) begin
            if (d_pending_write) begin
                if (d_pending_addr == UART_DATA_PADDR) begin
                    $write("%c", d_pending_wdata[7:0]);
                    tx_count <= tx_count + 1;
                    tx_text = {tx_text, string'(d_pending_wdata[7:0])};
                end else begin
                    dmem[d_pending_addr >> 2] <= d_pending_wdata;
                end
            end else begin
                if (d_pending_addr == UART_STAT_PADDR)
                    d_HRDATA <= 32'h0000_0001;
                else
                    d_HRDATA <= dmem[d_pending_addr >> 2];
            end
            d_pending <= 1'b0;
            d_have_wdata <= 1'b0;
        end

        if (d_HSEL && d_HTRANS[1]) begin
            d_pending_addr  <= d_HADDR;
            d_pending_write <= d_HWRITE;
            d_pending       <= 1'b1;
            d_have_wdata    <= 1'b0;
        end
    end

    mips32_1 #(.A(A), .D(D), .O(O)) u_dut (
        .i_clk(i_clk),
        .i_rst_n(i_rst_n),
        .ll_invalidate(1'b0),
        .i_HSEL(i_HSEL),
        .i_HWRITE(i_HWRITE),
        .i_HTRANS(i_HTRANS),
        .i_HSIZE(i_HSIZE),
        .i_HPROT(i_HPROT),
        .i_HADDR(i_HADDR),
        .i_HWDATA(i_HWDATA),
        .i_HRDATA(i_HRDATA),
        .i_HREADY(i_HREADY), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL),
        .d_HWRITE(d_HWRITE),
        .d_HTRANS(d_HTRANS),
        .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT),
        .d_HADDR(d_HADDR),
        .d_HWDATA(d_HWDATA),
        .d_HRDATA(d_HRDATA),
        .d_HREADY(d_HREADY), .d_HRESP(1'b0),
        .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(), .perf_ext(4'h0), .hw_irq(hw_irq), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .i_cop2_rdat(32'h0), .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),   // no CP2
        .i_iline_hit(1'b0),
        .i_iline_data('0),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst()
    );

endmodule
`default_nettype wire
