import axi_vip_pkg::*;  // Import AXI VIP package

module AXIM_To_AXIS_DMA_tb();
    `define AXI_IF u_axi_vip_master.inst.IF
    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    // AXI Memory Mapped Parameters         //-------------------------------------------
    localparam integer AXI =  1;            // Read/Write User ID.
    localparam integer AXA = 32;            // Read/Write Address bus width in bits
    localparam integer AXL =  8;            // Read/Write Write length bus width in bits
    localparam integer AXS =  3;            // Read/Write Burst size bus width in bits
    localparam integer AXT =  2;            // Read/Write Burst type bus width in bits
    localparam integer AXP =  3;            // Read/Write Protection flags bus width in bits
    localparam integer AXC =  4;            // Read/Write Cache flags bus width in bits
    localparam integer AXD = 64;            // Read/Write Data bus width in bits
    localparam integer AXB = AXD/8;         // Write Byte strobe bus width in bits
    localparam integer AXR =  2;            // Read/Write Response

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // AXI Memory Mapped Global Signals    //-------------------------------------------
    bit            axim_clk = 1'b1;        // AXI Memory Mapped clock
    bit            axim_rstn = 1'b0;       // AXI Memory Mapped reset (active-low)
    bit [64*4096-1:0] wdata = 'h0;          // Write data to AXI Memory Mapped interface
    bit [64*4096-1:0] rdata = 'h0;          // Read data from AXI Memory Mapped interface
    // Agents                              //-------------------------------------------
    axi_mst_agent  agent;                  // The AXI Master agent for driving the AXI interface
    // AXI Write Address Channel           //-------------------------------------------
    wire [AXA-1:0] m_axi_awaddr;           // AXI Write address
    wire [AXL-1:0] m_axi_awlen;            // AXI Write burst length
    wire [AXS-1:0] m_axi_awsize;           // AXI Write burst size
    wire [AXT-1:0] m_axi_awburst;          // AXI Burst type
    wire           m_axi_awvalid;          // AXI Address is valid
    wire           m_axi_awready;          // AXI Ready for address
    // AXI Write Data Channel              //-------------------------------------------
    wire [AXD-1:0] m_axi_wdata;            // AXI Write data.
    wire [AXB-1:0] m_axi_wstrb;            // AXI Write byte strobes.
    wire           m_axi_wlast;            // AXI Write last.
    wire           m_axi_wvalid;           // AXI Write data is valid.
    wire           m_axi_wready;           // AXI Write data is ready.
    // AXI Write Response Channel          //--------------------------------------------
    wire [AXR-1:0] m_axi_bresp;            // AXI Write response.
    wire           m_axi_bvalid;           // AXI Write response is valid
    wire           m_axi_bready;           // AXI Target is ready for response
    // AXI Read Address Channel            //--------------------------------------------
    wire [AXA-1:0] m_axi_araddr;           // AXI Read address
    wire [AXL-1:0] m_axi_arlen;            // AXI Read burst length
    wire [AXS-1:0] m_axi_arsize;           // AXI Read burst size
    wire [AXT-1:0] m_axi_arburst;          // AXI Burst type
    wire           m_axi_arvalid;          // AXI Address is valid
    wire           m_axi_arready;          // AXI Ready for address
    // AXI Read Data Channel               //--------------------------------------------
    wire [AXD-1:0] m_axi_rdata;            // AXI Read data.
    wire [AXR-1:0] m_axi_rresp;            // AXI Read response.
    wire           m_axi_rlast;            // AXI Read last.
    wire           m_axi_rvalid;           // AXI Read response is valid.
    wire           m_axi_rready;           // AXI Read data is ready.
    // DMA Configuration Signals           //--------------------------------------------
    reg  [AXA-1:0] m_axim_read_addr;       // Read address for DMA
    reg  [AXL-1:0] m_axim_read_length;     // Read burst length for DMA
    reg            m_axim_read_start;      // Start DMA read
    wire           m_axim_read_busy;       // Read DMA busy
    wire           m_axim_read_done;       // Read DMA done
    reg  [AXA-1:0] m_axim_write_addr;      // Write address for DMA
    reg  [AXL-1:0] m_axim_write_length;    // Write burst length for DMA
    reg            m_axim_write_start;     // Start DMA write
    wire           m_axim_write_busy;      // Write DMA busy
    wire           m_axim_write_done;      // Write DMA done
    // AXI Stream Global Signals           //--------------------------------------------
    bit            axis_clk = 1'b1;        // AXI-Stream clock
    bit            axis_rstn = 1'b0;       // AXI-Stream reset (active-low)
    // AXI Stream Slave Interface          //--------------------------------------------
    wire [AXD-1:0] s_axis_tdata;           // AXI Stream data
    reg            s_axis_tready;          // AXI-Stream ready
    wire           s_axis_tvalid;          // AXI-Stream valid
    // AXI VIP                             //--------------------------------------------
    xil_axi_resp_t wresp;                  // AXI Write response from VIP
    xil_axi_resp_t [255:0]    rresp;       // AXI Read response from VIP
    xil_axi_data_beat [255:0] ruser;       // AXI Read user data from VIP

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------

    //----------------------------------------------------------------------------------
    // Tasks
    //----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    AXIM_BRAM
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .AXI                ( AXI               ), // Read/Write User ID.
        .AXA                ( AXA               ), // Read/Write Address bus width in bits
        .AXL                ( AXL               ), // Read/Write Write length bus width in bits
        .AXS                ( AXS               ), // Read/Write Burst size bus width in bits
        .AXT                ( AXT               ), // Read/Write Burst type bus width in bits
        .AXP                ( AXP               ), // Read/Write Protection flags bus width in bits
        .AXC                ( AXC               ), // Read/Write Cache flags bus width in bits
        .AXD                ( AXD               ), // Read/Write Data bus width in bits
        .AXB                ( AXB               ), // Write Byte strobe bus width in bits
        .AXR                ( AXR               )) // Read/Write Response bus width in bits
    u_AXIM_BRAM                                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .s_axim_clk         ( axim_clk          ), // [I][1] AXI Memory Mapped clock
        .s_axim_rstn        ( axim_rstn         ), // [I][1] AXI Memory Mapped reset (active-low)
        //-----------------------------------------//------------------------------------
        // AXI Memory Mapped Write Address         // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .s_axim_awaddr      ( m_axi_awaddr      ), // [I][1] Write Address bus
        .s_axim_awlen       ( m_axi_awlen       ), // [I][L] Write Burst length bus
        .s_axim_awsize      ( m_axi_awsize      ), // [I][S] Write Burst size bus
        .s_axim_awburst     ( m_axi_awburst     ), // [I][T] Write Burst type bus
        .s_axim_awvalid     ( m_axi_awvalid     ), // [I][1] Write Address valid signal
        .s_axim_awready     ( m_axi_awready     ), // [O][1] Write Address ready signal
        //-----------------------------------------//------------------------------------
        // AXI Memory Mapped Write Data            // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .s_axim_wdata       ( m_axi_wdata       ), // [I][D] Write Data bus
        .s_axim_wstrb       ( m_axi_wstrb       ), // [I][B] Write Byte strobe bus
        .s_axim_wlast       ( m_axi_wlast       ), // [I][1] Write Last signal
        .s_axim_wvalid      ( m_axi_wvalid      ), // [I][1] Write Data valid signal
        .s_axim_wready      ( m_axi_wready      ), // [O][1] Write Data ready signal
        //-----------------------------------------//------------------------------------
        // AXI Memory Mapped Write Response        // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .s_axim_bresp       ( m_axi_bresp       ), // [O][R] Write Response bus
        .s_axim_bvalid      ( m_axi_bvalid      ), // [O][1] Write Response valid signal
        .s_axim_bready      ( m_axi_bready      ), // [I][1] Write Response ready signal
        //-----------------------------------------//------------------------------------
        // AXI Memory Mapped Read Address          // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .s_axim_araddr      ( m_axi_araddr      ), // [I][A] Read Address bus
        .s_axim_arlen       ( m_axi_arlen       ), // [I][L] Read Burst length bus
        .s_axim_arsize      ( m_axi_arsize      ), // [I][S] Read Burst size bus
        .s_axim_arburst     ( m_axi_arburst     ), // [I][T] Read Burst type bus
        .s_axim_arvalid     ( m_axi_arvalid     ), // [I][1] Read Address valid signal
        .s_axim_arready     ( m_axi_arready     ), // [O][1] Read Address ready signal
        //-----------------------------------------//-----------------------------------
        // AXI Memory Mapped Read Data/Response    // Direction, size and descriptions
        //-----------------------------------------//-----------------------------------
        .s_axim_rdata       ( m_axi_rdata       ), // [O][D] Read Data bus
        .s_axim_rresp       ( m_axi_rresp       ), // [O][R] Read Response bus
        .s_axim_rlast       ( m_axi_rlast       ), // [O][1] Last transaction in burst
        .s_axim_rvalid      ( m_axi_rvalid      ), // [O][1] Read data is valid
        .s_axim_rready      ( m_axi_rready      ));// [I][1] Ready for read data

    AXIM_To_AXIS_DMA
    #(  //-----------------------------------------//-----------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//-----------------------------------
        .AXI                ( AXI               ), // Read/Write User ID.
        .AXA                ( AXA               ), // Read/Write Address bus width in bits
        .AXL                ( AXL               ), // Read/Write Write length bus width in bits
        .AXS                ( AXS               ), // Read/Write Burst size bus width in bits
        .AXT                ( AXT               ), // Read/Write Burst type bus width in bits
        .AXP                ( AXP               ), // Read/Write Protection flags bus width in bits
        .AXC                ( AXC               ), // Read/Write Cache flags bus width in bits
        .AXD                ( AXD               ), // Read/Write Data bus width in bits
        .AXB                ( AXB               ), // Write Byte strobe bus width in bits
        .AXR                ( AXR               )) // Read/Write Response bus width in bits
    u_AXIM_To_AXIS_DMA                             //-----------------------------------
    (   //-----------------------------------------//-----------------------------------
        // Global Signals                          // Direction, size and descriptions
        //-----------------------------------------//-----------------------------------
        .m_axim_clk         ( axim_clk          ), // [I][1] AXI Memory Mapped clock
        .m_axim_rstn        ( axim_rstn         ), // [I][1] AXI Memory Mapped reset (active-low)
        //-----------------------------------------//-----------------------------------
        // AXI Memory Mapped Read Address          // Direction, size and descriptions
        //-----------------------------------------//-----------------------------------
        .m_axim_araddr      ( m_axi_araddr      ), // [O][A] Read Address bus
        .m_axim_arlen       ( m_axi_arlen       ), // [O][L] Read Burst length bus
        .m_axim_arsize      ( m_axi_arsize      ), // [O][S] Read Burst size bus
        .m_axim_arburst     ( m_axi_arburst     ), // [O][T] Read Burst type bus
        .m_axim_arvalid     ( m_axi_arvalid     ), // [O][1] Read Address valid signal
        .m_axim_arready     ( m_axi_arready     ), // [I][1] Read Address ready signal
        // AXI Memory Mapped Read Data/Response    //-----------------------------------
        .m_axim_rdata       ( m_axi_rdata       ), // [O][D] Read Data bus
        .m_axim_rresp       ( m_axi_rresp       ), // [O][R] Read Response bus
        .m_axim_rlast       ( m_axi_rlast       ), // [O][1] Last transaction in burst
        .m_axim_rvalid      ( m_axi_rvalid      ), // [O][1] Read data is valid
        .m_axim_rready      ( m_axi_rready      ), // [I][1] Ready for read data
        //-----------------------------------------//------------------------------------
        // AXI-Stream to BRAM                      // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        // AXI DMA Configuration                   //-----------------------------------
        .m_axim_read_addr   ( m_axim_read_addr  ), // [O][A] Write address for DMA
        .m_axim_read_length ( m_axim_read_length), // [O][L] Write burst length for DMA
        .m_axim_read_start  ( m_axim_read_start ), // [O][1] Start read DMA
        .m_axim_read_busy   ( m_axim_read_busy  ), // [I][1] Write DMA busy
        .m_axim_read_done   ( m_axim_read_done  ), // [I][1] Write DMA done
        //-----------------------------------------//-----------------------------------
        // BRAM to AXI-Stream                      // Direction, size and descriptions
        //-----------------------------------------//-----------------------------------
        // AXI-Stream                              //------------------------------------
        .m_axis_clk         ( axis_clk          ), // [O][1] AXI-Stream clock
        .m_axis_rstn        ( axis_rstn         ), // [O][1] AXI-Stream reset (active-low)
        .m_axis_tready      ( s_axis_tready     ), // [I][1] AXI-Stream ready
        .m_axis_tvalid      ( s_axis_tvalid     ), // [O][1] AXI-Stream valid
        .m_axis_tdata       ( s_axis_tdata      ));// [O][D] AXI-Stream data

    axis_protocol_checker u_axis_protocol_checker
    (   //-----------------------------------------//-----------------------------------
        // AXI-Stream Interface                    // Direction, size and descriptions
        //-----------------------------------------//-----------------------------------
        .aclk               ( axis_clk          ), // [I][1] AXI-Stream clock
        .aresetn            ( axis_rstn         ), // [I][1] AXI-Stream reset (active-low)
        .pc_axis_tready     ( s_axis_tready     ), // [I][1] AXI-Stream ready
        .pc_axis_tvalid     ( s_axis_tvalid     ), // [I][1] AXI-Stream valid
        .pc_axis_tdata      ( s_axis_tdata      ), // [I][D] AXI-Stream data
        .pc_asserted        (                   ), // [O][1] Protocol Checker asserted
        .pc_status          (                   ));// [O][D] Protocol Checker status


    axi_vip_master u_axi_vip_master                //------------------------------------
    (   //-----------------------------------------//-----------------------------------
        // Global Signals                          // Direction, size and descriptions
        //-----------------------------------------//-----------------------------------
        .aclk               ( axim_clk          ), // [I][1] AXI clock
        .aresetn            ( axim_rstn         ), // [I][1] AXI reset (active-low)
        //-----------------------------------------//-----------------------------------
        // AXI Write Address Channel               // Direction, size and descriptions
        //-----------------------------------------//-----------------------------------
        .m_axi_awlen       ( m_axi_awlen        ), // [O][L] Write Burst length bus
        .m_axi_awaddr      ( m_axi_awaddr       ), // [O][A] Write Address bus
        .m_axi_awcache     (                    ), //
        .m_axi_awlock      (                    ), //
        .m_axi_awprot      (                    ), //
        .m_axi_awregion    (                    ), //
        .m_axi_awqos       (                    ), //
        .m_axi_awsize      ( m_axi_awsize       ), // [O][S] Write Burst size bus
        .m_axi_awburst     ( m_axi_awburst      ), // [O][T] Write Burst type bus
        .m_axi_awvalid     ( m_axi_awvalid      ), // [O][1] Write Address valid signal
        .m_axi_awready     ( m_axi_awready      ), // [I][1] Write Address ready signal
        //-----------------------------------------//-----------------------------------
        // AXI Write Data Channel                  // Direction, size and descriptions
        //-----------------------------------------//-----------------------------------
        .m_axi_wdata        ( m_axi_wdata       ), // [O][D] Write Data bus
        .m_axi_wstrb        ( m_axi_wstrb       ), // [O][B] Write Byte strobe bus
        .m_axi_wlast        ( m_axi_wlast       ), // [O][1] Write Last signal
        .m_axi_wvalid       ( m_axi_wvalid      ), // [O][1] Write Data valid signal
        .m_axi_wready       ( m_axi_wready      ), // [I][1] Write Data ready signal
        //-----------------------------------------//-----------------------------------
        // AXI Write Response Channel              // Direction, size and descriptions
        //-----------------------------------------//-----------------------------------
        .m_axi_bresp        ( m_axi_bresp       ), // [I][R] Write Response bus
        .m_axi_bvalid       ( m_axi_bvalid      ), // [I][1] Write Response valid signal
        .m_axi_bready       ( m_axi_bready      ), // [O][1] Write Response ready signal
        //-----------------------------------------//-----------------------------------
        // AXI Read Address Channel                // Direction, size and descriptions
        //-----------------------------------------//-----------------------------------
        .m_axi_araddr       (                   ), // [O][A] Read Address bus
        .m_axi_arlen        (                   ), // [O][L] Read Burst length bus
        .m_axi_arlock       (                   ), // [O][2] Read lock type
        .m_axi_arcache      (                   ), // [O][C] Read cache flags
        .m_axi_arprot       (                   ), // [O][P] Read Protection flags
        .m_axi_arregion     (                   ), // [O][ ]
        .m_axi_arqos        (                   ), // [O][ ]
        .m_axi_arsize       (                   ), // [O][S] Read Burst size bus
        .m_axi_arburst      (                   ), // [O][T] Read Burst type bus
        .m_axi_arvalid      (                   ), // [O][1] Read Address valid signal
        .m_axi_arready      ( 1'b0              ), // [I][1] Read Address ready signal
        //-----------------------------------------//-----------------------------------
        // AXI Read Data Channel                   // Direction, size and descriptions
        //-----------------------------------------//-----------------------------------
        .m_axi_rdata        ( {AXD{1'b0}}       ), // [I][D] Read Data bus
        .m_axi_rresp        ( {AXR{1'b0}}       ), // [I][R] Read Response bus
        .m_axi_rlast        ( 1'b0              ), // [I][1] Last transaction in burst
        .m_axi_rvalid       ( 1'b0              ), // [I][1] Read data is valid
        .m_axi_rready       (                   ));// [O][1] AXI Read data ready signal)

    //-----------------------------------------------------------------------------------
    // Stimulus generation
    //-----------------------------------------------------------------------------------
    initial forever axis_clk = #5.000ns ~axis_clk; // Generate AXI-Stream clock with 10ns period
    initial forever axim_clk = #2.000ns ~axim_clk; // Generate AXI clock with 4ns period

    initial begin
        axim_rstn = 1'b0;
        #50ns; // Hold reset for 50ns
        axim_rstn = 1'b1; // Release reset after 50ns
    end

    initial begin
        axis_rstn = 1'b0;
        #50ns; // Hold reset for 50ns
        axis_rstn = 1'b1; // Release reset after 50ns
    end

    initial begin
        $dumpfile("AXIM_To_AXIS_DMA.vcd");
        $dumpvars(0, AXIM_To_AXIS_DMA_tb);
        $dumpon;
        // Initialize AXI Stream signals
        s_axis_tready = 1'b0;                   // Initialize AXI-Stream ready signal
        // Initialize AXI Memory Mapped signals //---------------------------------------
        m_axim_read_start = 1'b0;               // Initialize DMA read start signal
        m_axim_read_addr = {AXA{1'b0}};         // Initialize DMA read address
        m_axim_read_length = {AXL{1'b0}};       // Initialize DMA read length
        // Initialize AXI Master agent          //---------------------------------------
        agent = new("axi_mst_agent", u_axi_vip_master.inst.IF);
        u_axi_vip_master.inst.IF.set_supports_read();
        u_axi_vip_master.inst.IF.set_supports_write();
        u_axi_vip_master.inst.IF.clr_xilinx_slave_ready_check();
        u_axi_vip_master.inst.IF.clr_xilinx_reset_check();
        u_axi_vip_master.inst.clr_fatal_to_warnings();
        // Wait for reset to be released
        while (axim_rstn !== 1'b1) @(posedge axim_clk); // Wait for AXI Memory Mapped reset to be released
        while (axis_rstn !== 1'b1) @(posedge axis_clk); // Wait for AXI-Stream reset to be released
        repeat (10) @(posedge axim_clk); // Wait for 10 clock cycles after reset
        // Start the AXI Master agent

        agent.start_master();
        // Start the AXI test
        fork                                        //
            begin : TEST                            // Start the AXI test
                // Enable AXI-Stream                //-----------------------------------
                @(posedge axis_clk);                //
                s_axis_tready = 1'b1;               //
                @(posedge axis_clk);                //
                // Populate write data for AXI Memory Mapped interface
                @(posedge axim_clk);                // Wait for AXI Memory Mapped clock
                // Generate random write data for AXI Memory Mapped interface
                for (int i = 0; i < 4096; i++) begin
                    wdata[i*64 +: 64] = {$random(), $random()}; // Generate random 64-bit data for each word
                end
                // Write data to AXI Memory Mapped interface
                agent.AXI4_WRITE_BURST(
                    .id     ('0),
                    .addr   (xil_axi_ulong'(32'h00000000)),
                    .len    (xil_axi_len_t'(255)),
                    .size   (xil_axi_size_t'(XIL_AXI_SIZE_4BYTE)),
                    .burst  (xil_axi_burst_t'(XIL_AXI_BURST_TYPE_INCR)),
                    .lock   (xil_axi_lock_t'(XIL_AXI_ALOCK_NOLOCK)),
                    .cache  ('0),
                    .prot   ('0),
                    .region ('0),
                    .qos    ('0),
                    .awuser ('0),
                    .data   (wdata),
                    .wuser  ('0),
                    .resp   (wresp));
                // Start the read DMA operation     //-----------------------------------
                m_axim_read_addr = 'h0000_0000;     // Set read address
                m_axim_read_length = 8'd255;        // Set read burst length for DMA
                m_axim_read_start = 1'b1;           // Start DMA read

                while (m_axim_read_busy !== 1'b1) begin     // Wait for read DMA to complete
                    @(posedge axim_clk);            //
                end                                 //
                @(posedge axim_clk);                // Wait for 10 clock cycles
                m_axim_read_start = 1'b0;           // Stop DMA read after 10 cycles
                while (m_axim_read_done !== 1'b1) begin // Wait for read DMA to complete
                    @(posedge axim_clk);            //
                end                                 //

            end : TEST
            begin : TIMEOUT
                // Timeout after 1000 clock cycles
                repeat (1000000) @(posedge axim_clk);
                $display("Timeout: No response from AXI Memory Mapped interface.");
                $finish;
            end
        join_any
        #10us; // Allow time for operations to complete
        $finish; // End simulation after tests complete
    end

endmodule : AXIM_To_AXIS_DMA_tb
                // Timeout after 1000 clock cycles
                repeat (1000000) @(posedge axim_clk);
                $display("Timeout: No response from AXI Memory Mapped interface.");
                $finish;
            end
        join_any
        #10us; // Allow time for operations to complete
        $finish; // End simulation after tests complete
    end

endmodule : AXIM_To_AXIS_DMA_tb
