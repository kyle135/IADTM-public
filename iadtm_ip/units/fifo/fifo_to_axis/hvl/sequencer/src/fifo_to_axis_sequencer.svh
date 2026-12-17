// Author: Kyle D. Gilsdorf
`ifndef __FIFO_TO_AXISSEQUENCER__SVH
    `define __FIFO_TO_AXISSEQUENCER__SVH
//-----------------------------------------------------------------------------
// Sequencers — simple typedefs, no custom functionality needed.
//-----------------------------------------------------------------------------
typedef uvm_sequencer #(fifo_to_axis_write_sequence_item) FIFO_To_AXISWriteSequencer;
typedef uvm_sequencer #(fifo_to_axis_read_sequence_item)  FIFO_To_AXISReadSequencer;
`endif // __FIFO_TO_AXISSEQUENCER__SVH
