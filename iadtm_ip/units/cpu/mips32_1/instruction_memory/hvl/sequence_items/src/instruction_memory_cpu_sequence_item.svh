`ifndef __INSTRUCTION_MEMORYCPUSEQUENCEITEM__SVH
    `define __INSTRUCTION_MEMORYCPUSEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM sequence item representing a CPU-side instruction fetch
//              request to the instruction_memory module. Includes program
//              counter, stall, and flush controls.
//              Also captures DUT response fields for scoreboard comparison.
//-----------------------------------------------------------------------------
class instruction_memory_cpu_sequence_item extends uvm_sequence_item;
    typedef instruction_memory_cpu_sequence_item this_type_t;
    `uvm_object_utils(instruction_memory_cpu_sequence_item)

    //-------------------------------------------------------------------------
    // Class Attributes — Stimulus (randomized)
    //-------------------------------------------------------------------------
    rand bit [31:0]  program_counter;     // instruction address
    rand bit         stall;               // Pipeline stall
    rand bit         flush;               // Pipeline flush

    //-------------------------------------------------------------------------
    // Class Attributes — Response (captured by monitor)
    //-------------------------------------------------------------------------
    bit [31:0]       instruction;         // Fetched instruction from DUT
    bit              instruction_valid;   // instructionValid from DUT
    // Monitor only: the outputs one cycle earlier, before the edge these inputs met
    bit [31:0]       prev_instruction;
    bit              prev_instruction_valid;

    //-------------------------------------------------------------------------
    // Constraints
    //-------------------------------------------------------------------------
    // PC must be word-aligned (DUT forces this, but keep stimulus clean)
    constraint c_word_aligned {
        program_counter[1:0] == 2'b00;
    }

    // Stall and flush should not both be active simultaneously
    // (flush takes priority in DUT, but sequences should test them separately)
    constraint c_stall_flush_exclusive {
        !(stall && flush);
    }

    // By default, do a normal fetch (no stall, no flush)
    constraint c_normal_fetch {
        stall dist {1'b0 := 80, 1'b1 := 20};
        flush dist {1'b0 := 90, 1'b1 := 10};
    }

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "instruction_memory_cpu_sequence_item");
        super.new(name);
    endfunction : new

    function string convert2string();
        return $sformatf("PC=0x%08h stall=%0b flush=%0b instr=0x%08h valid=%0b",
            program_counter, stall, flush, instruction, instruction_valid);
    endfunction : convert2string

    function void do_copy(uvm_object rhs);
        instruction_memory_cpu_sequence_item rhs_;
        super.do_copy(rhs);
        $cast(rhs_, rhs);
        program_counter   = rhs_.program_counter;
        stall             = rhs_.stall;
        flush             = rhs_.flush;
        instruction       = rhs_.instruction;
        instruction_valid = rhs_.instruction_valid;
    endfunction : do_copy

    function bit do_compare(uvm_object rhs, uvm_comparer comparer);
        instruction_memory_cpu_sequence_item rhs_;
        bit result;
        result = super.do_compare(rhs, comparer);
        $cast(rhs_, rhs);
        result &= (program_counter   == rhs_.program_counter);
        result &= (stall             == rhs_.stall);
        result &= (flush             == rhs_.flush);
        result &= (instruction       == rhs_.instruction);
        result &= (instruction_valid == rhs_.instruction_valid);
        return result;
    endfunction : do_compare

endclass : instruction_memory_cpu_sequence_item
`endif // __INSTRUCTION_MEMORYCPUSEQUENCEITEM__SVH
