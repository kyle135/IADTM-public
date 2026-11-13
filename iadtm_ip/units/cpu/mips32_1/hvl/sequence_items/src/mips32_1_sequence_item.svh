//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_sequence_item
// Description:  UVM Sequence Item for mips32_1 top-level verification.
//               Models a memory transaction: load instructions/data into the
//               driver's memory model, or trigger execution for N cycles.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCEITEM__SVH
    `define __MIPS32_1_SEQUENCEITEM__SVH

typedef enum logic [1:0] {
    MIPS_OP_LOAD_IMEM = 2'b00,   // Load instruction into driver's IMEM
    MIPS_OP_LOAD_DMEM = 2'b01,   // Load data into driver's DMEM
    MIPS_OP_RUN       = 2'b10,   // Execute for run_cycles clock cycles
    MIPS_OP_SET_IRQ   = 2'b11    // Drive top-level hardware interrupt lines
} mips_op_e;

class mips32_1_sequence_item extends uvm_sequence_item;
    typedef mips32_1_sequence_item this_type_t;

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter integer D = 32;
    parameter integer A = 32;

    //-------------------------------------------------------------------------
    // Randomizable Fields
    //-------------------------------------------------------------------------
    rand mips_op_e         op;            // Operation type
    rand logic [A-1:0]     address;       // Memory address for LOAD_IMEM/LOAD_DMEM
    rand logic [D-1:0]     data;          // Data word (instruction or memory data)
    rand int unsigned      run_cycles;    // Cycles to execute (for RUN op)
    rand logic [5:0]       hw_irq;        // Hardware interrupt lines (for SET_IRQ)

    //-------------------------------------------------------------------------
    // Captured Fields (from monitor)
    //-------------------------------------------------------------------------
    // instruction bus
    logic         i_HSEL;
    logic         i_HWRITE;
    logic [  1:0] i_HTRANS;
    logic [A-1:0] i_HADDR;
    logic [D-1:0] i_HWDATA;
    logic [D-1:0] i_HRDATA;
    // Data bus
    logic         d_HSEL;
    logic         d_HWRITE;
    logic [  1:0] d_HTRANS;
    logic [A-1:0] d_HADDR;
    logic [D-1:0] d_HWDATA;
    logic [D-1:0] d_HRDATA;
    // Architectural GPR writeback
    logic [  4:0] wb_c_adr;
    logic [D-1:0] wb_c_dat;
    logic         wb_c_val;
    logic [31:0]  wb_retire_id;
    logic         wb_retire_valid;

    // Exception entry and ERET (monitor exc_ap only)
    logic         exc_valid;
    logic         exc_eret;
    logic [  4:0] exc_code;
    logic [A-1:0] exc_epc;
    logic         exc_bd;
    logic         exc_bad_vaddr_we;
    logic [A-1:0] exc_bad_vaddr;

    `uvm_object_utils_begin(mips32_1_sequence_item)
        `uvm_field_enum(mips_op_e, op,    UVM_ALL_ON)
        `uvm_field_int(address,           UVM_ALL_ON)
        `uvm_field_int(data,              UVM_ALL_ON)
        `uvm_field_int(run_cycles,        UVM_ALL_ON)
        `uvm_field_int(hw_irq,            UVM_ALL_ON)
        `uvm_field_int(i_HSEL,            UVM_ALL_ON)
        `uvm_field_int(i_HWRITE,          UVM_ALL_ON)
        `uvm_field_int(i_HTRANS,          UVM_ALL_ON)
        `uvm_field_int(i_HADDR,           UVM_ALL_ON)
        `uvm_field_int(i_HWDATA,          UVM_ALL_ON)
        `uvm_field_int(i_HRDATA,          UVM_ALL_ON)
        `uvm_field_int(d_HSEL,            UVM_ALL_ON)
        `uvm_field_int(d_HWRITE,          UVM_ALL_ON)
        `uvm_field_int(d_HTRANS,          UVM_ALL_ON)
        `uvm_field_int(d_HADDR,           UVM_ALL_ON)
        `uvm_field_int(d_HWDATA,          UVM_ALL_ON)
        `uvm_field_int(d_HRDATA,          UVM_ALL_ON)
        `uvm_field_int(wb_c_adr,          UVM_ALL_ON)
        `uvm_field_int(wb_c_dat,          UVM_ALL_ON)
        `uvm_field_int(wb_c_val,          UVM_ALL_ON)
        `uvm_field_int(wb_retire_id,      UVM_ALL_ON)
        `uvm_field_int(wb_retire_valid,   UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constraints
    //-------------------------------------------------------------------------
    constraint c_run_cycles {
        op == MIPS_OP_RUN -> run_cycles inside {[1:10000]};
    }

    constraint c_address_alignment {
        address[1:0] == 2'b00; // Word-aligned
    }

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_sequence_item");
        super.new(name);
    endfunction : new

    virtual function void do_copy(uvm_object rhs);
    mips32_1_sequence_item item;
    begin
        if (!$cast(item, rhs))
            `uvm_fatal(get_type_name(), "Illegal rhs argument")
        super.do_copy(rhs);
        this.op         = item.op;
        this.address    = item.address;
        this.data       = item.data;
        this.run_cycles = item.run_cycles;
        this.hw_irq     = item.hw_irq;
        this.i_HSEL     = item.i_HSEL;
        this.i_HWRITE   = item.i_HWRITE;
        this.i_HTRANS   = item.i_HTRANS;
        this.i_HADDR    = item.i_HADDR;
        this.i_HWDATA   = item.i_HWDATA;
        this.i_HRDATA   = item.i_HRDATA;
        this.d_HSEL     = item.d_HSEL;
        this.d_HWRITE   = item.d_HWRITE;
        this.d_HTRANS   = item.d_HTRANS;
        this.d_HADDR    = item.d_HADDR;
        this.d_HWDATA   = item.d_HWDATA;
        this.d_HRDATA   = item.d_HRDATA;
        this.wb_c_adr   = item.wb_c_adr;
        this.wb_c_dat   = item.wb_c_dat;
        this.wb_c_val   = item.wb_c_val;
        this.wb_retire_id    = item.wb_retire_id;
        this.wb_retire_valid = item.wb_retire_valid;
    end
    endfunction : do_copy

    virtual function string convert2string();
    string s;
    begin
        s = super.convert2string();
        case (op)
            MIPS_OP_LOAD_IMEM: s = {s, $sformatf("\nLOAD_IMEM: addr=%08X data=%08X", address, data)};
            MIPS_OP_LOAD_DMEM: s = {s, $sformatf("\nLOAD_DMEM: addr=%08X data=%08X", address, data)};
            MIPS_OP_RUN:       s = {s, $sformatf("\nRUN: cycles=%0d", run_cycles)};
            MIPS_OP_SET_IRQ:   s = {s, $sformatf("\nSET_IRQ: hw_irq=%02b", hw_irq)};
        endcase

        // Include captured architectural/bus observations for scoreboard debug.
        s = {s, $sformatf(
            "\nCAPTURE: i_hsel=%0b i_htrans=%02b i_haddr=%08X i_hrdata=%08X wb_val=%0b wb_adr=%0d wb_dat=%08X wb_id=%0d wb_id_v=%0b d_hsel=%0b d_htrans=%02b d_haddr=%08X d_hrdata=%08X",
            i_HSEL, i_HTRANS, i_HADDR, i_HRDATA,
            wb_c_val, wb_c_adr, wb_c_dat, wb_retire_id, wb_retire_valid,
            d_HSEL, d_HTRANS, d_HADDR, d_HRDATA)};

        return s;
    end
    endfunction : convert2string

    virtual function void do_print(uvm_printer printer);
        printer.m_string = this.convert2string();
    endfunction : do_print

endclass : mips32_1_sequence_item
`endif // __MIPS32_1_SEQUENCEITEM__SVH
