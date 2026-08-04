//---------------------------------------------------------------------------------------
//  apb_i2c_tb.sv - APB register smoke test for apb_i2c.
//  Exercises reset defaults, basic register read/write, FIFO push/pop plumbing,
//  and APB error response for an out-of-range DEV_ADDR write.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module apb_i2c_tb;
    localparam int D = 32;
    localparam int A = 8;
    localparam int O = 1;
    localparam int I = 0;

    localparam logic [A-1:0] ADDR_DEV_ADDR = 'h00;
    localparam logic [A-1:0] ADDR_WDATA    = 'h04;
    localparam logic [A-1:0] ADDR_RDATA    = 'h08;
    localparam logic [A-1:0] ADDR_CTRL     = 'h0C;
    localparam logic [A-1:0] ADDR_STATUS   = 'h10;
    localparam logic [A-1:0] ADDR_IRQ      = 'h14;
    localparam logic [A-1:0] ADDR_LEN      = 'h18;
    localparam logic [A-1:0] ADDR_ADDR_CFG = 'h1C;
    localparam logic [A-1:0] ADDR_INVALID  = 'h20;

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

    tri                 scl;
    tri                 sda;
    wire                irq;

    int pass_count = 0;
    int fail_count = 0;

    apb_i2c #(.D(D), .A(A), .O(O), .I(I)) dut (
        .i_pclk(pclk), .i_presetn(presetn),
        .i_paddr(paddr), .i_pprot(pprot), .i_pselx(pselx),
        .i_penable(penable), .i_pwrite(pwrite), .i_pwdata(pwdata), .i_pstrb(pstrb),
        .o_pready(pready), .o_prdata(prdata), .o_pslverr(pslverr),
        .io_scl(scl), .io_sda(sda),
        .o_irq(irq)
    );

    // 100 MHz clock
    initial pclk = 1'b0;
    always #5 pclk = ~pclk;

    // Pull-up behavior for open-drain I2C lines.
    assign scl = 1'bz;
    assign sda = 1'bz;
    pullup pu_scl(scl);
    pullup pu_sda(sda);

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

        // Reset defaults
        apb_read(ADDR_DEV_ADDR, rd); check_eq("DEV_ADDR reset", rd[9:0], 10'h000);
        apb_read(ADDR_LEN, rd);      check_eq("LEN reset", rd[15:0], 16'h0000);
        apb_read(ADDR_IRQ, rd);      check_eq("IRQ reset", rd[1:0], 2'b00);

        // Basic register write/read
        apb_write(ADDR_DEV_ADDR, 32'h0000_0055);
        apb_read (ADDR_DEV_ADDR, rd); check_eq("DEV_ADDR write/read", rd[9:0], 10'h055);

        apb_write(ADDR_LEN, 32'h0000_1203);
        apb_read (ADDR_LEN, rd);      check_eq("LEN write/read", rd[15:0], 16'h1203);

        apb_write(ADDR_ADDR_CFG, 32'h0000_0001);
        apb_read (ADDR_ADDR_CFG, rd); check_eq("ADDR_CFG write/read", rd[0], 1'b1);

        // TX FIFO push visible through WDATA mirror and status count.
        apb_write(ADDR_WDATA, 32'h0000_00A5, 4'b0001);
        apb_read (ADDR_WDATA, rd);    check_eq("WDATA mirror", rd[7:0], 8'hA5);
        apb_read (ADDR_STATUS, rd);   check_eq("STATUS tx_count", rd[20:16], 5'd1);

        // CTRL[1] resets both TX and RX FIFOs/counters.
        apb_write(ADDR_CTRL, 32'h0000_0002);
        apb_read (ADDR_STATUS, rd);   check_eq("STATUS tx_count reset", rd[20:16], 5'd0);
        apb_read (ADDR_STATUS, rd);   check_eq("STATUS rx_count reset", rd[28:24], 5'd0);

        // RX path should be empty after reset and no transfer.
        apb_read (ADDR_STATUS, rd);   check_bit("STATUS rx_empty", rd[7], 1'b1);

        // IRQ enable and pending clear path.
        apb_write(ADDR_IRQ, 32'h0000_0002);
        apb_read (ADDR_IRQ, rd);      check_bit("IRQ enable", rd[1], 1'b1);

        // Start request is consumed by the core and should self-clear.
        apb_write(ADDR_CTRL, 32'h0000_0001);
        repeat (4) @(posedge pclk);
        apb_read (ADDR_CTRL, rd);     check_bit("CTRL start self-clear", rd[0], 1'b0);

        // Out-of-range DEV_ADDR should assert APB slave error.
        apb_write(ADDR_DEV_ADDR, 32'h0000_0400);
        check_bit("PSLVERR on DEV_ADDR OOR", pslverr, 1'b1);
        apb_read (ADDR_DEV_ADDR, rd); check_eq("DEV_ADDR unchanged on OOR", rd[9:0], 10'h055);

        // Invalid address access should assert APB slave error.
        apb_read (ADDR_INVALID, rd);
        check_bit("PSLVERR on invalid read", pslverr, 1'b1);

        $display("[apb_i2c_tb] pass=%0d fail=%0d", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "apb_i2c_tb FAILED");
        $finish;
    end

    initial begin
        #1000000 $fatal(1, "apb_i2c_tb TIMEOUT");
    end
endmodule
`default_nettype wire
