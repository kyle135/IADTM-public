//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  apb_memory_interface_tb
// Description:  UVM Testbench top for apb_memory_interface verification.
//               Instantiates the DUT (apb_memory_interface) with a SimpleMemory
//               back-end. Uses a UVM dual-top pattern: the Interface bridges
//               the UVM environment to the DUT ports.
//-----------------------------------------------------------------------------
`timescale 1ns / 1ps
module apb_memory_interface_tb
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter integer D = 32,               // Data path width in bits
    parameter integer N = 1024,             // Memory depth
    parameter integer A = $clog2(N),        // Address width in bits
    parameter integer B = D / 8,            // Number of byte lanes
    parameter integer O = 1                 // Slave Select bus width
);
    import uvm_pkg::*;
    import apb_hdl_pkg::*;
    import apb_memory_interface_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Local TestBench Signals
    //-------------------------------------------------------------------------
    bit clk = 1'b1;

    // Memory Interface Signals (between DUT and SimpleMemory)
    wire         mem_wena;
    wire [A-1:0] mem_addr;
    wire [D-1:0] mem_wdat;
    wire         mem_rena;
    wire [D-1:0] mem_rdat;

    //-------------------------------------------------------------------------
    // UVM Interface
    //-------------------------------------------------------------------------
    apb_memory_interface_config apb_cfg;
    apb_memory_interface_interface #(
        .D(D), .A(A), .B(B), .O(O)
    ) apb_intf(clk);

    //-------------------------------------------------------------------------
    // Module Instantiation — DUT
    //-------------------------------------------------------------------------
    apb_memory_interface
    #(  //------------------------------------//-----------------------------------------
        // Parameter(s)                       // Description(s)
        //------------------------------------//-----------------------------------------
        .D            ( D                  ), // Data path width in bits
        .N            ( N                  ), // Memory depth
        .A            ( A                  ), // Address width in bits
        .B            ( B                  ), // Byte lanes
        .O            ( O                  ), // Slave Select bus width
        .I            ( 0                  ), // Slave index (bit 0 of pselx)
        .MEMINIT_FILE ( ""                 )) // No memory init file
    u_APBMemoryInterface                      //
    (   //------------------------------------//-----------------------------------------
        // Global Signals                     // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .pclk         ( clk                ), // [I][1] Clock
        .presetn      ( apb_intf.presetn   ), // [I][1] Reset (Active LOW)
        //------------------------------------//-----------------------------------------
        // APB Bus                            // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .paddr        ( apb_intf.paddr     ), // [I][A] Address
        .pprot        ( apb_intf.pprot     ), // [I][3] Protection type
        .pselx        ( apb_intf.pselx     ), // [I][O] Select
        .penable      ( apb_intf.penable   ), // [I][1] Enable
        .pwrite       ( apb_intf.pwrite    ), // [I][1] Direction
        .pwdata       ( apb_intf.pwdata    ), // [I][D] Write data
        .pstrb        ( apb_intf.pstrb     ), // [I][B] Write strobes
        .pready       ( apb_intf.pready    ), // [O][1] Ready
        .prdata       ( apb_intf.prdata    ), // [O][D] Read Data
        .pslverr      ( apb_intf.pslverr   ), // [O][1] Transfer failure
        //------------------------------------//-----------------------------------------
        // Memory Interface Signals           // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .mem_wena     ( mem_wena           ), // [O][1] Memory Write Enable
        .mem_addr     ( mem_addr           ), // [O][A] Memory Address
        .mem_wdat     ( mem_wdat           ), // [O][D] Memory Write Data
        .mem_rena     ( mem_rena           ), // [O][1] Memory Read Enable
        .mem_rdat     ( mem_rdat           ));// [I][D] Memory Read Data

    //-------------------------------------------------------------------------
    // Module Instantiation — SimpleMemory Back-End
    //-------------------------------------------------------------------------
    SimpleMemory
    #(  //------------------------------------//-----------------------------------------
        // Parameters                         // Description(s)
        //------------------------------------//-----------------------------------------
        .D            ( D                  ), // Data path width in bits
        .N            ( N                  ), // Number of memory locations
        .A            ( A                  ), // Address width in bits
        .MEMINIT_FILE ( ""                 )) // No init file
    u_SimpleMemory                            //
    (   //------------------------------------//-----------------------------------------
        // Port                               // Direction, Size & Description(s)
        //------------------------------------//-----------------------------------------
        .clk          ( clk                ), // [I][1] Core Clock
        .rstn         ( apb_intf.presetn   ), // [I][1] Active-Low Reset
        .addr         ( mem_addr           ), // [I][A] Address
        .wena         ( mem_wena           ), // [I][1] Write Enable
        .wdat         ( mem_wdat           ), // [I][D] Write Data
        .rena         ( mem_rena           ), // [I][1] Read Enable (unused)
        .rdat         ( mem_rdat           ));// [O][D] Read Data

    //-------------------------------------------------------------------------
    // Observable Memory Interface (for debug / monitoring)
    //-------------------------------------------------------------------------
    assign apb_intf.mem_wena = mem_wena;
    assign apb_intf.mem_addr = mem_addr;
    assign apb_intf.mem_wdat = mem_wdat;
    assign apb_intf.mem_rena = mem_rena;
    assign apb_intf.mem_rdat = mem_rdat;

    //-------------------------------------------------------------------------
    // Clock Generation — 100 MHz (10ns period)
    //-------------------------------------------------------------------------
    initial forever #5ns clk <= ~clk;

    //-------------------------------------------------------------------------
    // Reset Generation
    //-------------------------------------------------------------------------
    initial begin
        apb_intf.presetn = 1'b0;
        #50ns;
        apb_intf.presetn = 1'b1;
    end

    //-------------------------------------------------------------------------
    // UVM Test Start
    //-------------------------------------------------------------------------
    initial begin
        // VCD Dumping
        $dumpfile("apb_memory_interface.vcd");
        $dumpvars(0, apb_memory_interface_tb);
        $dumpon;
        // Initial Signals
        clk = 1'b1;
        // Create UVM Components
        apb_cfg = new("apb_cfg");
        uvm_config_db#(apb_vif_t)::set(uvm_root::get(), "*", "apb_intf", apb_intf);
        uvm_config_db#(apb_memory_interface_config)::set(uvm_root::get(), "*", "apb_cfg", apb_cfg);
        // Start the test
        run_test("apb_memory_interface_test");

        #100ns;
        $finish();
    end

    // UVM pass/fail summary
    final begin : UVM_FINAL_REPORT
        uvm_report_server svr = uvm_report_server::get_server();
        int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[apb_memory_interface_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[apb_memory_interface_tb] SIMULATION PASS");
        else
            $display("[apb_memory_interface_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : apb_memory_interface_tb
