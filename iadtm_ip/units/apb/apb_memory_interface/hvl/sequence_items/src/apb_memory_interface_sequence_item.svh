//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  apb_memory_interface_sequence_item
// Description:  UVM Sequence Item for apb_memory_interface verification.
//               Represents a single APB read or write transaction.
//-----------------------------------------------------------------------------
`ifndef __APBMEMORYINTERFACE_SEQUENCEITEM__SVH
    `define __APBMEMORYINTERFACE_SEQUENCEITEM__SVH
class apb_memory_interface_sequence_item extends uvm_sequence_item;
    typedef apb_memory_interface_sequence_item this_type_t;

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter integer D = 32;
    parameter integer A = 10;
    parameter integer B = D / 8;
    parameter integer N = 1024;

    //-------------------------------------------------------------------------
    // Rand Input Fields (stimulus)
    //-------------------------------------------------------------------------
    rand logic [A-1:0] addr;            // APB Address
    rand logic         write;           // 1 = write, 0 = read
    rand logic [D-1:0] wdata;           // Write Data
    rand logic [B-1:0] strb;            // Write Byte Strobes

    //-------------------------------------------------------------------------
    // Output Fields (captured from DUT response)
    //-------------------------------------------------------------------------
    logic [D-1:0] rdata;                // Read Data
    logic         slverr;               // Slave Error Response

    `uvm_object_utils_begin(apb_memory_interface_sequence_item)
        `uvm_field_int(addr,   UVM_ALL_ON)
        `uvm_field_int(write,  UVM_ALL_ON)
        `uvm_field_int(wdata,  UVM_ALL_ON)
        `uvm_field_int(strb,   UVM_ALL_ON)
        `uvm_field_int(rdata,  UVM_ALL_ON)
        `uvm_field_int(slverr, UVM_ALL_ON)
    `uvm_object_utils_end

    //-------------------------------------------------------------------------
    // Constraints
    //-------------------------------------------------------------------------
    constraint c_valid_addr {
        addr inside {[0:N-1]};
    }

    constraint c_strb_on_read {
        !write -> strb == {B{1'b0}};
    }

    constraint c_default_all_strb {
        soft strb == {B{1'b1}};
    }

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "apb_memory_interface_sequence_item");
        super.new(name);
    endfunction : new

    //-------------------------------------------------------------------------
    // UVM Utility Functions
    //-------------------------------------------------------------------------
    virtual function void do_copy(uvm_object rhs);
    apb_memory_interface_sequence_item item;
    begin
        if (!$cast(item, rhs))
            `uvm_fatal(get_type_name(), "Illegal rhs argument")
        super.do_copy(rhs);
        this.addr   = item.addr;
        this.write  = item.write;
        this.wdata  = item.wdata;
        this.strb   = item.strb;
        this.rdata  = item.rdata;
        this.slverr = item.slverr;
    end
    endfunction : do_copy

    virtual function bit do_compare;
    input uvm_object   rhs;
    input uvm_comparer comparer;
    apb_memory_interface_sequence_item item;
    begin
        do_compare = super.do_compare(rhs, comparer);
        if (!$cast(item, rhs)) begin
            `uvm_fatal("COMPARE", "$cast failed...")
            return 1'b0;
        end else begin
            do_compare &= comparer.compare_field_int("rdata",  this.rdata,  item.rdata,  D);
            do_compare &= comparer.compare_field_int("slverr", this.slverr, item.slverr, 1);
        end
    end
    endfunction : do_compare

    virtual function string convert2string();
    string returnString;
    begin
        returnString = super.convert2string();
        returnString = {returnString, $sformatf("\n")};
        returnString = {returnString, $sformatf("%s\n", get_full_name())};
        returnString = {returnString, $sformatf(".--------------------------------------------------.\n")};
        returnString = {returnString, $sformatf("|        apb_memory_interface Transaction            |\n")};
        returnString = {returnString, $sformatf(":--------------------------------------------------:\n")};
        returnString = {returnString, $sformatf("| Address           | %03Xh                        |\n", this.addr)};
        returnString = {returnString, $sformatf("| Direction         | %s                     |\n", this.write ? "WRITE" : "READ ")};
        returnString = {returnString, $sformatf("| Write Data        | %08Xh                     |\n", this.wdata)};
        returnString = {returnString, $sformatf("| Write Strobes     | %01Xh                          |\n", this.strb)};
        returnString = {returnString, $sformatf(":--------------------------------------------------:\n")};
        returnString = {returnString, $sformatf("|           Output            |       Value         |\n")};
        returnString = {returnString, $sformatf(":-----------------------------+---------------------:\n")};
        returnString = {returnString, $sformatf("| Read Data                   | %08Xh           |\n", this.rdata)};
        returnString = {returnString, $sformatf("| Slave Error                 | %01b                 |\n", this.slverr)};
        returnString = {returnString, $sformatf("'-----------------------------'---------------------'\n")};
        return returnString;
    end
    endfunction : convert2string

    virtual function void do_pack(uvm_packer packer);
    begin
        super.do_pack(packer);
        packer.pack_field_int(addr,   A);
        packer.pack_field_int(write,  1);
        packer.pack_field_int(wdata,  D);
        packer.pack_field_int(strb,   B);
        packer.pack_field_int(rdata,  D);
        packer.pack_field_int(slverr, 1);
    end
    endfunction : do_pack

    virtual function void do_unpack(uvm_packer packer);
    begin
        addr   = packer.unpack_field_int(A);
        write  = packer.unpack_field_int(1);
        wdata  = packer.unpack_field_int(D);
        strb   = packer.unpack_field_int(B);
        rdata  = packer.unpack_field_int(D);
        slverr = packer.unpack_field_int(1);
    end
    endfunction : do_unpack

    virtual function void do_record(uvm_recorder recorder);
        super.do_record(recorder);
        `uvm_record_int("addr",   addr,   A, UVM_HEX)
        `uvm_record_int("write",  write,  1, UVM_NORADIX)
        `uvm_record_int("wdata",  wdata,  D, UVM_HEX)
        `uvm_record_int("strb",   strb,   B, UVM_HEX)
        `uvm_record_int("rdata",  rdata,  D, UVM_HEX)
        `uvm_record_int("slverr", slverr, 1, UVM_NORADIX)
    endfunction : do_record

    virtual function void do_print(uvm_printer printer);
        printer.m_string = this.convert2string();
    endfunction : do_print

endclass : apb_memory_interface_sequence_item
`endif // __APBMEMORYINTERFACE_SEQUENCEITEM__SVH
