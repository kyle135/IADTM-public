// Author: Kyle D. Gilsdorf
// cache_seq_item — the transaction object that flows from sequences to the
// CPU driver.  It represents a single CPU read or write request.
//
// Fields driven BY the sequence (randomized or set by directed tests):
//   addr, we, wdata
//
// Fields filled BY the driver after the DUT responds:
//   rdata  (only meaningful when we=0)
//
// UVM automation macros (`uvm_field_*) give us copy(), compare(), print(),
// and pack()/unpack() for free.

class cache_seq_item extends uvm_sequence_item;

    `uvm_object_utils_begin(cache_seq_item)
        `uvm_field_int(addr,  UVM_ALL_ON)
        `uvm_field_int(we,    UVM_ALL_ON)
        `uvm_field_int(wdata, UVM_ALL_ON)
        `uvm_field_int(rdata, UVM_ALL_ON | UVM_NOPACK)  // response; do not randomize
    `uvm_object_utils_end

    // ── Randomizable request fields ───────────────────────────────────────────
    rand logic [31:0] addr;
    rand logic        we;
    rand logic [31:0] wdata;

    // ── Response field (filled by driver) ─────────────────────────────────────
    logic [31:0] rdata;

    // ── Constraints ───────────────────────────────────────────────────────────

    // All accesses must be word-aligned (bottom two address bits = 0).
    // The DUT ignores addr[1:0]; constraining them avoids confusing the scoreboard.
    constraint c_word_align {
        addr[1:0] == 2'b00;
    }

    // Limit the address range to keep most accesses within the cache's working
    // set so we get a useful mix of hits and misses.
    // Bits [7:4] are the index field (16 lines).  Bits [31:8] are the tag.
    // Keeping the tag in [0:7] means we exercise 8 different "pages" of 16 lines.
    constraint c_addr_range {
        addr[31:8] inside {[8'h00 : 8'h07]};
    }

    // Bias toward reads so cold-miss → warm-hit sequences exercise the hit path.
    constraint c_read_bias {
        we dist {1'b0 := 60, 1'b1 := 40};
    }

    function new(string name = "cache_seq_item");
        super.new(name);
    endfunction

    function string convert2string();
        return $sformatf("addr=0x%08h  we=%0b  wdata=0x%08h  rdata=0x%08h",
                         addr, we, wdata, rdata);
    endfunction

endclass : cache_seq_item
