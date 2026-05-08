`timescale 1ns/1ps
module axim_i2_c_master_tb;

    localparam integer AW       = 32;
    localparam integer DW       = 32;
    localparam [7:0]   DEV_ADDR = 8'h50;
    localparam integer SCL_DIV  = 4;

    reg        clk;
    reg        rstn;
    reg        m_awvalid;
    reg [AW-1:0] m_awaddr;
    reg        m_wvalid;
    reg [DW-1:0] m_wdata;
    reg        m_bready;
    reg        m_arvalid;
    reg [AW-1:0] m_araddr;
    reg        m_rready;

    wire       s_awready;
    wire       s_wready;
    wire       s_bvalid;
    wire [1:0] s_bresp;
    wire       s_arready;
    wire       s_rvalid;
    wire [DW-1:0] s_rdata;
    wire [1:0] s_rresp;
    wire       scl;
    wire       sda_net;

    integer pass_count;
    integer fail_count;
    integer i2c_bit;

    reg [7:0] i2c_addr_byte;
    reg [7:0] i2c_data_byte;
    reg       i2c_mon_done;

    pullup sda_pu(sda_net);

    initial clk = 1'b0;
    always #5 clk = ~clk;

    axim_i2_c_master #(
        .A(AW), .D(DW), .I2C_ADDR(DEV_ADDR), .SCL_DIV(SCL_DIV)
    ) u_dut (
        .s_axi_aclk    (clk        ),
        .s_axi_aresetn (rstn       ),
        .s_axi_awvalid (m_awvalid  ),
        .s_axi_awready (s_awready  ),
        .s_axi_awaddr  (m_awaddr   ),
        .s_axi_wvalid  (m_wvalid   ),
        .s_axi_wready  (s_wready   ),
        .s_axi_wdata   (m_wdata    ),
        .s_axi_bvalid  (s_bvalid   ),
        .s_axi_bready  (m_bready   ),
        .s_axi_bresp   (s_bresp    ),
        .s_axi_arvalid (m_arvalid  ),
        .s_axi_arready (s_arready  ),
        .s_axi_araddr  (m_araddr   ),
        .s_axi_rvalid  (s_rvalid   ),
        .s_axi_rready  (m_rready   ),
        .s_axi_rdata   (s_rdata    ),
        .s_axi_rresp   (s_rresp    ),
        .scl           (scl        ),
        .sda           (sda_net    )
    );

    task check_bit;
        input [127:0] lbl;
        input         got;
        input         exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s : got=%b exp=%b", lbl, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : %b", lbl, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    task check_eq;
        input [127:0] lbl;
        input [31:0]  got;
        input [31:0]  exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s : got=0x%0h exp=0x%0h", lbl, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] %0s : 0x%0h", lbl, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    // I2C monitor: runs as parallel initial block
    // Waits for TRUE START (SDA negedge while SCL=1), captures addr+data
    initial begin : i2c_monitor
        i2c_mon_done  = 1'b0;
        i2c_addr_byte = 8'hFF;
        i2c_data_byte = 8'hFF;

        // Wait for true START condition: SDA falls while SCL is HIGH
        begin : find_start
            forever begin
                @(negedge sda_net); #1;
                if (scl === 1'b1) disable find_start;
            end
        end
        $display("[I2C MON] START @%0t", $time);

        // Capture 8-bit address byte (7 addr bits + R/W), MSB first on SCL rising
        i2c_addr_byte = 8'd0;
        for (i2c_bit = 7; i2c_bit >= 0; i2c_bit = i2c_bit - 1) begin
            @(posedge scl); #1;
            i2c_addr_byte[i2c_bit] = sda_net;
        end

        // Wait for ACK clock pulse (one full SCL cycle)
        @(posedge scl); @(negedge scl);

        // Capture 8-bit data byte
        i2c_data_byte = 8'd0;
        for (i2c_bit = 7; i2c_bit >= 0; i2c_bit = i2c_bit - 1) begin
            @(posedge scl); #1;
            i2c_data_byte[i2c_bit] = sda_net;
        end

        i2c_mon_done = 1'b1;
        $display("[I2C MON] addr=0x%0h data=0x%0h @%0t",
                 i2c_addr_byte, i2c_data_byte, $time);
    end

    // AXI write helper — single-cycle handshakes (DUT always ready in IDLE)
    task axi_write;
        input [AW-1:0] addr;
        input [DW-1:0] data;
        begin
            // AW handshake
            @(negedge clk); m_awvalid = 1'b1; m_awaddr = addr;
            @(posedge clk);                    // handshake (awready=1 in IDLE)
            @(negedge clk); m_awvalid = 1'b0; m_wvalid = 1'b1; m_wdata = data;
            // W handshake
            @(posedge clk);                    // handshake (wready=1 in GOT_AW)
            @(negedge clk); m_wvalid = 1'b0; m_bready = 1'b1;
            // B handshake
            @(posedge clk); while (!s_bvalid) @(posedge clk);
            @(negedge clk); m_bready = 1'b0;
        end
    endtask

    // Main stimulus
    initial begin
        pass_count = 0; fail_count = 0;
        m_awvalid=1'b0; m_awaddr={AW{1'b0}};
        m_wvalid=1'b0; m_wdata={DW{1'b0}};
        m_bready=1'b0;
        m_arvalid=1'b0; m_araddr={AW{1'b0}};
        m_rready=1'b0;
        rstn = 1'b0;
        repeat (4) @(posedge clk); #1;

        // T1 — After reset release: awready=1, SCL=1
        rstn = 1'b1;
        repeat (2) @(posedge clk); #1;
        check_bit("T1_awready_high", s_awready, 1'b1);
        check_bit("T1_scl_idle",     scl,        1'b1);

        // T2 — AXI read stub returns 0
        @(negedge clk); m_arvalid = 1'b1; m_araddr = 32'h00;
        @(posedge clk);
        @(negedge clk); m_arvalid = 1'b0; m_rready = 1'b1;
        @(posedge clk); while (!s_rvalid) @(posedge clk); #1;
        check_eq("T2_rdata_zero", s_rdata,          32'd0);
        check_eq("T2_rresp_ok",   {30'd0, s_rresp}, 32'd0);
        @(negedge clk); m_rready = 1'b0;
        repeat(2) @(posedge clk);

        // T3 — AXI write → I2C transaction, monitor captures addr+data
        axi_write(32'h00, 32'hA5);

        // Wait for I2C monitor to finish (up to 50000 cycles)
        begin : wait_i2c
            integer timeout;
            timeout = 50000;
            forever begin
                @(posedge clk);
                timeout = timeout - 1;
                if (i2c_mon_done || timeout == 0) disable wait_i2c;
            end
        end
        #1;
        if (!i2c_mon_done) begin
            $display("[FAIL] T3_i2c_timeout : monitor did not complete");
            fail_count = fail_count + 1;
        end else begin
            check_eq("T3_i2c_dev_addr",  {25'd0, i2c_addr_byte[7:1]}, {25'd0, DEV_ADDR[6:0]});
            check_bit("T3_i2c_rw_write", i2c_addr_byte[0], 1'b0);
            check_eq("T3_i2c_data",      {24'd0, i2c_data_byte},       32'hA5);
        end

        // T4 — After I2C done, DUT returns to IDLE (awready=1, scl=1)
        begin : wait_idle
            integer timeout2;
            timeout2 = 10000;
            forever begin
                @(posedge clk); timeout2 = timeout2 - 1;
                if ((scl === 1'b1 && s_awready === 1'b1) || timeout2 == 0) disable wait_idle;
            end
        end
        #1;
        check_bit("T4_awready_idle", s_awready, 1'b1);
        check_bit("T4_scl_idle",     scl,        1'b1);

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

    initial begin #2000000; $display("[TIMEOUT]"); $finish; end

endmodule
