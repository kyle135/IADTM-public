`ifndef __INSTRUCTIONMEMORYSEQUENCE__SVH
    `define __INSTRUCTIONMEMORYSEQUENCE__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM sequences for the InstructionMemory testbench.
//
//              InstructionMemoryDirectedSequence — sequential instruction
//              fetch from known addresses with expected instruction data.
//
//              InstructionMemoryStallSequence — test instruction hold register
//              during pipeline stalls at various points in the fetch cycle.
//
//              InstructionMemoryFlushSequence — test flush suppression of
//              in-flight fetches and invalidation of held instructions.
//
//              InstructionMemoryWaitStateSequence — force the AHB slave to
//              insert wait states and verify DUT handles them correctly.
//
//              InstructionMemoryRandomSequence — fully random PC, stall,
//              and flush patterns.
//-----------------------------------------------------------------------------

//---------------------------------------------------------------------------
// Helper: send a single CPU fetch request
//---------------------------------------------------------------------------
virtual class InstructionMemoryBaseSequence extends uvm_sequence #(InstructionMemoryCPUSequenceItem);

    function new(string name = "InstructionMemoryBaseSequence");
        super.new(name);
    endfunction : new

    task send(
        bit [31:0] _pc,
        bit        _stall,
        bit        _flush
    );
        InstructionMemoryCPUSequenceItem item;
        item = InstructionMemoryCPUSequenceItem::type_id::create("item");
        start_item(item);
        item.program_counter = _pc;
        item.stall           = _stall;
        item.flush           = _flush;
        finish_item(item);
    endtask : send

endclass : InstructionMemoryBaseSequence


