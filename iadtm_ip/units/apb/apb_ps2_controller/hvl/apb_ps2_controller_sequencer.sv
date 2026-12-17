// Author: Kyle D. Gilsdorf
class apb_ps2_controller_sequencer extends uvm_sequencer #(apb_ps2_controller_seq_item);
    `uvm_component_utils(apb_ps2_controller_sequencer)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

endclass : apb_ps2_controller_sequencer