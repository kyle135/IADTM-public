`ifndef __ASYNCHRONOUSFIFOSEQUENCER__SVH
    `define __ASYNCHRONOUSFIFOSEQUENCER__SVH
//-----------------------------------------------------------------------------
// Sequencers — simple typedefs, no custom functionality needed.
//-----------------------------------------------------------------------------
typedef uvm_sequencer #(asynchronous_fifo_write_sequence_item) AsynchronousFIFOWriteSequencer;
typedef uvm_sequencer #(asynchronous_fifo_read_sequence_item)  AsynchronousFIFOReadSequencer;
`endif // __ASYNCHRONOUSFIFOSEQUENCER__SVH