//---------------------------------------------------------------------------
// Directed Sequence — sequential fetch from known addresses
//---------------------------------------------------------------------------
class InstructionMemoryDirectedSequence extends InstructionMemoryBaseSequence;
    typedef InstructionMemoryDirectedSequence this_type_t;
    `uvm_object_utils(InstructionMemoryDirectedSequence)

    function new(string name = "InstructionMemoryDirectedSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        // ── Sequential instruction fetches from address 0x00000000 ──
        // Fetch a stream of sequential instructions (PC+4 each time)
        for (int i = 0; i < 16; i++) begin
            automatic bit [31:0] pc = i * 4;
            send(pc, 1'b0, 1'b0);  // Normal fetch, no stall, no flush
        end

        // ── Fetch from non-zero base address ────────────────────
        for (int i = 0; i < 8; i++) begin
            automatic bit [31:0] pc = 32'h0000_1000 + (i * 4);
            send(pc, 1'b0, 1'b0);
        end

        // ── Fetch from high addresses ───────────────────────────
        send(32'h8000_0000, 1'b0, 1'b0);
        send(32'hBFC0_0000, 1'b0, 1'b0);  // MIPS reset vector
        send(32'hFFFF_FFFC, 1'b0, 1'b0);

        // ── Non-sequential fetches (branch targets) ─────────────
        send(32'h0000_0100, 1'b0, 1'b0);
        send(32'h0000_2000, 1'b0, 1'b0);
        send(32'h0000_0004, 1'b0, 1'b0);  // Back to near start
        send(32'h1000_0000, 1'b0, 1'b0);
        send(32'h0000_0200, 1'b0, 1'b0);
    endtask : body

endclass : InstructionMemoryDirectedSequence


//---------------------------------------------------------------------------
// Stall Sequence — test instruction hold register
//---------------------------------------------------------------------------
class InstructionMemoryStallSequence extends InstructionMemoryBaseSequence;
    typedef InstructionMemoryStallSequence this_type_t;
    `uvm_object_utils(InstructionMemoryStallSequence)

    function new(string name = "InstructionMemoryStallSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        bit [31:0] base = 32'h0000_3000;

        // ── Fetch then stall — verify instruction is held ───────
        send(base,     1'b0, 1'b0);  // Normal fetch
        send(base,     1'b1, 1'b0);  // Stall — hold instruction
        send(base,     1'b1, 1'b0);  // Continue stalling
        send(base,     1'b1, 1'b0);  // Continue stalling
        send(base + 4, 1'b0, 1'b0);  // Release stall, fetch next

        // ── Multiple stall/release cycles ───────────────────────
        for (int i = 0; i < 8; i++) begin
            automatic bit [31:0] pc = base + 32'h20 + (i * 4);
            send(pc, 1'b0, 1'b0);    // Fetch
            // Stall for random 1-4 cycles
            repeat ($urandom_range(1, 4)) begin
                send(pc, 1'b1, 1'b0);
            end
        end

        // ── Stall at S_IDLE (before fetch starts) ───────────────
        send(base + 32'h60, 1'b1, 1'b0);  // Stall at idle — no fetch
        send(base + 32'h60, 1'b1, 1'b0);  // Still stalling
        send(base + 32'h60, 1'b0, 1'b0);  // Release — now fetch
    endtask : body

endclass : InstructionMemoryStallSequence


//---------------------------------------------------------------------------
// Flush Sequence — test flush suppression
//---------------------------------------------------------------------------
class InstructionMemoryFlushSequence extends InstructionMemoryBaseSequence;
    typedef InstructionMemoryFlushSequence this_type_t;
    `uvm_object_utils(InstructionMemoryFlushSequence)

    function new(string name = "InstructionMemoryFlushSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        bit [31:0] base = 32'h0000_4000;

        // ── Flush at S_IDLE — no fetch in progress ──────────────
        send(base,     1'b0, 1'b1);  // Flush in idle — invalidate held
        send(base,     1'b0, 1'b0);  // Normal fetch after flush

        // ── Flush during fetch (in-flight suppression) ──────────
        // Start a normal fetch, then flush immediately after
        send(base + 4, 1'b0, 1'b0);  // Normal fetch
        send(base + 8, 1'b0, 1'b1);  // Flush during next fetch
        send(base + 12, 1'b0, 1'b0); // Resume normal fetching

        // ── Multiple consecutive flushes ────────────────────────
        send(base + 16, 1'b0, 1'b1);  // Flush
        send(base + 20, 1'b0, 1'b1);  // Flush again
        send(base + 24, 1'b0, 1'b1);  // Flush again
        send(base + 28, 1'b0, 1'b0);  // Resume

        // ── Flush after stall — verify held instruction invalidated ─
        send(base + 32, 1'b0, 1'b0);  // Fetch
        send(base + 32, 1'b1, 1'b0);  // Stall — hold instruction
        send(base + 36, 1'b0, 1'b1);  // Flush — should invalidate held instruction
        send(base + 40, 1'b0, 1'b0);  // Resume

        // ── Fetch, flush, fetch different address ───────────────
        send(base + 44, 1'b0, 1'b0);   // Fetch addr A
        send(base + 48, 1'b0, 1'b1);   // Flush
        send(base + 100, 1'b0, 1'b0);  // Fetch addr B (branch target)
    endtask : body

endclass : InstructionMemoryFlushSequence


//---------------------------------------------------------------------------
// Wait State Sequence — exercises AHB slave wait states
// (The AHB driver injects random waits; this sequence just ensures
//  many fetches occur so wait states are exercised)
//---------------------------------------------------------------------------
class InstructionMemoryWaitStateSequence extends InstructionMemoryBaseSequence;
    typedef InstructionMemoryWaitStateSequence this_type_t;
    `uvm_object_utils(InstructionMemoryWaitStateSequence)

    function new(string name = "InstructionMemoryWaitStateSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        bit [31:0] base = 32'h0000_5000;

        // Rapid sequential fetches — the AHB driver will randomly
        // insert wait states, exercising the S_DATA wait loop
        for (int i = 0; i < 32; i++) begin
            automatic bit [31:0] pc = base + (i * 4);
            send(pc, 1'b0, 1'b0);
        end

        // Interleave fetches with stalls to test wait + stall interaction
        for (int i = 0; i < 8; i++) begin
            automatic bit [31:0] pc = base + 32'h100 + (i * 4);
            send(pc, 1'b0, 1'b0);  // Fetch (may have AHB wait states)
            send(pc, 1'b1, 1'b0);  // Stall after fetch completes
            send(pc, 1'b1, 1'b0);  // Continue stall
        end
    endtask : body

endclass : InstructionMemoryWaitStateSequence


//---------------------------------------------------------------------------
// Random Sequence — fully randomized PC, stall, and flush patterns
//---------------------------------------------------------------------------
class InstructionMemoryRandomSequence extends uvm_sequence #(InstructionMemoryCPUSequenceItem);
    typedef InstructionMemoryRandomSequence this_type_t;
    `uvm_object_utils(InstructionMemoryRandomSequence)

    int num_items = 200;

    function new(string name = "InstructionMemoryRandomSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        InstructionMemoryCPUSequenceItem item;
        repeat (num_items) begin
            item = InstructionMemoryCPUSequenceItem::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("InstructionMemoryRandomSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : InstructionMemoryRandomSequence

`endif // __INSTRUCTIONMEMORYSEQUENCE__SVH
