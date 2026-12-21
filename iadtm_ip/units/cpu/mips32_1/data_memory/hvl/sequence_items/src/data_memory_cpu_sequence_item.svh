`ifndef __DATAMEMORYCPUSEQUENCEITEM__SVH
    `define __DATAMEMORYCPUSEQUENCEITEM__SVH
//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// Description: UVM sequence item representing a CPU-side memory request
//              to the data_memory module. Includes opcode, address, write data,
//              register data (for LWL/LWR merge), and read/write controls.
//              Also captures DUT response fields for scoreboard comparison.
//-----------------------------------------------------------------------------
class data_memory_cpu_sequence_item extends uvm_sequence_item;
    typedef data_memory_cpu_sequence_item this_type_t;
    `uvm_object_utils(data_memory_cpu_sequence_item)

    //-------------------------------------------------------------------------
    // Class Attributes — Stimulus (randomized)
    //-------------------------------------------------------------------------
    rand bit [  5:0] opcode;          // MIPS opcode (LB_OP, SW_OP, etc.)
    rand bit [ 31:0] address;         // Memory address
    rand bit [ 31:0] write_data;      // Store data (GPR[rt])
    rand bit [ 31:0] reg_data;        // Current register value (for LWL/LWR)
    rand bit         is_read;         // Load request
    rand bit         is_write;        // Store request

    //-------------------------------------------------------------------------
    // Class Attributes — Response (captured by monitor)
    //-------------------------------------------------------------------------
    bit [31:0] read_data;             // memory_read_data from DUT
    bit        stall;                 // memory_stall from DUT
    bit        align_fault;           // memory_align_fault from DUT
    bit        sc_fail;               // memory_sc_fail from DUT

    //-------------------------------------------------------------------------
    // Constraints
    //-------------------------------------------------------------------------
    // Only one of read or write should be active
    constraint c_rw_exclusive {
        !(is_read && is_write);
    }

    // Opcode must be a valid load/store instruction
    constraint c_valid_opcode {
        is_read  -> opcode inside {6'h20, 6'h24, 6'h21, 6'h25, 6'h23, 6'h30, 6'h22, 6'h26};
        is_write -> opcode inside {6'h28, 6'h29, 6'h2B, 6'h38, 6'h2A, 6'h2E};
    }

    // Address alignment based on opcode (for non-fault scenarios)
    constraint c_aligned_addr {
        // Halfword ops: addr[0] == 0
        (opcode inside {6'h21, 6'h25, 6'h29}) -> (address[0] == 1'b0);
        // Word ops: addr[1:0] == 00
        (opcode inside {6'h23, 6'h2B, 6'h30, 6'h38}) -> (address[1:0] == 2'b00);
    }

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "data_memory_cpu_sequence_item");
        super.new(name);
    endfunction : new

    // A random request that meets the constraints above, drawn with $urandom. randomize()
    // needs Verilator's SMT solver (z3 or cvc5, VERILATOR_SOLVER); without one every call
    // fails and the item stays all zeros, an idle request (VER-071). Addresses fall in a
    // 256-byte window so random loads read back what random stores wrote.
    function void draw(bit [31:0] base = 32'h0000_4000);
        localparam bit [5:0] LOADS[8]  = '{6'h20, 6'h24, 6'h21, 6'h25, 6'h23, 6'h30, 6'h22, 6'h26};
        localparam bit [5:0] STORES[6] = '{6'h28, 6'h29, 6'h2B, 6'h38, 6'h2A, 6'h2E};
        case ($urandom_range(2))
            0:       begin is_read = 1'b0; is_write = 1'b0; opcode = 6'($urandom); end
            1:       begin is_read = 1'b1; is_write = 1'b0; opcode = LOADS[$urandom_range(7)]; end
            default: begin is_read = 1'b0; is_write = 1'b1; opcode = STORES[$urandom_range(5)]; end
        endcase
        address    = base + 32'($urandom_range(255));
        if (opcode inside {6'h21, 6'h25, 6'h29})        address[0]   = 1'b0;
        if (opcode inside {6'h23, 6'h2B, 6'h30, 6'h38}) address[1:0] = 2'b00;
        write_data = $urandom;
        reg_data   = $urandom;
    endfunction : draw

    function string convert2string();
        return $sformatf("op=0x%02h addr=0x%08h wdata=0x%08h rdata=0x%08h rd=%0b wr=%0b stall=%0b fault=%0b sc_fail=%0b",
            opcode, address, write_data, read_data, is_read, is_write, stall, align_fault, sc_fail);
    endfunction : convert2string

    function void do_copy(uvm_object rhs);
        data_memory_cpu_sequence_item rhs_;
        super.do_copy(rhs);
        $cast(rhs_, rhs);
        opcode     = rhs_.opcode;
        address    = rhs_.address;
        write_data = rhs_.write_data;
        reg_data   = rhs_.reg_data;
        is_read    = rhs_.is_read;
        is_write   = rhs_.is_write;
        read_data  = rhs_.read_data;
        stall      = rhs_.stall;
        align_fault = rhs_.align_fault;
        sc_fail    = rhs_.sc_fail;
    endfunction : do_copy

    function bit do_compare(uvm_object rhs, uvm_comparer comparer);
        data_memory_cpu_sequence_item rhs_;
        bit result;
        result = super.do_compare(rhs, comparer);
        $cast(rhs_, rhs);
        result &= (opcode     == rhs_.opcode);
        result &= (address    == rhs_.address);
        result &= (write_data == rhs_.write_data);
        result &= (read_data  == rhs_.read_data);
        return result;
    endfunction : do_compare

endclass : data_memory_cpu_sequence_item
`endif // __DATAMEMORYCPUSEQUENCEITEM__SVH
