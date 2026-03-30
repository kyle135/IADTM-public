module fifo_to_axim_tb();
    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    // AXI Memory Mapped Parameters     //-----------------------------------------------
    localparam int AXI =  1;            // Read/Write User ID.
    localparam int AXA = 32;            // Read/Write Address bus width in bits
    localparam int AXL =  8;            // Read/Write Write length bus width in bits
    localparam int AXS =  3;            // Read/Write Burst size bus width in bits
    localparam int AXT =  2;            // Read/Write Burst type bus width in bits
    localparam int AXP =  3;            // Read/Write Protection flags bus width in bits
    localparam int AXC =  3;            // Read/Write Cache flags bus width in bits
    localparam int AXD = 64;            // Read/Write Data bus width in bits
    localparam int AXB = AXD/8;         // Write Byte strobe bus width in bits
    localparam int AXR =  2;            // Read/Write Response
    // Sample Parameters                //-----------------------------------------------
    localparam int AXSAMPLE = 8192;     // Number of elements in FIFO

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // AXI Memory Mapped globals        //-----------------------------------------------
    reg            m_axim_clk = 1'b1;   // AXI Memory Mapped clock
    reg            m_axim_rstn = 1'b0;  // AXI Memory Mapped reset (active-low)
    // FIFO Write Interface             //-----------------------------------------------
    reg            fifo_wclk = 1'b1;    // FIFO Write clock
    reg            fifo_wrstn = 1'b0;   // FIFO Write reset (active-low)
    reg  [AXD-1:0] fifo_wdata;          // FIFO Write data
    reg            fifo_wena;           // FIFO Write enable
    wire           fifo_full;           // FIFO Full signal
    // FIFO Read Interface              //-----------------------------------------------
    wire           fifo_rena;           // FIFO Read enable
    wire [AXD-1:0] fifo_rdata;          // FIFO Read data
    wire           fifo_empty;          // FIFO empty signal
    // AXI Memory Mapped Interface      //-----------------------------------------------
    reg  [AXA-1:0] m_axim_write_addr;   // DMA Base address for write operations
    reg            m_axim_write_start;  // Start DMA Write operation
    reg  [AXL-1:0] m_axim_write_length; // DMA Burst Write length
    wire           m_axim_write_busy;   // DMA Write operation is busy
    wire           m_axim_write_done;   // DMA Write operation is done
    // AXI Memory Mapped Write Address  //-----------------------------------------------
    wire           m_axim_awready;      // AXI Memory Mapped Write address ready
    wire           m_axim_awvalid;      // AXI Memory Mapped Write address valid
    wire [AXA-1:0] m_axim_awaddr;       // AXI Memory Mapped Write address
    wire [AXL-1:0] m_axim_awlen;        // AXI Memory Mapped Write length
    wire [AXS-1:0] m_axim_awsize;       // AXI Memory Mapped Write size
    wire [AXT-1:0] m_axim_awburst;      // AXI Memory Mapped Write burst type
    // AXI Memory Mapped Write Data     //-----------------------------------------------
    wire           m_axim_wready;       // AXI Memory Mapped Write data ready
    wire           m_axim_wvalid;       // AXI Memory Mapped Write data valid
    wire           m_axim_wlast;        // AXI Memory Mapped Write last
    wire [AXD-1:0] m_axim_wdata;        // AXI Memory Mapped Write data
    wire [AXB-1:0] m_axim_wstrb;        // AXI Memory Mapped Write strobe
    // AXI Memory Mapped Write Response //-----------------------------------------------
    wire [AXR-1:0] m_axim_bresp;        // AXI Memory Mapped Write response
    wire           m_axim_bvalid;       // AXI Memory Mapped Write response valid
    wire           m_axim_bready;       // AXI Memory Mapped Write response ready

    //-----------------------------------------------------------------------------------
    // Module Instantiation
    //-----------------------------------------------------------------------------------
    AsynchronousFIFO_8192_64
    #(  //------------------------------------------//-----------------------------------
        // Parameters                               // Descriptions
        //------------------------------------------//-----------------------------------
        .D                  ( AXD                ), // Data bus width in bits
        .N                  ( AXSAMPLE           )) // Number of elements
    u_AsynchronousFIFO                              //-----------------------------------
    (   //------------------------------------------//-----------------------------------
        // Write Interface                          // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .wclk               ( fifo_wclk          ), // [I][1] Write clock
        .wrstn              ( fifo_wrstn         ), // [I][1] Write reset (active-low)
        .wena               ( fifo_wena          ), // [I][1] Write enable
        .wdat               ( fifo_wdata         ), // [I][D] Write data
        .full               ( fifo_full          ), // [O][1] FIFO full
        //------------------------------------------//-----------------------------------
        // Read Interface                           // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .rclk               ( m_axim_clk         ), // [I][1] Read clock
        .rrstn              ( m_axim_rstn        ), // [I][1] Read reset (active-low)
        .rena               ( fifo_rena          ), // [I][1] Read enable
        .rdat               ( fifo_rdata         ), // [O][D] Read data
        .empty              ( fifo_empty         ));// [O][1] FIFO empty

    fifo_to_axim
    #(  //------------------------------------------//-----------------------------------
        // Parameters                               // Descriptions
        //------------------------------------------//-----------------------------------
        // AXI Memory Mapped parameters             //-----------------------------------
        .AXI                ( AXI                ), // AXI User ID bus width in bits
        .AXA                ( AXA                ), // AXI Address bus width in bits
        .AXL                ( AXL                ), // AXI Length bus width in bits
        .AXS                ( AXS                ), // AXI Size bus width in bits
        .AXT                ( AXT                ), // AXI Burst Type bus width in bits
        .AXP                ( AXP                ), // AXI Protection bus width in bits
        .AXC                ( AXC                ), // AXI Cache bus width in bits
        .AXD                ( AXD                ), // AXI Data bus width in bits
        .AXB                ( AXB                ), // AXI Byte Strobe bus width in bits
        .AXR                ( AXR                ), // AXI Response bus width in bits
        // FIFO parameters                          //-----------------------------------
        .AXSAMPLE           ( AXSAMPLE           )) // FIFO Sample count
    u_FIFO_To_AXIM                                  //-----------------------------------
    (   //------------------------------------------//-----------------------------------
        // Global Signals                           // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .clk                ( m_axim_clk         ), // [I][1] AXI Memory Mapped clock
        .rstn               ( m_axim_rstn        ), // [I][1] AXI Memory Mapped reset (active-low)
        //------------------------------------------//-----------------------------------
        // FIFO Read Interface                      // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .fifo_rena          ( fifo_rena          ), // [O][1] FIFO Read enable
        .fifo_rdata         ( fifo_rdata         ), // [I][D] FIFO Read data
        .fifo_empty         ( fifo_empty         ), // [I][1] FIFO empty
        //------------------------------------------//-----------------------------------
        // AXI Memory Mapped Interface              // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        // AXI Memory Mapped Control Signals        //-----------------------------------
        .m_axim_write_addr  ( m_axim_write_addr  ), // [I][A] DMA Base address for write operations
        .m_axim_write_start ( m_axim_write_start ), // [I][1] Start DMA Write operation
        .m_axim_write_length( m_axim_write_length), // [I][L] DMA Write length
        .m_axim_write_busy  ( m_axim_write_busy  ), // [O][1] DMA Write operation is busy
        .m_axim_write_done  ( m_axim_write_done  ), // [O][1] DMA Write operation is done
        // AXI Memory Mapped Write Address Channel  //-----------------------------------
        .m_axim_awaddr      ( m_axim_awaddr      ), // [O][A] AXI Memory Mapped Write address
        .m_axim_awlen       ( m_axim_awlen       ), // [O][L] AXI Memory Mapped Write length
        .m_axim_awsize      ( m_axim_awsize      ), // [O][S] AXI Memory Mapped Write size
        .m_axim_awburst     ( m_axim_awburst     ), // [O][T] AXI Memory Mapped Write burst type
        .m_axim_awvalid     ( m_axim_awvalid     ), // [O][1] AXI Memory Mapped Write address valid
        .m_axim_awready     ( m_axim_awready     ), // [I][1] AXI Memory Mapped Write address ready
        // AXI Memory Mapped Write Data Channel     //-----------------------------------
        .m_axim_wready      ( m_axim_wready      ), // [I][1] AXI Memory Mapped Write data ready
        .m_axim_wvalid      ( m_axim_wvalid      ), // [O][1] AXI Memory Mapped Write data valid
        .m_axim_wlast       ( m_axim_wlast       ), // [O][1] AXI Memory Mapped Last write in burst
        .m_axim_wdata       ( m_axim_wdata       ), // [O][D] AXI Memory Mapped Write data
        .m_axim_wstrb       ( m_axim_wstrb       ), // [O][B] AXI Memory Mapped Write byte strobe
        // AXI Memory Mapped Write Response Channel //-----------------------------------
        .m_axim_bresp       ( m_axim_bresp       ), // [I][R] AXI Memory Mapped Write response
        .m_axim_bvalid      ( m_axim_bvalid      ), // [I][1] AXI Memory Mapped Write response valid
        .m_axim_bready      ( m_axim_bready      ));// [O][1] AXI Memory Mapped Write response ready

    axim_bram
    #(  //------------------------------------------//-----------------------------------
        // Parameters                               // Descriptions
        //------------------------------------------//-----------------------------------
        // AXI Memory Mapped parameters             //-----------------------------------
        .AXI                ( AXI                ), // Read/Write User ID.
        .AXA                ( AXA                ), // Read/Write Address bus width in bits
        .AXL                ( AXL                ), // Read/Write Write length bus width in bits
        .AXS                ( AXS                ), // Read/Write Burst size bus width in bits
        .AXT                ( AXT                ), // Read/Write Burst type bus width in bits
        .AXP                ( AXP                ), // Read/Write Protection flags bus width in bits
        .AXC                ( AXC                ), // Read/Write Cache flags bus width in bits
        .AXD                ( AXD                ), // Read/Write Data bus width in bits
        .AXB                ( AXB                ), // Write Byte strobe bus width in bits
        .AXR                ( AXR                ), // Read/Write Response bus width in bits
        // BRAM parameters                          //-----------------------------------
        .BRAM_DEPTH         ( AXSAMPLE           )) // BRAM depth in words
    u_AXIM_BRAM                                     //-----------------------------------
    (   //------------------------------------------//-----------------------------------
        // Global Signals                           // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .s_axim_clk         ( m_axim_clk         ), // [I][1] AXI Memory Mapped clock
        .s_axim_rstn        ( m_axim_rstn        ), // [I][1] AXI Memory Mapped reset (active-low)
        //------------------------------------------//-----------------------------------
        // AXI Memory Mapped Write Address          // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .s_axim_awaddr      ( m_axim_awaddr      ), // [I][A] Write Address bus
        .s_axim_awlen       ( m_axim_awlen       ), // [I][L] Write Burst length bus
        .s_axim_awsize      ( m_axim_awsize      ), // [I][S] Write Burst size bus
        .s_axim_awburst     ( m_axim_awburst     ), // [I][T] Write Burst type bus
        .s_axim_awvalid     ( m_axim_awvalid     ), // [I][1] Write Address valid signal
        .s_axim_awready     ( m_axim_awready     ), // [O][1] Write Address ready signal
        //------------------------------------------//-----------------------------------
        // AXI Memory Mapped Write Data             // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .s_axim_wdata       ( m_axim_wdata       ), // [I][D] Write Data bus
        .s_axim_wstrb       ( m_axim_wstrb       ), // [I][B] Write Write Byte strobe bus
        .s_axim_wlast       ( m_axim_wlast       ), // [I][1] Write Last signal
        .s_axim_wvalid      ( m_axim_wvalid      ), // [I][1] Write Data valid signal
        .s_axim_wready      ( m_axim_wready      ), // [O][1] Write Data ready signal
        //------------------------------------------//-----------------------------------
        // AXI Memory Mapped Write Response         // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .s_axim_bresp       ( m_axim_bresp       ), // [O][R] Write Response bus
        .s_axim_bvalid      ( m_axim_bvalid      ), // [O][1] Write Response valid signal
        .s_axim_bready      ( m_axim_bready      ), // [I][1] Write Response ready signal
        //------------------------------------------//-----------------------------------
        // AXI Memory Mapped Read Address           // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .s_axim_araddr      ( {AXA{1'b0}}        ), // [I][A] Read Address bus
        .s_axim_arlen       ( {AXL{1'b0}}        ), // [I][L] Read Burst length bus
        .s_axim_arsize      ( {AXS{1'b0}}        ), // [I][S] Read Burst size bus
        .s_axim_arburst     ( {AXT{1'b0}}        ), // [I][B] Read Burst type bus
        .s_axim_arvalid     ( 1'b0               ), // [I][1] Read Address valid signal
        .s_axim_arready     ( m_axim_arready     ), // [O][1] Read Address ready signal
        //------------------------------------------//-----------------------------------
        // AXI Memory Mapped Read Data/Response     // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .s_axim_rready       ( 1'b0              ), // [I][1] Read Data ready signal
        .s_axim_rdata        ( m_axim_rdata      ), // [O][D] Read Data bus
        .s_axim_rresp        ( m_axim_rresp      ), // [O][R] Read Response bus
        .s_axim_rlast        ( m_axim_rlast      ), // [O][1] Last transaction in burst
        .s_axim_rvalid       ( m_axim_rvalid     ));// [O][1] Read data is valid

    //-----------------------------------------------------------------------------------
    // Clock Generation
    //-----------------------------------------------------------------------------------
    // 250 MHz AXIM clock (4 ns period)
    initial forever m_axim_clk = #2.00ns ~m_axim_clk;
    // 100 MHz FIFO write clock (10 ns period)
    initial forever fifo_wclk = #5ns ~fifo_wclk;

    //-----------------------------------------------------------------------------------
    // Reset Generation
    //-----------------------------------------------------------------------------------
    // Reset AXIM interface
    initial begin
        m_axim_rstn = 1'b0;
        #50ns;
        m_axim_rstn = 1'b1;
    end

    // Reset FIFO interface
    initial begin
        fifo_wrstn = 1'b0;
        #50ns;
        fifo_wrstn = 1'b1;
    end

    //-----------------------------------------------------------------------------------
    // Testbench stimulus and checks
    //-----------------------------------------------------------------------------------
    initial begin
        // Change how time is displayed
        $timeformat(-9, 2, " ns");
        // Enable VCD dump for waveform analysis
        $dumpfile("fifo_to_axim.vcd");
        $dumpvars(0, fifo_to_axim_tb);
        $dumpon;        
        // Initialize signals
        fifo_wdata = {AXD{1'b0}};
        fifo_wena = 1'b0;
        m_axim_write_addr = {AXA{1'b0}};
        m_axim_write_start = 1'b0;
        m_axim_write_length = {AXL{1'b0}};
        // Wait for clocks to stabilize
        @(posedge fifo_wclk);
        @(posedge m_axim_clk);
        // Wait for resets to deassert
        while (fifo_wrstn !== 1'b1) @(posedge fifo_wclk);
        $display("[TEST][INFO] FIFO write reset deasserted at %t", $realtime());
        while (m_axim_rstn !== 1'b1) @(posedge m_axim_clk);
        $display("[TEST][INFO] AXIM reset deasserted at %t", $realtime());
        repeat(100) @(posedge m_axim_clk);
        // Start the testbench
        $display("[TEST][INFO] Starting FIFO to AXIM testbench at %t", $realtime());
        fork
            begin : FIFO_WRITER_THREAD
                forever begin
                    // Write data to FIFO
                    fifo_wdata = {$random(), $random()};
                    fifo_wena = 1'b1;
                    @(posedge fifo_wclk);
                    // Wait for FIFO to be ready
                    fifo_wena = 1'b0;
                    while (fifo_full === 1'b1) @(posedge fifo_wclk);
                end
            end : FIFO_WRITER_THREAD
            begin : AXIM_WRITER_THREAD
                // Write data to AXIM interface
                m_axim_write_addr = {AXA{1'b0}};
                m_axim_write_start = 1'b1;
                m_axim_write_length = 8'd255;
                @(posedge m_axim_clk);
                m_axim_write_start = 1'b0;
                @(posedge m_axim_clk);
                // Wait for AXIM write to complete
                while (m_axim_write_done !== 1'b1) @(posedge m_axim_clk);
            end : AXIM_WRITER_THREAD
            begin : TIMEOUT_THREAD
                // Timeout after 1 ms
                #100us;
                $display("[TEST][ERROR] Test timed out at %t", $realtime());
                $finish();
            end : TIMEOUT_THREAD
        join

        #10us;
        $finish();
    end

endmodule : fifo_to_axim_tb
            begin : TIMEOUT_THREAD
                // Timeout after 1 ms
                #100us;
                $display("[TEST][ERROR] Test timed out at %t", $realtime());
                $finish();
            end : TIMEOUT_THREAD
        join

        #10us;
        $finish();
    end

endmodule : fifo_to_axim_tb
