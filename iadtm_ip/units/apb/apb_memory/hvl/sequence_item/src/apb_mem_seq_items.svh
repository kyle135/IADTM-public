// Author: Kyle D. Gilsdorf
class apb_mem_seq_item extends uvm_sequence_item;
  rand bit [31:0] addr;
  rand bit [31:0] data;
  rand bit        write;

  `uvm_object_utils(apb_mem_seq_item)

  function new(string name = "apb_mem_seq_item");
    super.new(name);
  endfunction
endclass