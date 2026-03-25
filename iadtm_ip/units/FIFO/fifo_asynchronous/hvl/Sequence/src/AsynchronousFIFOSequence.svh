`ifndef __ASYNCHRONOUSFIFOSEQUENCE__SVH
    `define __ASYNCHRONOUSFIFOSEQUENCE__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Write and Read sequences for the AsynchronousFIFO testbench.
//
//              AsynchronousFIFODirectedWriteSequence — hand-picked boundary
//              and corner-case write vectors.
//
//              AsynchronousFIFORandomWriteSequence — configurable number of
//              fully random write vectors.
//
//              AsynchronousFIFOReadSequence — issues a configurable number of
//              read requests (the driver handles empty-backpressure).
//-----------------------------------------------------------------------------

//---------------------------------------------------------------------------
// Directed Write Sequence
//---------------------------------------------------------------------------
class AsynchronousFIFODirectedWriteSequence extends uvm_sequence #(AsynchronousFIFOWriteSequenceItem);
    typedef AsynchronousFIFODirectedWriteSequence this_type_t;
    `uvm_object_utils(AsynchronousFIFODirectedWriteSequence)

    int num_items = 0;

    function new(string name = "AsynchronousFIFODirectedWriteSequence");
        super.new(name);
    endfunction : new

    task send(bit [31:0] _wdat);
        AsynchronousFIFOWriteSequenceItem item;
        item = AsynchronousFIFOWriteSequenceItem::type_id::create("item");
        start_item(item);
        item.wdat = _wdat;
        finish_item(item);
        num_items++;
    endtask : send

    virtual task body();
        // ── Boundary values ─────────────────────────────────────
        send(32'h0000_0000);   // All zeros
        send(32'hFFFF_FFFF);   // All ones
        send(32'hAAAA_AAAA);   // Alternating 10
        send(32'h5555_5555);   // Alternating 01
        send(32'h8000_0000);   // MSB only
        send(32'h0000_0001);   // LSB only
        send(32'h7FFF_FFFF);   // Max positive (signed)
        send(32'hDEAD_BEEF);   // Arbitrary pattern

        // ── Walking ones ────────────────────────────────────────
        for (int i = 0; i < 8; i++)
            send(32'h0000_0001 << i);

    endtask : body

endclass : AsynchronousFIFODirectedWriteSequence


//---------------------------------------------------------------------------
// Random Write Sequence
//---------------------------------------------------------------------------
class AsynchronousFIFORandomWriteSequence extends uvm_sequence #(AsynchronousFIFOWriteSequenceItem);
    typedef AsynchronousFIFORandomWriteSequence this_type_t;
    `uvm_object_utils(AsynchronousFIFORandomWriteSequence)

    int num_writes = 200;

    function new(string name = "AsynchronousFIFORandomWriteSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        AsynchronousFIFOWriteSequenceItem item;
        repeat (num_writes) begin
            item = AsynchronousFIFOWriteSequenceItem::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("AsynchronousFIFORandomWriteSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : AsynchronousFIFORandomWriteSequence


//---------------------------------------------------------------------------
// Read Sequence
//---------------------------------------------------------------------------
class AsynchronousFIFOReadSequence extends uvm_sequence #(AsynchronousFIFOReadSequenceItem);
    typedef AsynchronousFIFOReadSequence this_type_t;
    `uvm_object_utils(AsynchronousFIFOReadSequence)

    int num_reads = 200;

    function new(string name = "AsynchronousFIFOReadSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        AsynchronousFIFOReadSequenceItem item;
        repeat (num_reads) begin
            item = AsynchronousFIFOReadSequenceItem::type_id::create("item");
            start_item(item);
            finish_item(item);
        end
    endtask : body

endclass : AsynchronousFIFOReadSequence
`endif // __ASYNCHRONOUSFIFOSEQUENCE__SVH
