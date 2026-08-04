//---------------------------------------------------------------------------------------
//  apb_sdram_tb.sv - APB register smoke test for apb_sdram.
//  Exercises reset defaults, APB register read/write plumbing, and APB error behavior.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module apb_sdram_tb;
    localparam int D = 32;
    localparam int A = 8;
    localparam int O = 8;
    localparam int I = 5;

    localparam logic [A-1:0] ADDR_ID     = 'h00;
    localparam logic [A-1:0] ADDR_STATUS = 'h04;
    localparam logic [A-1:0] ADDR_CTRL   = 'h08;
    localparam logic [A-1:0] ADDR_ADDR   = 'h0C;
    localparam logic [A-1:0] ADDR_WDATA  = 'h10;
    localparam logic [A-1:0] ADDR_WSTRB  = 'h14;
    localparam logic [A-1:0] ADDR_RDATA  = 'h18;
    localparam logic [31:0]  REG_ID      = 32'h5344_524D;

    logic               pclk, presetn;
    logic [A-1:0]       paddr;
    logic [2:0]         pprot;
    logic [O-1:0]       pselx;
    logic               penable, pwrite;
    logic [D-1:0]       pwdata;
    logic [(D/8)-1:0]   pstrb;
    logic               pready;
    logic [D-1:0]       prdata;
    logic               pslverr;

    logic               sdclk;
    wire                sd_clk;
    wire                sd_cke;
    wire                sd_cs_n;
    wire                sd_ras_n;
    wire                sd_cas_n;
    wire                sd_we_n;
    wire                sd_ldqm;
    wire                sd_udqm;
    wire [1:0]          sd_bs;
    wire [11:0]         sd_a;
    tri  [15:0]         sd_dq;

    int pass_count = 0;
    int fail_count = 0;

    apb_sdram #(.D(D), .A(A), .O(O), .I(I), .SD_ASYNC(1'b0)) dut (
        .i_pclk(pclk), .i_presetn(presetn),
        .i_paddr(paddr), .i_pprot(pprot), .i_pselx(pselx),
        .i_penable(penable), .i_pwrite(pwrite), .i_pwdata(pwdata), .i_pstrb(pstrb),
        .o_pready(pready), .o_prdata(prdata), .o_pslverr(pslverr),
        .i_sdclk(sdclk), .o_sd_clk(sd_clk), .o_sd_cke(sd_cke), .o_sd_cs_n(sd_cs_n),
        .o_sd_ras_n(sd_ras_n), .o_sd_cas_n(sd_cas_n), .o_sd_we_n(sd_we_n),
        .o_sd_ldqm(sd_ldqm), .o_sd_udqm(sd_udqm), .o_sd_bs(sd_bs), .o_sd_a(sd_a),
        .io_sd_dq(sd_dq)
    );

    initial pclk = 1'b0;
    always #5 pclk = ~pclk;

    initial sdclk = 1'b0;
    always #5 sdclk = ~sdclk;

    assign sd_dq = 16'hzzzz;

    task automatic apb_write(input logic [A-1:0] a, input logic [D-1:0] d, input logic [(D/8)-1:0] st = '1);
        begin
            @(posedge pclk);
            paddr <= a; pwdata <= d; pstrb <= st; pwrite <= 1'b1; pselx <= (O'(1) << I); penable <= 1'b0;
            @(posedge pclk);
            penable <= 1'b1;
            @(posedge pclk);
            penable <= 1'b0; pselx <= '0; pwrite <= 1'b0; pstrb <= '0;
        end
    endtask

    task automatic apb_read(input logic [A-1:0] a, output logic [D-1:0] d);
        begin
            @(posedge pclk);
            paddr <= a; pwrite <= 1'b0; pselx <= (O'(1) << I); penable <= 1'b0;
            @(posedge pclk);
            penable <= 1'b1;
            @(posedge pclk);
            d = prdata;
            penable <= 1'b0; pselx <= '0;
        end
    endtask

    task automatic check_eq(input string name, input logic [31:0] got, exp);
        begin
            if (got === exp) begin
                pass_count++;
                $display("[PASS] %s = 0x%08x", name, got);
            end else begin
                fail_count++;
                $display("[FAIL] %s = 0x%08x (exp 0x%08x)", name, got, exp);
            end
        end
    endtask

    task automatic check_bit(input string name, input logic got, exp);
        begin
            if (got === exp) begin
                pass_count++;
                $display("[PASS] %s = %0d", name, got);
            end else begin
                fail_count++;
                $display("[FAIL] %s = %0d (exp %0d)", name, got, exp);
            end
        end
    endtask

    logic [D-1:0] rd;
    initial begin
        presetn = 1'b0;
        paddr = '0;
        pprot = '0;
        pselx = '0;
        penable = 1'b0;
        pwrite = 1'b0;
        pwdata = '0;
        pstrb = '0;

        repeat (5) @(posedge pclk);
        presetn = 1'b1;
        repeat (2) @(posedge pclk);

        apb_read(ADDR_ID, rd);       check_eq("ID", rd, REG_ID);
        apb_read(ADDR_CTRL, rd);     check_eq("CTRL reset", rd[1], 1'b0);
        apb_read(ADDR_ADDR, rd);     check_eq("ADDR reset", rd[24:0], 25'd0);
        apb_read(ADDR_WDATA, rd);    check_eq("WDATA reset", rd[15:0], 16'd0);
        apb_read(ADDR_WSTRB, rd);    check_eq("WSTRB reset", rd[1:0], 2'b11);
        apb_read(ADDR_RDATA, rd);    check_eq("RDATA reset", rd[15:0], 16'd0);

        apb_write(ADDR_CTRL, 32'h0000_0002);
        apb_read (ADDR_CTRL, rd);    check_eq("CTRL write/read", rd[1], 1'b1);

        apb_write(ADDR_ADDR, 32'h0012_3456);
        apb_read (ADDR_ADDR, rd);    check_eq("ADDR write/read", rd[24:0], 25'h0123456);

        apb_write(ADDR_WDATA, 32'h0000_ABCD);
        apb_read (ADDR_WDATA, rd);   check_eq("WDATA write/read", rd[15:0], 16'hABCD);

        apb_write(ADDR_WSTRB, 32'h0000_0001);
        apb_read (ADDR_WSTRB, rd);   check_eq("WSTRB write/read", rd[1:0], 2'b01);

        // WSTRB update is gated by pstrb[0]; byte-1-only write must not update.
        apb_write(ADDR_WSTRB, 32'h0000_0002, 4'b0010);
        apb_read (ADDR_WSTRB, rd);   check_eq("WSTRB pstrb gating", rd[1:0], 2'b01);

        // ADDR update requires any byte strobe; zero strobe must not update.
        apb_write(ADDR_ADDR, 32'h0012_00AA, 4'b0000);
        apb_read (ADDR_ADDR, rd);    check_eq("ADDR pstrb zero no-op", rd[24:0], 25'h0123456);

        // Start pulse should set cmd_pending in STATUS.
        apb_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);
        apb_read (ADDR_STATUS, rd);  check_bit("STATUS cmd_pending set", rd[3], 1'b1);

        // Invalid register offset should raise APB slave error in access phase.
        apb_write(8'h2C, 32'h0);
        check_bit("PSLVERR invalid addr", pslverr, 1'b1);

        $display("[apb_sdram_tb] pass=%0d fail=%0d", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "apb_sdram_tb FAILED");
        $finish;
    end

    initial begin
        #1000000 $fatal(1, "apb_sdram_tb TIMEOUT");
    end
endmodule
`default_nettype wire
