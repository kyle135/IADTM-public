//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_config.svh
// Description:  UVM Configuration object for coprocessor_0 testbench.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_0_CONFIG__SVH
    `define __COPROCESSOR_0_CONFIG__SVH
class coprocessor_0_config extends uvm_object;
    typedef coprocessor_0_config this_type_t;
    `uvm_object_utils(coprocessor_0_config);

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter string  DUT = "coprocessor_0";
    parameter integer D   = 32;
    // CP0 cp0_addr width — 8-bit {rd[4:0], sel[2:0]} composite per MIPS32r2.
    parameter integer O   = 8;

    //-------------------------------------------------------------------------
    // Runtime DUT mirror values
    // The predictor reads these to seed its shadow state at build time so
    // post-reset MFC0 reads of HW-tied or non-zero-reset registers can be
    // checked against the DUT. core_id reflects the DUT's CORE_ID parameter
    // (drives EBase[CPUNum]); tlb_n reflects the DUT's N (drives Random reset).
    //-------------------------------------------------------------------------
    int unsigned core_id = 0;
    int unsigned tlb_n   = 16;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_0_config");
        super.new(name);
    endfunction : new

endclass : coprocessor_0_config
`endif // __COPROCESSOR_0_CONFIG__SVH
