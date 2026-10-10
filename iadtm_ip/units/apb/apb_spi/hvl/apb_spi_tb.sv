`default_nettype none
`timescale 1ns/1ps

module apb_spi_tb;
    localparam int D = 32;
    localparam int A = 8;
    localparam int O = 1;
    localparam int NUM_CS = 2;

    localparam logic [A-1:0] ADDR_CMD      = 'h00;
    localparam logic [A-1:0] ADDR_ADR      = 'h04;
    localparam logic [A-1:0] ADDR_WDATA    = 'h08;
    localparam logic [A-1:0] ADDR_RDATA    = 'h0C;
    localparam logic [A-1:0] ADDR_CTRL     = 'h10;
    localparam logic [A-1:0] ADDR_STATUS   = 'h14;
    localparam logic [A-1:0] ADDR_CS_SEL   = 'h18;
    localparam logic [A-1:0] ADDR_PHASE_EN = 'h1C;
    localparam logic [A-1:0] ADDR_IRQ      = 'h20;

    logic pclk;
    logic presetn;

    logic [A-1:0]       paddr;
    logic [2:0]         pprot;
    logic [O-1:0]       pselx;
    logic               penable;
    logic               pwrite;
    logic [D-1:0]       pwdata;
    logic [(D/8)-1:0]   pstrb;
    logic               pready;
    logic [D-1:0]       prdata;
    logic               pslverr;

    logic [NUM_CS-1:0]  spi_cs;
    logic               spi_sclk;
    logic               spi_mosi;
    logic               spi_miso;
    logic               spi_dir;
    logic               irq;

    int pass_count = 0;
    int fail_count = 0;

    apb_spi #(
        .PCLK_IN_MHZ    (100),
        .SPI_CLK_IN_MHZ (10),
        .D              (D),
        .A              (A),
        .O              (O),
        .I              (0),
        .NUM_CS         (NUM_CS)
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
        .o_spi_cs  (spi_cs),
        .o_spi_sclk(spi_sclk),
        .o_spi_mosi(spi_mosi),
        .i_spi_miso(spi_miso),
        .o_spi_dir (spi_dir),
        .o_irq     (irq)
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

    task automatic apb_write(input logic [A-1:0] addr, input logic [D-1:0] data, input logic [(D/8)-1:0] strb, output logic err);
        begin
            @(negedge pclk);
            paddr   = addr;
            pselx   = 'b1;
            pwrite  = 1'b1;
            penable = 1'b0;
            pwdata  = data;
            pstrb   = strb;

            @(posedge pclk);
            @(negedge pclk);
            penable = 1'b1;

            @(posedge pclk);
            err = pslverr;
            @(negedge pclk);
            apb_idle();
        end
    endtask

    task automatic apb_read(input logic [A-1:0] addr, output logic [D-1:0] data, output logic err);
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
            err  = pslverr;

            @(negedge pclk);
            apb_idle();
        end
    endtask

    task automatic wait_not_busy;
        logic [31:0] rd;
        logic err;
        int timeout;
        logic idle;
        begin
            timeout = 0;
            idle    = 1'b0;
            while (!idle && timeout < 3000) begin
                apb_read(ADDR_STATUS, rd, err);
                if (!err && (rd[0] == 1'b0)) idle = 1'b1;
                else                         timeout++;
            end
            if (!idle) begin
                $display("[FAIL] timeout waiting for STATUS.busy to clear");
                fail_count++;
            end
        end
    endtask

    initial begin
        logic [31:0] rd;
        logic err;

        $dumpfile("apb_spi.vcd");
        $dumpvars(0, apb_spi_tb);

        apb_idle();
        spi_miso = 1'b0;
        presetn  = 1'b0;

        repeat (4) @(posedge pclk);
        presetn = 1'b1;
        repeat (2) @(posedge pclk);

        apb_write(ADDR_CMD, 32'h0000_0001, 4'hF, err);
        check_bit("write CMD no error", 1'b0, err);
        apb_read(ADDR_CMD, rd, err);
        check_equal("readback CMD", 32'h0000_0001, rd);

        apb_write(ADDR_ADR, 32'h0000_00A5, 4'hF, err);
        apb_read(ADDR_ADR, rd, err);
        check_equal("readback ADR", 32'h0000_00A5, rd);

        apb_write(ADDR_WDATA, 32'hDEAD_BEEF, 4'hF, err);
        apb_read(ADDR_WDATA, rd, err);
        check_equal("readback WDATA", 32'hDEAD_BEEF, rd);

        apb_write(ADDR_CS_SEL, 32'h0000_0001, 4'hF, err);
        apb_read(ADDR_CS_SEL, rd, err);
        check_equal("readback CS_SEL", 32'h0000_0001, rd);

        apb_write(ADDR_PHASE_EN, 32'h0000_0003, 4'hF, err);
        apb_read(ADDR_PHASE_EN, rd, err);
        check_equal("readback PHASE_EN", 32'h0000_0003, rd);

        apb_write(ADDR_IRQ, 32'h0000_0002, 4'hF, err);
        apb_write(ADDR_CTRL, 32'h0000_0001, 4'hF, err);
        wait_not_busy();

        apb_read(ADDR_IRQ, rd, err);
        check_bit("IRQ pending set after done", 1'b1, rd[0]);
        check_bit("IRQ output asserted", 1'b1, irq);

        apb_write(ADDR_IRQ, 32'h0000_0001, 4'hF, err);
        apb_read(ADDR_IRQ, rd, err);
        check_bit("IRQ pending cleared", 1'b0, rd[0]);
        check_bit("IRQ output cleared", 1'b0, irq);

        apb_write(ADDR_WDATA, 32'h1122_3344, 4'b0001, err);
        apb_read(ADDR_WDATA, rd, err);
        check_equal("byte strobe write", 32'hDEAD_BE44, rd);

        apb_read(8'h7C, rd, err);
        check_bit("invalid read pslverr", 1'b1, err);
        apb_write(8'h7C, 32'hCAFE_BABE, 4'hF, err);
        check_bit("invalid write pslverr", 1'b1, err);

        $display("[SUMMARY] apb_spi_tb: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count > 0)
            $finish(1);
        else
            $finish(0);
    end

endmodule : apb_spi_tb
