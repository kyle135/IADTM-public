`ifndef __FIFOWRITEBUFFERSEQUENCE__SVH
    `define __FIFOWRITEBUFFERSEQUENCE__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Write and Read sequences for the FIFO_Write_Buffer testbench.
//
//              FIFOWriteBufferDirectedWriteSequence — boundary / corner-case
//              write vectors.
//
//              FIFOWriteBufferRandomWriteSequence — configurable number of
//              fully random write vectors.
//
//              FIFOWriteBufferReadSequence — downstream always-accept (no
//              backpressure).
//
//              FIFOWriteBufferBackpressureReadSequence — randomised
//              out_fifo_full toggling for backpressure stress testing.
//-----------------------------------------------------------------------------

//---------------------------------------------------------------------------
// Directed Write Sequence
//---------------------------------------------------------------------------
class FIFOWriteBufferDirectedWriteSequence extends uvm_sequence #(FIFOWriteBufferWriteSequenceItem);
    typedef FIFOWriteBufferDirectedWriteSequence this_type_t;
    `uvm_object_utils(FIFOWriteBufferDirectedWriteSequence)

    int num_items = 0;

    function new(string name = "FIFOWriteBufferDirectedWriteSequence");
        super.new(name);
    endfunction : new

    task send(bit [63:0] _wdata);
        FIFOWriteBufferWriteSequenceItem item;
        item = FIFOWriteBufferWriteSequenceItem::type_id::create("item");
        start_item(item);
        item.wdata = _wdata;
        finish_item(item);
        num_items++;
    endtask : send

    virtual task body();
        // ── Boundary values ─────────────────────────────────────
        send(64'h0000_0000_0000_0000);   // All zeros
        send(64'hFFFF_FFFF_FFFF_FFFF);   // All ones
        send(64'hAAAA_AAAA_AAAA_AAAA);   // Alternating 10
        send(64'h5555_5555_5555_5555);   // Alternating 01
        send(64'h8000_0000_0000_0000);   // MSB only
        send(64'h0000_0000_0000_0001);   // LSB only
        send(64'h7FFF_FFFF_FFFF_FFFF);   // Max positive (signed)
        send(64'hDEAD_BEEF_CAFE_BABE);   // Arbitrary pattern

        // ── Walking ones ────────────────────────────────────────
        for (int i = 0; i < 64; i++)
            send(64'h0000_0000_0000_0001 << i);

    endtask : body

endclass : FIFOWriteBufferDirectedWriteSequence


//---------------------------------------------------------------------------
// Random Write Sequence
//---------------------------------------------------------------------------
class FIFOWriteBufferRandomWriteSequence extends uvm_sequence #(FIFOWriteBufferWriteSequenceItem);
    typedef FIFOWriteBufferRandomWriteSequence this_type_t;
    `uvm_object_utils(FIFOWriteBufferRandomWriteSequence)

    int num_writes = 200;

    function new(string name = "FIFOWriteBufferRandomWriteSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        FIFOWriteBufferWriteSequenceItem item;
        repeat (num_writes) begin
            item = FIFOWriteBufferWriteSequenceItem::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("FIFOWriteBufferRandomWriteSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : FIFOWriteBufferRandomWriteSequence


//---------------------------------------------------------------------------
// Read Sequence (always-accept — no backpressure)
//---------------------------------------------------------------------------
class FIFOWriteBufferReadSequence extends uvm_sequence #(FIFOWriteBufferReadSequenceItem);
    typedef FIFOWriteBufferReadSequence this_type_t;
    `uvm_object_utils(FIFOWriteBufferReadSequence)

    int num_reads = 200;

    function new(string name = "FIFOWriteBufferReadSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        FIFOWriteBufferReadSequenceItem item;
        repeat (num_reads) begin
            item = FIFOWriteBufferReadSequenceItem::type_id::create("item");
            start_item(item);
            item.full       = 1'b0;   // Downstream never asserts full
            item.full_delay = 0;
            finish_item(item);
        end
    endtask : body

endclass : FIFOWriteBufferReadSequence


//---------------------------------------------------------------------------
// Backpressure Read Sequence (randomised out_fifo_full toggling)
//---------------------------------------------------------------------------
class FIFOWriteBufferBackpressureReadSequence extends uvm_sequence #(FIFOWriteBufferReadSequenceItem);
    typedef FIFOWriteBufferBackpressureReadSequence this_type_t;
    `uvm_object_utils(FIFOWriteBufferBackpressureReadSequence)

    int num_reads = 200;

    function new(string name = "FIFOWriteBufferBackpressureReadSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        FIFOWriteBufferReadSequenceItem item;
        repeat (num_reads) begin
            item = FIFOWriteBufferReadSequenceItem::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("FIFOWriteBufferBackpressureReadSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : FIFOWriteBufferBackpressureReadSequence
`endif // __FIFOWRITEBUFFERSEQUENCE__SVH
