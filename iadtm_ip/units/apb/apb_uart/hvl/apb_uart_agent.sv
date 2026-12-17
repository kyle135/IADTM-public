// Author: Kyle D. Gilsdorf
class apb_uart_agent extends uvm_agent;
    `uvm_component_utils(apb_uart_agent)

    apb_uart_sequencer sequencer;
    apb_uart_driver    driver;
    apb_uart_monitor   monitor;
    uvm_analysis_port #(apb_uart_seq_item) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap      = new("ap", this);
        monitor = apb_uart_monitor::type_id::create("monitor", this);
        if (get_is_active() == UVM_ACTIVE) begin
            sequencer = apb_uart_sequencer::type_id::create("sequencer", this);
            driver    = apb_uart_driver::type_id::create("driver", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        if (get_is_active() == UVM_ACTIVE)
            driver.seq_item_port.connect(sequencer.seq_item_export);
        monitor.ap.connect(ap);
    endfunction

endclass : apb_uart_agent
