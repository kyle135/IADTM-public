// Author: Kyle D. Gilsdorf
class apb_mem_driver extends uvm_driver #(apb_mem_seq_item);
  `uvm_component_utils(apb_mem_driver)
  virtual apb_memory_interface_interface vif;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual apb_memory_interface_interface)::get(this, "", "vif", vif))
      `uvm_fatal("NOVIF", "No virtual interface specified for driver")
  endfunction

  virtual task run_phase(uvm_phase phase);
    apb_mem_seq_item req;
    forever begin
      seq_item_port.get_next_item(req);
      // Drive req onto vif here (add protocol logic)
      seq_item_port.item_done();
    end
  endtask
endclass