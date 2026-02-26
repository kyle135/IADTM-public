`ifndef __INSTRUCTIONMEMORYTEST__SVH
    `define __INSTRUCTIONMEMORYTEST__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM test for the InstructionMemory module. Runs directed and
//              random sequences in five phases to exercise all DUT features:
//              1. Directed sequential instruction fetch with known patterns
//              2. Pipeline stall — instruction hold register verification
//              3. Pipeline flush — in-flight fetch suppression
//              4. AHB wait states — HREADY deassertion handling
//              5. Fully random PC/stall/flush stress test
//-----------------------------------------------------------------------------
class InstructionMemoryTest extends uvm_test;
    typedef InstructionMemoryTest this_type_t;
    `uvm_component_utils(InstructionMemoryTest)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    InstructionMemoryConfig      cfg;
    InstructionMemoryEnvironment env;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);

        // Create and configure
        cfg = InstructionMemoryConfig::type_id::create("cfg");
        cfg.DUT                 = "InstructionMemory";
        cfg.A                   = 32;
        cfg.D                   = 32;
        cfg.num_directed_tests  = 50;
        cfg.num_random_tests    = 200;
        cfg.num_stress_tests    = 100;
        cfg.max_ahb_wait_cycles = 3;

        // Publish configuration
        uvm_config_db#(InstructionMemoryConfig)::set(this, "*", "InstructionMemoryConfig", cfg);

        // Create environment
        env = InstructionMemoryEnvironment::type_id::create("env", this);
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        InstructionMemoryDirectedSequence   directed_seq;
        InstructionMemoryStallSequence      stall_seq;
        InstructionMemoryFlushSequence      flush_seq;
        InstructionMemoryWaitStateSequence  wait_seq;
        InstructionMemoryRandomSequence     random_seq;

        phase.raise_objection(this);
        `uvm_info(get_name(), "Starting InstructionMemory Test", UVM_LOW)

        //---------------------------------------------------------------------
        // Pre-load instruction memory in the AHB slave driver
        //---------------------------------------------------------------------
        populate_instruction_memory();

        // Wait for reset to deassert
        #200;

        //---------------------------------------------------------------------
        // Phase 1: Directed sequential fetch
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 1: Directed Sequential Fetch Sequence...", UVM_LOW)
        directed_seq = InstructionMemoryDirectedSequence::type_id::create("directed_seq");
        directed_seq.start(env.cpu_agt.sqr);
        #500;

        //---------------------------------------------------------------------
        // Phase 2: Pipeline stall — instruction hold
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 2: Stall / Instruction Hold Sequence...", UVM_LOW)
        stall_seq = InstructionMemoryStallSequence::type_id::create("stall_seq");
        stall_seq.start(env.cpu_agt.sqr);
        #500;

        //---------------------------------------------------------------------
        // Phase 3: Pipeline flush — in-flight suppression
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 3: Flush Suppression Sequence...", UVM_LOW)
        flush_seq = InstructionMemoryFlushSequence::type_id::create("flush_seq");
        flush_seq.start(env.cpu_agt.sqr);
        #500;

        //---------------------------------------------------------------------
        // Phase 4: AHB wait states
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 4: AHB Wait State Sequence...", UVM_LOW)
        wait_seq = InstructionMemoryWaitStateSequence::type_id::create("wait_seq");
        wait_seq.start(env.cpu_agt.sqr);
        #500;

        //---------------------------------------------------------------------
        // Phase 5: Random stress test
        //---------------------------------------------------------------------
        `uvm_info(get_name(), "Phase 5: Random Fetch Stress Test...", UVM_LOW)
        random_seq = InstructionMemoryRandomSequence::type_id::create("random_seq");
        random_seq.num_items = cfg.num_random_tests;
        random_seq.start(env.cpu_agt.sqr);

        // Final drain time
        #2000;

        `uvm_info(get_name(), "InstructionMemory Test Complete", UVM_LOW)
        phase.drop_objection(this);
    endtask : run_phase

    //-------------------------------------------------------------------------
    // Populate AHB slave instruction memory with known instruction patterns
    //-------------------------------------------------------------------------
    function void populate_instruction_memory();
        // Fill sequential addresses with recognizable instruction patterns
        // Pattern: addr XOR 32'hA5A5_A5A5 — deterministic and unique per address
        for (int i = 0; i < 256; i++) begin
            automatic bit [31:0] addr  = i * 4;
            automatic bit [31:0] instr = addr ^ 32'hA5A5_A5A5;
            env.ahb_agt.drv.load_instruction(addr, instr);
        end

        // Fill addresses used by directed sequences
        for (int i = 0; i < 64; i++) begin
            automatic bit [31:0] addr  = 32'h0000_1000 + (i * 4);
            automatic bit [31:0] instr = addr ^ 32'hDEAD_BEEF;
            env.ahb_agt.drv.load_instruction(addr, instr);
        end

        // Fill addresses used by stall/flush sequences
        for (int i = 0; i < 64; i++) begin
            automatic bit [31:0] addr  = 32'h0000_3000 + (i * 4);
            automatic bit [31:0] instr = addr ^ 32'hCAFE_BABE;
            env.ahb_agt.drv.load_instruction(addr, instr);
        end
        for (int i = 0; i < 64; i++) begin
            automatic bit [31:0] addr  = 32'h0000_4000 + (i * 4);
            automatic bit [31:0] instr = addr ^ 32'h1234_5678;
            env.ahb_agt.drv.load_instruction(addr, instr);
        end

        // Fill addresses used by wait state sequences
        for (int i = 0; i < 128; i++) begin
            automatic bit [31:0] addr  = 32'h0000_5000 + (i * 4);
            automatic bit [31:0] instr = addr ^ 32'h5555_AAAA;
            env.ahb_agt.drv.load_instruction(addr, instr);
        end

        // Special addresses
        env.ahb_agt.drv.load_instruction(32'h8000_0000, 32'h0800_0001);  // j 0x00000004
        env.ahb_agt.drv.load_instruction(32'hBFC0_0000, 32'h3C08_0000);  // lui $t0, 0
        env.ahb_agt.drv.load_instruction(32'hFFFF_FFFC, 32'h0000_000D);  // break
        env.ahb_agt.drv.load_instruction(32'h0000_0100, 32'h0100_0100);
        env.ahb_agt.drv.load_instruction(32'h0000_2000, 32'h2000_2000);
        env.ahb_agt.drv.load_instruction(32'h1000_0000, 32'h1000_1000);
        env.ahb_agt.drv.load_instruction(32'h0000_0200, 32'h0200_0200);

        `uvm_info("InstructionMemoryTest", "Instruction memory pre-populated", UVM_LOW)
    endfunction : populate_instruction_memory

endclass : InstructionMemoryTest
`endif // __INSTRUCTIONMEMORYTEST__SVH
