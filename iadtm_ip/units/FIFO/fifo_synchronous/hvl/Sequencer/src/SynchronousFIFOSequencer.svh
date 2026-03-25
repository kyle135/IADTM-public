`ifndef __SYNCHRONOUSFIFOSEQUENCER__SVH
    `define __SYNCHRONOUSFIFOSEQUENCER__SVH
//-----------------------------------------------------------------------------
// Sequencers — simple typedefs, no custom functionality needed.
//-----------------------------------------------------------------------------
typedef uvm_sequencer #(SynchronousFIFOWriteSequenceItem) SynchronousFIFOWriteSequencer;
typedef uvm_sequencer #(SynchronousFIFOReadSequenceItem)  SynchronousFIFOReadSequencer;
`endif // __SYNCHRONOUSFIFOSEQUENCER__SVH
