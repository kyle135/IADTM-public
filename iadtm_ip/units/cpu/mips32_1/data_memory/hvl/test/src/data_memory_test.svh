`ifndef __DATAMEMORYTEST__SVH
    `define __DATAMEMORYTEST__SVH
//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// Description: UVM test for the data_memory module. Runs directed and random
//              sequences in six phases to exercise all DUT features:
//              1. Directed word-level store/load with known data patterns
//              2. Sub-word access (LB/LBU/LH/LHU/SB/SH) at all byte offsets
//              3. Unaligned access (LWL/LWR/SWL/SWR) with register merge
//              4. Atomic operations (LL/SC pass and fail)
//              5. Alignment fault injection
//              6. Fully random load/store stress test
//-----------------------------------------------------------------------------
class data_memory_test extends uvm_test;
    typedef data_memory_test this_type_t;
    `uvm_component_utils(data_memory_test)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    data_memory_config      cfg;
    data_memory_environment env;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // Create and configure
        cfg = data_memory_config::type_id::create("cfg");
        cfg.DUT                = "data_memory";
        cfg.A                  = 32;
        cfg.D                  = 32;
        cfg.num_directed_tests = 50;
        cfg.num_random_tests   = 200;
        cfg.num_stress_tests   = 100;
        cfg.max_ahb_wait_cycles = 3;

        // Publish configuration
        uvm_config_db#(data_memory_config)::set(this, "*", "data_memory_config", cfg);

        // Create environment
        env = data_memory_environment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        DataMemoryDirectedSequence    directed_seq;
        DataMemorySubWordSequence     subword_seq;
        DataMemoryUnalignedSequence   unaligned_seq;
        DataMemoryAtomicSequence      atomic_seq;
        DataMemoryAlignFaultSequence  fault_seq;
        DataMemoryRandomSequence      random_seq;
        int unsigned                  random_checked, random_loads, random_stores;

        phase.raise_objection(this);
        `uvm_info(get_name(), "Starting data_memory Test", UVM_LOW)

        // Wait for reset to deassert
        #200;

        //---------------------------------------------------------------------
        // Phase 1: Directed word-level store/load
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 1: Directed Word Store/Load Sequence...", UVM_LOW)
        directed_seq = DataMemoryDirectedSequence::type_id::create("directed_seq");
        directed_seq.start(env.cpu_agt.sqr);
        #500;

        //---------------------------------------------------------------------
        // Phase 2: Sub-word access (LB/LBU/LH/LHU/SB/SH)
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 2: Sub-Word Access Sequence...", UVM_LOW)
        subword_seq = DataMemorySubWordSequence::type_id::create("subword_seq");
        subword_seq.start(env.cpu_agt.sqr);
        #500;

        //---------------------------------------------------------------------
        // Phase 3: Unaligned access (LWL/LWR/SWL/SWR)
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 3: Unaligned Access Sequence...", UVM_LOW)
        unaligned_seq = DataMemoryUnalignedSequence::type_id::create("unaligned_seq");
        unaligned_seq.start(env.cpu_agt.sqr);
        #500;

        //---------------------------------------------------------------------
        // Phase 4: Atomic operations (LL/SC)
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 4: Atomic LL/SC Sequence...", UVM_LOW)
        atomic_seq = DataMemoryAtomicSequence::type_id::create("atomic_seq");
        atomic_seq.start(env.cpu_agt.sqr);
        #500;

        //---------------------------------------------------------------------
        // Phase 5: Alignment fault injection
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 5: Alignment Fault Sequence...", UVM_LOW)
        fault_seq = DataMemoryAlignFaultSequence::type_id::create("fault_seq");
        fault_seq.start(env.cpu_agt.sqr);
        #500;

        //---------------------------------------------------------------------
        // Phase 6: Random stress test
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 6: Random Load/Store Stress Test...", UVM_LOW)
        random_seq = DataMemoryRandomSequence::type_id::create("random_seq");
        random_seq.num_items = cfg.num_random_tests;
        random_checked = env.scb.pass_count + env.scb.fail_count;
        random_loads   = env.scb.load_count;
        random_stores  = env.scb.store_count;
        random_seq.start(env.cpu_agt.sqr);

        // Final drain time
        #2000;

        // The random phase must check something (VER-071: it once checked nothing)
        random_checked = env.scb.pass_count + env.scb.fail_count - random_checked;
        random_loads   = env.scb.load_count  - random_loads;
        random_stores  = env.scb.store_count - random_stores;
        `uvm_info(get_name(), $sformatf("Random phase checked %0d requests (%0d loads, %0d stores)",
            random_checked, random_loads, random_stores), UVM_LOW)
        if (cfg.num_random_tests != 0 && (random_loads == 0 || random_stores == 0))
            `uvm_error(get_name(), "The random phase checked no loads or no stores")

        `uvm_info(get_name(), "data_memory Test Complete", UVM_LOW)
        phase.drop_objection(this);
    endtask : run_phase

endclass : data_memory_test
`endif // __DATAMEMORYTEST__SVH
