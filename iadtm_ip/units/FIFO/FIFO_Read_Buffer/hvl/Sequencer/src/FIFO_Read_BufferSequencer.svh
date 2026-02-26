`ifndef __FIFO_READ_BUFFERSEQUENCER__SVH
    `define __FIFO_READ_BUFFERSEQUENCER__SVH
//-----------------------------------------------------------------------------
// Sequencers — simple typedefs, no custom functionality needed.
//-----------------------------------------------------------------------------
typedef uvm_sequencer #(FIFO_Read_BufferWriteSequenceItem) FIFO_Read_BufferWriteSequencer;
typedef uvm_sequencer #(FIFO_Read_BufferReadSequenceItem)  FIFO_Read_BufferReadSequencer;
`endif // __FIFO_READ_BUFFERSEQUENCER__SVH
