`ifndef __SYNCHRONOUSFIFOSEQUENCE__SVH
    `define __SYNCHRONOUSFIFOSEQUENCE__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Write and Read sequences for the SynchronousFIFO testbench.
//
//              SynchronousFIFODirectedWriteSequence — boundary / corner-case
//              write vectors.
//
//              SynchronousFIFORandomWriteSequence — configurable number of
//              fully random write vectors.
//
//              SynchronousFIFOReadSequence — issues a configurable number of
//              read requests (always-ready).
//
//              SynchronousFIFOBackpressureReadSequence — randomised rena
//              toggling for backpressure stress testing.
//-----------------------------------------------------------------------------

//---------------------------------------------------------------------------
// Directed Write Sequence
//---------------------------------------------------------------------------
class SynchronousFIFODirectedWriteSequence extends uvm_sequence #(synchronous_fifo_write_sequence_item);
    typedef SynchronousFIFODirectedWriteSequence this_type_t;
    `uvm_object_utils(SynchronousFIFODirectedWriteSequence)

    int num_items = 0;

    function new(string name = "SynchronousFIFODirectedWriteSequence");
        super.new(name);
    endfunction : new

    task send(bit [31:0] _wdat);
        synchronous_fifo_write_sequence_item item;
        item = synchronous_fifo_write_sequence_item::type_id::create("item");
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
        for (int i = 0; i < 32; i++)
            send(32'h0000_0001 << i);

    endtask : body

endclass : SynchronousFIFODirectedWriteSequence


//---------------------------------------------------------------------------
// Random Write Sequence
//---------------------------------------------------------------------------
class SynchronousFIFORandomWriteSequence extends uvm_sequence #(synchronous_fifo_write_sequence_item);
    typedef SynchronousFIFORandomWriteSequence this_type_t;
    `uvm_object_utils(SynchronousFIFORandomWriteSequence)

    int num_writes = 200;

    function new(string name = "SynchronousFIFORandomWriteSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        synchronous_fifo_write_sequence_item item;
        repeat (num_writes) begin
            item = synchronous_fifo_write_sequence_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("SynchronousFIFORandomWriteSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : SynchronousFIFORandomWriteSequence


//---------------------------------------------------------------------------
// Read Sequence (always-ready)
//---------------------------------------------------------------------------
class SynchronousFIFOReadSequence extends uvm_sequence #(synchronous_fifo_read_sequence_item);
    typedef SynchronousFIFOReadSequence this_type_t;
    `uvm_object_utils(SynchronousFIFOReadSequence)

    int num_reads = 200;

    function new(string name = "SynchronousFIFOReadSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        synchronous_fifo_read_sequence_item item;
        repeat (num_reads) begin
            item = synchronous_fifo_read_sequence_item::type_id::create("item");
            start_item(item);
            item.rena       = 1'b1;
            item.rena_delay = 0;
            finish_item(item);
        end
    endtask : body

endclass : SynchronousFIFOReadSequence


//---------------------------------------------------------------------------
// Backpressure Read Sequence (randomised rena toggling)
//---------------------------------------------------------------------------
class SynchronousFIFOBackpressureReadSequence extends uvm_sequence #(synchronous_fifo_read_sequence_item);
    typedef SynchronousFIFOBackpressureReadSequence this_type_t;
    `uvm_object_utils(SynchronousFIFOBackpressureReadSequence)

    int num_reads = 200;

    function new(string name = "SynchronousFIFOBackpressureReadSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        synchronous_fifo_read_sequence_item item;
        repeat (num_reads) begin
            item = synchronous_fifo_read_sequence_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("SynchronousFIFOBackpressureReadSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : SynchronousFIFOBackpressureReadSequence
`endif // __SYNCHRONOUSFIFOSEQUENCE__SVH
