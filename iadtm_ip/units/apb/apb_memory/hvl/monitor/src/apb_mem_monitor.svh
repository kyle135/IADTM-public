// Author: Kyle D. Gilsdorf
class apb_mem_monitor extends uvm_monitor;
  `uvm_component_utils(apb_mem_monitor)
  virtual apb_memory_interface_interface vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual apb_memory_interface_interface)::get(this, "", "vif", vif))
      `uvm_fatal("NOVIF", "No virtual interface specified for monitor")
  endfunction

  virtual task run_phase(uvm_phase phase);
    // Sample transactions from vif and write to analysis port
  endtask
endclass