// Author: Kyle D. Gilsdorf
class apb_ps2_controller_smoke_seq extends uvm_sequence #(apb_ps2_controller_seq_item);
    `uvm_object_utils(apb_ps2_controller_smoke_seq)

    rand logic [31:0] control_value;

    function new(string name = "apb_ps2_controller_smoke_seq");
        super.new(name);
    endfunction

    task body();
        apb_ps2_controller_seq_item item;
        item = apb_ps2_controller_seq_item::type_id::create("control_write");
        item.addr  = 8'h08;
        item.data  = control_value;
        item.write = 1'b1;
        item.strb  = 4'hF;
        start_item(item);
        finish_item(item);
    endtask

endclass : apb_ps2_controller_smoke_seq