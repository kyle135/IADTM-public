`ifndef __SYNCHRONOUSFIFOSEQUENCER__SVH
    `define __SYNCHRONOUSFIFOSEQUENCER__SVH
//-----------------------------------------------------------------------------
// Sequencers — simple typedefs, no custom functionality needed.
//-----------------------------------------------------------------------------
typedef uvm_sequencer #(synchronous_fifo_write_sequence_item) SynchronousFIFOWriteSequencer;
typedef uvm_sequencer #(synchronous_fifo_read_sequence_item)  SynchronousFIFOReadSequencer;
`endif // __SYNCHRONOUSFIFOSEQUENCER__SVH
