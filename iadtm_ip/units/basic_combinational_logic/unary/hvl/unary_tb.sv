//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:      BasicCombinationalLogic
// Unit Name:    Unary
// Module Name:  unary_tb — top-level UVM test bench for unary reduction ops.
//-----------------------------------------------------------------------------
`ifndef __UNARY_TB__SV
    `define __UNARY_TB__SV

module unary_tb
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter string  DUT   = "unary_and",   // Reduction operator under test
    parameter string  MODEL = "behavioral",  // Modeling style prefix
    parameter integer N     = 32             // Bit-width of input vector
);
    import uvm_pkg::*;
    import unary_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Test Bench Signals
    //-------------------------------------------------------------------------
    wire unary_and_c;
    wire unary_nand_c;
    wire unary_or_c;
    wire unary_nor_c;
    wire unary_xor_c;
    wire unary_xnor_c;
    wire unary_nxor_c;

    //-------------------------------------------------------------------------
    // UVM Configuration Objects
    //-------------------------------------------------------------------------
    unary_config    cfg;
    unary_interface intf();

    //-------------------------------------------------------------------------
    // DUT Instantiations — only the "behavioral" variants exist today; add
    // data_flow_* / structural_* parallel instances here as they land.
    //-------------------------------------------------------------------------
    behavioral_unary_and  #(.n(N)) u_unary_and  (.a(intf.a), .c(unary_and_c));
    behavioral_unary_nand #(.n(N)) u_unary_nand (.a(intf.a), .c(unary_nand_c));
    behavioral_unary_or   #(.n(N)) u_unary_or   (.a(intf.a), .c(unary_or_c));
    behavioral_unary_nor  #(.n(N)) u_unary_nor  (.a(intf.a), .c(unary_nor_c));
    behavioral_unary_xor  #(.n(N)) u_unary_xor  (.a(intf.a), .c(unary_xor_c));
    behavioral_unary_xnor #(.n(N)) u_unary_xnor (.a(intf.a), .c(unary_xnor_c));
    behavioral_unary_nxor #(.n(N)) u_unary_nxor (.a(intf.a), .c(unary_nxor_c));

    //-------------------------------------------------------------------------
    // DUT-output mux feeding the interface based on the selected DUT.
    //-------------------------------------------------------------------------
    assign intf.c = (DUT == "unary_and")  ? unary_and_c  :
                    (DUT == "unary_nand") ? unary_nand_c :
                    (DUT == "unary_or")   ? unary_or_c   :
                    (DUT == "unary_nor")  ? unary_nor_c  :
                    (DUT == "unary_xor")  ? unary_xor_c  :
                    (DUT == "unary_xnor") ? unary_xnor_c :
                    (DUT == "unary_nxor") ? unary_nxor_c :
                    1'b0;

    //-------------------------------------------------------------------------
    // UVM Test Start
    //-------------------------------------------------------------------------
    initial begin
        cfg = new ("cfg");
        cfg.dut = DUT;
        cfg.n   = N;

        uvm_config_db#(virtual unary_interface)::set(uvm_root::get(), "*", "intf", intf);
        uvm_config_db#(unary_config)         ::set(uvm_root::get(), "*", "cfg",  cfg );

        run_test ("unary_test");
    end

    final begin : UVM_FINAL_REPORT
        // `automatic` so the initializers fire at block entry (final time),
        // not pre-T0; the implicit-static default would capture stale values.
        automatic uvm_report_server svr   = uvm_report_server::get_server();
        automatic int unsigned      n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned      n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[unary_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[unary_tb] SIMULATION PASS");
        else
            $display("[unary_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : unary_tb

`endif // __UNARY_TB__SV

//-----------------------------------------------------------------------------
// Revision History
//   v1.0  2026-05-14  934f18b  KDG  Initial release. Instantiates all seven
//                                   behavioral unary reduction DUTs, muxes
//                                   the selected output to the interface,
//                                   and launches unary_test under UVM.
//-----------------------------------------------------------------------------
