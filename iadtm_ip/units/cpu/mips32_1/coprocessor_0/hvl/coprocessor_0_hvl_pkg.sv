//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        coprocessor_0_hvl_pkg.sv
// Description: HVL package for coprocessor_0 verification.
//              Provides typedef aliases, transaction type, and stubs for a
//              future UVM agent. The RTL coprocessor_0 is currently a register-
//              file stub; the full UVM stack should be added when CP0 exception
//              semantics (Status/Cause/EPC) are implemented.
//---------------------------------------------------------------------------------------
package coprocessor_0_hvl_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    import coprocessor_0_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Integer type aliases (match conventions used across mips32_1 HVL)
    //-------------------------------------------------------------------------
    typedef byte unsigned     uint8_t;
    typedef int  unsigned     uint32_t;
    typedef int  signed       int32_t;

    //-------------------------------------------------------------------------
    // CP0 register access transaction
    //   op   : 0 = MFC0 (read from CP0), 1 = MTC0 (write to CP0)
    //   addr : CP0 register address (CP0_ADDR_W bits)
    //   data : value read or written
    //-------------------------------------------------------------------------
    class cp0_seq_item extends uvm_sequence_item;

        `uvm_object_utils_begin(cp0_seq_item)
            `uvm_field_int(op,   UVM_ALL_ON)
            `uvm_field_int(addr, UVM_ALL_ON)
            `uvm_field_int(data, UVM_ALL_ON)
        `uvm_object_utils_end

        rand logic                   op;
        rand logic [CP0_ADDR_W-1:0]  addr;
        rand logic [D-1:0]           data;

        // Constrain to valid CP0 register addresses (0-30; register 7 not used)
        constraint c_valid_addr {
            addr inside {[5'd0:5'd6], [5'd8:5'd30]};
        }

        function new(string name = "cp0_seq_item");
            super.new(name);
        endfunction : new

        virtual function string convert2string();
            return $sformatf("CP0 %s addr=%02d data=0x%08X",
                             op ? "MTC0" : "MFC0", addr, data);
        endfunction : convert2string

    endclass : cp0_seq_item

endpackage : coprocessor_0_hvl_pkg
