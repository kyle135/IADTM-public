// Author: Kyle D. Gilsdorf
class apb_mem_agent extends uvm_agent;
  `uvm_component_utils(apb_mem_agent)
  apb_mem_sequencer sequencer;
  apb_mem_driver    driver;
  apb_mem_monitor   monitor;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    sequencer = apb_mem_sequencer::type_id::create("sequencer", this);
    driver    = apb_mem_driver::type_id::create("driver", this);
    monitor   = apb_mem_monitor::type_id::create("monitor", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    driver.seq_item_port.connect(sequencer.seq_item_export);
  endfunction
endclass
