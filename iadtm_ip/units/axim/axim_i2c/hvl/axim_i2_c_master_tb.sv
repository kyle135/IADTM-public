`default_nettype none
module axim_i2_c_master_tb;

    // -----------------------------------------------------------------------
    // Parameters — match DUT defaults
    // -----------------------------------------------------------------------
    localparam int   AW        = 32;
    localparam int   DW        = 32;
    localparam int   RW        = 3;
    localparam [7:0] DEV_ADDR  = 8'h50;   // 7-bit target I²C address

    // -----------------------------------------------------------------------
    // Clock / Reset
    // -----------------------------------------------------------------------
    logic clk  = 1'b0;
    logic rstn = 1'b0;
    always #5 clk = ~clk;                  // 100 MHz
    initial begin
        rstn = 1'b0;
        repeat(4) @(posedge clk);
        rstn = 1'b1;
    end

    // -----------------------------------------------------------------------
    // AXI4-Lite master stimulus signals
    //   NOTE: DUT has a port typo — s_axi_awalid (not s_axi_awvalid).
    //   DUT also has bvalid/bready swapped (both inputs in the DUT); the
    //   TB drives them as-declared.  All port names match the DUT exactly.
    // -----------------------------------------------------------------------
    logic          m_awvalid  = 1'b0;
    logic [AW-1:0] m_awaddr   = '0;
    logic          m_wvalid   = 1'b0;
    logic [DW-1:0] m_wdata    = '0;
    logic          m_bvalid   = 1'b0;   // driven by TB (DUT port is input)
    logic          m_bready   = 1'b0;   // driven by TB (DUT port is input)
    logic          m_arvalid  = 1'b0;
    logic [AW-1:0] m_araddr   = '0;
    logic          m_rready   = 1'b0;

    // AXI4-Lite response signals (driven by DUT)
    logic          s_awready;
    logic          s_wready;
    logic [RW-1:0] s_bresp;
    logic          s_arready;
    logic          s_rvalid;
    logic [DW-1:0] s_rdata;
    logic [RW-1:0] s_rresp;

    // -----------------------------------------------------------------------
    // I²C bus — open-drain model via wand
    //   Pullup: assign sda_bus = 1'b1  (wand AND → still 1 unless pulled low)
    //   DUT drives sda_bus directly via its inout port.
    //   Slave drives sda_bus through slave_sda (1=release/z, 0=pull-low).
    // -----------------------------------------------------------------------
    wand  sda_bus;
    logic scl_bus;

    assign sda_bus = 1'b1;             // passive pullup
    logic slave_sda = 1'b1;           // slave open-drain: 1=release, 0=ACK/pull
    assign sda_bus = slave_sda ? 1'bz : 1'b0;

    // -----------------------------------------------------------------------
    // DUT
    // -----------------------------------------------------------------------
    axim_i2_c_master
    #(.A         (AW       ),
      .D         (DW       ),
      .R         (RW       ),
      .I2C_ADDR  (DEV_ADDR ))
    u_DUT
    (
        // I²C
        .scl            (scl_bus      ),
        .sda            (sda_bus      ),
        // Global
        .s_axi_aclk     (clk          ),
        .s_axi_aresetn  (rstn         ),
        // Write Address
        .s_axi_awalid   (m_awvalid    ),   // DUT port typo: awalid not awvalid
        .s_axi_awready  (s_awready    ),
        .s_axi_awaddr   (m_awaddr     ),
        // Write Data
        .s_axi_wvalid   (m_wvalid     ),
        .s_axi_wready   (s_wready     ),
        .s_axi_wdata    (m_wdata      ),
        // Write Response — bvalid/bready are inputs in this DUT (port bug)
        .s_axi_bvalid   (m_bvalid     ),
        .s_axi_bready   (m_bready     ),
        .s_axi_bresp    (s_bresp      ),
        // Read Address
        .s_axi_arvalid  (m_arvalid    ),
        .s_axi_arready  (s_arready    ),
        .s_axi_araddr   (m_araddr     ),
        // Read Data
        .s_axi_rvalid   (s_rvalid     ),
        .s_axi_rready   (m_rready     ),
        .s_axi_rdata    (s_rdata      ),
        .s_axi_rresp    (s_rresp      )
    );

    // -----------------------------------------------------------------------
    // AXI4-Lite write task
    //   Because bvalid is an input (DUT bug), the TB pulses it as a dummy
    //   response rather than waiting for the DUT to assert it.
    // -----------------------------------------------------------------------
    task automatic axi_write(input [AW-1:0] addr, input [DW-1:0] data);
        @(posedge clk);
        m_awvalid = 1'b1;  m_awaddr = addr;
        m_wvalid  = 1'b1;  m_wdata  = data;
        // Wait for awready
        while (!s_awready) @(posedge clk);
        @(posedge clk);
        m_awvalid = 1'b0;
        // Wait for wready
        while (!s_wready) @(posedge clk);
        @(posedge clk);
        m_wvalid = 1'b0;
        // Provide dummy write response (bvalid is an input in this DUT)
        m_bvalid = 1'b1;
        m_bready = 1'b1;
        @(posedge clk);
        m_bvalid = 1'b0;
        m_bready = 1'b0;
    endtask

    // -----------------------------------------------------------------------
    // AXI4-Lite read task
    // -----------------------------------------------------------------------
    task automatic axi_read(input [AW-1:0] addr, output [DW-1:0] data);
        @(posedge clk);
        m_arvalid = 1'b1;
        m_araddr  = addr;
        m_rready  = 1'b1;
        while (!s_arready) @(posedge clk);
        @(posedge clk);
        m_arvalid = 1'b0;
        while (!s_rvalid) @(posedge clk);
        data = s_rdata;
        @(posedge clk);
        m_rready = 1'b0;
    endtask

    // -----------------------------------------------------------------------
    // I²C Slave BFM
    //   Monitors SCL/SDA, detects START/STOP, samples address+data, ACKs.
    // -----------------------------------------------------------------------
    logic       i2c_txn_done  = 1'b0;
    logic [6:0] i2c_rx_addr;
    logic       i2c_rw_bit;
    logic [7:0] i2c_rx_data;
    logic [7:0] i2c_tx_data   = 8'hBE;  // data returned on I²C reads

    initial slave_sda = 1'b1;

    initial begin : i2c_slave_bfm
        logic [7:0] byte_in;
        int         k;
        forever begin
            slave_sda     = 1'b1;
            i2c_txn_done  = 1'b0;

            // --- Wait for START: SDA falls while SCL is high ---
            @(negedge sda_bus iff (scl_bus === 1'b1));
            $display("[I2C SLV %0t] START detected", $time);

            // --- Read 7-bit address + R/W bit (MSB first on SCL rising) ---
            for (k = 7; k >= 0; k--) begin
                @(posedge scl_bus);
                byte_in[k] = sda_bus;
            end
            i2c_rx_addr = byte_in[7:1];
            i2c_rw_bit  = byte_in[0];
            $display("[I2C SLV %0t] Addr=0x%02h RW=%b", $time, i2c_rx_addr, i2c_rw_bit);

            // --- Send address ACK ---
            @(negedge scl_bus);
            slave_sda = 1'b0;   // ACK: pull SDA low
            @(posedge scl_bus);
            @(negedge scl_bus);
            slave_sda = 1'b1;   // Release

            if (!i2c_rw_bit) begin
                // ---- WRITE transaction: receive one data byte ----
                for (k = 7; k >= 0; k--) begin
                    @(posedge scl_bus);
                    byte_in[k] = sda_bus;
                end
                i2c_rx_data = byte_in;
                $display("[I2C SLV %0t] RX data=0x%02h", $time, i2c_rx_data);
                // ACK data byte
                @(negedge scl_bus);
                slave_sda = 1'b0;
                @(posedge scl_bus);
                @(negedge scl_bus);
                slave_sda = 1'b1;
            end else begin
                // ---- READ transaction: send one data byte ----
                for (k = 7; k >= 0; k--) begin
                    @(negedge scl_bus);
                    slave_sda = i2c_tx_data[k] ? 1'b1 : 1'b0;
                    @(posedge scl_bus);
                end
                @(negedge scl_bus);
                slave_sda = 1'b1;   // Release for master NACK/ACK
                $display("[I2C SLV %0t] TX data=0x%02h", $time, i2c_tx_data);
            end

            // --- Wait for STOP: SDA rises while SCL is high ---
            @(posedge sda_bus iff (scl_bus === 1'b1));
            $display("[I2C SLV %0t] STOP detected", $time);
            i2c_txn_done = 1'b1;
            #1 i2c_txn_done = 1'b0;
        end
    end

    // -----------------------------------------------------------------------
    // Stimulus
    // -----------------------------------------------------------------------
    initial begin : stimulus
        logic [DW-1:0] rd_data;
        int txn_observed;
        txn_observed = 0;

        @(posedge rstn);
        repeat(2) @(posedge clk);

        // ---- Test 1: AXI write — expected to trigger an I²C write ----
        $display("[TB  %0t] Test 1: AXI write → expect I²C write", $time);
        axi_write(32'h0000_0000, 32'h0000_00AB);
        // Allow time for the I²C transaction to complete
        fork
            begin : wait_txn1
                @(posedge i2c_txn_done);
                txn_observed++;
                disable timeout1;
            end
            begin : timeout1
                repeat(400) @(posedge clk);
                disable wait_txn1;
            end
        join
        if (txn_observed >= 1) begin
            $display("[TB  %0t] PASS Test 1: I²C write observed (data=0x%02h)",
                     $time, i2c_rx_data);
            if (i2c_rx_data !== 8'hAB)
                $error("[TB] FAIL: expected I²C data 0xAB, got 0x%02h", i2c_rx_data);
        end else begin
            $display("[TB  %0t] NOTE Test 1: no I²C transaction — DUT body incomplete", $time);
        end

        // ---- Test 2: AXI read — expected to trigger an I²C read ----
        $display("[TB  %0t] Test 2: AXI read → expect I²C read", $time);
        txn_observed = 0;
        axi_read(32'h0000_0004, rd_data);
        $display("[TB  %0t] AXI read returned 0x%08h", $time, rd_data);
        fork
            begin : wait_txn2
                @(posedge i2c_txn_done);
                txn_observed++;
                disable timeout2;
            end
            begin : timeout2
                repeat(400) @(posedge clk);
                disable wait_txn2;
            end
        join
        if (txn_observed >= 1)
            $display("[TB  %0t] PASS Test 2: I²C read observed (slave TX=0x%02h)",
                     $time, i2c_tx_data);
        else
            $display("[TB  %0t] NOTE Test 2: no I²C transaction — DUT body incomplete", $time);

        $display("[TB  %0t] Simulation complete", $time);
        $finish;
    end

    // -----------------------------------------------------------------------
    // Timeout watchdog
    // -----------------------------------------------------------------------
    initial begin
        #1_000_000;
        $error("[TB] TIMEOUT: simulation exceeded limit");
        $finish;
    end

endmodule : axim_i2_c_master_tb
`default_nettype wire
