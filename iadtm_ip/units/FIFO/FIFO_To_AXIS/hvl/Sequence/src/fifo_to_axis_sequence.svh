`ifndef __FIFO_TO_AXISSEQUENCE__SVH
    `define __FIFO_TO_AXISSEQUENCE__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Write and Read sequences for the fifo_to_axis testbench.
//
//              FIFO_To_AXISDirectedWriteSequence — boundary / corner-case
//              write vectors.
//
//              FIFO_To_AXISRandomWriteSequence — configurable number of
//              fully random write vectors.
//
//              FIFO_To_AXISReadSequence — issues a configurable number of
//              AXI-Stream read-acceptance requests (tready).
//
//              FIFO_To_AXISBackpressureReadSequence — randomised tready
//              toggling for backpressure stress testing.
//-----------------------------------------------------------------------------

//---------------------------------------------------------------------------
// Directed Write Sequence
//---------------------------------------------------------------------------
class FIFO_To_AXISDirectedWriteSequence extends uvm_sequence #(fifo_to_axis_write_sequence_item);
    typedef FIFO_To_AXISDirectedWriteSequence this_type_t;
    `uvm_object_utils(FIFO_To_AXISDirectedWriteSequence)

    int num_items = 0;

    function new(string name = "FIFO_To_AXISDirectedWriteSequence");
        super.new(name);
    endfunction : new

    task send(bit [31:0] _wdat);
        fifo_to_axis_write_sequence_item item;
        item = fifo_to_axis_write_sequence_item::type_id::create("item");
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

endclass : FIFO_To_AXISDirectedWriteSequence


//---------------------------------------------------------------------------
// Random Write Sequence
//---------------------------------------------------------------------------
class FIFO_To_AXISRandomWriteSequence extends uvm_sequence #(fifo_to_axis_write_sequence_item);
    typedef FIFO_To_AXISRandomWriteSequence this_type_t;
    `uvm_object_utils(FIFO_To_AXISRandomWriteSequence)

    int num_writes = 200;

    function new(string name = "FIFO_To_AXISRandomWriteSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        fifo_to_axis_write_sequence_item item;
        repeat (num_writes) begin
            item = fifo_to_axis_write_sequence_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("FIFO_To_AXISRandomWriteSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : FIFO_To_AXISRandomWriteSequence


//---------------------------------------------------------------------------
// Read Sequence (always-ready AXI-Stream slave)
//---------------------------------------------------------------------------
class FIFO_To_AXISReadSequence extends uvm_sequence #(fifo_to_axis_read_sequence_item);
    typedef FIFO_To_AXISReadSequence this_type_t;
    `uvm_object_utils(FIFO_To_AXISReadSequence)

    int num_reads = 200;

    function new(string name = "FIFO_To_AXISReadSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        fifo_to_axis_read_sequence_item item;
        repeat (num_reads) begin
            item = fifo_to_axis_read_sequence_item::type_id::create("item");
            start_item(item);
            item.tready       = 1'b1;
            item.tready_delay = 0;
            finish_item(item);
        end
    endtask : body

endclass : FIFO_To_AXISReadSequence


//---------------------------------------------------------------------------
// Backpressure Read Sequence (randomised tready toggling)
//---------------------------------------------------------------------------
class FIFO_To_AXISBackpressureReadSequence extends uvm_sequence #(fifo_to_axis_read_sequence_item);
    typedef FIFO_To_AXISBackpressureReadSequence this_type_t;
    `uvm_object_utils(FIFO_To_AXISBackpressureReadSequence)

    int num_reads = 200;

    function new(string name = "FIFO_To_AXISBackpressureReadSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        fifo_to_axis_read_sequence_item item;
        repeat (num_reads) begin
            item = fifo_to_axis_read_sequence_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("FIFO_To_AXISBackpressureReadSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : FIFO_To_AXISBackpressureReadSequence
`endif // __FIFO_TO_AXISSEQUENCE__SVH
