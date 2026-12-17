// Author: Kyle D. Gilsdorf
class apb_ps2_controller_agent extends uvm_agent;
    `uvm_component_utils(apb_ps2_controller_agent)

    apb_ps2_controller_sequencer sequencer;
    apb_ps2_controller_driver    driver;
    apb_ps2_controller_monitor   monitor;
    uvm_analysis_port #(apb_ps2_controller_seq_item) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap      = new("ap", this);
        monitor = apb_ps2_controller_monitor::type_id::create("monitor", this);
        if (get_is_active() == UVM_ACTIVE) begin
            sequencer = apb_ps2_controller_sequencer::type_id::create("sequencer", this);
            driver    = apb_ps2_controller_driver::type_id::create("driver", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        if (get_is_active() == UVM_ACTIVE)
            driver.seq_item_port.connect(sequencer.seq_item_export);
        monitor.ap.connect(ap);
    endfunction

endclass : apb_ps2_controller_agent