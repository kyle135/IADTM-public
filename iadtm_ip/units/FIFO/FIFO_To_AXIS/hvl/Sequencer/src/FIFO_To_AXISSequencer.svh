`ifndef __FIFO_TO_AXISSEQUENCER__SVH
    `define __FIFO_TO_AXISSEQUENCER__SVH
//-----------------------------------------------------------------------------
// Sequencers — simple typedefs, no custom functionality needed.
//-----------------------------------------------------------------------------
typedef uvm_sequencer #(FIFO_To_AXISWriteSequenceItem) FIFO_To_AXISWriteSequencer;
typedef uvm_sequencer #(FIFO_To_AXISReadSequenceItem)  FIFO_To_AXISReadSequencer;
`endif // __FIFO_TO_AXISSEQUENCER__SVH
