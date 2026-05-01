interface axi4_lite_memory_mapped_if(input axim_clk, input axim_rst);

    //--------------------------------------//-------------------------------------------
    // Parameter(s)                         // Description(s)
    //--------------------------------------//-------------------------------------------
    // AXI Memory Mapped Parameters         //-------------------------------------------
    localparam integer AXI =  1;            // Read/Write User ID.
    localparam integer AXA = 32;            // Read/Write Address bus width in bits
    localparam integer AXL =  8;            // Read/Write Write length bus width in bits
    localparam integer AXS =  3;            // Read/Write Burst size bus width in bits
    localparam integer AXT =  2;            // Read/Write Burst type bus width in bits
    localparam integer AXP =  3;            // Read/Write Protection flags bus width in bits
    localparam integer AXC =  3;            // Read/Write Cache flags bus width in bits
    localparam integer AXD = 32;            // Read/Write Data bus width in bits
    localparam integer AXB =  4;            // Write Byte strobe bus width in bits
    localparam integer AXR =  2;            // Read/Write Response
    
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // AXI Memory Mapped Response Parameters            //-------------------------------
    localparam [AXR-1:0] AXI_RESP_OKAY   = 2'b00;       // Normal response
    localparam [AXR-1:0] AXI_RESP_EXOKAY  = 2'b01;      // Exclusive OKAY response
    localparam [AXR-1:0] AXI_RESP_SLVERR  = 2'b10;      // Slave error response
    localparam [AXR-1:0] AXI_RESP_DECERR  = 2'b11;      // Decode error response
    // AXI Memory Mapped Burst Size Parameters          //-------------------------------
    localparam [AXS-1:0] AXI_SIZE_1BYTE = 3'b000;       // 1 byte
    localparam [AXS-1:0] AXI_SIZE_2BYTE = 3'b001;       // 2 bytes
    localparam [AXS-1:0] AXI_SIZE_4BYTE = 3'b010;       // 4 bytes
    localparam [AXS-1:0] AXI_SIZE_8BYTE = 3'b011;       // 8 bytes
    localparam [AXS-1:0] AXI_SIZE_16BYTE = 3'b100;      // 16 bytes
    localparam [AXS-1:0] AXI_SIZE_32BYTE = 3'b101;      // 32 bytes
    localparam [AXS-1:0] AXI_SIZE_64BYTE = 3'b110;      // 64 bytes
    localparam [AXS-1:0] AXI_SIZE_128BYTE = 3'b111;     // 128 bytes
    // AXI Memory Mapped Burst Type Parameters          //-------------------------------
    localparam [AXT-1:0] AXI_BURST_TYPE_FIXED = 2'b00;  // Fixed burst type
    localparam [AXT-1:0] AXI_BURST_TYPE_INCR = 2'b01;   // Incrementing burst type
    localparam [AXT-1:0] AXI_BURST_TYPE_WRAP = 2'b10;   // Wrapping burst type
    localparam [AXT-1:0] AXI_BURST_TYPE_RSVD = 2'b11;   // Reserved burst type

    parameter bit   INVALID   = 1'b0;
    parameter bit   VALID     = 1'b1;
    parameter bit   NOT_READY = 1'b0;
    parameter bit   READY     = 1'b1;

    parameter bit   FALSE     = 1'b0;

    //---------------------------------------------------------------------------------------------
    // Local Nets
    //---------------------------------------------------------------------------------------------
    // AXI Write Address Phase          //---------------------------------------------------------
    logic [AXI-1:0] axim_awid;          // AXI Write User ID    
    logic           axim_awready;       // Ready for AXI Write Response
    logic           axim_awvalid;       // AXI Source address is valid
    logic [AXA-1:0] axim_awaddr;        // AXI Write Address
    logic [AXL-1:0] axim_awlen;         // AXI Write Burst Length
    logic [AXS-1:0] axim_awsize;        // AXI Write Burst Size
    logic [AXT-1:0] axim_awburst;       // AXI Write Burst Type
    logic           axim_awlock;        // AXI Lock Type
    logic [AXC-1:0] axim_awcache;       // AXI Cache Type
    logic [AXP-1:0] axim_awprot;        // AXI Protected Region
    // AXI Write Data Phase             //---------------------------------------------------------
    logic           axim_wready;        // Ready for AXI Write Data
    logic           axim_wvalid;        // AXI Write Data Valid
    logic [AXD-1:0] axim_wdata;         // AXI Write Data
    logic [AXB-1:0] axim_wstrb;         // AXI Write Data Strobe
    logic           axim_wlast;         // AXI Write Last.
    // AXI Write Response Phase         //---------------------------------------------------------
    logic           axim_bready;        // Ready for AXI Write Response
    logic           axim_bvalid;        // AXI Write Response Valid
    logic [AXR-1:0] axim_bresp;         // AXI Write Response
    // AXI Read Address Phase           //---------------------------------------------------------
    logic [AXI-1:0] axim_arid;          // AXI Read User ID
    logic           axim_arready;       // Ready for AXI Read Address
    logic           axim_arvalid;       // AXI Read Address is Valid
    logic [AXA-1:0] axim_araddr;        // AXI Read Address
    logic [AXP-1:0] axim_arprot;        // AXI Read Address Protection
    logic [AXL-1:0] axim_arlen;         // AXI Read Burst Length
    logic [AXS-1:0] axim_arsize;        // AXI Read Burst Size
    logic [AXT-1:0] axim_arburst;       // AXI Read Burst Type
    logic           axim_arlock;        // AXI Read Lock Type (AXI4: 1-bit; 0=Normal, 1=Exclusive)
    logic [AXC-1:0] axim_arcache;       // AXI Cache Type
    logic           axim_rlast;         // AXI Read Last
    // AXI Read Response/Data Phase     //---------------------------------------------------------
    logic           axim_rready;        // AXI Read Response Ready
    logic           axim_rvalid;        // AXI Read Data Valid
    logic [AXD-1:0] axim_rdata;         // AXI Read Data
    logic [AXR-1:0] axim_rresp;         // AXI Read Response
    //
    semaphore       token;
    //---------------------------------------------------------------------------------------------
    // Modports
    //---------------------------------------------------------------------------------------------
    // AXI4 Master driver — drives all master-side outputs, samples slave responses
    modport driver_mp (
        input  axim_clk, axim_rst,
        // Write address channel
        output axim_awvalid, axim_awaddr, axim_awprot, axim_awlen, axim_awsize, axim_awburst,
               axim_awlock, axim_awcache, axim_awid,
        input  axim_awready,
        // Write data channel
        output axim_wvalid, axim_wdata, axim_wstrb, axim_wlast,
        input  axim_wready,
        // Write response channel
        output axim_bready,
        input  axim_bvalid, axim_bresp,
        // Read address channel
        output axim_arvalid, axim_araddr, axim_arprot, axim_arlen, axim_arsize, axim_arburst,
               axim_arlock, axim_arcache, axim_arid,
        input  axim_arready,
        // Read data/response channel
        output axim_rready,
        input  axim_rvalid, axim_rdata, axim_rresp, axim_rlast
    );
    // Passive monitor — observes all channels read-only
    modport monitor_mp (
        input  axim_clk, axim_rst,
        input  axim_awvalid, axim_awaddr, axim_awprot, axim_awlen, axim_awsize, axim_awburst,
               axim_awlock, axim_awcache, axim_awid, axim_awready,
        input  axim_wvalid,  axim_wdata,  axim_wstrb,  axim_wlast,  axim_wready,
        input  axim_bready,  axim_bvalid, axim_bresp,
        input  axim_arvalid, axim_araddr, axim_arprot, axim_arlen,  axim_arsize, axim_arburst,
               axim_arlock,  axim_arcache, axim_arid,  axim_arready,
        input  axim_rready,  axim_rvalid, axim_rdata,  axim_rresp,  axim_rlast
    );

    //---------------------------------------------------------------------------------------------
    // Assertions
    //---------------------------------------------------------------------------------------------
    // property AXI4_ERRM_AWVALID_STABLE;
    //     @(posedge axim_clk) disable iff (axim_rst) 
    //     $rose(axim_awvalid) |-> 
    //          strong(drv_mp.axim_awvalid[*1:$] intersect drv_mp.axim_awready[->1); // need the goto
    // endproperty 
    
    // property AXI4_ERRM_AWVALID_STABLE2;
    //     @(posedge axim_clk) disable iff (axim_rst) 
    //           $rose(drv_mp.axim_awvalid) |-> drv_mp.axim_awvalid s_until_with drv_mp.axim_awready;
    // endproperty 

    //-----------------------------------------------------------------------------------
    // Tasks
    //-----------------------------------------------------------------------------------
    task initialize_interface;
    begin
        token = new(1);
        token.get();
        // Write Address Channel          //-------------------------------------------
        axim_awid    <= {AXI{1'b0}};        // AXI Write User ID
        axim_awaddr  <= {AXA{1'b0}};        // AXI Write Address
        axim_awlen   <= {AXL{1'b0}};        // AXI4-Lite: single beat (len=0)
        axim_awsize  <= 3'b010;             // AXI4-Lite: 4-byte transfer
        axim_awburst <= AXI_BURST_TYPE_INCR;// AXI4-Lite: INCR burst
        axim_awlock  <= 1'b0;               // AXI Normal access
        axim_awcache <= {AXC{1'b0}};        // AXI Non-bufferable
        axim_awprot  <= {AXP{1'b0}};        // AXI Unprivileged, secure, data
        axim_awvalid <= INVALID;            // AXI Write address not yet valid
        // Write Data Channel               //-------------------------------------------
        axim_wdata   = {AXD{1'b0}};         // AXI Write Data is null
        axim_wstrb   = {AXB{1'b0}};         // No bytes selected yet
        axim_wlast   = FALSE;               // Not the last beat
        axim_wvalid  = INVALID;             // AXI Write Data not valid
        // Write Response Channel           //-------------------------------------------
        axim_bready  = NOT_READY;           // Not ready for write response
        // Read Address Channel             //-------------------------------------------
        axim_arid    <= {AXI{1'b0}};        // AXI Read User ID
        axim_araddr  = {AXA{1'b0}};         // AXI Read Address
        axim_arlen   <= {AXL{1'b0}};        // AXI4-Lite: single beat
        axim_arsize  <= 3'b010;             // AXI4-Lite: 4-byte transfer
        axim_arburst <= AXI_BURST_TYPE_INCR;// AXI4-Lite: INCR burst
        axim_arlock  <= 1'b0;               // AXI Normal access
        axim_arcache <= {AXC{1'b0}};        // AXI Non-bufferable
        axim_arprot  = {AXP{1'b0}};         // AXI Unprivileged, secure, data
        axim_arvalid = INVALID;             // AXI Read Address not valid
        // Read Data/Response Channel       //-------------------------------------------
        axim_rready  = NOT_READY;           // Not ready for read data
        @(posedge axim_clk);                // Wait one cycle for values to propagate
        token.put();                        // Return mutex token
    end
    endtask : initialize_interface


    task automatic axi4_lite_single_register_write;
    input logic [AXA-1:0] waddr;           // Write address
    input bit   [80*8-1:0] rname;           // Register name
    input logic [AXD-1:0] wdata;           // Write data
    begin
        token.get();
        // `uvm_info ( "AXI_MEMORY_MAPPED_INTERFACE", $psprintf ( "%m.Enter" ), UVM_INFO )
        ///////////////////////////////////////////////////////////////////////////////////////////
        // ADDRESS PHASE ADDRESS PHASE ADDRESS PHASE ADDRESS PHASE ADDRESS PHASE ADDRESS PHASE ADDR
        // Write Address Interface          //-----------------------------------------------------
        axim_awvalid <= 1'b1;               // AXI write address is valid
        axim_awaddr  <= waddr;              // AXI write address
        axim_awprot  <= {AXP{1'b0}};        // AXI protected region access flags
        // Write Data Interface             //-----------------------------------------------------
        axim_wvalid  <= 1'b0;               // AXI write data valid
        axim_wdata   <= wdata;              // AXI write data
        axim_wstrb   <= {AXB{1'b0}};        // AXI write data strobe
        // Write Response Interface         //-----------------------------------------------------
        axim_bready  <= NOT_READY;          // Ready for AXI write response
        
        while (axim_awready !== 1'b1) @(posedge axim_clk);
        @(posedge axim_clk);
        // DATA PHASE DATA PHASE DATA PHASE DATA PHASE DATA PHASE DATA PHASE DATA PHASE DATA PHASE
        // Write Address Interface          //-----------------------------------------------------
        axim_awvalid <= 1'b0;               // AXI write address is valid
        axim_awaddr  <= {AXA{1'b0}};        // AXI write address
        axim_awprot  <= {AXP{1'b0}};        // AXI protected region
        // Write Data Interface             //-----------------------------------------------------
        axim_wvalid  <= VALID;              // AXI write data valid
        axim_wdata   <= wdata;              // AXI write data
        axim_wstrb   <= {AXB{1'b1}};        // AXI write data strobe (all byte lanes enabled)
        // Write Response Phase             //-----------------------------------------------------
        axim_bready  <= NOT_READY;          //
        while (axim_awready !== 1'b1) @(posedge axim_clk);
        @(posedge axim_clk);
        // RESPONSE PHASE RESPONSE PHASE RESPONSE PHASE RESPONSE PHASE RESPONSE PHASE RESPONSE PHAS
        // Write Address Interface          //-----------------------------------------------------
        axim_awvalid <= 1'b0;               // AXI Write Address is valid.
        axim_awaddr  <= {AXA{1'b0}};        // AXI Write Address
        axim_awprot  <= {AXP{1'b0}};        // AXI Protected Region
        // Write Data Interface             //-----------------------------------------------------
        axim_wvalid  <= 1'b0;               // AXI write data valid
        axim_wdata   <= {AXD{1'b0}};        // AXI write data
        axim_wstrb   <= {AXS{1'b1}};        // AXI write data strobe
        // Write Response Phase             //-----------------------------------------------------
        axim_bready  <= READY;              //
        @(posedge axim_clk);
        while (axim_bvalid !== 1'b1) @(posedge axim_clk);
        // `uvm_info ( "AXI_MEMORY_MAPPED_INTERFACE", $psprintf ( "REG.WRITE  [0x%08x] = 0x%08x (%-25s) |%-t|", waddr, wdata, rname, $realtime ), UVM_INFO )
        ///////////////////////////////////////////////////////////////////////////////////////////
        // `uvm_info ( "AXI_MEMORY_MAPPED_INTERFACE", $psprintf ( "%m.Exit" ), UVM_INFO )
        token.put();
    end
    endtask : axi4_lite_single_register_write

    task axi4_lite_single_register_read;
    input  logic [AXA-1:0] raddr;          //
    input  bit   [80*8-1:0] rname;          //
    output logic [AXD-1:0] rdata;          //
    begin
        token.get();
        // `uvm_info("AXI_MEMORY_MAPPED_INTERFACE", $psprintf ( "%m.Enter" ), UVM_DEBUG)
        ///////////////////////////////////////////////////////////////////////////////////////////
        // ADDRESS PHASE ADDRESS PHASE ADDRESS PHASE ADDRESS PHASE ADDRESS PHASE ADDRESS PHASE ADDR
        // Read Address Interface           //-----------------------------------------------------
        axim_araddr <= raddr;               // Assign the address to be read.
        axim_arvalid <= VALID;              // Indicate the address is valid.
        // Read Data/Response Interface     //-----------------------------------------------------
        axim_rready <= NOT_READY;           // Ready for read data and response.
        while (axim_arready !== 1'b1) @(posedge axim_clk);
        @(posedge axim_clk);                // Wait for the address to be accepted.
        // DATA/RESPONSE PHASE DATA/RESPONSE PHASE DATA/RESPONSE PHASE DATA/RESPONSE PHASE DATA/RES
        // Read Address Interface           //-----------------------------------------------------
        axim_araddr <= {AXA{1'b0}};         // Assign the address to be read.
        axim_arvalid <= INVALID;            // Indicate the address is valid.
        // Read Data/Response Interface     //-----------------------------------------------------
        axim_araddr <= {AXA{1'b0}};         // Assign the address to be read.
        axim_rready <= READY;               // Ready for read data and response.
        while (axim_rvalid !== 1'b1) @(posedge axim_clk);
        @(posedge axim_clk);                 // Wait for the read data to be valid.
        rdata <= axim_rdata;                // Read data is assigned to the output.
        axim_araddr  <= {AXA{1'b0}};         // Assign the address to be read.
        axim_arvalid <= INVALID;             // Indicate the address is valid.
        axim_rready  <= NOT_READY;           //
        @(posedge axim_clk);
        // `uvm_info("AXI_MEMORY_MAPPED_INTERFACE", $psprintf ( "REG.READ  [0x%08x] = 0x%08x (%-25s) |%-t|", raddr, rdata, rname, $realtime), UVM_INFO)
        ///////////////////////////////////////////////////////////////////////////////////////////
        // `uvm_info("AXI_MEMORY_MAPPED_INTERFACE", $psprintf ( "%m.Exit" ), UVM_INFO)
        token.put();
    end
    endtask : axi4_lite_single_register_read

    task axi4_burst_read;
        input  reg [AXA-1:0] raddr;          // Read address
        input  reg [AXL-1:0] rlen;           // Read burst length (AXI4 ARLEN field)
        input  reg [80*8-1:0] rname;         // Register name
        output reg [AXD-1:0] rdata[];        // Read data
        integer i;
        begin
            token.get();
            // Address phase
            axim_araddr  <= raddr;
            axim_arvalid <= VALID;
            axim_arlen   <= rlen;
            axim_rready  <= NOT_READY;
            // Wait for address handshake
            while (axim_arready !== 1'b1) @(posedge axim_clk);
            @(posedge axim_clk);
            axim_arvalid <= INVALID;
            axim_araddr  <= {AXA{1'b0}};
            // Data phase
            for (i = 0; i < rlen; i = i + 1) begin
                axim_rready <= READY;
                while (axim_rvalid !== 1'b1) @(posedge axim_clk);
                @(posedge axim_clk);
                rdata[i] = axim_rdata;
                // Optionally print or log each beat
                // $display("[AXI4_BURST_READ] %0d: 0x%08x", i, rdata[i]);
                if (axim_rlast) begin
                    axim_rready <= NOT_READY;
                    break;
                end
            end
            axim_rready <= NOT_READY;
            token.put();
        end
    endtask : axi4_burst_read


    task axi4_burst_write;
        input  reg [AXA-1:0] waddr;          // Write address
        input  reg [AXL-1:0] wlen;           // Write burst length (AXI4 AWLEN field)
        input  reg [80*8-1:0] wname;         // Register name
        input  reg [AXD-1:0] wdata[];        // Write data
        integer i;
        begin
            token.get();
            // Address phase
            axim_awaddr  <= waddr;
            axim_awvalid <= VALID;
            // The Length attribute is set to the number of beats minus one
            // This is because AXI4 uses a zero-based index for burst lengths
            axim_awlen   <= wlen;
            axim_wvalid  <= INVALID;
            // Wait for address handshake
            while (axim_awready !== 1'b1) @(posedge axim_clk);
            @(posedge axim_clk);
            axim_awvalid <= INVALID;
            axim_awaddr  <= {AXA{1'b0}};
            // Data phase
            for (i = 0; i < wlen; i = i + 1) begin
                axim_wdata  <= wdata[i];
                axim_wvalid <= VALID;
                axim_wstrb  <= {AXB{1'b1}};
                if (i == wlen - 1) begin
                    axim_wlast <= VALID;
                end else begin
                    axim_wlast <= NOT_READY;
                end
                // Wait for handshake
                while (axim_wready !== 1'b1) @(posedge axim_clk);
                @(posedge axim_clk); // Hold wvalid/wlast for one more cycle after handshake
                axim_wvalid <= INVALID;
                axim_wlast  <= NOT_READY;
            end
            // Wait for write response
            axim_bready <= READY;
            while (axim_bvalid !== 1'b1) @(posedge axim_clk);
            @(posedge axim_clk);
            axim_bready <= NOT_READY;
            token.put();
        end
    endtask : axi4_burst_write

endinterface : axi4_lite_memory_mapped_if
