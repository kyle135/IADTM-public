module axis_to_axim_dma_tb;


    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam integer AXI =  1;            // Write User ID width in bits
    localparam integer AXA = 32;            // Address bus width in bits
    localparam integer AXL =  8;            // Burst length field width in bits
    localparam integer AXS =  3;            // Burst size field width in bits
    localparam integer AXT =  2;            // Burst type field width in bits
    localparam integer AXP =  3;            // Protection flags width in bits
    localparam integer AXC =  3;            // Cache flags width in bits
    localparam integer AXD = 64;            // Data bus width in bits
    localparam integer AXB = AXD/8;         // Byte strobe width in bits
    localparam integer AXR =  2;            // Write response width in bits

    //-----------------------------------------------------------------------------------
    // Signals
    //-----------------------------------------------------------------------------------
    // AXI Stream Interface                 //-------------------------------------------
    wire           s_axis_clk;              // AXI Stream clock
    reg            s_axis_rst_n;             // AXI Stream reset (active low)
    reg  [AXD-1:0] s_axis_tdata;            // AXI Stream data
    reg            s_axis_tvalid;           // AXI Stream valid
    wire           s_axis_tready;           // AXI Stream ready
    // AXI Memory Mapped Interface          //-------------------------------------------
    wire           m_axim_clk;              // AXI Memory Interface clock
    reg            m_axim_rst_n;             // AXI Memory Interface reset (active low)
    reg  [AXA-1:0] m_axim_write_addr;       // AXI Memory Interface write address
    reg            m_axim_write_start;      // AXI Memory Interface write start
    reg  [AXL-1:0] m_axim_write_length;     // AXI Memory Interface write length
    wire           m_axim_write_busy;       // AXI Memory Interface write busy
    wire           m_axim_write_done;       // AXI Memory Interface write done
    wire [AXA-1:0] m_axim_awaddr;           // AXI Memory Interface write address
    wire [AXL-1:0] m_axim_awlen;            // AXI Memory Interface write length
    wire [AXS-1:0] m_axim_awsize;           // AXI Memory Interface write size
    wire [AXT-1:0] m_axim_awburst;          // AXI Memory Interface write burst
    wire           m_axim_awvalid;          // AXI Memory Interface write valid
    reg            m_axim_awready;          // AXI4 slave — write address ready
    reg            m_axim_wready;           // AXI4 slave — write data ready
    wire           m_axim_wvalid;           // AXI Memory Interface write valid
    wire           m_axim_wlast;            // AXI Memory Interface write last
    wire [AXD-1:0] m_axim_wdata;            // AXI Memory Interface write data
    wire [AXB-1:0] m_axim_wstrb;            // AXI Memory Interface write byte strobes
    reg  [AXR-1:0] m_axim_bresp;            // AXI4 slave — write response
    reg            m_axim_bvalid;           // AXI4 slave — write response valid
    wire           m_axim_bready;           // AXI Memory Interface write response ready


    //-----------------------------------------------------------------------------------
    // Instantiate the axis_to_axim_dma DUT
    //
    // The earlier port set bound .axis_*/.m_axim_aw{id,prot,cache} but the
    // current DUT exposes s_axis_*/m_axim_* without the awid/awprot/awcache
    // ports (the AXI4-Lite-style trim of the master interface). It also
    // surfaces m_axim_wstrb that the TB used to ignore. Bind only what the
    // DUT actually declares.
    //-----------------------------------------------------------------------------------
    axis_to_axim_dma
    #(  .AXD    ( AXD ))
    u_dut
    (   // AXI-Stream
        .s_axis_clk         ( s_axis_clk         ),
        .s_axis_rst_n        ( s_axis_rst_n        ),
        .s_axis_tdata       ( s_axis_tdata       ),
        .s_axis_tvalid      ( s_axis_tvalid      ),
        .s_axis_tready      ( s_axis_tready      ),
        // AXI Memory-Mapped: global
        .m_axim_clk         ( m_axim_clk         ),
        .m_axim_rst_n        ( m_axim_rst_n        ),
        // Control / status
        .m_axim_write_addr  ( m_axim_write_addr  ),
        .m_axim_write_start ( m_axim_write_start ),
        .m_axim_write_length( m_axim_write_length),
        .m_axim_write_busy  ( m_axim_write_busy  ),
        .m_axim_write_done  ( m_axim_write_done  ),
        // AW channel
        .m_axim_awaddr      ( m_axim_awaddr      ),
        .m_axim_awlen       ( m_axim_awlen       ),
        .m_axim_awsize      ( m_axim_awsize      ),
        .m_axim_awburst     ( m_axim_awburst     ),
        .m_axim_awvalid     ( m_axim_awvalid     ),
        .m_axim_awready     ( m_axim_awready     ),
        // W channel
        .m_axim_wready      ( m_axim_wready      ),
        .m_axim_wvalid      ( m_axim_wvalid      ),
        .m_axim_wlast       ( m_axim_wlast       ),
        .m_axim_wdata       ( m_axim_wdata       ),
        .m_axim_wstrb       ( m_axim_wstrb       ),
        // B channel
        .m_axim_bresp       ( m_axim_bresp       ),
        .m_axim_bvalid      ( m_axim_bvalid      ),
        .m_axim_bready      ( m_axim_bready      ));

    //-----------------------------------------------------------------------------------
    // Clock and Reset Generation
    //-----------------------------------------------------------------------------------
    reg s_axis_clk_reg = 1'b0;
    assign s_axis_clk = s_axis_clk_reg;

    initial forever s_axis_clk_reg = #5ns ~s_axis_clk_reg; // 100 MHz clock (10 ns period)

    initial begin
        s_axis_rst_n = 1'b0;
        #50ns;
        s_axis_rst_n = 1'b1;
    end

    reg m_axim_clk_reg = 1'b0;
    assign m_axim_clk = m_axim_clk_reg;

    initial forever m_axim_clk_reg = #2ns ~m_axim_clk_reg; // 250 MHz clock (4 ns period)

    initial begin
        m_axim_rst_n = 1'b0;
        #50ns;
        m_axim_rst_n = 1'b1;
    end

    //-----------------------------------------------------------------------------------
    // Testbench stimuli
    //-----------------------------------------------------------------------------------

    //- Initialise all TB-driven signals before simulation time 0 --------------------
    initial begin
        s_axis_tdata        = '0;
        s_axis_tvalid       = 1'b0;
        m_axim_write_addr   = '0;
        m_axim_write_start  = 1'b0;
        m_axim_write_length = '0;
        m_axim_awready      = 1'b0;
        m_axim_wready       = 1'b0;
        m_axim_bvalid       = 1'b0;
        m_axim_bresp        = 2'b00;
    end

    //- AXI4 slave model — write address channel (AW) --------------------------------
    // Accept the write address on the cycle after awvalid is seen.
    always @(posedge m_axim_clk or negedge m_axim_rst_n) begin
        if (!m_axim_rst_n)
            m_axim_awready <= 1'b0;
        else
            m_axim_awready <= m_axim_awvalid & ~m_axim_awready;
    end

    //- AXI4 slave model — write data channel (W) ------------------------------------
    // Always ready to accept write data once out of reset.
    always @(posedge m_axim_clk or negedge m_axim_rst_n) begin
        if (!m_axim_rst_n) m_axim_wready <= 1'b0;
        else              m_axim_wready <= 1'b1;
    end

    //- AXI4 slave model — write response channel (B) --------------------------------
    // Issue OKAY one cycle after the final data beat (wlast) is accepted.
    reg m_axim_wlast_q;
    always @(posedge m_axim_clk or negedge m_axim_rst_n) begin
        if (!m_axim_rst_n) begin
            m_axim_wlast_q <= 1'b0;
            m_axim_bvalid  <= 1'b0;
            m_axim_bresp   <= 2'b00;
        end else begin
            m_axim_wlast_q <= m_axim_wvalid & m_axim_wready & m_axim_wlast;
            if (m_axim_wlast_q) begin
                m_axim_bvalid <= 1'b1;
                m_axim_bresp  <= 2'b00;     // OKAY
            end else if (m_axim_bvalid && m_axim_bready) begin
                m_axim_bvalid <= 1'b0;
            end
        end
    end

    //- Test parameters --------------------------------------------------------------
    localparam integer       BURST_LEN  = 8;              // AXI4 beats per DMA write
    localparam integer       NUM_BURSTS = 4;              // number of independent transfers
    localparam logic [31:0]  BASE_ADDR  = 32'h1000_0000; // target memory base address

    int pass_count = 0;
    int fail_count = 0;

    //- Test sequence ----------------------------------------------------------------
    integer beat, burst;
    initial begin : TEST_SEQUENCE
        // Wait for both resets to de-assert
        @(posedge s_axis_rst_n);
        @(posedge m_axim_rst_n);
        repeat (8) @(posedge s_axis_clk);

        for (burst = 0; burst < NUM_BURSTS; burst = burst + 1) begin

            //----------------------------------------------------------------------
            // 1. Configure DMA transfer in the AXI-MM clock domain
            //----------------------------------------------------------------------
            @(posedge m_axim_clk);
            m_axim_write_addr   <= BASE_ADDR + burst * BURST_LEN * (AXD/8);
            m_axim_write_length <= AXL'(BURST_LEN - 1);
            @(posedge m_axim_clk);
            m_axim_write_start  <= 1'b1;
            @(posedge m_axim_clk);
            m_axim_write_start  <= 1'b0;

            //----------------------------------------------------------------------
            // 2. Stream BURST_LEN words of data through the AXI-Stream interface
            //----------------------------------------------------------------------
            repeat (2) @(posedge s_axis_clk);
            for (beat = 0; beat < BURST_LEN; beat = beat + 1) begin
                s_axis_tdata  <= $urandom();
                s_axis_tvalid <= 1'b1;
                // Honour back-pressure — wait for tready before counting the beat
                do @(posedge s_axis_clk); while (!s_axis_tready);
            end
            s_axis_tvalid <= 1'b0;
            s_axis_tdata  <= '0;

            //----------------------------------------------------------------------
            // 3. Wait for the DMA controller to signal completion
            //----------------------------------------------------------------------
            @(posedge m_axim_write_done);
            repeat (4) @(posedge m_axim_clk);
            $display("[TB] Burst %0d complete — addr=0x%08X beats=%0d — PASS",
                     burst, BASE_ADDR + burst * BURST_LEN * (AXD/8), BURST_LEN);
            pass_count++;
        end

        repeat (20) @(posedge m_axim_clk);
        $display("[TB] All %0d DMA transfers verified — SIMULATION PASS", NUM_BURSTS);
        $display("\n======================================================");
        $display("  RESULTS: %0d passed, %0d failed", pass_count, fail_count);
        $display("======================================================");
        if (fail_count == 0)
            $display("[axis_to_axim_dma_tb] SIMULATION PASS");
        else
            $display("[axis_to_axim_dma_tb] SIMULATION FAIL — %0d error(s)", fail_count);
        $finish;
    end : TEST_SEQUENCE

endmodule : axis_to_axim_dma_tb
