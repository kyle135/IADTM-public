module fifo_asynchronous_tb;

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int N = 1024;
    localparam int D = 32;
    localparam int T = 100;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // FIFO read interface                      //---------------------------------------
    bit          rclk;                          // FIFO read clock
    bit          rrstn;                         // FIFO read reset (active-low)
    bit          rena;                          // FIFO read enable
    wire [D-1:0] rdata;                         // FIFO read data
    wire         empty;                         // FIFO is empty
    // FIFO write interface                     //---------------------------------------
    bit          wclk;                          // FIFO write clock
    bit          wrstn;                         // FIFO write reset (active-low)
    bit          wena;                          // FIFO write enable
    wire         full;                          // FIFO is full
    // Test bench                               //---------------------------------------
    reg  [D-1:0] wdata_q[$];                    // Queue to push data_in
    reg  [D-1:0] wdata_drv;                     //
    reg  [D-1:0] wdata_mon;                     //

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    fifo_asynchronous
    #(  //----------------------------------//-------------------------------------------
        // Parameters                       // Descriptions
        //----------------------------------//-------------------------------------------
        .N          ( N                  ), // Data bus width in bits
        .D          ( D                  )) // Depth of FIFO
    u_AsynchronousFIFO                      //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        //
        //----------------------------------//-------------------------------------------
        .wclk       ( wclk               ), // [I][1] Write clock
        .wrstn      ( wrstn              ), // [I][1] Write reset (Active-Low)
        .wena       ( wena               ), // [I][1] Write enable
        .wdat       ( wdata_drv          ), // [I][N] Write data
        .full       ( full               ), // [O][1] FIFO is full
        //----------------------------------//-------------------------------------------
        // Read Interface                   // Direction, Size and Descriptions
        //----------------------------------//-------------------------------------------
        .rclk       ( rclk               ), // [I][1] Read clock
        .rrstn      ( rrstn              ), // [I][1] Read reset (Active-Low)
        .rena       ( rena               ), // [I][1] Read enable
        .rdat       ( rdata              ), // [O][N] Read data
        .empty      ( empty              ));// [O][1] FIFO is emtpy


    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------        
    always #10ns wclk = ~wclk;
    always #35ns rclk = ~rclk;
  
    initial begin
        $dumpfile("AsynchronousFIFO.vcd");
        $dumpvars(0, asynchronous_fifo_tb);
        $dumpon;
        // Initialize Signals
        wclk        = 1'b0; 
        wrstn       = 1'b0;
        wena        = 1'b0;
        wdata_drv   = {32{1'b0}}; // QuestaSim: repetition multiplier must be constant
        // Bring write interface out of reset
        repeat(10) @(posedge wclk);
        wrstn       <= 1'b1;
        @(posedge wclk);
        // Wait for read interface get come out of reset
        while (rrstn !== 1'b1) @(posedge rclk);
        @(posedge wclk);
        // Start writing
        for (int i = 0; i < T; i++) begin
            while (full !== 0) @(posedge wclk);
            @(posedge wclk);
            wdata_drv <= $urandom;
            wena      <= 1'b1;
            wdata_q.push_back(wdata_drv);
            @(posedge wclk);
            wena <= 1'b0;
        end
    end

    initial begin
        // Initialize Signals
        rclk = 1'b0; 
        rrstn = 1'b0;
        rena = 1'b0;
        // Bring write interface out of reset
        repeat(20) @(posedge rclk);
        rrstn = 1'b1;
        @(posedge rclk);
        // Wait for read interface get come out of reset
        while (wrstn !== 1'b1) @(posedge wclk);
        @(posedge rclk);
        // Start reading
        for (int i = 0; i < T; i++) begin
            while (empty !== 0) @(posedge rclk);
            wdata_mon = wdata_q.pop_front();
            if (rdata !== wdata_mon)
                $error("Time = %0t: Comparison Failed: expected wrdata = %h, rddata = %h", $time, wdata_mon, rdata);
            else
                $display("Time = %0t: Comparison Passed: wrdata = %h and rddata = %h",$time, wdata_mon, rdata);
            @(posedge rclk);
            rena      <= 1'b1;
            @(posedge rclk);
            rena      <= 1'b0;
        end
        #1us;
        $finish();
    end

endmodule : fifo_asynchronous_tb
