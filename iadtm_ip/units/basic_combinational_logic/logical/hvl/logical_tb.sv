//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is 
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:      BasicCombinationalLogic
// Unit Name:    Logical
// Module Name:  Logical Test Bench
// Dependencies: The design...
//-----------------------------------------------------------------------------
`ifndef __LOGICAL_TB__SV
    `define __LOGICAL_TB__SV 
//---------------------------------------------------------------------------------

//---------------------------------------------------------------------------------
module logical_tb 
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter string  DUT   = "logical_and",
    parameter string  MODEL = "behavioral",
    parameter integer N     = 32
);
    import uvm_pkg::*;
    import logical_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // UVM Test Bench Components (declared before module instances so
    // intf.a / intf.b are visible to the DUT port connections below.)
    //-------------------------------------------------------------------------
    logical_config    cfg;
    logical_interface intf(); // Interface to connect DUT to UVM test

    //-------------------------------------------------------------------------
    // Local TestBench Signals — capture each operator's result so the mux
    // below can pick the one matching DUT.
    //-------------------------------------------------------------------------
    wire logical_and_c;
    wire logical_eq_c;
    wire logical_gt_c;
    wire logical_gteq_c;
    wire logical_lt_c;
    wire logical_lteq_c;
    wire logical_neq_c;
    wire logical_not_c;
    wire logical_or_c;

    //-------------------------------------------------------------------------
    // DUT Instantiations. Modules take `n` then `model` (lowercase) and ports
    // a/b/c; using named-arg parameter binding avoids the old positional
    // bug where MODEL (string) was passed into n (integer).
    //-------------------------------------------------------------------------
    logical_and   #(.n(N), .model(MODEL)) u_logical_and   (.a(intf.a), .b(intf.b), .c(logical_and_c));   // &&
    logical_eq    #(.n(N), .model(MODEL)) u_logical_eq    (.a(intf.a), .b(intf.b), .c(logical_eq_c));    // ==
    logical_gt    #(.n(N), .model(MODEL)) u_logical_gt    (.a(intf.a), .b(intf.b), .c(logical_gt_c));    // >
    logical_gteq  #(.n(N), .model(MODEL)) u_logical_gteq  (.a(intf.a), .b(intf.b), .c(logical_gteq_c));  // >=
    logical_lt    #(.n(N), .model(MODEL)) u_logical_lt    (.a(intf.a), .b(intf.b), .c(logical_lt_c));    // <
    logical_lteq  #(.n(N), .model(MODEL)) u_logical_lteq  (.a(intf.a), .b(intf.b), .c(logical_lteq_c));  // <=
    logical_neq   #(.n(N), .model(MODEL)) u_logical_neq   (.a(intf.a), .b(intf.b), .c(logical_neq_c));   // !=
    logical_not   #(.n(N), .model(MODEL)) u_logical_not   (.a(intf.a),             .c(logical_not_c));   // !
    logical_or    #(.n(N), .model(MODEL)) u_logical_or    (.a(intf.a), .b(intf.b), .c(logical_or_c));    // ||

    //-------------------------------------------------------------------------
    // UVM Test Start
    //-------------------------------------------------------------------------
    initial begin
        // Create and Populate the Logical Configuration object
        cfg = new ("cfg");
        cfg.dut = DUT;
        cfg.n   = N;

        uvm_config_db#(virtual logical_interface)::set(uvm_root::get(), "*", "intf", intf);
        uvm_config_db#(logical_config)         ::set(uvm_root::get(), "*", "cfg",  cfg );

        run_test ("logical_test");
    end

    //-------------------------------------------------------------------------
    // Interface Connections
    //-------------------------------------------------------------------------
    assign intf.c = (DUT == "logical_and")  ? logical_and_c  : // = a && b
                    (DUT == "logical_eq")   ? logical_eq_c   : // = a == b
                    (DUT == "logical_gt")   ? logical_gt_c   : // = a >  b
                    (DUT == "logical_gteq") ? logical_gteq_c : // = a >= b
                    (DUT == "logical_lt")   ? logical_lt_c   : // = a <  b
                    (DUT == "logical_lteq") ? logical_lteq_c : // = a <= b
                    (DUT == "logical_neq")  ? logical_neq_c  : // = a != b
                    (DUT == "logical_not")  ? logical_not_c  : // = ! a
                    (DUT == "logical_or")   ? logical_or_c   : // = a || b
                    1'b0;

    final begin : UVM_FINAL_REPORT
        // `automatic` so the initializers fire at block entry (final time),
        // not pre-T0; the implicit-static default would capture stale values.
        automatic uvm_report_server svr   = uvm_report_server::get_server();
        automatic int unsigned      n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned      n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[logical_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[logical_tb] SIMULATION PASS");
        else
            $display("[logical_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : logical_tb
`endif //  __LOGICAL_TB__SV
