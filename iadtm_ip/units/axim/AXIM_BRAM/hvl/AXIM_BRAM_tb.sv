import axi_vip_pkg::*;  // Import AXI VIP package

module axim_bram_tb();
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
    localparam integer AXD = 32;            // Read/Write Data bus width in bits
    localparam integer AXB =  4;            // Write Byte strobe bus width in bits
    localparam integer AXR =  2;            // Read/Write Response

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
   
    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // AXI Memory Mapped Global Signals    //-------------------------------------------
    bit           axim_clk = 1'b1;         // AXI Memory Mapped clock
    bit           axim_rstn = 1'b0;        // AXI Memory Mapped reset (active-low)
    bit [8*4096-1:0] wdata = 'h0;          // Write data to AXI Memory Mapped interface
    bit [8*4096-1:0] rdata = 'h0;          // Read data from AXI Memory Mapped interface
    // Agents                              //-------------------------------------------
    axi_mst_agent agent;                   // The AXI Master agent for driving the AXI interface
    // AXI Write Address Channel           //-------------------------------------------
    wire [AXA-1:0] m_axi_awaddr;           // AXI Write address
    wire [AXL-1:0] m_axi_awlen;            // AXI Write burst length
    wire [AXS-1:0] m_axi_awsize;           // AXI Write burst size
    wire [AXT-1:0] m_axi_awburst;          // AXI Burst type
    wire           m_axi_awvalid;          // AXI Address is valid
    wire           m_axi_awready;          // AXI Ready for address
    // AXI Write Data Channel               //-------------------------------------------
    wire [AXD-1:0] m_axi_wdata;            // AXI Write data.
    wire [AXB-1:0] m_axi_wstrb;            // AXI Write byte strobes.
    wire           m_axi_wlast;            // AXI Write last.
    wire           m_axi_wvalid;           // AXI Write data is valid.
    wire           m_axi_wready;           // AXI Write data is ready.
    // AXI Write Response Channel           //-------------------------------------------
    wire [AXR-1:0] m_axi_bresp;            // AXI Write response.
    wire           m_axi_bvalid;           // AXI Write response is valid
    wire           m_axi_bready;           // AXI Target is ready for response
    // AXI Read Address Channel             //-------------------------------------------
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
    // AXI VIP                             //--------------------------------------------
    xil_axi_resp_t wresp;                  // AXI Write response from VIP
    xil_axi_resp_t [255:0]    rresp;       // AXI Read response from VIP
    xil_axi_data_beat [255:0] ruser;       //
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
    axim_bram
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .AXI            ( AXI               ), // Read/Write User ID.
        .AXA            ( AXA               ), // Read/Write Address bus width in bits
        .AXL            ( AXL               ), // Read/Write Write length bus width in bits
        .AXS            ( AXS               ), // Read/Write Burst size bus width in bits
        .AXT            ( AXT               ), // Read/Write Burst type bus width in bits
        .AXP            ( AXP               ), // Read/Write Protection flags bus width in bits
        .AXC            ( AXC               ), // Read/Write Cache flags bus width in bits
        .AXD            ( AXD               ), // Read/Write Data bus width in bits
        .AXB            ( AXB               ), // Write Byte strobe bus width in bits
        .AXR            ( AXR               )) // Read/Write Response bus width in bits
    u_axim_bram                                //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global Signals                      // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .s_axim_clk     ( axim_clk          ), // [I][1] AXI Memory Mapped clock
        .s_axim_rstn    ( axim_rstn         ), // [I][1] AXI Memory Mapped reset (active-low)
        //-------------------------------------//----------------------------------------
        // AXI Memory Mapped Write Address     // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .s_axim_awaddr  ( m_axi_awaddr      ), // [I][1] Write Address bus
        .s_axim_awlen   ( m_axi_awlen       ), // [I][L] Write Burst length bus
        .s_axim_awsize  ( m_axi_awsize      ), // [I][S] Write Burst size bus
        .s_axim_awburst ( m_axi_awburst     ), // [I][T] Write Burst type bus
        .s_axim_awvalid ( m_axi_awvalid     ), // [I][1] Write Address valid signal
        .s_axim_awready ( m_axi_awready     ), // [O][1] Write Address ready signal
        //-------------------------------------//----------------------------------------
        // AXI Memory Mapped Write Data        // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .s_axim_wdata   ( m_axi_wdata       ), // Write Data bus
        .s_axim_wstrb   ( m_axi_wstrb       ), // Write Write Byte strobe bus
        .s_axim_wlast   ( m_axi_wlast       ), // Write Last signal
        .s_axim_wvalid  ( m_axi_wvalid      ), // Write Data valid signal
        .s_axim_wready  ( m_axi_wready      ), // Write Data ready signal
        //-------------------------------------//----------------------------------------
        // AXI Memory Mapped Write Response    // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .s_axim_bresp   ( m_axi_bresp       ), // Write Response bus
        .s_axim_bvalid  ( m_axi_bvalid      ), // Write Response valid signal
        .s_axim_bready  ( m_axi_bready      ), // Write Response ready signal
        //-------------------------------------//----------------------------------------
        // AXI Memory Mapped Read Address      // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .s_axim_araddr  ( m_axi_araddr      ), // Read Address bus
        .s_axim_arlen   ( m_axi_arlen       ), // Read Burst length bus
        .s_axim_arsize  ( m_axi_arsize      ), // Read Burst size bus
        .s_axim_arburst ( m_axi_arburst     ), // Read Burst type bus
        .s_axim_arvalid ( m_axi_arvalid     ), // Read Address valid signal
        .s_axim_arready ( m_axi_arready     ), // Read Address ready signal
        //-------------------------------------//----------------------------------------
        // AXI Memory Mapped Read Data/Response// Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .s_axim_rdata   ( m_axi_rdata       ), // Read Data bus
        .s_axim_rresp   ( m_axi_rresp       ), // Read Response bus
        .s_axim_rlast   ( m_axi_rlast       ), // Last transaction in burst
        .s_axim_rvalid  ( m_axi_rvalid      ), // Read data is valid
        .s_axim_rready  ( m_axi_rready      ));// Ready for read data
    
    axi_vip_master u_axi_vip_master            //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Global Signals                      // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .aclk           ( axim_clk          ), // [I][1] AXI clock
        .aresetn        ( axim_rstn         ), // [I][1] AXI reset (active-low)
        //-------------------------------------//----------------------------------------
        // AXI Write Address Channel           // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .m_axi_awlen    ( m_axi_awlen       ), // [O][L] Write Burst length bus
        .m_axi_awaddr   ( m_axi_awaddr      ), // [O][A] Write Address bus
        .m_axi_awcache  (                   ), //
        .m_axi_awlock   (                   ), //        
        .m_axi_awprot   (                   ), //
        .m_axi_awregion (                   ), //
        .m_axi_awqos    (                   ), //
        .m_axi_awsize   ( m_axi_awsize      ), // [O][S] Write Burst size bus
        .m_axi_awburst  ( m_axi_awburst     ), // [O][T] Write Burst type bus
        .m_axi_awvalid  ( m_axi_awvalid     ), // [O][1] Write Address valid signal
        .m_axi_awready  ( m_axi_awready     ), // [I][1] Write Address ready signal
        //-------------------------------------//----------------------------------------
        // AXI Write Data Channel              // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .m_axi_wdata    ( m_axi_wdata       ), // [O][D] Write Data bus
        .m_axi_wstrb    ( m_axi_wstrb       ), // [O][B] Write Byte strobe bus
        .m_axi_wlast    ( m_axi_wlast       ), // [O][1] Write Last signal
        .m_axi_wvalid   ( m_axi_wvalid      ), // [O][1] Write Data valid signal
        .m_axi_wready   ( m_axi_wready      ), // [I][1] Write Data ready signal
        //-------------------------------------//----------------------------------------
        // AXI Write Response Channel          // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .m_axi_bresp    ( m_axi_bresp       ), // [I][R] Write Response bus
        .m_axi_bvalid   ( m_axi_bvalid      ), // [I][1] Write Response valid signal
        .m_axi_bready   ( m_axi_bready      ), // [O][1] Write Response ready signal
        //-------------------------------------//----------------------------------------
        // AXI Read Address Channel            // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .m_axi_araddr   ( m_axi_araddr      ), // [O][A] Read Address bus
        .m_axi_arlen    ( m_axi_arlen       ), // [O][L] Read Burst length bus
        .m_axi_arlock   (                   ), // [O][2] Read lock type
        .m_axi_arcache  (                   ), // [O][C] Read cache flags
        .m_axi_arprot   (                   ), // [O][P] Read Protection flags
        .m_axi_arregion (                   ), // [O][ ]
        .m_axi_arqos    (                   ), // [O][ ]
        .m_axi_arsize   ( m_axi_arsize      ), // [O][S] Read Burst size bus
        .m_axi_arburst  ( m_axi_arburst     ), // [O][T] Read Burst type bus
        .m_axi_arvalid  ( m_axi_arvalid     ), // [O][1] Read Address valid signal
        .m_axi_arready  ( m_axi_arready     ), // [I][1] Read Address ready signal
        //-------------------------------------//----------------------------------------
        // AXI Read Data Channel               // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .m_axi_rdata    ( m_axi_rdata       ), // [I][D] Read Data bus
        .m_axi_rresp    ( m_axi_rresp       ), // [I][R] Read Response bus
        .m_axi_rlast    ( m_axi_rlast       ), // [I][1] Last transaction in burst
        .m_axi_rvalid   ( m_axi_rvalid      ), // [I][1] Read data is valid
        .m_axi_rready   ( m_axi_rready      ));// [O][1] AXI Read data ready signal)

    //-----------------------------------------------------------------------------------
    // Stimulus generation
    //-----------------------------------------------------------------------------------
    initial forever axim_clk = #5 ~axim_clk; // Generate AXI clock with 10ns period

    initial begin
        axim_rstn = 1'b0;
        #50ns; // Hold reset for 50ns
        axim_rstn = 1'b1; // Release reset after 50ns
    end
    
    initial begin
        $dumpfile("axim_bram.vcd");
        $dumpvars(0, axim_bram_tb);
        $dumpon;
        // Initialize AXI Master agent
        agent = new("axi_mst_agent", u_axi_vip_master.inst.IF);
        u_axi_vip_master.inst.IF.set_supports_read();
        u_axi_vip_master.inst.IF.set_supports_write();
        u_axi_vip_master.inst.IF.clr_xilinx_slave_ready_check();
        u_axi_vip_master.inst.IF.clr_xilinx_reset_check(); 
        u_axi_vip_master.inst.clr_fatal_to_warnings();
        // Wait for reset to be released
        @(posedge axim_rstn); // Wait for reset to be released
        @(posedge axim_clk);
        repeat (10) @(posedge axim_clk); // Wait for 10 clock cycles after reset
        // Start the AXI Master agent
        agent.start_master();
        // Start the AXI test
        fork
            begin : TEST
                wdata[31:0]     = 32'hDEADBEEF;
                wdata[63:32]    = 32'hCAFEBABE;
                wdata[95:64]    = 32'h12345678;
                wdata[127:96]   = 32'h87654321;
                wdata[159:128]  = 32'hAABBCCDD;
                wdata[191:160]  = 32'h11223344;
                wdata[223:192]  = 32'h55667788;
                wdata[255:224]  = 32'h99AABBCC;
                wdata[287:256]  = 32'hDDEEFF00;
                wdata[319:288]  = 32'h11223344;
                wdata[351:320]  = 32'h55667788;
                wdata[383:352]  = 32'h99AABBCC;      

                agent.AXI4_WRITE_BURST(
                    .id     ('0),
                    .addr   (xil_axi_ulong'(32'h00000000)),
                    .len    (xil_axi_len_t'(8)),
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


                agent.AXI4_READ_BURST(
                    .id     ( 0                                         ),
                    .addr   ( xil_axi_ulong'(32'h00000000)              ),
                    .len    ( xil_axi_len_t'(8)                         ),
                    .size   ( xil_axi_size_t'(XIL_AXI_SIZE_4BYTE)       ),
                    .burst  ( xil_axi_burst_t'(XIL_AXI_BURST_TYPE_INCR) ),
                    .lock   ( xil_axi_lock_t'(XIL_AXI_ALOCK_NOLOCK)     ),
                    .cache  ( 0                                         ),
                    .prot   ( 0                                         ),
                    .region ( 0                                         ),
                    .qos    ( 0                                         ),
                    .aruser ( 0                                         ),
                    .data   ( rdata                                     ),
                    .resp   ( rresp                                     ),
                    .ruser  ( ruser                                     ));    
            end
            begin : TIMEOUT
                //---------------------------------------------------------------------------------
                // Timeout after 1000 clock cycles
                repeat (100000) @(posedge axim_clk);
                $display("Timeout: No response from AXI Memory Mapped interface.");
                $finish;
            end
        join_any
        #1us; // Allow time for operations to complete
        agent.stop_master();     
        $finish; // End simulation after tests complete
    end
        
endmodule : axim_bram_tb

