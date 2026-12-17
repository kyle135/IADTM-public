// Author: Kyle D. Gilsdorf
`ifndef __FIFO_SYNCHRONOUS_SEQUENCER__SVH
    `define __FIFO_SYNCHRONOUS_SEQUENCER__SVH
//-----------------------------------------------------------------------------
// Sequencers — simple typedefs, no custom functionality needed.
//-----------------------------------------------------------------------------
typedef uvm_sequencer #(fifo_synchronous_write_sequence_item) fifo_synchronous_write_sequencer;
typedef uvm_sequencer #(fifo_synchronous_read_sequence_item)  fifo_synchronous_read_sequencer;
`endif // __FIFO_SYNCHRONOUS_SEQUENCER__SVH
