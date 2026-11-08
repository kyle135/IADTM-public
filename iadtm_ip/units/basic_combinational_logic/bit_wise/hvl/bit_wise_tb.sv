//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International 
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf
// Create Date:  11/26/2020, 1:19:27 PM 
// Project Name: basic_combinational_logic
// Unit Name:    bit_wise
// Design Name:  bit_wise_tb
// Module Name:  UVM Test Bench for testing bitwise designs.
// Dependencies:
//-----------------------------------------------------------------------------
`ifndef __BIT_WISE_TB__SV
    `define __BIT_WISE_TB__SV 
module bit_wise_tb
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter string  dut   = "unary_and",   // Design Under Test
    parameter string  model = "behavioral", // Model type
    parameter integer n     = 32,           // Bit-width
    parameter integer o     = $clog2(n)     //
);
    import uvm_pkg::*;
    // import bit_wise_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Local TestBench Signals
    //-------------------------------------------------------------------------
    logic [n-1:0] bit_wise_and_c;
    logic [n-1:0] bit_wise_nand_c;
    logic [n-1:0] bit_wise_or_c;
    logic [n-1:0] bit_wise_nor_c;
    logic [n-1:0] bit_wise_xor_c;
    logic [n-1:0] bit_wise_xnor_c;
    logic [n-1:0] bit_wise_not_c;
    logic [n-1:0] bit_wise_shift_left_c;
    logic [n-1:0] bit_wise_shift_right_c;

    // ...existing code...

    //-------------------------------------------------------------------------
    // UVM Test Start
    //-------------------------------------------------------------------------
    initial begin
        run_test();
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[bit_wise_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[bit_wise_tb] SIMULATION PASS");
        else
            $display("[bit_wise_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : bit_wise_tb
`endif // __BIT_WISE_TB__SV
