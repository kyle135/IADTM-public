//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  alu_sequencer
// Description:
// · The sequencer receives handles to transactions from one or more sequences, and routes them
//   to a driver.
// · Arbitrates transactions from multiple sequences.
// · Almost never extended.
//-----------------------------------------------------------------------------
`ifndef __ALU_SEQUENCER__SVH
    `define __ALU_SEQUENCER__SVH
typedef uvm_sequencer #( alu_sequence_item) alu_sequencer;
`endif // __ALU_SEQUENCER__SVH