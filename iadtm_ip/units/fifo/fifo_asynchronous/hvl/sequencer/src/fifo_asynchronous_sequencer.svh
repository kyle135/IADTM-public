// Author: Kyle D. Gilsdorf
`ifndef __FIFO_ASYNCHRONOUS_SEQUENCER__SVH
    `define __FIFO_ASYNCHRONOUS_SEQUENCER__SVH
//-----------------------------------------------------------------------------
// Sequencers — simple typedefs, no custom functionality needed.
//-----------------------------------------------------------------------------
typedef uvm_sequencer #(fifo_asynchronous_write_sequence_item) fifo_asynchronous_write_sequencer;
typedef uvm_sequencer #(fifo_asynchronous_read_sequence_item)  fifo_asynchronous_read_sequencer;
`endif // __FIFO_ASYNCHRONOUS_SEQUENCER__SVH
