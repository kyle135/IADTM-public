// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  apb_i2c_tb.sv - APB register smoke test for apb_i2c.
//  Exercises reset defaults, basic register read/write, FIFO push/pop plumbing,
//  and APB error response for an out-of-range DEV_ADDR write. A companion
//  i2c_slave covers WRITE/READ and the NACK policy (address and data NACKs).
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

    //-------------------------------------------------------------------------------
    // Protocol-level companion slave sharing the open-drain bus. Lets the
    // directed regression exercise a full address/data/ACK exchange end to
    // end, instead of only the APB register smoke path.
    //-------------------------------------------------------------------------------
    localparam logic [6:0] SLAVE_ADDR = 7'h55;

    wire        slv_scl_oen;
    wire        slv_sda_oen;
    wire        slv_rx_valid;
    wire [7:0]  slv_rx_data;
    wire        slv_tx_pop;
    wire        slv_addr_match;
    // While slv_capture_cnt == slv_nack_at the slave's ACK is withheld, which
    // the master sees as a NACK of the byte just received.
    integer     slv_capture_cnt;
    integer     slv_nack_at     = -1;
    wire        slv_nack_mask   = (slv_capture_cnt == slv_nack_at);
    assign scl = slv_scl_oen ? 1'bz : 1'b0;
    assign sda = (slv_sda_oen || slv_nack_mask) ? 1'bz : 1'b0;

    // Byte source for the slave's READ direction (master issues a read).
    reg  [7:0]  slv_tx_buf [0:7];
    integer     slv_tx_rd_idx;
    wire [7:0]  slv_tx_head = slv_tx_buf[slv_tx_rd_idx];
    initial begin
        slv_tx_buf[0] = 8'h11;
        slv_tx_buf[1] = 8'h22;
        slv_tx_buf[2] = 8'h33;
        slv_tx_buf[3] = 8'h44;
        slv_tx_buf[4] = 8'h55;
        slv_tx_buf[5] = 8'h66;
        slv_tx_buf[6] = 8'h77;
        slv_tx_buf[7] = 8'h88;
    end
    always @(posedge pclk) begin
        if (!presetn)          slv_tx_rd_idx <= 0;
        else if (slv_tx_pop)   slv_tx_rd_idx <= slv_tx_rd_idx + 1;
    end

    i2c_slave
    u_slave
    (   .i_clk         ( pclk            ),
        .i_rst_n       ( presetn         ),
        .i_dev_addr    ( SLAVE_ADDR      ),
        .i_gen_call_en ( 1'b0            ),
        .i_scl         ( scl             ),
        .i_sda         ( sda             ),
        .o_scl_oen     ( slv_scl_oen     ),
        .o_sda_oen     ( slv_sda_oen     ),
        .o_rx_valid    ( slv_rx_valid    ),
        .o_rx_data     ( slv_rx_data     ),
        .o_tx_pop      ( slv_tx_pop      ),
        .i_tx_data     ( slv_tx_head     ),
        .i_stall       ( 1'b0            ),
        .o_addr_match  ( slv_addr_match  ),
        .o_gen_call    ( /* unused */    ));

    // Capture every byte the slave receives (master WRITE direction).
    reg  [7:0]  slv_capture [0:7];
    reg         slv_addr_match_sticky;
    always @(posedge pclk) begin
        if (!presetn) begin
            slv_capture_cnt       <= 0;
            slv_addr_match_sticky <= 1'b0;
        end
        else begin
            if (slv_rx_valid) begin
                slv_capture[slv_capture_cnt] <= slv_rx_data;
                slv_capture_cnt              <= slv_capture_cnt + 1;
            end
            if (slv_addr_match) slv_addr_match_sticky <= 1'b1;
        end
    end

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

    // Poll STATUS.busy until clear (with a timeout so a stuck bus fails fast).
    task automatic wait_for_idle;
        logic [D-1:0] status;
        int to;
        begin
            to = 20000;
            apb_read(ADDR_STATUS, status);
            while (status[0] === 1'b1 && to > 0) begin
                @(posedge pclk);
                apb_read(ADDR_STATUS, status);
                to = to - 1;
            end
            if (to == 0) $fatal(1, "wait_for_idle TIMEOUT");
        end
    endtask

    logic [D-1:0] rd;
    int           slv_wr_baseline;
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

        // Start request is consumed by the core and should self-clear. Point
        // DEV_ADDR at an address the companion slave does not answer first,
        // so this degenerate start (stale LEN=0x1203, empty FIFOs) runs out
        // against a floating bus instead of racing the real slave model.
        apb_write(ADDR_DEV_ADDR, 32'h0000_007F);
        apb_write(ADDR_CTRL, 32'h0000_0001);
        repeat (4) @(posedge pclk);
        apb_read (ADDR_CTRL, rd);     check_bit("CTRL start self-clear", rd[0], 1'b0);
        wait_for_idle;
        apb_write(ADDR_DEV_ADDR, 32'h0000_0055);       // restore for the checks below

        // Out-of-range DEV_ADDR should assert APB slave error.
        apb_write(ADDR_DEV_ADDR, 32'h0000_0400);
        check_bit("PSLVERR on DEV_ADDR OOR", pslverr, 1'b1);
        apb_read (ADDR_DEV_ADDR, rd); check_eq("DEV_ADDR unchanged on OOR", rd[9:0], 10'h055);

        // Invalid address access should assert APB slave error.
        apb_read (ADDR_INVALID, rd);
        check_bit("PSLVERR on invalid read", pslverr, 1'b1);

        // ------------------------------------------------------------------
        // Protocol-level regression: drive a real START/ADDR/DATA/ACK/STOP
        // exchange against the companion i2c_slave model sharing the bus,
        // end to end through the APB register file.
        // ------------------------------------------------------------------
        $display("--- Protocol: WRITE 2 bytes to slave 0x55 ---");
        apb_write(ADDR_CTRL, 32'h0000_0002);           // clear TX/RX FIFOs and counters
        apb_write(ADDR_ADDR_CFG, 32'h0000_0000);       // 7-bit addressing (the smoke test above left it 10-bit)
        apb_write(ADDR_DEV_ADDR, 32'h0000_0055);       // SLAVE_ADDR
        apb_write(ADDR_WDATA, 32'h0000_00DE, 4'b0001);
        apb_write(ADDR_WDATA, 32'h0000_00AD, 4'b0001);
        apb_write(ADDR_LEN, 32'h0000_0002);            // tx_len=2, rx_len=0
        apb_write(ADDR_IRQ, 32'h0000_0001);            // clear any stale pending
        slv_wr_baseline = slv_capture_cnt;
        apb_write(ADDR_CTRL, 32'h0000_0001);           // start
        wait_for_idle;

        apb_read(ADDR_STATUS, rd);
        check_bit("PROTO_WR_addr_ack",   rd[1], 1'b0);
        check_bit("PROTO_WR_data_ack",   rd[2], 1'b0);
        check_bit("PROTO_WR_bus_err",    rd[3], 1'b0);
        check_eq ("PROTO_WR_slave_bytes", slv_capture_cnt - slv_wr_baseline, 32'd2);
        check_eq ("PROTO_WR_byte0", {24'b0, slv_capture[slv_wr_baseline]},   32'h0000_00DE);
        check_eq ("PROTO_WR_byte1", {24'b0, slv_capture[slv_wr_baseline+1]}, 32'h0000_00AD);
        check_bit("PROTO_WR_addr_match", slv_addr_match_sticky, 1'b1);

        apb_read(ADDR_IRQ, rd);
        check_bit("PROTO_WR_irq_pending", rd[0], 1'b1);
        apb_write(ADDR_IRQ, 32'h0000_0001);            // W1C clear

        $display("--- Protocol: READ 2 bytes from slave 0x55 ---");
        apb_write(ADDR_CTRL, 32'h0000_0002);           // clear TX/RX FIFOs and counters
        apb_write(ADDR_LEN, 32'h0000_0200);            // tx_len=0, rx_len=2
        apb_write(ADDR_CTRL, 32'h0000_0001);           // start
        wait_for_idle;

        apb_read(ADDR_STATUS, rd);
        check_bit("PROTO_RD_addr_ack", rd[1], 1'b0);
        check_eq ("PROTO_RD_rx_count", rd[28:24], 32'd2);

        apb_read(ADDR_RDATA, rd); check_eq("PROTO_RD_byte0", rd[7:0], 32'h0000_0011);
        apb_read(ADDR_RDATA, rd); check_eq("PROTO_RD_byte1", rd[7:0], 32'h0000_0022);

        // ------------------------------------------------------------------
        // NACK policy: a NACK on the address or a written byte ends the
        // transaction with a STOP; unsent TX bytes stay in the TX FIFO.
        // ------------------------------------------------------------------
        $display("--- Protocol: NACK, WRITE 3 bytes to an absent device ---");
        apb_write(ADDR_CTRL, 32'h0000_0002);           // clear TX/RX FIFOs and counters
        apb_write(ADDR_DEV_ADDR, 32'h0000_0056);       // no slave answers here
        apb_write(ADDR_WDATA, 32'h0000_0001, 4'b0001);
        apb_write(ADDR_WDATA, 32'h0000_0002, 4'b0001);
        apb_write(ADDR_WDATA, 32'h0000_0003, 4'b0001);
        apb_write(ADDR_LEN, 32'h0000_0003);            // tx_len=3, rx_len=0
        apb_write(ADDR_IRQ, 32'h0000_0001);            // clear any stale pending
        slv_wr_baseline = slv_capture_cnt;
        apb_write(ADDR_CTRL, 32'h0000_0001);           // start
        wait_for_idle;

        apb_read(ADDR_STATUS, rd);
        check_bit("NACK_WR_addr_nack",    rd[1], 1'b1);
        check_bit("NACK_WR_bus_err",      rd[3], 1'b0);
        check_eq ("NACK_WR_tx_count",     rd[20:16], 32'd3);   // none popped
        check_eq ("NACK_WR_slave_bytes",  slv_capture_cnt - slv_wr_baseline, 32'd0);
        apb_read(ADDR_IRQ, rd);
        check_bit("NACK_WR_irq_pending",  rd[0], 1'b1);
        apb_write(ADDR_IRQ, 32'h0000_0001);            // W1C clear

        $display("--- Protocol: NACK, READ 2 bytes from an absent device ---");
        apb_write(ADDR_CTRL, 32'h0000_0002);
        apb_write(ADDR_LEN, 32'h0000_0200);            // tx_len=0, rx_len=2
        apb_write(ADDR_CTRL, 32'h0000_0001);           // start
        wait_for_idle;

        apb_read(ADDR_STATUS, rd);
        check_bit("NACK_RD_addr_nack",    rd[1], 1'b1);
        check_eq ("NACK_RD_rx_count",     rd[28:24], 32'd0);   // no 0xFF bytes pushed
        check_bit("NACK_RD_rx_empty",     rd[7], 1'b1);

        $display("--- Protocol: NACK, 2nd of 3 written bytes ---");
        apb_write(ADDR_CTRL, 32'h0000_0002);
        apb_write(ADDR_DEV_ADDR, 32'h0000_0055);       // SLAVE_ADDR
        apb_write(ADDR_WDATA, 32'h0000_0011, 4'b0001);
        apb_write(ADDR_WDATA, 32'h0000_0022, 4'b0001);
        apb_write(ADDR_WDATA, 32'h0000_0033, 4'b0001);
        apb_write(ADDR_LEN, 32'h0000_0003);            // tx_len=3, rx_len=0
        slv_wr_baseline = slv_capture_cnt;
        slv_nack_at     = slv_capture_cnt + 2;         // withhold the ACK of byte 1
        apb_write(ADDR_CTRL, 32'h0000_0001);           // start
        wait_for_idle;
        slv_nack_at     = -1;

        apb_read(ADDR_STATUS, rd);
        check_bit("NACK_DATA_addr_ack",   rd[1], 1'b0);
        check_bit("NACK_DATA_data_nack",  rd[2], 1'b1);
        check_bit("NACK_DATA_bus_err",    rd[3], 1'b0);
        check_eq ("NACK_DATA_slave_bytes", slv_capture_cnt - slv_wr_baseline, 32'd2);
        check_eq ("NACK_DATA_tx_count",   rd[20:16], 32'd1);   // 3rd byte unsent

        $display("--- Protocol: WRITE after a NACK ---");
        apb_write(ADDR_CTRL, 32'h0000_0002);           // drop the unsent byte
        apb_write(ADDR_WDATA, 32'h0000_0044, 4'b0001);
        apb_write(ADDR_LEN, 32'h0000_0001);            // tx_len=1, rx_len=0
        slv_wr_baseline = slv_capture_cnt;
        apb_write(ADDR_CTRL, 32'h0000_0001);           // start
        wait_for_idle;

        apb_read(ADDR_STATUS, rd);
        check_bit("NACK_NEXT_addr_ack",   rd[1], 1'b0);
        check_bit("NACK_NEXT_data_ack",   rd[2], 1'b0);
        check_eq ("NACK_NEXT_slave_bytes", slv_capture_cnt - slv_wr_baseline, 32'd1);
        check_eq ("NACK_NEXT_byte0", {24'b0, slv_capture[slv_wr_baseline]}, 32'h0000_0044);

        $display("[apb_i2c_tb] pass=%0d fail=%0d", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "apb_i2c_tb FAILED");
        $finish;
    end

    initial begin
        #1000000 $fatal(1, "apb_i2c_tb TIMEOUT");
    end
endmodule
`default_nettype wire
