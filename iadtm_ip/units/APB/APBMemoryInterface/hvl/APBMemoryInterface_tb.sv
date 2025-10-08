//---------------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is 
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf
// Module Name:  APBSlaveMemory_hdl_top
// Description:   HDL top for UVM Dual Top.
//---------------------------------------------------------------------------------------
module APBMemoryInterface_tb;
    import APB_hvl_pkg::*;

    //-----------------------------------------------------------------------------------
    // Local Parameter Declarations 
    //-----------------------------------------------------------------------------------
    // Memory Parameters                      //-----------------------------------------
    localparam string MEMINIT_FILE = "";      // Memory initialization file (if any)
    localparam integer D = 32;                // Width of Data bus in bits.
    localparam integer N = 1024;              // Depth of memory
    localparam integer A = $clog2(N);         // Width of Address bus in bits.
    localparam integer B = 4;                 // Number of byte lanes.
    localparam integer O = 1;                 // Width of Slave Select bus in bits.

    //-----------------------------------------------------------------------------------
    // Local Net Declarations
    //-----------------------------------------------------------------------------------
    // Global Signals                         //-----------------------------------------
    bit          pclk;                        // Clock
    bit          presetn;                     // Reset (Active LOW)
    // Memory Interface Signals               //-----------------------------------------
    wire         mem_wena;                    // Memory Write Enable
    wire [A-1:0] mem_addr;                    // Memory Address
    wire [D-1:0] mem_wdat;                    // Memory Write Data
    wire         mem_rena;                    // Memory Read Enable
    wire [D-1:0] mem_rdat;                    // Memory Read Data

    //-----------------------------------------------------------------------------------
    // Module Instantiations
    //-----------------------------------------------------------------------------------
    APBInterface #(D, A, 1) u_APB_intf (pclk, presetn);

    APBMemoryInterface
    #(  //------------------------------------//-----------------------------------------
        // Parameter(s)                       // Description(s)
        //------------------------------------//-----------------------------------------
        .N            ( N                  ), // Width of Data bus in bits.
        .D            ( D                  ), // Depth of memory
        .A            ( A                  ), // Width of Address bus in bits.
        .B            ( B                  ), // Number of byte lanes.
        .O            ( O                  ), // Width of Slave Select bus in bits.
        .I            ( 0                  )) // ID of Slave for select line.
    u_APBMemoryInterface                      //
    (   //------------------------------------//-----------------------------------------
        // Global Signals                     // Direciton, Size &  Description(s)
        //------------------------------------//-----------------------------------------
        .pclk         ( pclk               ), // [I][1] Clock
        .presetn      ( presetn            ), // [I][1] Reset (Active LOW)
        //------------------------------------//-----------------------------------------
        // APB Bus                            // Direciton, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .paddr        ( u_APB_intf.PADDR   ), // [I][A] Address
        .pprot        ( u_APB_intf.PPROT   ), // [I][1] Protection type
        .pselx        ( u_APB_intf.PSELx   ), // [I][O] Select
        .penable      ( u_APB_intf.PENABLE ), // [I][1] Enable
        .pwrite       ( u_APB_intf.PWRITE  ), // [I][1] Direction
        .pwdata       ( u_APB_intf.PWDATA  ), // [I][N] Write data
        .pstrb        ( u_APB_intf.PSTRB   ), // [I][B] Write strobes
        .pready       ( u_APB_intf.PREADY  ), // [O][1] Ready
        .prdata       ( u_APB_intf.PRDATA  ), // [O][N] Read Data
        .pslverr      ( u_APB_intf.PSLVERR ), // [O][1] Transfer failure
        //------------------------------------//-----------------------------------------
        // Memory Interface Signals           // Direciton, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .mem_wena     ( mem_wena           ), // [O][1] Memory Write Enable
        .mem_addr     ( mem_addr           ), // [O][A] Memory Address
        .mem_wdat     ( mem_wdat           ), // [O][N] Memory Write Data
        .mem_rena     ( mem_rena           ), // [O][1] Memory Read Enable
        .mem_rdat     ( mem_rdat           ));// [I][N] Memory Read Data

    SimpleMemory
    #(  //------------------------------------//-----------------------------------------
        // Parameters                         // Description(s)
        //------------------------------------//-----------------------------------------
        .D            ( D                  ), // The data path width in bits.
        .N            ( N                  ), // The number of elements in the RAM (must be a power of two).
        .A            ( A                  ), // The width, in bits, of the address for specifying the memory location to read or write
        .MEMINIT_FILE ( MEMINIT_FILE       )) // Optional memory initialization file
    u_SimpleMemory                            //-----------------------------------------
    (   //------------------------------------//-----------------------------------------
        // Port                               // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .clk          ( pclk               ), // [I][1] Core Clock
        .rstn         ( presetn            ), // [I][1] Active-Low Reset
        .addr         ( mem_addr           ), // [I][A] Address (used for both read and write)
        .wena         ( mem_wena           ), // [I][1] Write Enable
        .wdat         ( mem_wdat           ), // [I][D] Write Data
        .rena         ( mem_rena           ), // [I][1] Read Enable
        .rdat         ( mem_rdat           ));// [O][D] Read Data

    //-------------------------------------------------------------------------
    // Clock and Reset
    //-------------------------------------------------------------------------
    initial begin : FREE_RUNNING_CLOCK
        pclk = 1'b1;
        forever begin
            #5 pclk = ~pclk;
        end
    end : FREE_RUNNING_CLOCK

    // Reset
    initial begin : RESET
        presetn     = 1'b0;
        #50 presetn = 1'b1;
    end : RESET

    //-----------------------------------------------------------------------------------
    // Testbench stimulus
    //-----------------------------------------------------------------------------------
    initial begin
        logic [D-1:0] rdata;
        logic slave_error;
        int i;                              //
        u_APB_intf.initialize_outputs();    // Initialize outputs
        // VCD Dumping                      //-------------------------------------------
        $dumpfile("APBMemoryInterface.vcd");// VCD file name
        $dumpvars(0, APBMemoryInterface_tb);// Dump all variables in Add_tb
        $dumpon;                            // Turn on dumping
        // Test Sequence                    //-------------------------------------------
        fork
            begin
                $display("Wait for reset deassertion");
                @(posedge presetn);
                @(posedge pclk);
                $display("Out of reset");                

                $display("1. Basic write and read, all bytes");
                u_APB_intf.write(32'h00000010, 32'hA5A5A5A5, 1'b1, 4'b1111, slave_error);
                u_APB_intf.read (32'h00000010, 1'b1, rdata, slave_error);
                assert(rdata == 32'hA5A5A5A5) else $fatal(1, "Full write/read failed: %h (0xA5A5A5A5)", rdata);

                $display("2. Partial write (lower byte only)");
                u_APB_intf.write(32'h00000010, 32'h000000FF, 1'b1, 4'b0001, slave_error);
                u_APB_intf.read (32'h00000010, 1'b1, rdata, slave_error);
                assert(rdata[D-1:0] == 32'hA5A5A5FF) else $fatal(1, "Partial write failed: %h", rdata);

                $display("3. Read-modify-write (upper half)");
                u_APB_intf.write(32'h10, 32'hABCD0000, 1'b1, 4'b1100, slave_error);
                u_APB_intf.read (32'h10, 1'b1, rdata, slave_error);
                assert(rdata[31:16] == 16'hABCD) else $fatal(1, "Read-modify-write failed: %h", rdata);

                $display("4. Multiple address test");
                for (i = 0; i < 4; i++) begin
                    u_APB_intf.write(i*4, i, 1'b1, 4'b1111, slave_error);
                end
                for (i = 0; i < 4; i++) begin
                    u_APB_intf.read(i*4, 1'b1, rdata, slave_error);
                    assert(rdata == i) else $fatal(1, "Multi-address failed at %0d: %h", i, rdata);
                end

                // 5. Reset test
                @(negedge presetn);
                @(posedge presetn);
                u_APB_intf.read(32'h10, 1'b1, rdata, slave_error);
                assert(rdata == 0) else $fatal(1, "Reset did not clear memory: %h", rdata);

                // 6. Error response (if PSLVERR is supported)
                // (Optional: Add out-of-bounds or protocol violation to check PSLVERR)
                $display("All tests completed successfully.");
            end
            begin : TIMEOUT
                #1us;
                $fatal(0, "Testbench timed out.");
            end : TIMEOUT
        join
        $display("All APBMemoryInterface tests PASSED");
        $finish;
    end    

endmodule : APBMemoryInterface_tb
