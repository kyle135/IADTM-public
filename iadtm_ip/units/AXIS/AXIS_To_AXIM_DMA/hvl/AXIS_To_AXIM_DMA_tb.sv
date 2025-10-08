module AXISToAXIM_tb();


    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam integer AXD = 64;            // Data bus width in bits

    //-----------------------------------------------------------------------------------
    // Signals
    //-----------------------------------------------------------------------------------
    // AXI Stream Interface                 //-------------------------------------------
    wire           s_axis_clk;              // AXI Stream clock
    wire           s_axis_rstn;             // AXI Stream reset (active low)
    reg  [AXD-1:0] s_axis_tdata;            // AXI Stream data
    reg            s_axis_tvalid;           // AXI Stream valid
    wire           s_axis_tready;           // AXI Stream ready
    // AXI Memory Mapped Interface          //-------------------------------------------
    wire           m_axim_clk;              // AXI Memory Interface clock
    wire           m_axim_rstn;             // AXI Memory Interface reset (active low)
    reg  [AXA-1:0] m_axim_write_addr;       // AXI Memory Interface write address
    reg            m_axim_write_start;      // AXI Memory Interface write start
    reg  [AXL-1:0] m_axim_write_length;     // AXI Memory Interface write length
    wire           m_axim_write_busy;       // AXI Memory Interface write busy
    wire           m_axim_write_done;       // AXI Memory Interface write done
    wire [AXI-1:0] m_axim_awid;             // AXI Memory Interface write ID
    wire [AXA-1:0] m_axim_awaddr;           // AXI Memory Interface write address
    wire [AXL-1:0] m_axim_awlen;            // AXI Memory Interface write length
    wire [AXS-1:0] m_axim_awsize;           // AXI Memory Interface write size
    wire [AXT-1:0] m_axim_awburst;          // AXI Memory Interface write burst
    wire [AXP-1:0] m_axim_awprot;           // AXI Memory Interface write protection
    wire [AXC-1:0] m_axim_awcache;          // AXI Memory Interface write cache
    wire           m_axim_awvalid;          // AXI Memory Interface write valid
    wire           m_axim_awready;          // AXI Memory Interface write ready
    wire           m_axim_wready;           // AXI Memory Interface write ready
    wire           m_axim_wvalid;           // AXI Memory Interface write valid
    wire           m_axim_wlast;            // AXI Memory Interface write last
    wire [AXD-1:0] m_axim_wdata;            // AXI Memory Interface write data
    wire [AXR-1:0] m_axim_bresp;            // AXI Memory Interface write response
    wire           m_axim_bvalid;           // AXI Memory Interface write response valid
    wire           m_axim_bready;           // AXI Memory Interface write response ready


    //-----------------------------------------------------------------------------------
    // Instantiate the AXISToAXIM module
    //-----------------------------------------------------------------------------------
    AXISToAXIM
    #(  //------------------------------------------//-----------------------------------
        // Parameters                               // Descriptions 
        //------------------------------------------//-----------------------------------
        .AXD    ( AXD))                             // Read/Write Data bus width in bits
    u_AXISToAXIM                                    //-----------------------------------
    (   //------------------------------------------//-----------------------------------
        // AXI-Stream data                          // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .axis_clk           ( s_axis_clk         ), // [I][1] AXI Stream clock
        .axis_rstn          ( s_axis_rstn        ), // [I][1] AXI Stream reset (active low)
        .axis_ready         ( s_axis_tready      ), // [I][1] AXI Stream ready signal
        .axis_valid         ( s_axis_tvalid      ), // [O][1] AXI Stream valid signal
        .axis_data          ( s_axis_tdata       ), // [O][D] AXI Stream data
        //------------------------------------------//-----------------------------------
        // AXI Memory Mapped Interface              // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        // Global Signals                           //-----------------------------------
        .m_axim_clk         ( m_axim_clk         ), // [I][1] AXI Memory Interface clock
        .m_axim_rstn        ( m_axim_rstn        ), // [I][1] AXI Memory Interface reset (active low)
        // Control and Status Signals               //-----------------------------------
        .m_axim_write_addr  ( m_axim_write_addr  ), // [I][A] AXI Memory Interface write address
        .m_axim_write_start ( m_axim_write_start ), // [I][1] AXI Memory Interface write start
        .m_axim_write_length( m_axim_write_length), // [I][L] AXI Memory Interface write length
        .m_axim_write_busy  ( m_axim_write_busy  ), // [I][1] AXI Memory Interface write busy
        .m_axim_write_done  ( m_axim_write_done  ), // [I][1] AXI Memory Interface write done
        .m_axim_awid        ( m_axim_awid        ), // [I][I] AXI Memory Interface write ID
        .m_axim_awaddr      ( m_axim_awaddr      ), // [I][A] AXI Memory Interface write address
        .m_axim_awlen       ( m_axim_awlen       ), // [I][L] AXI Memory Interface write length
        .m_axim_awsize      ( m_axim_awsize      ), // [I][S] AXI Memory Interface write size
        .m_axim_awburst     ( m_axim_awburst     ), // [I][T] AXI Memory Interface write burst
        .m_axim_awprot      ( m_axim_awprot      ), // [I][P] AXI Memory Interface write protection
        .m_axim_awcache     ( m_axim_awcache     ), // [I][C] AXI Memory Interface write cache
        .m_axim_awvalid     ( m_axim_awvalid     ), // [I][1] AXI Memory Interface write address valid
        .m_axim_awready     ( m_axim_awready     ), // [O][1] AXI Memory Interface write address ready
        // Write Data Signals                       //-----------------------------------
        .m_axim_wready      ( m_axim_wready      ), // [O][1] AXI Memory Interface write ready
        .m_axim_wvalid      ( m_axim_wvalid      ), // [I][1] AXI Memory Interface write valid
        .m_axim_wlast       ( m_axim_wlast       ), // [I][1] AXI Memory Interface write last
        .m_axim_wdata       ( m_axim_wdata       ), // [I][D] AXI Memory Interface write data
        .m_axim_bresp       ( m_axim_bresp       ), // [O][2] AXI Memory Interface write response
        .m_axim_bvalid      ( m_axim_bvalid      ), // [O][1] AXI Memory Interface write response valid
        .m_axim_bready      ( m_axim_bready      ));// [I][1] AXI Memory Interface write response ready

    axis_protocol_checker u_axis_protocol_checker 
    (   //------------------------------------------//-----------------------------------
        // AXI-Stream Global Signals                // Direction, size and descriptions
        //------------------------------------------//-----------------------------------
        .aclk               ( s_axis_clk         ), // [I][1] AXI Stream clock
        .aresetn            ( s_axis_rstn        ), // [I][1] AXI Stream reset (active low)
        //------------------------------------------//-----------------------------------
        // AXI-Stream Signals                       // Direction, size and descriptions 
        //------------------------------------------//-----------------------------------
        .tvalid             ( s_axis_tvalid      ), // [I][1] AXI Stream valid
        .tready             ( s_axis_tready      ), // [I][1] AXI Stream ready
        .tdata              ( s_axis_tdata       ));// [I][D] AXI Stream data

    //-----------------------------------------------------------------------------------
    // Clock and Reset Generation
    //-----------------------------------------------------------------------------------
    reg s_axis_clk_reg = 1'b0;
    assign s_axis_clk = s_axis_clk_reg;

    initial forever s_axis_clk_reg = #5ns ~s_axis_clk_reg; // 100 MHz clock (10 ns period)

    initial begin
        s_axis_rstn = 1'b0;
        #50ns;
        s_axis_rstn = 1'b1;
    end

    reg m_axim_clk_reg = 1'b0;
    assign m_axim_clk = m_axim_clk_reg;

    initial forever m_axim_clk_reg = #2ns ~m_axim_clk_reg; // 250 MHz clock (4 ns period)

    initial begin
        m_axim_rstn = 1'b0;
        #50ns;
        m_axim_rstn = 1'b1;
    end

    //-----------------------------------------------------------------------------------
    // Testbench stimuli
    //-----------------------------------------------------------------------------------


endmodule : AXISToAXIM_tb
