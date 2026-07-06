//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_test
// Description:  UVM Test — builds the mips32_1 Environment, creates and
//               starts the master Sequence that exercises alu, branch,
//               LoadStore, and Random sub-sequences.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_TEST__SVH
    `define __MIPS32_1_TEST__SVH
class mips32_1_test extends uvm_test;
    typedef mips32_1_test this_type_t;
    `uvm_component_utils(mips32_1_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    mips32_1_environment mips_env;
    mips32_1_config      mips_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        // Create configuration object and share it
        mips_cfg = mips32_1_config::type_id::create("mips_cfg");
        uvm_config_db#(mips32_1_config)::set(this, "*", "mips_cfg", mips_cfg);

        // Create environment
        mips_env = mips32_1_environment::type_id::create("mips_env", this);
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        mips32_1_sequence mseq;
    begin
        phase.raise_objection(.obj(this));

        `uvm_info("mips32_1_test", "Starting mips32_1 master sequence", UVM_MEDIUM)
        mseq = mips32_1_sequence::type_id::create("mseq", this);
        mseq.start(mips_env.mips_agt.mips_sqr);

        // Allow pipeline to drain
        #200ns;

        `uvm_info("mips32_1_test", "Test complete", UVM_MEDIUM)
        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

    //-------------------------------------------------------------------------
    // Authoritative pass/fail verdict. Read the report server HERE (report_phase
    // runs as a real UVM phase with the server fully populated) — NOT from an SV
    // `final` block, where uvm_report_server::get_server() returns counts of 0
    // and silently hides SVA/`uvm_error failures behind a false "PASS".
    //-------------------------------------------------------------------------
    function void report_phase(uvm_phase phase);
        uvm_report_server svr;
        int unsigned n_err;
        int unsigned n_fat;
    begin
        super.report_phase(phase);
        svr   = uvm_report_server::get_server();
        n_err = svr.get_severity_count(UVM_ERROR);
        n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[mips32_1_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[mips32_1_tb] SIMULATION PASS");
        else
            $display("[mips32_1_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end
    endfunction : report_phase

endclass : mips32_1_test

class mips32_1_test_opcode_sweep extends mips32_1_test;
    typedef mips32_1_test_opcode_sweep this_type_t;
    `uvm_component_utils(mips32_1_test_opcode_sweep)

    function new(string name = "mips32_1_test_opcode_sweep", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    task run_phase(uvm_phase phase);
        mips32_1_sequence_opcode_sweep sweep_seq;
    begin
        phase.raise_objection(.obj(this));

        `uvm_info("mips32_1_test_opcode_sweep", "Starting opcode sweep only sequence", UVM_MEDIUM)
        sweep_seq = mips32_1_sequence_opcode_sweep::type_id::create("sweep_seq", this);
        sweep_seq.start(mips_env.mips_agt.mips_sqr);

        // Allow pipeline effects to retire before dropping objection.
        #200ns;

        `uvm_info("mips32_1_test_opcode_sweep", "Opcode sweep test complete", UVM_MEDIUM)
        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

endclass : mips32_1_test_opcode_sweep
`endif // __MIPS32_1_TEST__SVH
