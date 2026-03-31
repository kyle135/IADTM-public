`ifndef __FIFOTOBRAMSEQUENCE__SVH
    `define __FIFOTOBRAMSEQUENCE__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Sequences for the fifo_to_bram testbench.
//
//              FIFOToBRAMDirectedWriteSequence — boundary / corner-case data.
//
//              FIFOToBRAMRandomWriteSequence — configurable number of random
//              data items pushed into the emulated FIFO.
//-----------------------------------------------------------------------------

//---------------------------------------------------------------------------
// Directed Write Sequence
//---------------------------------------------------------------------------
class FIFOToBRAMDirectedWriteSequence extends uvm_sequence #(fifo_to_bram_write_sequence_item);
    typedef FIFOToBRAMDirectedWriteSequence this_type_t;
    `uvm_object_utils(FIFOToBRAMDirectedWriteSequence)

    int num_items = 0;

    function new(string name = "FIFOToBRAMDirectedWriteSequence");
        super.new(name);
    endfunction : new

    task send(bit [31:0] _rdata);
        fifo_to_bram_write_sequence_item item;
        item = fifo_to_bram_write_sequence_item::type_id::create("item");
        start_item(item);
        item.rdata = _rdata;
        finish_item(item);
        num_items++;
    endtask : send

    virtual task body();
        // ── Boundary values ─────────────────────────────────────
        send(32'h0000_0000);
        send(32'hFFFF_FFFF);
        send(32'hAAAA_AAAA);
        send(32'h5555_5555);
        send(32'h8000_0000);
        send(32'h0000_0001);
        send(32'h7FFF_FFFF);
        send(32'hDEAD_BEEF);

        // ── Walking ones ────────────────────────────────────────
        for (int i = 0; i < 32; i++)
            send(32'h0000_0001 << i);

    endtask : body

endclass : FIFOToBRAMDirectedWriteSequence


//---------------------------------------------------------------------------
// Random Write Sequence
//---------------------------------------------------------------------------
class FIFOToBRAMRandomWriteSequence extends uvm_sequence #(fifo_to_bram_write_sequence_item);
    typedef FIFOToBRAMRandomWriteSequence this_type_t;
    `uvm_object_utils(FIFOToBRAMRandomWriteSequence)

    int num_writes = 200;

    function new(string name = "FIFOToBRAMRandomWriteSequence");
        super.new(name);
    endfunction : new

    virtual task body();
        fifo_to_bram_write_sequence_item item;
        repeat (num_writes) begin
            item = fifo_to_bram_write_sequence_item::type_id::create("item");
            start_item(item);
            if (!item.randomize())
                `uvm_error("FIFOToBRAMRandomWriteSequence", "Randomisation failed")
            finish_item(item);
        end
    endtask : body

endclass : FIFOToBRAMRandomWriteSequence
`endif // __FIFOTOBRAMSEQUENCE__SVH
