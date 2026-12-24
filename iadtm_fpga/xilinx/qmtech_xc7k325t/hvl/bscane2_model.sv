//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        bscane2_model.sv
//  Module:      BSCANE2
//  Description:
//      Simulation model of the 7-series BSCANE2, with tasks that a bench calls to scan
//      it the way the TAP would: select() and deselect() are Update-IR with this
//      instruction and with another one, scan() a whole DR scan. A register's bits come
//      out bit 0 first, as from scan_dr_hw_jtag. transfer() is a scan of any length with
//      data in as well: the bits of tdi_q in, as many out into tdo_q.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module BSCANE2
#(  parameter integer     JTAG_CHAIN = 1,       // USER instruction, 1 to 4 (not used here)
    parameter real        TCK_NS     = 66.0     // TCK period: 15 MHz
)  (output logic          CAPTURE,
    output logic          DRCK,
    output logic          RESET,
    output logic          RUNTEST,
    output logic          SEL,
    output logic          SHIFT,
    output logic          TCK,
    output logic          TDI,
    output logic          TMS,
    output logic          UPDATE,
    input  wire           TDO
);
    initial begin
        CAPTURE = 1'b0; DRCK = 1'b0; RESET = 1'b0; RUNTEST = 1'b0; SEL = 1'b0;
        SHIFT   = 1'b0; TCK  = 1'b0; TDI   = 1'b0; TMS     = 1'b0; UPDATE = 1'b0;
    end

    task automatic select();
        SEL = 1'b1;
    endtask

    task automatic deselect();
        SEL = 1'b0;
        #(4.0 * TCK_NS);
    endtask

    // Called right after select(): Capture-DR's edge comes 2.5 TCKs after Update-IR.
    task automatic scan(input int bits, output logic [511:0] data);
        data = '0;
        #(2.0 * TCK_NS);
        CAPTURE = 1'b1;
        #(0.5 * TCK_NS) DRCK = 1'b1;
        #(0.5 * TCK_NS) DRCK = 1'b0;
        CAPTURE = 1'b0;
        SHIFT   = 1'b1;
        for (int i = 0; i < bits; i++) begin
            #(0.5 * TCK_NS) data[i] = TDO;
            DRCK = 1'b1;
            #(0.5 * TCK_NS) DRCK = 1'b0;
        end
        SHIFT  = 1'b0;
        #(0.5 * TCK_NS) UPDATE = 1'b1;
        #(0.5 * TCK_NS) UPDATE = 1'b0;
    endtask

    logic tdi_q [$];
    logic tdo_q [$];
    real  tck_ns = TCK_NS;                      // A bench may change it
    task automatic transfer();
        tdo_q.delete();
        #(2.0 * tck_ns);
        CAPTURE = 1'b1;
        #(0.5 * tck_ns) DRCK = 1'b1;
        #(0.5 * tck_ns) DRCK = 1'b0;
        CAPTURE = 1'b0;
        SHIFT   = 1'b1;
        while (tdi_q.size() > 0) begin
            TDI = tdi_q.pop_front();
            #(0.5 * tck_ns) tdo_q.push_back(TDO);
            DRCK = 1'b1;
            #(0.5 * tck_ns) DRCK = 1'b0;
        end
        SHIFT  = 1'b0;
        TDI    = 1'b0;
        #(0.5 * tck_ns) UPDATE = 1'b1;
        #(0.5 * tck_ns) UPDATE = 1'b0;
    endtask
endmodule : BSCANE2
`default_nettype wire
