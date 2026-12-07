//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is 
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf
// Module Name:  apb_memory_tb
// Description:   HDL top for UVM Dual Top.
//-----------------------------------------------------------------------------
module apb_memory_tb;
    import apb_hvl_pkg::*;

    parameter integer D = 32;
    parameter integer N = 1024;
    parameter integer A = $clog2(N);
    parameter integer B = 4;
    parameter integer O = 1;

    bit pclk;
    bit presetn;

    apb_interface #(D, A, 1) u_APB_intf (pclk, presetn);

    apb_memory
    #(  //------------------------------//-------------------------------------
        // Parameter(s)                 // Description(s)
        //------------------------------//-------------------------------------
        .N      ( N                  ), // Width of Data bus in bits.
        .D      ( D                  ), // Depth of memory
        .A      ( A                  ), // Width of Address bus in bits.
        .B      ( B                  ), // Number of byte lanes.
        .O      ( O                  ), // Width of Slave Select bus in bits.
        .I      ( 0                  )  // ID of Slave for select line.
    )                                   //
    u_APBSlaveMemory                    //
    (   //------------------------------//-------------------------------------
        // Global Signals               // Direciton, Size &  Description(s)
        //------------------------------//-------------------------------------
        .pclk   ( pclk               ), // [I][1] Clock
        .presetn( presetn            ), // [I][1] Reset (Active LOW)
        //------------------------------//-------------------------------------
        // APB Bus                      // Direciton, Size & Description(s)
        //------------------------------//-------------------------------------
        .paddr  ( u_APB_intf.PADDR   ), // [I][A] Address
        .pprot  ( u_APB_intf.PPROT   ), // [I][1] Protection type
        .pselx  ( u_APB_intf.PSELx   ), // [I][O] Select
        .penable( u_APB_intf.PENABLE ), // [I][1] Enable
        .pwrite ( u_APB_intf.PWRITE  ), // [I][1] Direction
        .pwdata ( u_APB_intf.PWDATA  ), // [I][N] Write data
        .pstrb  ( u_APB_intf.PSTRB   ), // [I][B] Write strobes
        .pready ( u_APB_intf.PREADY  ), // [O][1] Ready
        .prdata ( u_APB_intf.PRDATA  ), // [O][N] Read Data
        .pslverr( u_APB_intf.PSLVERR ));// [O][1] Transfer failure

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

    //-------------------------------------------------------------------------
    // Testbench stimulus
    //-------------------------------------------------------------------------
    initial begin
        logic [D-1:0] rdata;
        logic slave_error;
        bit test_done;
        int i;
        test_done = 1'b0;
        u_APB_intf.initialize_outputs();    // Initialize outputs
        // VCD Dumping                      //-------------------------------------------
        $dumpfile("apb_memory.vcd");    // VCD file name
        $dumpvars(0, apb_memory_tb);    // Dump all variables in add_tb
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

                // 5. Reset the APB control path; the backing memory is retained.
                presetn = 1'b0;
                repeat (2) @(posedge pclk);
                presetn = 1'b1;
                @(posedge pclk);
                u_APB_intf.read(32'h10, 1'b1, rdata, slave_error);
                assert(rdata == 32'hABCDA5FF)
                    else $fatal(1, "Reset changed retained memory: %h", rdata);

                // 6. A write access for another slave (PSELx bit I low) must not
                //    change this memory (BUG-077).
                $display("6. Write with this slave not selected");
                u_APB_intf.write(32'h10, 32'hDEAD_BEEF, 1'b0, 4'b1111, slave_error);
                u_APB_intf.read (32'h10, 1'b1, rdata, slave_error);
                assert(rdata == 32'hABCDA5FF)
                    else $fatal(1, "Unselected write changed memory: %h", rdata);
                $display("All tests completed successfully.");
                test_done = 1'b1;
            end
            begin : TIMEOUT
                #1us;
                if (!test_done) $fatal(0, "Testbench timed out.");
            end : TIMEOUT
        join
        $display("All apb_memory tests PASSED");
        $finish;
    end    

endmodule : apb_memory_tb
