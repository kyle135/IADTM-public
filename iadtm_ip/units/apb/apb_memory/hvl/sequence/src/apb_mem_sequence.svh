// Author: Kyle D. Gilsdorf
class apb_mem_sequence extends uvm_sequence #(apb_mem_seq_item);
  `uvm_object_utils(apb_mem_sequence)

  function new(string name = "apb_mem_sequence");
    super.new(name);
  endfunction

  virtual task body();
    apb_mem_seq_item req;
    foreach (int i[0:9]) begin
      req = apb_mem_seq_item::type_id::create("req");
      req.addr = $urandom_range(0, 1023);
      req.data = $urandom();
      req.write = $urandom_range(0, 1);
      start_item(req);
      finish_item(req);
    end
  endtask
endclass