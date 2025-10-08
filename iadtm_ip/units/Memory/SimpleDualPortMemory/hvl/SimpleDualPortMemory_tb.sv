//---------------------------------------------------------------------------------------
// Copyright:
// Company Name:    It's All Digital To Me
// Engineer Name:   Kyle D. Gilsdorf (Kyle.Gilsdorf@iadtm.com)
// 
//---------------------------------------------------------------------------------------
module SimpleDualPortMemory_tb;



    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int T = 500;

    localparam int D = 32;
    localparam int N = 1024;
    localparam int A = $clog2(N);

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef int     unsigned uint32_t;
    typedef longint unsigned uint64_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Write interface                          //---------------------------------------
    bit          wclk;                          //
    bit          wrstn;                         //
    bit  [A-1:0] wadr;                          //
    bit          wena;                          //
    bit  [D-1:0] wdat;                          //
    // Read interface                           //---------------------------------------
    bit          rclk;                          // Memory read clock
    bit          rrstn;                         // Memory read reset (active-low)
    bit  [A-1:0] radr;                          // Memory read address
    bit          rena;                          // Memory read enable
    wire [D-1:0] rdat;                          // Memory read data
    // Test bench                               //---------------------------------------
    event        write_done;                    // Synchronization event for write and read
    bit  [D-1:0] memory[uint32_t];              // Hash table for memory
    bit  [D-1:0] memory_data;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combintational logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    SimpleDualPortMemory
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .D          ( D                     ), // Data bus width in bits.
        .N          ( N                     ), // Number of ram entries.
        .A          ( A                     )) // Address bus width in bits.
    u_SimpleDualPortMemory                     //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Memory write interface              // Direction, size and descriptions
        //-------------------------------------//----------------------------------------    
        .wclk       ( wclk                  ), // [I][1] Write core clock
        .wadr       ( wadr                  ), // [I][A] Write address
        .wena       ( wena                  ), // [I][1] Write enable
        .wdat       ( wdat                  ), // [I][D] Write data
        //-------------------------------------//----------------------------------------
        // Memory read interface               // Direction, size and descriptions
        //-------------------------------------//----------------------------------------
        .rclk       ( rclk                  ), // [I][1] Read code clock
        .radr       ( radr                  ), // [I][A] Read address  
        .rena       ( 1'b1                  ), // [I][1] Read enable
        .rdat       ( rdat                  ));// [O][D] Read data

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial forever  #5ns wclk = ~wclk;
    initial forever #10ns rclk = ~rclk;

    initial begin : TIMEOUT
        #1ms;
        $display("[TEST][ERROR] Test timed out at %t", $realtime());
        $finish();
    end : TIMEOUT
    
    initial begin
        // Change how time is displayed
        $timeformat(-9, 3, " ns");
        // Dump VCD for waveform viewing
        $dumpfile("SimpleDualPortMemory.vcd");
        $dumpvars(0, SimpleDualPortMemory_tb);
        $dumpon;
        fork
            begin : WRITE_INTERFACE
                // Initialze signals
                wrstn = 1'b0;
                wadr  = {A{1'b0}};
                wena  = 1'b0;
                wdat  = {D{1'b0}};
                // Reset the write interface
                repeat(20) @(posedge wclk);
                wrstn = 1'b1;
                @(posedge wclk);
                // Wait for the read interface to come out of reset.
                while (rrstn !== 1'b1) @(posedge rclk);
                @(posedge wclk);
                $display("[TEST][INFO] Write interface out of reset");
                
                // Dumb test... write 30 random locations
                repeat (T) begin 
                    wadr         = A'($random());
                    wdat         = D'($random());
                    wena         = 1'b1;
                    memory[wadr] = wdat;
                    @(posedge wclk);
                    wena             = 1'b0;
                    @(posedge wclk);
                end
                ->write_done;

            end : WRITE_INTERFACE
            begin : READ_INTERFACE
                // Initialze signals
                rrstn = 1'b0;
                radr  = {A{1'b0}};
                rena  = 1'b0;
                // Reset the write interface
                repeat(20) @(posedge rclk);
                rrstn = 1'b1;
                @(posedge rclk);
                // Wait for the write interface to come out of reset.
                while (wrstn !== 1'b1) @(posedge wclk);
                @(posedge rclk);
                $display("[TEST][INFO] Read interface out of reset");

                @write_done;
                // Go through all elements in the RAM
                for (uint32_t i = 0; i < N; i = i + 1) begin 
                    radr  = i;
                    @(posedge rclk);
                    if (memory.exists(radr)) begin
                        memory_data = memory[radr];
                        if (memory_data !== rdat) begin
                            $display("[TEST][ERROR] Memory read %08x does not match the memory written %08x at %t", rdat, memory[radr], $realtime());
                            $finish();
                        end
                        else begin
                            $display("[TEST][INFO] Memory read %08x matches the memory written %08x at %t", rdat, memory[radr], $realtime());
                        end
                    end
                    else
                    @(posedge rclk);
                end

            end : READ_INTERFACE
        join

        #1us;
        $display("[TEST][PASS] Test passed at %t", $realtime());
        $finish();
    end


endmodule : SimpleDualPortMemory_tb
