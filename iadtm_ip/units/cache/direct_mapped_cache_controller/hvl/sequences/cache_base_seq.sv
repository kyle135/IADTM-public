// Author: Kyle D. Gilsdorf
// cache_base_seq — convenience base class for all cache sequences.
//
// Provides a helper task, do_access(), that creates one cache_seq_item,
// randomizes it with optional inline constraints, sends it to the driver,
// and returns the completed item (with rdata filled in).
//
// Concrete sequences extend this class and call do_access() (or build
// seq_items manually for fully directed transactions).

class cache_base_seq extends uvm_sequence #(cache_seq_item);

    `uvm_object_utils(cache_base_seq)

    function new(string name = "cache_base_seq");
        super.new(name);
    endfunction

    // do_read — send a directed read to a specific address.
    task do_read(input bit [31:0] addr, output bit [31:0] rdata);
        cache_seq_item item;
        item = cache_seq_item::type_id::create("item");
        start_item(item);
        if (!item.randomize() with { item.addr == addr; item.we == 1'b0; })
            `uvm_fatal("SEQ", "Randomization failed in do_read")
        finish_item(item);
        rdata = item.rdata;
    endtask

    // do_write — send a directed write to a specific address.
    task do_write(input bit [31:0] addr, input bit [31:0] wdata);
        cache_seq_item item;
        item = cache_seq_item::type_id::create("item");
        start_item(item);
        if (!item.randomize() with { item.addr == addr; item.we == 1'b1; item.wdata == wdata; })
            `uvm_fatal("SEQ", "Randomization failed in do_write")
        finish_item(item);
    endtask

    // do_random — send one fully randomized transaction.
    task do_random();
        cache_seq_item item;
        item = cache_seq_item::type_id::create("item");
        start_item(item);
        if (!item.randomize())
            `uvm_fatal("SEQ", "Randomization failed in do_random")
        finish_item(item);
    endtask

endclass : cache_base_seq
