`ifndef __ASYNCHRONOUSFIFOSEQUENCER__SVH
    `define __ASYNCHRONOUSFIFOSEQUENCER__SVH
//-----------------------------------------------------------------------------
// Sequencers — simple typedefs, no custom functionality needed.
//-----------------------------------------------------------------------------
typedef uvm_sequencer #(AsynchronousFIFOWriteSequenceItem) AsynchronousFIFOWriteSequencer;
typedef uvm_sequencer #(AsynchronousFIFOReadSequenceItem)  AsynchronousFIFOReadSequencer;
`endif // __ASYNCHRONOUSFIFOSEQUENCER__SVH
