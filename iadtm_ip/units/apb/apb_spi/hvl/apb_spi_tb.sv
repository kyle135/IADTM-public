// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// apb_spi_tb: register checks on a two-chip-select apb_spi, then a second apb_spi with
// the Cyclone IV GX150 board's flash parameters (PCLK:SCLK = 4, SA = 32) reading
// spi_nor_model (peripheral/spi/hvl) through APB the way stage-0 software would: a
// single-lane read, a held 1-4-4 burst, a 1-1-4 read, and a single-lane command after
// quad reads. The model checks contention, undriven lanes, W#/HOLD#, mode bits and
// setup/hold.
//---------------------------------------------------------------------------------------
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
    localparam logic [A-1:0] ADDR_QSPI     = 'h24;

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

    // Second DUT: the board's flash configuration, with spi_nor_model on its lanes
    int                 tgt = 0;                // APB target of the tasks: 0 = u_dut, 1 = u_nor
    logic [O-1:0]       pselx_nor;
    logic               pready_nor;
    logic [D-1:0]       prdata_nor;
    logic               pslverr_nor;
    wire                nor_cs_n, nor_sclk;
    wire  [3:0]         m_io, m_oe, f_io, f_oe, lane_in;
    logic [7:0]         cfg_cmd = '0;
    logic [2:0]         cfg_adr_lanes = '0, cfg_dat_lanes = '0;
    logic [4:0]         cfg_dummy = '0;
    int                 n_cs, n_rise, n_viol;
    wire  [7:0]         rx_cmd;
    wire  [31:0]        rx_adr;
    wire  [127:0]       rx_wdata;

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
        .o_spi_io   (),
        .o_spi_io_oe(),
        .i_spi_io   ({2'b00, spi_miso, 1'b0}),
        .o_irq     (irq)
    );

    apb_spi #(
        .PCLK_IN_MHZ    (20),
        .SPI_CLK_IN_MHZ (5),
        .SC             (8),
        .SA             (32),
        .SD             (32),
        .D              (D),
        .A              (A),
        .O              (O),
        .I              (0),
        .NUM_CS         (1)
    ) u_nor (
        .i_pclk    (pclk),
        .i_presetn (presetn),
        .i_paddr   (paddr),
        .i_pprot   (pprot),
        .i_pselx   (pselx_nor),
        .i_penable (penable),
        .i_pwrite  (pwrite),
        .i_pwdata  (pwdata),
        .i_pstrb   (pstrb),
        .o_pready  (pready_nor),
        .o_prdata  (prdata_nor),
        .o_pslverr (pslverr_nor),
        .o_spi_cs  (nor_cs_n),
        .o_spi_sclk(nor_sclk),
        .o_spi_mosi(),
        .i_spi_miso(lane_in[1]),
        .o_spi_dir (),
        .o_spi_io   (m_io),
        .o_spi_io_oe(m_oe),
        .i_spi_io   (lane_in),
        .o_irq     ()
    );

    assign lane_in = (f_oe & f_io) | (~f_oe & m_oe & m_io);

    // PCLK 10 ns, SCLK = PCLK / 4: half period 20 ns
    spi_nor_model #(.HALF(20.0), .TDIS(3.0)) u_flash (
        .sclk(nor_sclk), .cs_n(nor_cs_n), .m_io(m_io), .m_oe(m_oe), .f_io(f_io), .f_oe(f_oe),
        .cfg_cmd(cfg_cmd), .cfg_adr_lanes(cfg_adr_lanes), .cfg_dat_lanes(cfg_dat_lanes),
        .cfg_dummy(cfg_dummy), .cfg_write(1'b0),
        .n_cs(n_cs), .n_rise(n_rise), .rx_cmd(rx_cmd), .rx_adr(rx_adr), .rx_wdata(rx_wdata),
        .n_viol(n_viol)
    );

    // Same byte stream as spi_nor_model::mem_byte
    function automatic logic [7:0] mem_byte(input logic [31:0] a);
        return (a[7:0] * 8'd37) ^ a[15:8] ^ {a[18:16], 5'b10101} ^ 8'h3C;
    endfunction

    function automatic logic [31:0] mem_word(input logic [31:0] a);
        return {mem_byte(a), mem_byte(a + 1), mem_byte(a + 2), mem_byte(a + 3)};
    endfunction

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
            pselx_nor = '0;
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
            pselx   = (tgt == 0) ? 'b1 : 'b0;
            pselx_nor = (tgt == 1) ? 'b1 : 'b0;
            pwrite  = 1'b1;
            penable = 1'b0;
            pwdata  = data;
            pstrb   = strb;

            @(posedge pclk);
            @(negedge pclk);
            penable = 1'b1;

            @(posedge pclk);
            err = (tgt == 0) ? pslverr : pslverr_nor;
            @(negedge pclk);
            apb_idle();
        end
    endtask

    task automatic apb_read(input logic [A-1:0] addr, output logic [D-1:0] data, output logic err);
        begin
            @(negedge pclk);
            paddr   = addr;
            pselx   = (tgt == 0) ? 'b1 : 'b0;
            pselx_nor = (tgt == 1) ? 'b1 : 'b0;
            pwrite  = 1'b0;
            penable = 1'b0;
            pwdata  = '0;
            pstrb   = {(D/8){1'b1}};

            @(posedge pclk);
            @(negedge pclk);
            penable = 1'b1;

            @(posedge pclk);
            data = (tgt == 0) ? prdata : prdata_nor;
            err  = (tgt == 0) ? pslverr : pslverr_nor;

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

    //-----------------------------------------------------------------------------------
    // Flash reads through APB on u_nor
    //-----------------------------------------------------------------------------------
    task automatic nor_word(input string lbl, input logic [31:0] exp);
        logic [31:0] rd;
        logic err;
        apb_write(ADDR_CTRL, 32'h0000_0001, 4'hF, err);
        wait_not_busy();
        apb_read(ADDR_RDATA, rd, err);
        check_equal(lbl, exp, rd);
    endtask

    task automatic nor_reads;
        logic [31:0] rd;
        logic        err;
        int          n_cs0;
        logic [31:0] a;
        tgt = 1;

        // Single-lane read (1-1-1, no dummy clocks)
        a = 32'h00AB_CDE1;
        cfg_cmd = 8'h13; cfg_adr_lanes = 3'd1; cfg_dat_lanes = 3'd1; cfg_dummy = 5'd0;
        n_cs0 = n_cs;
        apb_write(ADDR_CMD, 32'h0000_0013, 4'hF, err);
        apb_write(ADDR_ADR, a, 4'hF, err);
        apb_write(ADDR_PHASE_EN, 32'h0000_0003, 4'hF, err);
        nor_word("NOR 1-1-1 read", mem_word(a));
        check_bit("NOR 1-1-1: one CS assertion", 1'b1, n_cs == n_cs0 + 1);
        check_equal("NOR 1-1-1: clocks", 32'd72, 32'(n_rise));

        // Held 1-4-4 burst of 8 words: QSPI = DUMMY 10, CS_HOLD, DAT_QUAD, ADR_QUAD
        a = 32'h0012_3455;
        cfg_cmd = 8'hEC; cfg_adr_lanes = 3'd4; cfg_dat_lanes = 3'd4; cfg_dummy = 5'd10;
        n_cs0 = n_cs;
        apb_write(ADDR_QSPI, (32'd10 << 3) | 32'h7, 4'hF, err);
        check_bit("QSPI write no pslverr", 1'b0, err);
        apb_write(ADDR_CMD, 32'h0000_00EC, 4'hF, err);
        apb_write(ADDR_ADR, a, 4'hF, err);
        for (int w = 0; w < 8; w++) begin
            nor_word($sformatf("NOR 1-4-4 burst word %0d", w), mem_word(a + 32'(4 * w)));
            apb_read(ADDR_STATUS, rd, err);
            check_equal($sformatf("NOR 1-4-4 burst word %0d: STATUS CS held", w), 32'h0000_0002, rd);
        end
        apb_write(ADDR_QSPI, (32'd10 << 3) | 32'h3, 4'hF, err);   // clear CS_HOLD
        apb_read(ADDR_STATUS, rd, err);
        check_equal("NOR 1-4-4 burst: STATUS after release", 32'h0000_0000, rd);
        check_bit("NOR 1-4-4 burst: CS released", 1'b1, nor_cs_n);
        check_bit("NOR 1-4-4 burst: one CS assertion", 1'b1, n_cs == n_cs0 + 1);
        check_equal("NOR 1-4-4 burst: clocks", 32'(8 + 8 + 10 + 8 * 8), 32'(n_rise));
        check_equal("NOR 1-4-4 burst: address", a, rx_adr);

        // 1-1-4 read, one word
        a = 32'h01FF_FFFC;
        cfg_cmd = 8'h6C; cfg_adr_lanes = 3'd1; cfg_dat_lanes = 3'd4; cfg_dummy = 5'd8;
        apb_write(ADDR_QSPI, (32'd8 << 3) | 32'h2, 4'hF, err);
        apb_write(ADDR_CMD, 32'h0000_006C, 4'hF, err);
        apb_write(ADDR_ADR, a, 4'hF, err);
        nor_word("NOR 1-1-4 read", mem_word(a));
        check_equal("NOR 1-1-4: clocks", 32'(8 + 32 + 8 + 8), 32'(n_rise));

        // Single-lane command + data after the quad reads (address phase skipped)
        cfg_cmd = 8'h05; cfg_adr_lanes = 3'd0; cfg_dat_lanes = 3'd1; cfg_dummy = 5'd0;
        apb_write(ADDR_QSPI, 32'h0000_0000, 4'hF, err);
        apb_write(ADDR_CMD, 32'h0000_0005, 4'hF, err);
        apb_write(ADDR_PHASE_EN, 32'h0000_0002, 4'hF, err);
        nor_word("NOR 1-0-1 read after quad", mem_word(32'h0));
        check_equal("NOR 1-0-1: clocks", 32'd40, 32'(n_rise));

        tgt = 0;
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

        // QSPI register: resets to 0 (single lane), fields read back, byte 0 only
        apb_read(ADDR_QSPI, rd, err);
        check_bit("QSPI no pslverr", 1'b0, err);
        check_equal("QSPI reset value", 32'h0000_0000, rd);
        apb_write(ADDR_QSPI, 32'hFFFF_FFFB, 4'hF, err);
        apb_read(ADDR_QSPI, rd, err);
        check_equal("QSPI readback (DUMMY=31, DAT_QUAD, ADR_QUAD)", 32'h0000_00FB, rd);
        apb_write(ADDR_QSPI, 32'h0000_0000, 4'b1110, err);
        apb_read(ADDR_QSPI, rd, err);
        check_equal("QSPI ignores bytes 1-3", 32'h0000_00FB, rd);
        apb_write(ADDR_QSPI, 32'h0000_0000, 4'hF, err);
        apb_read(ADDR_STATUS, rd, err);
        check_equal("STATUS idle, CS not held", 32'h0000_0000, rd);

        nor_reads();

        check_bit("flash model: no violations", 1'b1, n_viol == 0);
        $display("[SUMMARY] apb_spi_tb: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count > 0)
            $finish(1);
        else
            $finish(0);
    end

endmodule : apb_spi_tb
