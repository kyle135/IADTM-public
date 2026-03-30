module axim_to_fifo_tb();

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    // AXI Memory Mapped Parameters         //-------------------------------------------
    localparam int AXI =  1;                // Read/Write User ID.
    localparam int AXA = 32;                // Read/Write Address bus width in bits
    localparam int AXL =  8;                // Read/Write Write length bus width in bits
    localparam int AXS =  3;                // Read/Write Burst size bus width in bits
    localparam int AXT =  2;                // Read/Write Burst type bus width in bits
    localparam int AXP =  3;                // Read/Write Protection flags bus width in bits
    localparam int AXC =  3;                // Read/Write Cache flags bus width in bits
    localparam int AXD = 64;                // Read/Write Data bus width in bits
    localparam int AXB = AXD/8;             // Write Byte strobe bus width in bits
    localparam int AXR =  2;                // Read/Write Response
    // AXI FIFO Parameters                  //-------------------------------------------
    localparam int AXSAMPLE = 8192;         // Depth of FIFO

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    // Thread control                       //-------------------------------------------
    process        DMA_READ;                // DMA Read process
    process        FIFO_READ;               // FIFO Read process
    // AXI Memory Mapped Interface          //-------------------------------------------
    reg            m_axim_clk = 1'b1;       // AXI Memory Mapped Clock
    reg            m_axim_rstn = 1'b0;      // AXI Memory Mapped reset, active low
    // AXI Read Control/Status Signals      //-------------------------------------------
    reg  [AXA-1:0] m_axim_read_addr;        // AXI Memory Mapped Read Address
    reg  [AXL-1:0] m_axim_read_length;      // AXI Memory Mapped Read Length
    reg            m_axim_read_start;       // AXI Memory Mapped Read Start
    wire           m_axim_read_busy;        // AXI Memory Mapped Read Busy
    wire           m_axim_read_done;        // AXI Memory Mapped Read Done
    // AXI Read Address Channel             //-------------------------------------------
    wire [AXA-1:0] m_axim_araddr;           // AXI Read Address
    wire [AXL-1:0] m_axim_arlen;            // AXI Read Length
    wire [AXS-1:0] m_axim_arsize;           // AXI Read Burst Size
    wire [AXT-1:0] m_axim_arburst;          // AXI Read Burst Type
    wire           m_axim_arvalid;          // AXI Read Address Valid
    // AXI Read Data/Response Channel       //-------------------------------------------
    reg            m_axim_rready;           // AXI Read Data Ready
    wire [AXD-1:0] m_axim_rdata;            // AXI Read Data
    wire [AXR-1:0] m_axim_rresp;            // AXI Read Response
    wire           m_axim_rlast;            // AXI Read Last
    wire           m_axim_rvalid;           // AXI Read Valid
    // FIFO Write Interface                 //-------------------------------------------
    reg            fifo_wena;               // FIFO Write Enable
    reg [AXD-1:0]  fifo_wdata;              // FIFO Write Data
    wire           fifo_full;               // FIFO Full Signal
    // FIFO Read Interface                  //-------------------------------------------
    reg            fifo_rclk = 1'b1;        // FIFO Read Clock
    reg            fifo_rrstn = 1'b0;       // FIFO Read Reset, active low
    wire [AXD-1:0] fifo_rdata;              // FIFO Read Data
    wire           fifo_empty;              // FIFO Empty Signal
    reg            fifo_rena;               // FIFO Read Enable

    reg [AXD-1:0] fifo_rdata_queue[$]; // FIFO Write Data Queue
    reg [AXD-1:0] bram_rdata_queue[$]; // FIFO Read Data Queue


    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    axim_bram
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
        .s_axim_clk         ( m_axim_clk        ), // [I][1] AXI Memory Mapped clock
        .s_axim_rstn        ( m_axim_rstn       ), // [I][1] AXI Memory Mapped reset (active-low)
        //-----------------------------------------//------------------------------------
        // AXI Memory Mapped Write Address         // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .s_axim_awaddr      ( {AXA{1'b0}}       ), // [I][1] Write Address bus
        .s_axim_awlen       ( {AXL{1'b0}}       ), // [I][L] Write Burst length bus
        .s_axim_awsize      ( {AXS{1'b0}}       ), // [I][S] Write Burst size bus
        .s_axim_awburst     ( {AXT{1'b0}}       ), // [I][T] Write Burst type bus
        .s_axim_awvalid     ( 1'b0              ), // [I][1] Write Address valid signal
        .s_axim_awready     (                   ), // [O][1] Write Address ready signal
        //-----------------------------------------//------------------------------------
        // AXI Memory Mapped Write Data            // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .s_axim_wdata       ( {AXD{1'b0}}       ), // [I][D] Write Data bus
        .s_axim_wstrb       ( {AXB{1'b0}}       ), // [I][B] Write Byte strobe bus
        .s_axim_wlast       ( 1'b0              ), // [I][1] Write Last signal
        .s_axim_wvalid      ( 1'b0              ), // [I][1] Write Data valid signal
        .s_axim_wready      (                   ), // [O][1] Write Data ready signal
        //-----------------------------------------//------------------------------------
        // AXI Memory Mapped Write Response        // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .s_axim_bresp       (                   ), // [I][R] Write Response bus
        .s_axim_bvalid      (                   ), // [I][1] Write Response valid signal
        .s_axim_bready      ( 1'b0              ), // [I][1] Write Response ready signal
        //-----------------------------------------//------------------------------------
        // AXI Memory Mapped Read Address          // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .s_axim_araddr      ( m_axim_araddr     ), // [I][A] Read Address bus
        .s_axim_arlen       ( m_axim_arlen      ), // [I][L] Read Burst length bus
        .s_axim_arsize      ( m_axim_arsize     ), // [I][S] Read Burst size bus
        .s_axim_arburst     ( m_axim_arburst    ), // [I][T] Read Burst type bus
        .s_axim_arvalid     ( m_axim_arvalid    ), // [I][1] Read Address valid signal
        .s_axim_arready     ( m_axim_arready    ), // [O][1] Read Address ready signal
        //-----------------------------------------//------------------------------------
        // AXI Memory Mapped Read Data/Response    // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .s_axim_rdata       ( m_axim_rdata      ), // [O][D] Read Data bus
        .s_axim_rresp       ( m_axim_rresp      ), // [O][R] Read Response bus
        .s_axim_rlast       ( m_axim_rlast      ), // [O][1] Last transaction in burst
        .s_axim_rvalid      ( m_axim_rvalid     ), // [O][1] Read data is valid
        .s_axim_rready      ( m_axim_rready     ));// [I][1] Ready for read data
    
    axim_to_fifo
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        // AXI Memory Mapped Parameters            //------------------------------------
        .AXI                ( AXI               ), // AXI Memory Mapped User ID bus width in bits
        .AXA                ( AXA               ), // AXI Memory Mapped Read/Write Address bus width in bits
        .AXL                ( AXL               ), // AXI Memory Mapped Read/Write Length bus width in bits
        .AXS                ( AXS               ), // AXI Memory Mapped Read/Write Burst size bus width in bits
        .AXT                ( AXT               ), // AXI Memory Mapped Read/Write Burst type bus width in bits
        .AXP                ( AXP               ), // AXI Memory Mapped Read/Write Protection flags bus width in bits
        .AXC                ( AXC               ), // AXI Memory Mapped Read/Write Cache flags bus width in bits
        .AXD                ( AXD               ), // AXI Memory Mapped Read/Write Data bus width in bits
        .AXB                ( AXB               ), // AXI Memory Mapped Write Byte strobe bus width in bits
        .AXR                ( AXR               )) // AXI Memory Mapped Data bus width in bits
    u_AXIM_To_FIFO                                 //
    (   //-----------------------------------------//------------------------------------
        // AXI Memory Mapped Interface             // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        // Global Signals                          //------------------------------------
        .m_axim_clk         ( m_axim_clk        ), // [I][1] AXI Memory Mapped Clock
        .m_axim_rstn        ( m_axim_rstn       ), // [I][1] AXI Memory Mapped reset, active low
        // AXI Read Control/Status Signals         //------------------------------------
        .m_axim_read_addr   ( m_axim_read_addr  ), // [I][D] AXI Read address
        .m_axim_read_length ( m_axim_read_length), // [I][L] AXI Read length
        .m_axim_read_start  ( m_axim_read_start ), // [I][1] AXI Read start
        .m_axim_read_busy   ( m_axim_read_busy  ), // [O][1] AXI Read busy
        .m_axim_read_done   ( m_axim_read_done  ), // [O][1] AXI Read done
        // AXI Read Address Channel                //------------------------------------
        .m_axim_araddr      ( m_axim_araddr     ), // [O][A] AXI Read address
        .m_axim_arlen       ( m_axim_arlen      ), // [O][L] AXI Read length
        .m_axim_arsize      ( m_axim_arsize     ), // [O][S] AXI Read burst size
        .m_axim_arburst     ( m_axim_arburst    ), // [O][T] AXI Read burst type
        .m_axim_arvalid     ( m_axim_arvalid    ), // [O][1] AXI Read address valid
        .m_axim_arready     ( m_axim_arready    ), // [I][1] AXI Read address ready
        // AXI Read Data/Response Channel          //------------------------------------
        .m_axim_rdata       ( m_axim_rdata      ), // [I][D] AXI Read data
        .m_axim_rresp       ( m_axim_rresp      ), // [I][R] AXI Read response
        .m_axim_rlast       ( m_axim_rlast      ), // [I][1] AXI Read last
        .m_axim_rvalid      ( m_axim_rvalid     ), // [I][1] AXI Read valid
        .m_axim_rready      ( m_axim_rready     ), // [O][1] AXI Read ready
        //-----------------------------------------//------------------------------------
        // FIFO Interface                          // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .fifo_wena          ( fifo_wena         ), // [O][1] FIFO Write enable
        .fifo_wdata         ( fifo_wdata        ), // [O][D] FIFO Write data
        .fifo_full          ( fifo_full         ));// [I][1] FIFO Full signal

    AsynchronousFIFO_8192_64
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .N                  ( AXSAMPLE          ), // Depth of FIFO
        .D                  ( AXD               )) // Data bus width in bits
    u_AsynchronousFIFO                             //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // FIFO Write Interface                    // Direction, size and descriptions
        //-----------------------------------------//------------------------------------
        .wclk               ( m_axim_clk        ), // [I][1] Write clock
        .wrstn              ( m_axim_rstn       ), // [I][1] Write reset (Active-Low)
        .wena               ( fifo_wena         ), // [I][1] Write enable
        .wdat               ( fifo_wdata        ), // [I][N] Write data
        .full               ( fifo_full         ), // [O][1] FIFO is full
        //-----------------------------------------//------------------------------------
        // FIFO Read Interface                     // Direction, Size and Descriptions
        //-----------------------------------------//------------------------------------
        .rclk               ( fifo_rclk         ), // [I][1] Read clock
        .rrstn              ( fifo_rrstn        ), // [I][1] Read reset (Active-Low)
        .rena               ( fifo_rena         ), // [I][1] Read enable
        .rdat               ( fifo_rdata        ), // [O][N] Read data
        .empty              ( fifo_empty        ));// [O][1] FIFO is emtpy

    //-----------------------------------------------------------------------------------
    // Clock and Reset Generation
    //-----------------------------------------------------------------------------------
    // 250 MHz clock (4 ns period)
    initial forever m_axim_clk = #2.00ns ~m_axim_clk;

    // Reset: held low for 50 ns
    initial begin
        m_axim_rstn = 1'b0;
        #50ns;
        m_axim_rstn = 1'b1;
    end

    // 100 MHz FIFO read clock (10 ns period)
    initial forever fifo_rclk = #5.00ns ~fifo_rclk;

    // FIFO read reset: held low for 75 ns
    initial begin
        fifo_rrstn = 1'b0;
        #75;
        fifo_rrstn = 1'b1;
    end

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    task AXIM_To_FIFO_stimulus();
    begin
        // Stimulus for AXI Memory Interface read operation
        m_axim_read_addr = {AXA{1'b0}};             // AXI Memory Interface read address
        m_axim_read_length = 255;                   // AXI Memory Interface read length
        m_axim_read_start = 1'b0;                   // AXI Memory Interface read start
        @(posedge m_axim_clk);                      // Wait for next clock cycle
        while (m_axim_read_busy === 1'b1)           // Wait for read operation to complete
            @(posedge m_axim_clk);                  // Wait for read operation to start      
        while (m_axim_read_done === 1'b0)           // Wait for read operation to complete
            @(posedge m_axim_clk);                  // Wait for next clock cycle
        @(posedge m_axim_clk);                      // Wait for next clock cycle
        m_axim_read_start = 1'b1;                   // AXI Memory Interface read start
        @(posedge m_axim_clk);                      // Wait for read operation to complete
        m_axim_read_start = 1'b0;                   // Clear read start signal
        @(posedge m_axim_clk);                      // Wait for next clock cycle
        while (m_axim_read_busy === 1'b1)           // Wait for read operation to complete
            @(posedge m_axim_clk);                  // Wait for next clock cycle

    
    end
    endtask

    task AXIM_To_FIFO_monitor();
        fifo_rena = 1'b0; // Initialize FIFO read enable
        forever begin
            while (fifo_empty === 1'b1) begin                   // While the 
                fifo_rena = 1'b0;                       // Disable FIFO read
                @(posedge fifo_rclk);                   // Wait for FIFO read clock
            end                                         //
            fifo_rena = 1'b1;                           // Enable FIFO read
            fifo_rdata_queue.push_front(fifo_rdata);    // Store read data in queue
            @(posedge fifo_rclk);                       // Wait for FIFO read clock
            fifo_rena = 1'b0;                           // Disable FIFO read
        end
    endtask

    initial begin : STIMULUS
        // Initialize AXI Memory Interface read operation
        m_axim_read_addr = {AXA{1'b0}};         // AXI Memory Interface read address
        m_axim_read_length = 0;                 // AXI Memory Interface read length
        m_axim_read_start = 1'b0;               // Start AXI Memory Interface read operation        
        // Capture simulation waveforms         //---------------------------------------
        $dumpfile("axim_to_fifo.vcd");          // Specify the VCD file name
        $dumpvars(0, axim_to_fifo_tb);          // Dump all variables in the testbench
        $dumpon;                                // Enable dumping of variables
        //
        $display("Waiting for configuration (AXI) reset deassertion");
        while (m_axim_rstn !== 1'b1) @(posedge m_axim_clk);
        $display("axim_to_fifo_tb: Configuration reset deasserted");
        // Wait for FIFO read reset deassertion
        while (fifo_rrstn !== 1'b1) @(posedge fifo_rclk);
        $display("axim_to_fifo_tb: FIFO read reset deasserted");

        for (int i = 0; i < AXSAMPLE; i = i + 1) begin
            u_AXIM_BRAM.u_SimpleDualPortMemory.mem[i] = {$random(), $random()}; // Initialize BRAM with random data
            fifo_rdata_queue.push_back(u_AXIM_BRAM.u_SimpleDualPortMemory.mem[i]); // Initialize FIFO write data queue
        end 
        
        fork
            begin
                // DMA_READ = process::self();                   // Create DMA_READ process tracker
                AXIM_To_FIFO_stimulus();
            end
            begin
                // FIFO_READ = process::self();                  // Create FIFO_READ process tracker
                AXIM_To_FIFO_monitor();
            end
            begin : TIMEOUT
                // Timeout logic can be added here if needed
                #100us; // Example timeout after 100us
                $display("axim_to_fifo_tb: Timeout reached, terminating testbench.");  
                $finish(); // Terminate testbench
            end
        join


        // DMA_READ.kill(); // Terminate DMA_READ process
        // FIFO_READ.kill(); // Terminate FIFO_READ process

        #10us;
        $finish();
    end
endmodule : axim_to_fifo_tb
                // Timeout logic can be added here if needed
                #100us; // Example timeout after 100us
                $display("axim_to_fifo_tb: Timeout reached, terminating testbench.");  
                $finish(); // Terminate testbench
            end
        join


        // DMA_READ.kill(); // Terminate DMA_READ process
        // FIFO_READ.kill(); // Terminate FIFO_READ process

        #10us;
        $finish();
    end
endmodule : axim_to_fifo_tb
