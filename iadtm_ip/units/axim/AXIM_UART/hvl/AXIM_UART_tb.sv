
module axim_uart_tb();

    `include "axim_uart_registers.vh"

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam int CLK_FREQ = 100_000_000;  // Clock frequency in Hz
    // AXI Memory Mapped Parameters         //-------------------------------------------
    localparam int AXI =  1;                // Read/Write User ID.
    localparam int AXA = 32;                // Read/Write Address bus width in bits
    localparam int AXL =  8;                // Read/Write Write length bus width in bits
    localparam int AXS =  3;                // Read/Write Burst size bus width in bits
    localparam int AXT =  2;                // Read/Write Burst type bus width in bits
    localparam int AXP =  3;                // Read/Write Protection flags bus width in bits
    localparam int AXC =  3;                // Read/Write Cache flags bus width in bits
    localparam int AXB =  4;                // Write Byte strobe bus width in bits
    localparam int AXR =  2;                // Read/Write Response bus width in bits
    localparam int AXD = 64;                // Read/Write Response

    //----------------------------------------------------------------------------------
    // Local Nets
    //----------------------------------------------------------------------------------
    // AXI Memory Mapped Global Signals    //-------------------------------------------
    bit              axim_clk = 1'b1;      // AXI Memory Mapped clock
    bit              axim_rstn = 1'b0;     // AXI Memory Mapped reset (active-low)
    reg   [AXD-1:0] axi_rdata_tmp;

    //----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //----------------------------------------------------------------------------------

    //----------------------------------------------------------------------------------
    // Sequential Logic
    //----------------------------------------------------------------------------------

    //----------------------------------------------------------------------------------
    // Module Instances
    //----------------------------------------------------------------------------------
    axim_uart
    #(  //----------------------------------//------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//------------------------------------------
        .CLK_FREQ       ( CLK_FREQ       ), // Clock frequency in Hz
        // AXI Memory Mapped Parameters     //------------------------------------------
        .AXI            ( AXI            ), // Read/Write User ID.
        .AXA            ( AXA            ), // Read/Write Address bus width in bits
        .AXL            ( AXL            ), // Read/Write Write length bus width in bits
        .AXS            ( AXS            ), // Read/Write Burst size bus width in bits
        .AXT            ( AXT            ), // Read/Write Burst type bus width in bits
        .AXP            ( AXP            ), // Read/Write Protection flags bus width in bits
        .AXC            ( AXC            ), // Read/Write Cache flags bus width in bits
        .AXD            ( AXD            ), // Read/Write Data bus width in bits
        .AXB            ( AXB            ), // Write Byte strobe bus width in bits
        .AXR            ( AXR            )) // Read/Write Response
    u_AXIM_UART                             //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Global Signals                   // Direction, size and descriptions
        //----------------------------------//----------------------------------------
        .s_axim_clk     ( axim_clk       ), // [I][1] AXI Memory Mapped clock
        .s_axim_rstn    ( axim_rstn      ), // [I][1] AXI Memory Mapped reset (active-low)
        //----------------------------------//----------------------------------------
        // AXI Memory Mapped Write Address  // Direction, size and descriptions
        //----------------------------------//----------------------------------------
        .s_axim_awaddr  ( axi_if.axi_awaddr   ), // [I][1] Write Address bus
        .s_axim_awlen   ( axi_if.axi_awlen    ), // [I][L] Write Burst length bus
        .s_axim_awsize  ( axi_if.axi_awsize   ), // [I][S] Write Burst size bus
        .s_axim_awburst ( axi_if.axi_awburst  ), // [I][T] Write Burst type bus
        .s_axim_awvalid ( axi_if.axi_awvalid  ), // [I][1] Write Address valid signal
        .s_axim_awready ( axi_if.axi_awready  ), // [O][1] Write Address ready signal
        //-------------------------------------//----------------------------------------
        // AXI Memory Mapped Write Data        // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .s_axim_wdata   ( axi_if.axi_wdata    ), // Write Data bus
        .s_axim_wstrb   ( axi_if.axi_wstrb    ), // Write Write Byte strobe bus
        .s_axim_wlast   ( axi_if.axi_wlast    ), // Write Last signal
        .s_axim_wvalid  ( axi_if.axi_wvalid   ), // Write Data valid signal
        .s_axim_wready  ( axi_if.axi_wready   ), // Write Data ready signal
        //----------------------------------//----------------------------------------
        // AXI Memory Mapped Write Response // Direction, size and descriptions
        //----------------------------------//----------------------------------------
        .s_axim_bresp   ( axi_if.axi_bresp    ), // Write Response bus
        .s_axim_bvalid  ( axi_if.axi_bvalid   ), // Write Response valid signal
        .s_axim_bready  ( axi_if.axi_bready   ), // Write Response ready signal
        //-------------------------------------//----------------------------------------
        // AXI Memory Mapped Read Address      // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .s_axim_araddr  ( axi_if.axi_araddr   ), // Read Address bus
        .s_axim_arlen   ( axi_if.axi_arlen    ), // Read Burst length bus
        .s_axim_arsize  ( axi_if.axi_arsize   ), // Read Burst size bus
        .s_axim_arburst ( axi_if.axi_arburst  ), // Read Burst type bus
        .s_axim_arvalid ( axi_if.axi_arvalid  ), // Read Address valid signal
        .s_axim_arready ( axi_if.axi_arready  ), // Read Address ready signal
        //-------------------------------------//----------------------------------------
        // AXI Memory Mapped Read Data/Response// Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .s_axim_rdata   ( axi_if.axi_rdata    ), // Read Data bus
        .s_axim_rresp   ( axi_if.axi_rresp    ), // Read Response bus
        .s_axim_rlast   ( axi_if.axi_rlast    ), // Last transaction in burst
        .s_axim_rvalid  ( axi_if.axi_rvalid   ), // Read data is valid
        .s_axim_rready  ( axi_if.axi_rready   ), // Ready for read data
        //----------------------------------//-------------------------------------------
        // uart Signals                     // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .TxD            ( TxD            ), // [O][1] Transmit data
        .RxD            ( RxD            ), // [I][1] Receive data
        .DCD            ( DCD            ), // [I][1] Data Carrier Detect (when connected)
        .DTR            ( DTR            ), // [I][1] Data Terminal Ready (for connection)
        .GND            ( GND            ), // [I][1] Common ground
        .DSR            ( DSR            ), // [I][1] Data Set Ready (to connect)
        .RTS            ( RTS            ), // [I][1] Request To Send (or DTE ready to receive)
        .CTS            ( CTS            ), // [I][1] Clear To Send (or DCE ready to receive)
        .RI             ( RI             ));// [I][1] Ring Indicator (with incoming call)

        
    axi4_lite_memory_mapped_if axi_if                         //-----------------------------------
    (   //----------------------------------------------------//-----------------------------------
        // AXI Lite Interface                                 // Direction, Size and Descriptions
        //----------------------------------------------------//-----------------------------------
        // AXI Globals Signals                                //-----------------------------------
        .axim_clk                 ( axim_clk           ), // [I][1] AXI core clock 
        .axim_rst                 (~axim_rstn          ));// [I][1] AXI core reset (active-high)

    //-----------------------------------------------------------------------------------
    // Stimulus generation
    //-----------------------------------------------------------------------------------
    initial forever axi_if.axim_clk = #5 ~axi_if.axim_clk; // Generate AXI clock with 10ns period

    initial begin
        axi_if.axim_rstn = 1'b0;
        #50ns; // Hold reset for 50ns
        axi_if.axim_rstn = 1'b1; // Release reset after 50ns
    end
    
    initial begin
        $dumpfile("axim_uart.vcd");
        $dumpvars(0, axim_uart_tb);
        $dumpon;

            fork
                begin
                    @(posedge axim_clk);
                    axi_if.axi4_lite_single_register_write(THR, "THR", {32'h0000_0000}); 
                    axi_if.axi4_lite_single_register_read(RBR, "RBR", axi_rdata_tmp);
                    // if (axi_rdata_tmp !== 32'h0000_0400) begin
                    //     $display("Error: ADC_DMA_2 does not match expected values. Read: 0x%8x", axi_rdata_tmp);
                    //     $finish();
                    // end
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
        

endmodule : axim_uart_tb
