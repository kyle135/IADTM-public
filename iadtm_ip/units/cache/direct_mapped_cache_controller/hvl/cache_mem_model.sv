// Author: Kyle D. Gilsdorf
// cache_mem_model — software model of main memory shared between the memory
// responder (which uses it to answer FILL requests) and the scoreboard (which
// uses it as the ground truth when predicting CPU read responses after misses).
//
// Passing the SAME object handle to both components via uvm_config_db ensures
// they always agree on memory contents — exactly what the real DUT and a real
// DRAM would do.
//
// Address convention: all addresses are byte-addressed but word-aligned
// (bits [1:0] = 0).  The internal associative array is keyed on the full
// 32-bit byte address.
//
// Default value: for any address not explicitly preloaded, read() returns
// the address itself.  This property is useful in directed tests: a read
// from 0x0000_0100 should return 0x0000_0100 unless something else was
// written there first.

class cache_mem_model extends uvm_object;

    `uvm_object_utils(cache_mem_model)

    // Internal word-addressed memory store
    bit [31:0] store[bit[31:0]];

    function new(string name = "cache_mem_model");
        super.new(name);
    endfunction

    // preload — initialize an address before the test begins.
    function void preload(bit [31:0] addr, bit [31:0] data);
        store[{addr[31:2], 2'b00}] = data;  // force word alignment
    endfunction

    // read — return the word at addr (default: addr == data for uninitialized locations).
    function bit [31:0] read(bit [31:0] addr);
        bit [31:0] key = {addr[31:2], 2'b00};
        return store.exists(key) ? store[key] : key;
    endfunction

    // write — update the word at addr (called by the memory responder on WRITEBACK).
    function void write(bit [31:0] addr, bit [31:0] data);
        store[{addr[31:2], 2'b00}] = data;
    endfunction

endclass : cache_mem_model
