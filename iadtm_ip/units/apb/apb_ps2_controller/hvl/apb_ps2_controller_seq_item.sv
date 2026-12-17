// Author: Kyle D. Gilsdorf
class apb_ps2_controller_seq_item extends uvm_sequence_item;

    rand logic [7:0]  addr;
    rand logic [31:0] data;
    rand logic        write;
    rand logic [3:0]  strb;
    logic [31:0]      rdata;
    logic             err;

    `uvm_object_utils_begin(apb_ps2_controller_seq_item)
        `uvm_field_int(addr,  UVM_ALL_ON)
        `uvm_field_int(data,  UVM_ALL_ON)
        `uvm_field_int(write, UVM_ALL_ON)
        `uvm_field_int(strb,  UVM_ALL_ON)
        `uvm_field_int(rdata, UVM_ALL_ON | UVM_NOPACK)
        `uvm_field_int(err,   UVM_ALL_ON | UVM_NOPACK)
    `uvm_object_utils_end

    constraint c_addr_valid {
        addr inside {8'h00, 8'h04, 8'h08};
    }

    constraint c_write_strobe {
        strb == 4'hF;
    }

    function new(string name = "apb_ps2_controller_seq_item");
        super.new(name);
    endfunction

    function string convert2string();
        return $sformatf("addr=0x%02h data=0x%08h write=%0b strb=0x%1h rdata=0x%08h err=%0b",
                         addr, data, write, strb, rdata, err);
    endfunction

endclass : apb_ps2_controller_seq_item