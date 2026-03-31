`ifndef __DATAMEMORYSEQUENCE__SVH
    `define __DATAMEMORYSEQUENCE__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM sequences for the data_memory testbench.
//
//              DataMemoryDirectedSequence — boundary / corner‑case load/store
//              vectors covering all opcodes, byte offsets, sign extension, etc.
//
//              DataMemorySubWordSequence — targeted sub-word (LB/LBU/LH/LHU/
//              SB/SH) access at every byte offset.
//
//              DataMemoryUnalignedSequence — LWL/LWR/SWL/SWR with register
//              merge at every byte offset.
//
//              DataMemoryAtomicSequence — LL/SC pass and fail scenarios.
//
//              DataMemoryAlignFaultSequence — intentionally misaligned
//              accesses to trigger alignment faults.
//
//              DataMemoryRandomSequence — fully random load/store operations.
//-----------------------------------------------------------------------------

//---------------------------------------------------------------------------
// Helper: send a single CPU request
//---------------------------------------------------------------------------
virtual class DataMemoryBaseSequence extends uvm_sequence #(data_memory_cpu_sequence_item);

    function new(string name = "DataMemoryBaseSequence");
        super.new(name);
    endfunction : new

    task send(
        bit [5:0]  _opcode,
        bit [31:0] _addr,
        bit [31:0] _wdata,
        bit [31:0] _regdata,
        bit        _read,
        bit        _write
    );
        data_memory_cpu_sequence_item item;
        item = data_memory_cpu_sequence_item::type_id::create("item");
        start_item(item);
        item.opcode     = _opcode;
        item.address    = _addr;
        item.write_data = _wdata;
        item.reg_data   = _regdata;
        item.is_read    = _read;
        item.is_write   = _write;
        finish_item(item);
    endtask : send

endclass : DataMemoryBaseSequence


