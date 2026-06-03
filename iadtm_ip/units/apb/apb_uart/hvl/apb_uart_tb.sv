`default_nettype none
`timescale 1ns/1ps

module apb_uart_tb;
    localparam int D = 32;
    localparam int A = 8;
    localparam int O = 1;

    localparam logic [A-1:0] ADDR_TXDATA = 'h00;
    localparam logic [A-1:0] ADDR_BAUD   = 'h04;
    localparam logic [A-1:0] ADDR_CTRL   = 'h08;
    localparam logic [A-1:0] ADDR_STATUS = 'h0C;

    logic pclk;
    logic presetn;

    logic [A-1:0]         paddr;
    logic [2:0]           pprot;
    logic [O-1:0]         pselx;
    logic                 penable;
    logic                 pwrite;
    logic [D-1:0]         pwdata;
    logic [(D/8)-1:0]     pstrb;
    logic                 pready;
    logic [D-1:0]         prdata;
    logic                 pslverr;

    logic txd;
    logic rxd;

    int pass_count = 0;
    int fail_count = 0;

    apb_uart #(
        .CLK_FREQ(1_000_000),
        .D(D),
        .A(A),
        .O(O),
        .I(0)
    ) u_dut (
        .i_pclk    (pclk),
        .i_presetn (presetn),
        .i_paddr   (paddr),
        .i_pprot   (pprot),
        .i_pselx   (pselx),
        .i_penable (penable),
        .i_pwrite  (pwrite),
        .i_pwdata  (pwdata),
        .i_pstrb   (pstrb),
        .o_pready  (pready),
        .o_prdata  (prdata),
        .o_pslverr (pslverr),
        .o_txd     (txd),
        .i_rxd     (rxd)
    );

    initial pclk = 1'b0;
    always #5ns pclk = ~pclk;

    task automatic check_equal(input string lbl, input logic [31:0] exp, input logic [31:0] got);
        if (exp !== got) begin
            $display("[FAIL] %s expected=0x%08h got=0x%08h", lbl, exp, got);
            fail_count++;
        end else begin
            $display("[PASS] %s value=0x%08h", lbl, got);
            pass_count++;
        end
    endtask

    task automatic check_bit(input string lbl, input logic exp, input logic got);
        if (exp !== got) begin
            $display("[FAIL] %s expected=%0b got=%0b", lbl, exp, got);
            fail_count++;
        end else begin
            $display("[PASS] %s value=%0b", lbl, got);
            pass_count++;
        end
    endtask

    task automatic apb_idle;
        begin
            paddr   = '0;
            pprot   = '0;
            pselx   = '0;
            penable = 1'b0;
            pwrite  = 1'b0;
            pwdata  = '0;
            pstrb   = {(D/8){1'b1}};
        end
    endtask

    task automatic apb_write(input logic [A-1:0] addr, input logic [D-1:0] data);
        begin
            @(negedge pclk);
            paddr   = addr;
            pselx   = 'b1;
            pwrite  = 1'b1;
            penable = 1'b0;
            pwdata  = data;
            pstrb   = {(D/8){1'b1}};

            @(posedge pclk);
            @(negedge pclk);
            penable = 1'b1;

            @(posedge pclk);
            @(negedge pclk);
            apb_idle();
        end
    endtask

    task automatic apb_read(input logic [A-1:0] addr, output logic [D-1:0] data);
        begin
            @(negedge pclk);
            paddr   = addr;
            pselx   = 'b1;
            pwrite  = 1'b0;
            penable = 1'b0;
            pwdata  = '0;
            pstrb   = {(D/8){1'b1}};

            @(posedge pclk);
            @(negedge pclk);
            penable = 1'b1;

            @(posedge pclk);
            data = prdata;

            @(negedge pclk);
            apb_idle();
        end
    endtask

    initial begin
        logic [31:0] rd;
        int wait_cycles;

        $dumpfile("apb_uart.vcd");
        $dumpvars(0, apb_uart_tb);

        apb_idle();
        presetn = 1'b0;
        rxd     = 1'b1;

        repeat (4) @(posedge pclk);
        presetn = 1'b1;
        repeat (2) @(posedge pclk);

        check_bit("txd idle high", 1'b1, txd);

        apb_write(ADDR_BAUD, 32'd9600);
        apb_read(ADDR_BAUD, rd);
        check_equal("baud readback", 32'd9600, rd);

        apb_write(ADDR_TXDATA, 32'h0000_00A5);
        apb_read(ADDR_TXDATA, rd);
        check_equal("txdata readback", 32'h0000_00A5, rd);

        apb_write(ADDR_CTRL, 32'h0000_010F); // start + ctrl fields
        apb_read(ADDR_CTRL, rd);
        check_equal("ctrl readback", 32'h0000_000F, rd);

        wait_cycles = 0;
        while ((txd !== 1'b0) && (wait_cycles < 2000)) begin
            @(posedge pclk);
            wait_cycles++;
        end
        check_bit("start bit observed", 1'b0, txd);

        apb_read(8'h7C, rd);
        check_bit("invalid read pslverr", 1'b1, pslverr);

        $display("[SUMMARY] apb_uart_tb: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count > 0)
            $finish(1);
        else
            $finish(0);
    end

endmodule : apb_uart_tb
