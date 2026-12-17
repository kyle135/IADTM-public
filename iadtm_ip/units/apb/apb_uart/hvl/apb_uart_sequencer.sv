// Author: Kyle D. Gilsdorf
class apb_uart_sequencer extends uvm_sequencer #(apb_uart_seq_item);
    `uvm_component_utils(apb_uart_sequencer)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

endclass : apb_uart_sequencer
