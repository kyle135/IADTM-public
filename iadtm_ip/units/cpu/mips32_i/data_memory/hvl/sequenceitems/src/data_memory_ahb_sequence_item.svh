`ifndef __DATAMEMORYAHBSEQUENCEITEM__SVH
    `define __DATAMEMORYAHBSEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM sequence item representing an AHB-Lite slave response.
//              The AHB agent acts as a memory slave, so this item carries
//              the observed bus transaction and the slave's response data.
//-----------------------------------------------------------------------------
class data_memory_ahb_sequence_item extends uvm_sequence_item;
    typedef data_memory_ahb_sequence_item this_type_t;
    `uvm_object_utils(data_memory_ahb_sequence_item)

    //-------------------------------------------------------------------------
    // Class Attributes — Observed AHB signals (from DUT master outputs)
    //-------------------------------------------------------------------------
    bit             hsel;
    bit             hwrite;
    bit [  1:0]     htrans;
    bit [  2:0]     hsize;
    bit [  3:0]     hprot;
    bit [ 31:0]     haddr;
    bit [ 31:0]     hwdata;

    //-------------------------------------------------------------------------
    // Class Attributes — Slave response (driven by AHB driver)
    //-------------------------------------------------------------------------
    rand bit [31:0] hrdata;            // Read data from slave memory
    rand int unsigned wait_cycles;     // Number of wait states before HREADY

    //-------------------------------------------------------------------------
    // Constraints
    //-------------------------------------------------------------------------
    constraint c_wait_cycles {
        wait_cycles inside {[0:3]};
    }

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "data_memory_ahb_sequence_item");
        super.new(name);
    endfunction : new

    function string convert2string();
        return $sformatf("hsel=%0b hwrite=%0b htrans=0x%01h hsize=0x%01h haddr=0x%08h hwdata=0x%08h hrdata=0x%08h wait=%0d",
            hsel, hwrite, htrans, hsize, hprot, haddr, hwdata, hrdata, wait_cycles);
    endfunction : convert2string

endclass : data_memory_ahb_sequence_item
`endif // __DATAMEMORYAHBSEQUENCEITEM__SVH
