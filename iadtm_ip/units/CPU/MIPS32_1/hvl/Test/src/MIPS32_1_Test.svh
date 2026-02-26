//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  MIPS32_1_Test
// Description:  UVM Test — builds the MIPS32_1 Environment, creates and
//               starts the master Sequence that exercises ALU, Branch,
//               LoadStore, and Random sub-sequences.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_TEST__SVH
    `define __MIPS32_1_TEST__SVH
class MIPS32_1_Test extends uvm_test;
    typedef MIPS32_1_Test this_type_t;
    `uvm_component_utils(MIPS32_1_Test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    MIPS32_1_Environment mips_env;
    MIPS32_1_Config      mips_cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "MIPS32_1_Test", uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);

        // Create configuration object and share it
        mips_cfg = MIPS32_1_Config::type_id::create("mips_cfg");
        uvm_config_db#(MIPS32_1_Config)::set(this, "*", "mips_cfg", mips_cfg);

        // Create environment
        mips_env = MIPS32_1_Environment::type_id::create("mips_env", this);
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        MIPS32_1_Sequence mseq;
    begin
        phase.raise_objection(.obj(this));

        `uvm_info("MIPS32_1_Test", "Starting MIPS32_1 master sequence", UVM_MEDIUM)
        mseq = MIPS32_1_Sequence::type_id::create("mseq", this);
        mseq.start(mips_env.mips_agt.mips_sqr);

        // Allow pipeline to drain
        #200ns;

        `uvm_info("MIPS32_1_Test", "Test complete", UVM_MEDIUM)
        phase.drop_objection(.obj(this));
    end
    endtask : run_phase

endclass : MIPS32_1_Test
`endif // __MIPS32_1_TEST__SVH
