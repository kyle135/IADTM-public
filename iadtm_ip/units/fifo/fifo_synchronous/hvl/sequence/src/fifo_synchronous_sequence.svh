`ifndef __FIFO_SYNCHRONOUS_SEQUENCE__SVH
    `define __FIFO_SYNCHRONOUS_SEQUENCE__SVH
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
class fifo_synchronous_directed_write_sequence extends uvm_sequence #(fifo_synchronous_write_sequence_item);
    typedef fifo_synchronous_directed_write_sequence this_type_t;
    `uvm_object_utils(fifo_synchronous_directed_write_sequence)

    localparam int NUM_WALKING  = 32;                // walking-one patterns
    localparam int NUM_PATTERNS = 8 + NUM_WALKING;   // items body() sends

    int num_items = 0;

    function new(string name = "fifo_synchronous_directed_write_sequence");
        super.new(name);
    endfunction : new

    task send(bit [31:0] _wdat);
        fifo_synchronous_write_sequence_item item;
        item = fifo_synchronous_write_sequence_item::type_id::create("item");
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
        for (int i = 0; i < NUM_WALKING; i++)
            send(32'h0000_0001 << i);

    endtask : body

endclass : fifo_synchronous_directed_write_sequence


//---------------------------------------------------------------------------
// Random Write Sequence
//---------------------------------------------------------------------------
class fifo_synchronous_random_write_sequence extends uvm_sequence #(fifo_synchronous_write_sequence_item);
    typedef fifo_synchronous_random_write_sequence this_type_t;
    `uvm_object_utils(fifo_synchronous_random_write_sequence)

    int num_writes = 200;

    function new(string name = "fifo_synchronous_random_write_sequence");
        super.new(name);
    endfunction : new

    virtual task body();
        fifo_synchronous_write_sequence_item item;
        repeat (num_writes) begin
            item = fifo_synchronous_write_sequence_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("fifo_synchronous_random_write_sequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : fifo_synchronous_random_write_sequence


//---------------------------------------------------------------------------
// Read Sequence (always-ready)
//---------------------------------------------------------------------------
class fifo_synchronous_read_sequence extends uvm_sequence #(fifo_synchronous_read_sequence_item);
    typedef fifo_synchronous_read_sequence this_type_t;
    `uvm_object_utils(fifo_synchronous_read_sequence)

    int num_reads = 200;

    function new(string name = "fifo_synchronous_read_sequence");
        super.new(name);
    endfunction : new

    virtual task body();
        fifo_synchronous_read_sequence_item item;
        repeat (num_reads) begin
            item = fifo_synchronous_read_sequence_item::type_id::create("item");
            start_item(item);
            item.rena       = 1'b1;
            item.rena_delay = 0;
            finish_item(item);
        end
    endtask : body

endclass : fifo_synchronous_read_sequence


//---------------------------------------------------------------------------
// Backpressure Read Sequence (randomised rena toggling)
//---------------------------------------------------------------------------
class fifo_synchronous_backpressure_read_sequence extends uvm_sequence #(fifo_synchronous_read_sequence_item);
    typedef fifo_synchronous_backpressure_read_sequence this_type_t;
    `uvm_object_utils(fifo_synchronous_backpressure_read_sequence)

    int num_reads = 200;

    function new(string name = "fifo_synchronous_backpressure_read_sequence");
        super.new(name);
    endfunction : new

    // num_reads counts reads, not items: about one item in five is an idle clock (rena = 0),
    // and stopping after num_reads items left the writer stalled on a full FIFO.
    virtual task body();
        fifo_synchronous_read_sequence_item item;
        int reads = 0;
        while (reads < num_reads) begin
            item = fifo_synchronous_read_sequence_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("fifo_synchronous_backpressure_read_sequence", "Randomisation failed")
            finish_item(item);
            if (item.rena) reads++;
        end
    endtask : body

endclass : fifo_synchronous_backpressure_read_sequence
`endif // __FIFO_SYNCHRONOUS_SEQUENCE__SVH
