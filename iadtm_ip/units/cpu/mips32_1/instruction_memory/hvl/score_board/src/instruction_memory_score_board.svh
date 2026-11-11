`ifndef __INSTRUCTION_MEMORYSCOREBOARD__SVH
    `define __INSTRUCTION_MEMORYSCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM scoreboard for the instruction_memory module. Contains a
//              reference instruction memory model that tracks instruction
//              fetches from the AHB slave driver. Verifies:
//                - Correct instruction returned for each PC address
//                - instructionValid properly qualified by stall/flush
//                - Flush suppression of in-flight fetches
//                - instruction hold during pipeline stalls
//                - AHB protocol compliance (HSEL, HTRANS, HWRITE=0)
//              Includes functional coverage for fetch scenarios, stall/flush,
//              address patterns, and AHB wait states.
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_cpu)
`uvm_analysis_imp_decl(_ahb)
class instruction_memory_score_board extends uvm_scoreboard;
    typedef instruction_memory_score_board this_type_t;
    `uvm_component_utils(instruction_memory_score_board)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    instruction_memory_config cfg;
    uvm_analysis_imp_cpu #(instruction_memory_cpu_sequence_item,  instruction_memory_score_board) cpu_imp;
    uvm_analysis_imp_ahb #(instruction_memory_ahb_sequence_item,  instruction_memory_score_board) ahb_imp;

    // Reference instruction memory (mirrors AHB slave)
    // Word-addressable: key = addr[31:2]
    bit [31:0] ref_instr_mem [bit [29:0]];

    // Track last AHB transaction for cross-reference
    bit [31:0] last_ahb_addr;
    bit [31:0] last_ahb_data;
    bit        last_ahb_valid;

    // Counters
    int unsigned pass_count;
    int unsigned fail_count;
    int unsigned fetch_count;
    int unsigned flush_count;
    int unsigned stall_hold_count;

    // Coverage sampling variables
    bit          cov_instr_valid;
    bit          cov_stall;
    bit          cov_flush;
    bit [  1:0]  cov_addr_low;      // PC[3:2] — word offset within cache line
    int unsigned cov_ahb_wait;
    bit          cov_flush_during_fetch;

    // Functional Coverage
    covergroup instruction_memory_coverage;
        // instruction valid vs invalid
        cp_instr_valid: coverpoint cov_instr_valid {
            bins valid   = {1'b1};
            bins invalid = {1'b0};
        }
        // Stall active
        cp_stall: coverpoint cov_stall {
            bins no_stall = {1'b0};
            bins stall    = {1'b1};
        }
        // Flush active
        cp_flush: coverpoint cov_flush {
            bins no_flush = {1'b0};
            bins flush    = {1'b1};
        }
        // Word offset in PC (address diversity)
        cp_addr_offset: coverpoint cov_addr_low {
            bins off_0 = {2'b00};
            bins off_1 = {2'b01};
            bins off_2 = {2'b10};
            bins off_3 = {2'b11};
        }
        // AHB wait states
        cp_ahb_wait: coverpoint cov_ahb_wait {
            bins zero     = {0};
            bins one      = {1};
            bins two      = {2};
            bins three    = {3};
            bins more     = {[4:$]};
        }
        // Cross: stall x valid
        cx_stall_valid: cross cp_stall, cp_instr_valid;
        // Cross: flush x valid
        cx_flush_valid: cross cp_flush, cp_instr_valid;
    endgroup : instruction_memory_coverage

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        instruction_memory_coverage = new();
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        cpu_imp = new("cpu_imp", this);
        ahb_imp = new("ahb_imp", this);
        if (!uvm_config_db#(instruction_memory_config)::get(this, "", "instruction_memory_config", cfg))
            `uvm_fatal(get_name(), "Failed to get instruction_memory_config from config_db")
        pass_count       = 0;
        fail_count       = 0;
        fetch_count      = 0;
        flush_count      = 0;
        stall_hold_count = 0;
        last_ahb_valid   = 1'b0;
    endfunction : build_phase

    //-------------------------------------------------------------------------
    // Reference Memory Helpers
    //-------------------------------------------------------------------------
    function void ref_store_instruction(bit [31:0] addr, bit [31:0] instr);
        bit [29:0] word_addr = addr[31:2];
        ref_instr_mem[word_addr] = instr;
    endfunction : ref_store_instruction

    function bit [31:0] ref_read_instruction(bit [31:0] addr);
        bit [29:0] word_addr = addr[31:2];
        if (ref_instr_mem.exists(word_addr))
            return ref_instr_mem[word_addr];
        else
            return 32'h0000_0000;  // NOP for unmapped
    endfunction : ref_read_instruction

    //-------------------------------------------------------------------------
    // CPU-side analysis port write — verify fetched instructions
    //-------------------------------------------------------------------------
    function void write_cpu(instruction_memory_cpu_sequence_item item);
        bit [31:0] exp_instr;

        // Sample coverage
        cov_instr_valid = item.instruction_valid;
        cov_stall       = item.stall;
        cov_flush       = item.flush;
        cov_addr_low    = item.program_counter[3:2];

        // Each item holds one cycle's inputs and the outputs the next edge registered.
        // A flush clears the output at that edge.
        if (item.flush) begin
            flush_count++;
            if (item.instruction_valid) begin
                `uvm_error(get_name(), $sformatf(
                    "FAIL FLUSH: PC=0x%08h instructionValid should be 0 after a flush but got 1",
                    item.program_counter))
                fail_count++;
            end else begin
                `uvm_info(get_name(), $sformatf(
                    "PASS FLUSH: PC=0x%08h correctly invalidated",
                    item.program_counter), UVM_HIGH)
                pass_count++;
            end
            instruction_memory_coverage.sample();
            return;
        end

        // A stall holds the output: the same instruction and valid bit as before the edge
        if (item.stall) begin
            stall_hold_count++;
            if (item.instruction !== item.prev_instruction ||
                item.instruction_valid !== item.prev_instruction_valid) begin
                `uvm_error(get_name(), $sformatf(
                    "FAIL STALL: PC=0x%08h output changed during a stall: %08h/%0b to %08h/%0b",
                    item.program_counter, item.prev_instruction, item.prev_instruction_valid,
                    item.instruction, item.instruction_valid))
                fail_count++;
            end else
                pass_count++;
            instruction_memory_coverage.sample();
            return;
        end

        // Otherwise a valid instruction is the word at the program counter of that cycle
        if (item.instruction_valid) begin
            fetch_count++;

            // Look up expected instruction from reference memory
            exp_instr = ref_read_instruction(item.program_counter);

            if (item.instruction !== exp_instr) begin
                `uvm_error(get_name(), $sformatf(
                    "FAIL FETCH: PC=0x%08h got=0x%08h exp=0x%08h",
                    item.program_counter, item.instruction, exp_instr))
                fail_count++;
            end else begin
                `uvm_info(get_name(), $sformatf(
                    "PASS FETCH: PC=0x%08h instr=0x%08h",
                    item.program_counter, item.instruction), UVM_HIGH)
                pass_count++;
            end
        end

        instruction_memory_coverage.sample();
    endfunction : write_cpu

    //-------------------------------------------------------------------------
    // AHB-side analysis port write — track instruction memory contents
    // and verify AHB protocol compliance
    //-------------------------------------------------------------------------
    function void write_ahb(instruction_memory_ahb_sequence_item item);
        cov_ahb_wait = item.wait_cycles;

        // Store the instruction in our reference memory
        ref_store_instruction(item.haddr, item.hrdata);

        // Track last AHB transaction
        last_ahb_addr  = item.haddr;
        last_ahb_data  = item.hrdata;
        last_ahb_valid = 1'b1;

        // Protocol check: HSEL should be asserted
        if (!item.hsel) begin
            `uvm_error(get_name(), "AHB TXN received but HSEL was not asserted")
            fail_count++;
        end

        // Protocol check: HTRANS should be an active transfer (NONSEQ/SEQ)
        if (item.htrans[1] != 1'b1) begin
            `uvm_error(get_name(), $sformatf(
                "AHB TXN HTRANS=0x%01h (expected active transfer: NONSEQ/SEQ)", item.htrans))
            fail_count++;
        end

        // Protocol check: HWRITE must be 0 (instruction fetch is read-only)
        if (item.hwrite) begin
            `uvm_error(get_name(), "AHB TXN HWRITE=1 (instruction memory is read-only!)")
            fail_count++;
        end

        // Protocol check: HSIZE should be word (3'b010)
        if (item.hsize != 3'b010) begin
            `uvm_error(get_name(), $sformatf(
                "AHB TXN HSIZE=%0d (expected word=2)", item.hsize))
            fail_count++;
        end

        // Protocol check: HADDR must be word-aligned
        if (|item.haddr[1:0]) begin
            `uvm_error(get_name(), $sformatf(
                "AHB TXN HADDR=0x%08h is not word-aligned", item.haddr))
            fail_count++;
        end

        `uvm_info(get_name(), $sformatf(
            "AHB TXN: addr=0x%08h instr=0x%08h hwrite=%0b size=%0d wait=%0d",
            item.haddr, item.hrdata, item.hwrite, item.hsize, item.wait_cycles), UVM_HIGH)
    endfunction : write_ahb

    //-------------------------------------------------------------------------
    // Report Phase — Final Summary
    //-------------------------------------------------------------------------
    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info(get_name(), "============================================================", UVM_LOW)
        `uvm_info(get_name(), "    instruction_memory SCOREBOARD SUMMARY                    ", UVM_LOW)
        `uvm_info(get_name(), "============================================================", UVM_LOW)
        `uvm_info(get_name(), $sformatf("  Total Fetches:        %0d", fetch_count),         UVM_LOW)
        `uvm_info(get_name(), $sformatf("  Flush Events:         %0d", flush_count),         UVM_LOW)
        `uvm_info(get_name(), $sformatf("  Stall Holds:          %0d", stall_hold_count),    UVM_LOW)
        `uvm_info(get_name(), $sformatf("  PASS:                 %0d", pass_count),          UVM_LOW)
        `uvm_info(get_name(), $sformatf("  FAIL:                 %0d", fail_count),          UVM_LOW)
        `uvm_info(get_name(), $sformatf("  TOTAL CHECKED:        %0d", pass_count + fail_count), UVM_LOW)
        `uvm_info(get_name(), "============================================================", UVM_LOW)
        if (fail_count > 0)
            `uvm_error(get_name(), $sformatf("TEST FAILED with %0d errors", fail_count))
        else if (fetch_count == 0 || flush_count == 0 || stall_hold_count == 0)
            `uvm_error(get_name(), "TEST FAILED: no fetch, flush or stall was checked")
        else
            `uvm_info(get_name(), "TEST PASSED", UVM_LOW)
    endfunction : report_phase

endclass : instruction_memory_score_board
`endif // __INSTRUCTION_MEMORYSCOREBOARD__SVH
