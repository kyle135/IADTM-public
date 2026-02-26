`ifndef __FIFOWRITEBUFFERSEQUENCER__SVH
    `define __FIFOWRITEBUFFERSEQUENCER__SVH
//-----------------------------------------------------------------------------
// Sequencers — simple typedefs, no custom functionality needed.
//-----------------------------------------------------------------------------
typedef uvm_sequencer #(FIFOWriteBufferWriteSequenceItem) FIFOWriteBufferWriteSequencer;
typedef uvm_sequencer #(FIFOWriteBufferReadSequenceItem)  FIFOWriteBufferReadSequencer;
`endif // __FIFOWRITEBUFFERSEQUENCER__SVH