//---------------------------------------------------------------------------
// Directed Sequence — covers every opcode with known data patterns
//---------------------------------------------------------------------------
class DataMemoryDirectedSequence extends DataMemoryBaseSequence;
    typedef DataMemoryDirectedSequence this_type_t;
    `uvm_object_utils(DataMemoryDirectedSequence)

    function new(string name = "DataMemoryDirectedSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        // ── Word store/load at base address ─────────────────────
        send(6'h2B, 32'h0000_1000, 32'hDEAD_BEEF, 32'h0, 1'b0, 1'b1); // SW
        send(6'h23, 32'h0000_1000, 32'h0,          32'h0, 1'b1, 1'b0); // LW

        // ── Word store/load — all zeros ─────────────────────────
        send(6'h2B, 32'h0000_1004, 32'h0000_0000, 32'h0, 1'b0, 1'b1); // SW
        send(6'h23, 32'h0000_1004, 32'h0,          32'h0, 1'b1, 1'b0); // LW

        // ── Word store/load — all ones ──────────────────────────
        send(6'h2B, 32'h0000_1008, 32'hFFFF_FFFF, 32'h0, 1'b0, 1'b1); // SW
        send(6'h23, 32'h0000_1008, 32'h0,          32'h0, 1'b1, 1'b0); // LW

        // ── Alternating patterns ────────────────────────────────
        send(6'h2B, 32'h0000_100C, 32'hAAAA_AAAA, 32'h0, 1'b0, 1'b1); // SW
        send(6'h23, 32'h0000_100C, 32'h0,          32'h0, 1'b1, 1'b0); // LW

        send(6'h2B, 32'h0000_1010, 32'h5555_5555, 32'h0, 1'b0, 1'b1); // SW
        send(6'h23, 32'h0000_1010, 32'h0,          32'h0, 1'b1, 1'b0); // LW

        // ── Walking ones: store words then read back ────────────
        for (int i = 0; i < 32; i++) begin
            automatic bit [31:0] pattern = 32'h1 << i;
            automatic bit [31:0] addr    = 32'h0000_2000 + (i * 4);
            send(6'h2B, addr, pattern, 32'h0, 1'b0, 1'b1); // SW
            send(6'h23, addr, 32'h0,   32'h0, 1'b1, 1'b0); // LW
        end
    endtask : body

endclass : DataMemoryDirectedSequence


//---------------------------------------------------------------------------
// Sub-Word Sequence — LB/LBU/LH/LHU/SB/SH at all byte offsets
//---------------------------------------------------------------------------
class DataMemorySubWordSequence extends DataMemoryBaseSequence;
    typedef DataMemorySubWordSequence this_type_t;
    `uvm_object_utils(DataMemorySubWordSequence)

    function new(string name = "DataMemorySubWordSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        bit [31:0] base = 32'h0000_3000;

        // Pre-fill a word with known data
        send(6'h2B, base, 32'h8192_A3B4, 32'h0, 1'b0, 1'b1); // SW

        // ── LB at each byte offset (sign-extension) ────────────
        send(6'h20, base + 0, 32'h0, 32'h0, 1'b1, 1'b0); // LB byte 0
        send(6'h20, base + 1, 32'h0, 32'h0, 1'b1, 1'b0); // LB byte 1
        send(6'h20, base + 2, 32'h0, 32'h0, 1'b1, 1'b0); // LB byte 2
        send(6'h20, base + 3, 32'h0, 32'h0, 1'b1, 1'b0); // LB byte 3

        // ── LBU at each byte offset (zero-extension) ────────────
        send(6'h24, base + 0, 32'h0, 32'h0, 1'b1, 1'b0); // LBU byte 0
        send(6'h24, base + 1, 32'h0, 32'h0, 1'b1, 1'b0); // LBU byte 1
        send(6'h24, base + 2, 32'h0, 32'h0, 1'b1, 1'b0); // LBU byte 2
        send(6'h24, base + 3, 32'h0, 32'h0, 1'b1, 1'b0); // LBU byte 3

        // ── LH at each halfword offset (sign-extension) ────────
        send(6'h21, base + 0, 32'h0, 32'h0, 1'b1, 1'b0); // LH half 0
        send(6'h21, base + 2, 32'h0, 32'h0, 1'b1, 1'b0); // LH half 1

        // ── LHU at each halfword offset (zero-extension) ───────
        send(6'h25, base + 0, 32'h0, 32'h0, 1'b1, 1'b0); // LHU half 0
        send(6'h25, base + 2, 32'h0, 32'h0, 1'b1, 1'b0); // LHU half 1

        // ── SB at each byte offset then read back ──────────────
        send(6'h2B, base + 4, 32'h0000_0000, 32'h0, 1'b0, 1'b1); // SW clear
        send(6'h28, base + 4, 32'h0000_00AA, 32'h0, 1'b0, 1'b1); // SB byte 0
        send(6'h23, base + 4, 32'h0,         32'h0, 1'b1, 1'b0); // LW verify

        send(6'h28, base + 5, 32'h0000_00BB, 32'h0, 1'b0, 1'b1); // SB byte 1
        send(6'h23, base + 4, 32'h0,         32'h0, 1'b1, 1'b0); // LW verify

        send(6'h28, base + 6, 32'h0000_00CC, 32'h0, 1'b0, 1'b1); // SB byte 2
        send(6'h28, base + 7, 32'h0000_00DD, 32'h0, 1'b0, 1'b1); // SB byte 3
        send(6'h23, base + 4, 32'h0,         32'h0, 1'b1, 1'b0); // LW verify all

        // ── SH at each halfword offset then read back ──────────
        send(6'h2B, base + 8, 32'h0000_0000, 32'h0, 1'b0, 1'b1); // SW clear
        send(6'h29, base + 8, 32'h0000_1234, 32'h0, 1'b0, 1'b1); // SH half 0
        send(6'h23, base + 8, 32'h0,         32'h0, 1'b1, 1'b0); // LW verify

        send(6'h29, base + 10, 32'h0000_5678, 32'h0, 1'b0, 1'b1); // SH half 1
        send(6'h23, base + 8,  32'h0,          32'h0, 1'b1, 1'b0); // LW verify
    endtask : body

endclass : DataMemorySubWordSequence


//---------------------------------------------------------------------------
// Unaligned Sequence — LWL/LWR/SWL/SWR at each byte offset with reg merge
//---------------------------------------------------------------------------
class DataMemoryUnalignedSequence extends DataMemoryBaseSequence;
    typedef DataMemoryUnalignedSequence this_type_t;
    `uvm_object_utils(DataMemoryUnalignedSequence)

    function new(string name = "DataMemoryUnalignedSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        bit [31:0] base     = 32'h0000_4000;
        bit [31:0] reg_val  = 32'hCAFE_BABE;
        bit [31:0] mem_data = 32'h1122_3344;

        // Pre-fill memory with known data
        send(6'h2B, base, mem_data, 32'h0, 1'b0, 1'b1); // SW

        // ── LWL at each byte offset (merge with reg_val) ───────
        send(6'h22, base + 0, 32'h0, reg_val, 1'b1, 1'b0); // LWL off=0
        send(6'h22, base + 1, 32'h0, reg_val, 1'b1, 1'b0); // LWL off=1
        send(6'h22, base + 2, 32'h0, reg_val, 1'b1, 1'b0); // LWL off=2
        send(6'h22, base + 3, 32'h0, reg_val, 1'b1, 1'b0); // LWL off=3

        // ── LWR at each byte offset (merge with reg_val) ───────
        send(6'h26, base + 0, 32'h0, reg_val, 1'b1, 1'b0); // LWR off=0
        send(6'h26, base + 1, 32'h0, reg_val, 1'b1, 1'b0); // LWR off=1
        send(6'h26, base + 2, 32'h0, reg_val, 1'b1, 1'b0); // LWR off=2
        send(6'h26, base + 3, 32'h0, reg_val, 1'b1, 1'b0); // LWR off=3

        // ── SWL at each byte offset then read back ─────────────
        for (int off = 0; off < 4; off++) begin
            automatic bit [31:0] addr = base + 32'h10 + (off * 4);
            // Clear target word
            send(6'h2B, {addr[31:2], 2'b00}, 32'h0, 32'h0, 1'b0, 1'b1); // SW clear
            // SWL
            send(6'h2A, {addr[31:2], 2'b00} + off[1:0], 32'hAABB_CCDD, 32'h0, 1'b0, 1'b1);
            // Verify
            send(6'h23, {addr[31:2], 2'b00}, 32'h0, 32'h0, 1'b1, 1'b0); // LW
        end

        // ── SWR at each byte offset then read back ─────────────
        for (int off = 0; off < 4; off++) begin
            automatic bit [31:0] addr = base + 32'h20 + (off * 4);
            // Clear target word
            send(6'h2B, {addr[31:2], 2'b00}, 32'h0, 32'h0, 1'b0, 1'b1); // SW clear
            // SWR
            send(6'h2E, {addr[31:2], 2'b00} + off[1:0], 32'hAABB_CCDD, 32'h0, 1'b0, 1'b1);
            // Verify
            send(6'h23, {addr[31:2], 2'b00}, 32'h0, 32'h0, 1'b1, 1'b0); // LW
        end
    endtask : body

endclass : DataMemoryUnalignedSequence


//---------------------------------------------------------------------------
// Atomic Sequence — LL/SC pass and fail scenarios
//---------------------------------------------------------------------------
class DataMemoryAtomicSequence extends DataMemoryBaseSequence;
    typedef DataMemoryAtomicSequence this_type_t;
    `uvm_object_utils(DataMemoryAtomicSequence)

    function new(string name = "DataMemoryAtomicSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        bit [31:0] base = 32'h0000_5000;

        // ── SC should pass: LL then SC to same address ──────────
        send(6'h2B, base, 32'h1111_1111, 32'h0, 1'b0, 1'b1); // SW initial value
        send(6'h30, base, 32'h0,         32'h0, 1'b1, 1'b0); // LL (sets link)
        send(6'h38, base, 32'h2222_2222, 32'h0, 1'b0, 1'b1); // SC (should pass)
        send(6'h23, base, 32'h0,         32'h0, 1'b1, 1'b0); // LW verify updated

        // ── SC should fail: LL then SW (breaks link) then SC ────
        send(6'h30, base, 32'h0,         32'h0, 1'b1, 1'b0); // LL (sets link)
        send(6'h2B, base + 4, 32'hAAAA_AAAA, 32'h0, 1'b0, 1'b1); // SW (breaks link)
        send(6'h38, base, 32'h3333_3333, 32'h0, 1'b0, 1'b1); // SC (should fail)
        send(6'h23, base, 32'h0,         32'h0, 1'b1, 1'b0); // LW verify unchanged

        // ── SC should fail: LL to addr A, SC to addr B ──────────
        send(6'h30, base,     32'h0,         32'h0, 1'b1, 1'b0); // LL addr A
        send(6'h38, base + 8, 32'h4444_4444, 32'h0, 1'b0, 1'b1); // SC addr B (fail: mismatch)

        // ── SC should fail: no LL beforehand ────────────────────
        // After previous SC fail, link is still invalid
        send(6'h38, base, 32'h5555_5555, 32'h0, 1'b0, 1'b1); // SC (should fail: no valid link)

        // ── Multiple LL/SC pairs ────────────────────────────────
        for (int i = 0; i < 4; i++) begin
            automatic bit [31:0] addr = base + 32'h10 + (i * 4);
            send(6'h2B, addr, 32'h0,         32'h0, 1'b0, 1'b1); // SW clear
            send(6'h30, addr, 32'h0,         32'h0, 1'b1, 1'b0); // LL
            send(6'h38, addr, i * 32'h1111,  32'h0, 1'b0, 1'b1); // SC (should pass)
            send(6'h23, addr, 32'h0,         32'h0, 1'b1, 1'b0); // LW verify
        end
    endtask : body

endclass : DataMemoryAtomicSequence


//---------------------------------------------------------------------------
// Alignment Fault Sequence — intentionally misaligned accesses
//---------------------------------------------------------------------------
class DataMemoryAlignFaultSequence extends DataMemoryBaseSequence;
    typedef DataMemoryAlignFaultSequence this_type_t;
    `uvm_object_utils(DataMemoryAlignFaultSequence)

    function new(string name = "DataMemoryAlignFaultSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        bit [31:0] base = 32'h0000_6000;

        // ── LH with addr[0] != 0  (fault) ──────────────────────
        send(6'h21, base + 1, 32'h0, 32'h0, 1'b1, 1'b0); // LH  misaligned
        send(6'h21, base + 3, 32'h0, 32'h0, 1'b1, 1'b0); // LH  misaligned

        // ── LHU with addr[0] != 0 (fault) ──────────────────────
        send(6'h25, base + 1, 32'h0, 32'h0, 1'b1, 1'b0); // LHU misaligned
        send(6'h25, base + 3, 32'h0, 32'h0, 1'b1, 1'b0); // LHU misaligned

        // ── LW with addr[1:0] != 00 (fault) ────────────────────
        send(6'h23, base + 1, 32'h0, 32'h0, 1'b1, 1'b0); // LW  misaligned
        send(6'h23, base + 2, 32'h0, 32'h0, 1'b1, 1'b0); // LW  misaligned
        send(6'h23, base + 3, 32'h0, 32'h0, 1'b1, 1'b0); // LW  misaligned

        // ── SH with addr[0] != 0  (fault) ──────────────────────
        send(6'h29, base + 1, 32'hAAAA, 32'h0, 1'b0, 1'b1); // SH misaligned
        send(6'h29, base + 3, 32'hBBBB, 32'h0, 1'b0, 1'b1); // SH misaligned

        // ── SW with addr[1:0] != 00 (fault) ────────────────────
        send(6'h2B, base + 1, 32'h1111, 32'h0, 1'b0, 1'b1); // SW misaligned
        send(6'h2B, base + 2, 32'h2222, 32'h0, 1'b0, 1'b1); // SW misaligned
        send(6'h2B, base + 3, 32'h3333, 32'h0, 1'b0, 1'b1); // SW misaligned

        // ── LL with addr[1:0] != 00 (fault) ────────────────────
        send(6'h30, base + 1, 32'h0, 32'h0, 1'b1, 1'b0); // LL misaligned
        send(6'h30, base + 2, 32'h0, 32'h0, 1'b1, 1'b0); // LL misaligned

        // ── SC with addr[1:0] != 00 (fault) ────────────────────
        send(6'h38, base + 1, 32'hCCCC, 32'h0, 1'b0, 1'b1); // SC misaligned
        send(6'h38, base + 3, 32'hDDDD, 32'h0, 1'b0, 1'b1); // SC misaligned

        // ── Byte ops should NOT fault (even at odd addresses) ──
        send(6'h28, base + 1, 32'h0000_00FF, 32'h0, 1'b0, 1'b1); // SB (ok)
        send(6'h20, base + 3, 32'h0,         32'h0, 1'b1, 1'b0); // LB (ok)
        send(6'h24, base + 1, 32'h0,         32'h0, 1'b1, 1'b0); // LBU (ok)

        // ── LWL/LWR should NOT fault ───────────────────────────
        send(6'h22, base + 1, 32'h0, 32'h0, 1'b1, 1'b0); // LWL (ok)
        send(6'h26, base + 3, 32'h0, 32'h0, 1'b1, 1'b0); // LWR (ok)
    endtask : body

endclass : DataMemoryAlignFaultSequence


//---------------------------------------------------------------------------
// Random Sequence — fully randomized load/store operations
//---------------------------------------------------------------------------
class DataMemoryRandomSequence extends uvm_sequence #(data_memory_cpu_sequence_item);
    typedef DataMemoryRandomSequence this_type_t;
    `uvm_object_utils(DataMemoryRandomSequence)

    int num_items = 200;

    function new(string name = "DataMemoryRandomSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        data_memory_cpu_sequence_item item;
        repeat (num_items) begin
            item = data_memory_cpu_sequence_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("DataMemoryRandomSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : DataMemoryRandomSequence

`endif // __DATAMEMORYSEQUENCE__SVH
