module AXIS_Buffer_tb;

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam int D = 32;
    localparam int T = 3000;
    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    // AXI stream globals                       //---------------------------------------
    bit          axis_clk  = 1'b1;              //
    bit          axis_rstn = 1'b0;              //
    // AXI stream to be buffered                //---------------------------------------
    wire         axis_in_ready;                 //
    reg          axis_in_valid;                 //
    reg  [D-1:0] axis_in_data;                  //
    // Buffered AXI stream                      //---------------------------------------
    reg          axis_out_ready;                //
    wire         axis_out_valid;                //
    wire [D-1:0] axis_out_data;                 //
    // Test-Bench
    reg  [D-1:0] axis_data_queue[$];
    reg  [D-1:0] axis_data_sent;
    reg  [D-1:0] axis_data_captured;
    

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    AXIS_Buffer
    #(  //--------------------------------------//---------------------------------------
        // Parameters                           // Descriptions
        //--------------------------------------//---------------------------------------
        .D                    ( D            )) //
    u_AXIS_Buffer                               //---------------------------------------
    (   //--------------------------------------//---------------------------------------
        // AXI stream globals                   // Direction, size and descriptions
        //--------------------------------------//---------------------------------------
        .axis_clk       ( axis_clk           ), // [I][1] AXI stream core clock
        .axis_rstn      ( axis_rstn          ), // [I][1] AXI stream core reset (active-low)
        //--------------------------------------//---------------------------------------
        // AXI stream to be buffered            // Direction, size and descriptions
        //--------------------------------------//---------------------------------------
        .axis_in_ready  ( axis_in_ready      ), // [O][1]
        .axis_in_valid  ( axis_in_valid      ), // [I][1]
        .axis_in_data   ( axis_in_data       ), // [I][D]
        //--------------------------------------//---------------------------------------
        // Buffered AXI stream                  // Direction, size and descriptions
        //--------------------------------------//---------------------------------------
        .axis_out_ready ( axis_out_ready     ), // [I][1]
        .axis_out_valid ( axis_out_valid     ), // [O][1]
        .axis_out_data  ( axis_out_data      ));// [O][D]

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial forever #1.666ns axis_clk = ~axis_clk;

    initial begin : RESET
        axis_rstn = 1'b0;
        repeat(20) @(posedge axis_clk);
        axis_rstn = 1'b1;
        @(posedge axis_clk);
    end : RESET

    initial begin : TIMEOUT
        #1ms;
        $display("[TEST][ERROR] Test timed out at %t", $realtime());
        $finish();
    end : TIMEOUT

    initial begin : AXIS_READY_STALL
        axis_out_ready = 1'b0;
        forever begin
            @(posedge axis_clk);
            axis_out_ready <= 1'($random());
            @(posedge axis_clk);
        end

    end


    initial begin
        // Change how time is displayed
        $timeformat(-9, 3, " ns");
        // Dump VCD for waveform viewing
        $dumpfile("AXIS_Buffer.vcd");
        $dumpvars(0, AXIS_Buffer_tb);
        $dumpon;
        // Initialize signals
        axis_in_data       <= {D{1'b0}};
        axis_in_valid      <=    1'b0;
        axis_data_sent     <= {D{1'b0}};
        axis_data_captured <= {D{1'b0}};
        axis_data_queue    <= {};
        @(posedge axis_clk);
        // Wait for all resets to complete
        while (axis_rstn !== 1'b1) @(posedge axis_clk);
        @(posedge axis_clk);
        fork
            repeat (T) begin
                axis_in_valid <= 1'b1;
                axis_in_data  <= D'($random());
                axis_data_queue.push_front(axis_in_data);
                @(posedge axis_clk);
                while (axis_in_ready !== 1'b1 || (axis_in_valid !== 1'b1)) @(posedge axis_clk);
                
            end
            repeat (T) begin
                axis_data_sent     = axis_data_queue.pop_back();
                while(axis_out_ready !== 1'b1 || axis_out_valid !== 1'b1) begin
                    axis_data_captured = axis_out_data;
                    @(posedge axis_clk);
                end
                if (axis_data_captured !== axis_data_sent) begin
                    $display("[TEST][ERROR] Data written into the buffer (0x%x) does not match data fetched from the buffer (0x%x) @(%t)", axis_data_sent, axis_data_captured, $realtime());
                    #100ns;
                    $finish();
                end
                else begin
                    $display("[TEST][INFO] Data written into the buffer (0x%x) matches data fetched from the buffer (0x%x) @(%t)", axis_data_sent, axis_data_captured, $realtime());
                end
                @(posedge axis_clk);
            end
        join
        #1us;
        $finish();
    end

endmodule : AXIS_Buffer_tb
