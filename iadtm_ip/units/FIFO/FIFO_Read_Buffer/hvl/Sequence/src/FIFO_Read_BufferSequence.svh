`ifndef __FIFO_READ_BUFFERSEQUENCE__SVH
    `define __FIFO_READ_BUFFERSEQUENCE__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Write and Read sequences for the FIFO_Read_Buffer testbench.
//
//              FIFO_Read_BufferDirectedWriteSequence — boundary / corner-case
//              write vectors.
//
//              FIFO_Read_BufferRandomWriteSequence — configurable number of
//              fully random write vectors.
//
//              FIFO_Read_BufferReadSequence — always-ready read requests.
//
//              FIFO_Read_BufferBackpressureReadSequence — randomised read
//              timing for backpressure stress testing.
//-----------------------------------------------------------------------------

//---------------------------------------------------------------------------
// Directed Write Sequence
//---------------------------------------------------------------------------
class FIFO_Read_BufferDirectedWriteSequence extends uvm_sequence #(FIFO_Read_BufferWriteSequenceItem);
    typedef FIFO_Read_BufferDirectedWriteSequence this_type_t;
    `uvm_object_utils(FIFO_Read_BufferDirectedWriteSequence)

    int num_items = 0;

    function new(string name = "FIFO_Read_BufferDirectedWriteSequence");
        super.new(name);
    endfunction : new

    task send(bit [31:0] _wdat);
        FIFO_Read_BufferWriteSequenceItem item;
        item = FIFO_Read_BufferWriteSequenceItem::type_id::create("item");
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

endclass : FIFO_Read_BufferDirectedWriteSequence


//---------------------------------------------------------------------------
// Random Write Sequence
//---------------------------------------------------------------------------
class FIFO_Read_BufferRandomWriteSequence extends uvm_sequence #(FIFO_Read_BufferWriteSequenceItem);
    typedef FIFO_Read_BufferRandomWriteSequence this_type_t;
    `uvm_object_utils(FIFO_Read_BufferRandomWriteSequence)

    int num_writes = 200;

    function new(string name = "FIFO_Read_BufferRandomWriteSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        FIFO_Read_BufferWriteSequenceItem item;
        repeat (num_writes) begin
            item = FIFO_Read_BufferWriteSequenceItem::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("FIFO_Read_BufferRandomWriteSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : FIFO_Read_BufferRandomWriteSequence


//---------------------------------------------------------------------------
// Read Sequence (always-ready)
//---------------------------------------------------------------------------
class FIFO_Read_BufferReadSequence extends uvm_sequence #(FIFO_Read_BufferReadSequenceItem);
    typedef FIFO_Read_BufferReadSequence this_type_t;
    `uvm_object_utils(FIFO_Read_BufferReadSequence)

    int num_reads = 200;

    function new(string name = "FIFO_Read_BufferReadSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        FIFO_Read_BufferReadSequenceItem item;
        repeat (num_reads) begin
            item = FIFO_Read_BufferReadSequenceItem::type_id::create("item");
            start_item(item);
            item.rena_delay = 0;
            finish_item(item);
        end
    endtask : body

endclass : FIFO_Read_BufferReadSequence


//---------------------------------------------------------------------------
// Backpressure Read Sequence (randomised read timing)
//---------------------------------------------------------------------------
class FIFO_Read_BufferBackpressureReadSequence extends uvm_sequence #(FIFO_Read_BufferReadSequenceItem);
    typedef FIFO_Read_BufferBackpressureReadSequence this_type_t;
    `uvm_object_utils(FIFO_Read_BufferBackpressureReadSequence)

    int num_reads = 200;

    function new(string name = "FIFO_Read_BufferBackpressureReadSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        FIFO_Read_BufferReadSequenceItem item;
        repeat (num_reads) begin
            item = FIFO_Read_BufferReadSequenceItem::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("FIFO_Read_BufferBackpressureReadSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : FIFO_Read_BufferBackpressureReadSequence
`endif // __FIFO_READ_BUFFERSEQUENCE__SVH
