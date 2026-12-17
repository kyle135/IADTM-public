//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// Module Name: apb_sequencer
// Description:
// · The sequencer receives handles to transactions from one or more sequences, and routes them
//   to a driver.
// · Arbitrates transactions from multiple sequences.
// · Almost never extended.
//-----------------------------------------------------------------------------
`ifndef __APBSEQUENCER__SVH
    `define __APBSEQUENCER__SVH
typedef uvm_sequencer #(apb_sequence_item) apb_sequencer;
`endif // __APBSEQUENCER__SVH