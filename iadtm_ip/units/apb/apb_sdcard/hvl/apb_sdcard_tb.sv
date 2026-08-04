//---------------------------------------------------------------------------------------
//  apb_sdcard_tb.sv - APB register smoke test for apb_sdcard.
//  Exercises the APB register interface (reset, write/read-back, buffer window, start)
//  without an SD-card model. Verifies register plumbing and that a command issue drives
//  the CMD line and eventually returns to idle (response times out with no card).
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module apb_sdcard_tb;
    localparam int D = 32;
    localparam int A = 8;
    localparam int O = 8;
    localparam int I = 7;

    localparam logic [A-1:0] ADDR_ARG    = 'h00;
    localparam logic [A-1:0] ADDR_CMD    = 'h04;
    localparam logic [A-1:0] ADDR_CTRL   = 'h08;
    localparam logic [A-1:0] ADDR_CLKDIV = 'h0C;
    localparam logic [A-1:0] ADDR_STATUS = 'h10;
    localparam logic [A-1:0] ADDR_DATA   = 'h24;
    localparam logic [A-1:0] ADDR_BUFPTR = 'h28;
    localparam logic [A-1:0] ADDR_IRQ    = 'h2C;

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

    wire                sd_clk;
    tri                 sd_cmd;
    tri  [3:0]          sd_dat;
    logic               sd_cd;
    wire                irq;

    int pass_count = 0, fail_count = 0;

    apb_sdcard #(.D(D), .A(A), .O(O), .I(I)) dut (
        .i_pclk(pclk), .i_presetn(presetn),
        .i_paddr(paddr), .i_pprot(pprot), .i_pselx(pselx), .i_penable(penable),
        .i_pwrite(pwrite), .i_pwdata(pwdata), .i_pstrb(pstrb),
        .o_pready(pready), .o_prdata(prdata), .o_pslverr(pslverr),
        .o_sd_clk(sd_clk), .t_sd_cmd(sd_cmd), .t_sd_dat(sd_dat), .i_sd_cd(sd_cd),
        .o_irq(irq)
    );

    // 100 MHz APB clock
    initial pclk = 1'b0;
    always #5 pclk = ~pclk;

    // Idle the (released) CMD/DAT lines high, as a card / pull-ups would.
    assign sd_cmd = 1'bz;
    assign sd_dat = 4'bzzzz;
    pullup(sd_cmd);
    pullup pu_dat [3:0] (sd_dat);

    task automatic apb_write(input logic [A-1:0] a, input logic [D-1:0] d);
        begin
            @(posedge pclk);
            paddr <= a; pwdata <= d; pwrite <= 1'b1; pselx <= (O'(1) << I);
            penable <= 1'b0; pstrb <= '1;
            @(posedge pclk); penable <= 1'b1;
            @(posedge pclk); penable <= 1'b0; pselx <= '0; pwrite <= 1'b0;
        end
    endtask

    task automatic apb_read(input logic [A-1:0] a, output logic [D-1:0] d);
        begin
            @(posedge pclk);
            paddr <= a; pwrite <= 1'b0; pselx <= (O'(1) << I); penable <= 1'b0;
            @(posedge pclk); penable <= 1'b1;
            @(posedge pclk); d = prdata; penable <= 1'b0; pselx <= '0;
        end
    endtask

    task automatic check(input string name, input logic [D-1:0] got, exp);
        begin
            if (got === exp) begin pass_count++; $display("[PASS] %s = 0x%08x", name, got); end
            else begin fail_count++; $display("[FAIL] %s = 0x%08x (exp 0x%08x)", name, got, exp); end
        end
    endtask

    logic [D-1:0] rd;
    initial begin
        presetn = 1'b0; paddr='0; pprot='0; pselx='0; penable=0; pwrite=0; pwdata='0; pstrb='0;
        sd_cd = 1'b1;
        repeat (5) @(posedge pclk);
        presetn = 1'b1;
        repeat (2) @(posedge pclk);

        // Register read/write-back
        apb_write(ADDR_ARG, 32'hDEAD_BEEF);
        apb_read (ADDR_ARG, rd);   check("ARG", rd, 32'hDEAD_BEEF);
        apb_write(ADDR_CLKDIV, 32'h0000_0002);
        apb_read (ADDR_CLKDIV, rd); check("CLKDIV", rd, 32'h0000_0002);

        // Buffer window auto-increment
        apb_write(ADDR_BUFPTR, 32'd0);
        apb_write(ADDR_DATA, 32'h1111_0000);
        apb_write(ADDR_DATA, 32'h2222_1111);
        apb_write(ADDR_BUFPTR, 32'd0);
        apb_read (ADDR_DATA, rd);  check("DATA[0]", rd, 32'h1111_0000);
        apb_read (ADDR_DATA, rd);  check("DATA[1]", rd, 32'h2222_1111);

        // Issue a no-data command (CMD0, no response) and confirm it returns to idle.
        apb_write(ADDR_CTRL, 32'h0000_0004);          // clk_en=1
        apb_write(ADDR_CMD,  32'h0000_0000);          // index 0, resp none
        apb_write(ADDR_CTRL, 32'h0000_0005);          // clk_en + start

        // Start resets BUFPTR to zero.
        apb_read(ADDR_BUFPTR, rd);
        check("BUFPTR reset on start", rd, 32'h0000_0000);

        repeat (2000) @(posedge pclk);
        apb_read(ADDR_STATUS, rd);
        check("STATUS.busy cleared", rd[0], 1'b0);

        // Transaction completion latches IRQ pending; W1C clears it.
        apb_read(ADDR_IRQ, rd);
        check("IRQ pending set", rd[0], 1'b1);
        apb_write(ADDR_IRQ, 32'h0000_0001);
        apb_read(ADDR_IRQ, rd);
        check("IRQ pending clear", rd[0], 1'b0);

        $display("[apb_sdcard_tb] pass=%0d fail=%0d", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "apb_sdcard_tb FAILED");
        $finish;
    end

    initial begin
        #500000 $fatal(1, "apb_sdcard_tb TIMEOUT");
    end
endmodule
`default_nettype wire
