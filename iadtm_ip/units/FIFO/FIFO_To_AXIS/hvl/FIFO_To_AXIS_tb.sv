module FIFO_To_AXIS_tb;

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int AXD = 64; // AXI Stream Data bus width in bits
    localparam int T_COUNT = 1000; // Number of transactions to test
    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // FIFO write interface                     //---------------------------------------
    reg            fifo_wclk = 1'b1;            // Write clock
    reg            fifo_wrstn = 1'b0;           // Write reset (active-low)
    reg  [AXD-1:0] fifo_wdata = {AXD{1'b0}};    // Initialize to zero
    reg            fifo_wena = 1'b0;            // Write enable
    wire           fifo_full;                   // FIFO full signal
    // FIFO read interface                      //--------------------------------------
    reg            fifo_rclk = 1'b1;            // Read clock
    reg            fifo_rrstn = 1'b0;           // Read reset (active-low)
    wire           fifo_rena;                   // FIFO Read enable
    wire [AXD-1:0] fifo_rdata;                  // FIFO Read data
    wire           fifo_empty;                  // FIFO empty signal
    // AXI Stream interface                     //---------------------------------------
    reg            axis_tready;                 // Target is ready for AXI-Stream data.
    wire           axis_tvalid;                 // The AXI-Stream data is valid.
    wire [AXD-1:0] axis_tdata;                  // AXI Stream data
    // Test checks and stimulus                 //---------------------------------------
    reg  [AXD-1:0] expected_data = 0;           // 
    integer        error_count = 0;             //
    reg  [AXD-1:0] write_data = 0;              //
    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    AsynchronousFIFO
    #(  //-----------------------------//------------------------------------------------
        // Parameters                  // Descriptions
        //-----------------------------//------------------------------------------------
        .D          ( AXD           ), // AXI Stream Data bus width in bits
        .N          ( 4096          )) // FIFO depth
    u_AsynchronousFIFO
    (   //-----------------------------//------------------------------------------------
        // FIFO Write Interface        // Direction, size and descriptions
        //-----------------------------//------------------------------------------------
        .wclk       ( fifo_wclk     ), // [I][1] FIFO Write clock
        .wrstn      ( fifo_wrstn    ), // [I][1] FIFO Write reset (active-low)
        .wena       ( fifo_wena     ), // [I][1] FIFO Write enable
        .wdat       ( fifo_wdata    ), // [I][D] FIFO Write data
        .full       ( fifo_full     ), // [O][1] FIFO Full signal
        //-----------------------------//------------------------------------------------
        // FIFO Read Interface         // Direction, size and descriptions
        //-----------------------------//------------------------------------------------
        .rclk       ( fifo_rclk     ), // [I][1] FIFO Read clock
        .rrstn      ( fifo_rrstn    ), // [I][1] FIFO Read reset (active-low)
        .rena       ( fifo_rena     ), // [I][1] FIFO Read enable
        .rdat       ( fifo_rdata    ), // [O][D] FIFO Read data
        .empty      ( fifo_empty    ));// [O][1] FIFO Empty signal

    FIFO_To_AXIS
    #(  //-----------------------------//------------------------------------------------
        // Parameters                  // Descriptions
        //-----------------------------//------------------------------------------------
        .AXD         ( AXD          )) // Data bus width in bits
    u_FIFO_To_AXIS                     //------------------------------------------------
    (   //-----------------------------//------------------------------------------------
        // Global Signals              // Direction, size and descriptions
        //-----------------------------//------------------------------------------------
        .clk         ( fifo_rclk    ), // [I][1] Core clock    
        .rstn        ( fifo_rrstn   ), // [I][1] Core reset (active-low)
        //-----------------------------//------------------------------------------------
        // FIFO Interface              // Direction, size and descriptions
        //-----------------------------//------------------------------------------------
        .fifo_rena   ( fifo_rena    ), // [O][1] FIFO Read enable
        .fifo_rdata  ( fifo_rdata   ), // [I][1] FIFO Read data
        .fifo_empty  ( fifo_empty   ), // [I][1] FIFO No more read data.
        //-----------------------------//------------------------------------------------
        // AXI Stream Interface        // Direction, size and descriptions
        //-----------------------------//------------------------------------------------
        .axis_tready ( axis_tready    ), // [I][1] Target is ready for AXI-Stream data.
        .axis_tvalid ( axis_tvalid    ), // [O][1] The AXI-Stream data is valid.
        .axis_tdata  ( axis_tdata     ));// [O][D] AXI Stream data
    
    //-----------------------------------------------------------------------------------
    // Clock and Reset Generation
    //-----------------------------------------------------------------------------------
    // 100 MHz read clock (10 ns period)
    initial forever #5ns fifo_rclk = ~fifo_rclk;

    // 250 MHz write clock (4 ns period)
    initial forever #2ns fifo_wclk = ~fifo_wclk;

    // Reset generation for read and write domains (50 ns reset pulse)
    initial begin
        fifo_rrstn = 1'b0;
        fifo_wrstn = 1'b0;
        #50ns;
        fifo_rrstn = 1'b1;
        fifo_wrstn = 1'b1;
    end

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------          
    initial begin
        $dumpfile("FIFO_To_AXIS.vcd");
        $dumpvars(0, FIFO_To_AXIS_tb);
        $dumpon;

        // Initialize signals
        fifo_wena = 1'b0;
        axis_tready = 1'b0;
        // Wait for clocks to stabilize
        @(posedge fifo_rclk);
        @(posedge fifo_wclk);
        // Wait for reset deassertion
        wait((fifo_rrstn === 1'b1) && (fifo_wrstn === 1'b1)); // Wait for reset deassertion
        $display("Reset deasserted, starting FIFO to AXI Stream testbench...");
        fork
            begin : AXI_STREAM_SLAVE
                // Capture and compare streamed AXI data with FIFO input data
                axis_tready = 1'b1; // Assume AXI Stream is always ready
                repeat(T_COUNT) begin : AXI_STREAM_CAPTURE
                    @(posedge fifo_rclk);
                    if (axis_tvalid) begin
                        if (axis_tdata !== expected_data) begin
                            #1ns; // Allow time for data to stabilize
                            $display("ERROR: AXIS data mismatch at time %0t. Expected: %h, Got: %h", $time, expected_data, axis_tdata);
                            error_count = error_count + 1;
                        end
                        expected_data = expected_data + 1;
                    end
                end : AXI_STREAM_CAPTURE
            end : AXI_STREAM_SLAVE

            begin : FIFO_DATA_WRITER
                // Drive data into the FIFO while not full
                // Assumes signals: wclk, wrstn, wena, wdat, full are available
                // Wait for reset deassertion
                forever begin
                    @(posedge fifo_wclk);
                    if (fifo_full !== 1'b1) begin
                        fifo_wena <= 1'b1;                      // Enable write when FIFO is not full
                        fifo_wdata <= fifo_wdata + 1;          // Increment write data
                        write_data <= write_data + 1;           // Increment write data counter
                    end else begin
                        fifo_wena <= 1'b0;
                    end
                end
            end : FIFO_DATA_WRITER
            begin : TIMEOUT
                #1ms;
                $display("ERROR: Timeout reached without completion.");
                $finish();
            end : TIMEOUT
        join_any


        #1us;
        $finish();
    end

endmodule : FIFO_To_AXIS_tb
