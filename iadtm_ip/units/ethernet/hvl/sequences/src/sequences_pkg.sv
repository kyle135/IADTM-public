//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        sequences_pkg.sv
// Description: Ethernet MAC UVM sequences package.
//              Provides base sequences that compose the packet transaction types
//              defined in transactions_pkg into MAC-level stimulus. Each sequence
//              sends one or more frames through the DUT's transmit path.
//---------------------------------------------------------------------------------------
package sequences_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    import transactions_pkg::*;

    //-------------------------------------------------------------------------
    // eth_base_seq
    //   Abstract base class. Subclasses override body() to send specific
    //   frame patterns. Provides common sequencer handle and helper task.
    //-------------------------------------------------------------------------
    class eth_base_seq extends uvm_sequence #(ip4_eth_packet);

        `uvm_object_utils(eth_base_seq)

        function new(string name = "eth_base_seq");
            super.new(name);
        endfunction : new

        // Override in subclasses to define the packet stream.
        virtual task body();
        endtask : body

    endclass : eth_base_seq

    //-------------------------------------------------------------------------
    // eth_unicast_seq
    //   Sends N unicast IPv4 Ethernet frames with random payload.
    //-------------------------------------------------------------------------
    class eth_unicast_seq extends eth_base_seq;

        `uvm_object_utils(eth_unicast_seq)

        int unsigned num_frames = 8;

        function new(string name = "eth_unicast_seq");
            super.new(name);
        endfunction : new

        virtual task body();
            ip4_eth_packet pkt;
            repeat (num_frames) begin
                pkt = ip4_eth_packet::type_id::create("pkt");
                start_item(pkt);
                if (!pkt.randomize()) begin
                    `uvm_fatal("ETH_SEQ", "Failed to randomize ip4_eth_packet")
                end
                finish_item(pkt);
            end
        endtask : body

    endclass : eth_unicast_seq

    //-------------------------------------------------------------------------
    // eth_broadcast_seq
    //   Sends N broadcast frames (destination MAC = FF:FF:FF:FF:FF:FF).
    //-------------------------------------------------------------------------
    class eth_broadcast_seq extends eth_base_seq;

        `uvm_object_utils(eth_broadcast_seq)

        int unsigned num_frames = 4;

        function new(string name = "eth_broadcast_seq");
            super.new(name);
        endfunction : new

        virtual task body();
            ip4_eth_packet pkt;
            repeat (num_frames) begin
                pkt = ip4_eth_packet::type_id::create("pkt");
                start_item(pkt);
                if (!pkt.randomize() with { pkt.dst_mac == 48'hFF_FF_FF_FF_FF_FF; }) begin
                    `uvm_fatal("ETH_SEQ", "Failed to randomize broadcast ip4_eth_packet")
                end
                finish_item(pkt);
            end
        endtask : body

    endclass : eth_broadcast_seq

endpackage : sequences_pkg
