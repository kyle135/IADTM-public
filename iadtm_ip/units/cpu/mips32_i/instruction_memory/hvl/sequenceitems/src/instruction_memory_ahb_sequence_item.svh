`ifndef __INSTRUCTION_MEMORYAHBSEQUENCEITEM__SVH
    `define __INSTRUCTION_MEMORYAHBSEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM sequence item representing an AHB-Lite bus transaction
//              observed on the instruction memory bus. Used by the AHB
//              monitor and scoreboard for protocol verification.
//-----------------------------------------------------------------------------
class instruction_memory_ahb_sequence_item extends uvm_sequence_item;
    typedef instruction_memory_ahb_sequence_item this_type_t;
    `uvm_object_utils(instruction_memory_ahb_sequence_item)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    bit             hsel;
    bit             hwrite;
    bit [  1:0]     htrans;
    bit [  2:0]     hsize;
    bit [  3:0]     hprot;
    bit [ 31:0]     haddr;
    bit [ 31:0]     hrdata;
    rand int unsigned wait_cycles;     // Number of HREADY wait states inserted

    //-------------------------------------------------------------------------
    // Constraints
    //-------------------------------------------------------------------------
    constraint c_wait_range {
        wait_cycles inside {[0:5]};
    }

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "instruction_memory_ahb_sequence_item");
        super.new(name);
    endfunction : new

    function string convert2string();
        return $sformatf("hsel=%0b hwrite=%0b htrans=0x%01h hsize=%0d haddr=0x%08h hrdata=0x%08h wait=%0d",
            hsel, hwrite, htrans, hsize, haddr, hrdata, wait_cycles);
    endfunction : convert2string

    function void do_copy(uvm_object rhs);
        instruction_memory_ahb_sequence_item rhs_;
        super.do_copy(rhs);
        $cast(rhs_, rhs);
        hsel        = rhs_.hsel;
        hwrite      = rhs_.hwrite;
        htrans      = rhs_.htrans;
        hsize       = rhs_.hsize;
        hprot       = rhs_.hprot;
        haddr       = rhs_.haddr;
        hrdata      = rhs_.hrdata;
        wait_cycles = rhs_.wait_cycles;
    endfunction : do_copy

    function bit do_compare(uvm_object rhs, uvm_comparer comparer);
        instruction_memory_ahb_sequence_item rhs_;
        bit result;
        result = super.do_compare(rhs, comparer);
        $cast(rhs_, rhs);
        result &= (hsel   == rhs_.hsel);
        result &= (haddr  == rhs_.haddr);
        result &= (hrdata == rhs_.hrdata);
        return result;
    endfunction : do_compare

endclass : instruction_memory_ahb_sequence_item
`endif // __INSTRUCTION_MEMORYAHBSEQUENCEITEM__SVH
