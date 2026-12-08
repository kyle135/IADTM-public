//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        ch7301c_init_tb.sv
// Module:      ch7301c_init_tb
// Description: Direct (non-UVM) self-checking testbench for ch7301c_init.
//
//              Captures the raw I2C waveform the DUT drives into an event
//              array during simulation, then decodes and checks it in a
//              single sequential pass after the run completes. An i2c_slave
//              at 0x76 ACKs every byte: i2c_master ends a transaction on a
//              NACK, so with no slave on the bus each register write would
//              stop after its address byte.
//
//              An earlier version of this testbench used a reactive
//              slave-BFM state machine (driving real ACKs on every byte)
//              that had a real edge-race bug of its own - it resumed
//              bit-sampling one SCL pulse too early after each byte,
//              silently capturing the ACK bit as bit 0 of the next byte.
//              Caught by independently decoding a raw waveform trace in
//              Python during development and comparing against the
//              reactive BFM's (wrong) result, not by re-reading the BFM
//              code closely enough to spot it. This capture-then-decode
//              structure is a direct port of that same successful
//              from-scratch Python decode into self-contained Verilog,
//              since it is far less prone to the kind of race the reactive
//              version hit (no logic here reacts to what happened on the
//              immediately preceding edge - it only appends to a flat
//              event log, and all the assembly happens later, once, on a
//              medium the tester can pause and re-derive by hand).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module ch7301c_init_tb;

    reg clk = 1'b0;
    reg rst_n;
    reg start;
    wire done, bus_err;
    wire scl_oen, sda_oen;

    always #5 clk = ~clk;

    wire slv_sda_oen;
    tri  scl_bus;
    tri  sda_bus;
    assign scl_bus = scl_oen ? 1'bz : 1'b0;
    assign sda_bus = (sda_oen && slv_sda_oen) ? 1'bz : 1'b0;
    pullup pu_scl(scl_bus);
    pullup pu_sda(sda_bus);

    ch7301c_init u_dut (
        .i_clk      ( clk      ),
        .i_rst_n    ( rst_n    ),
        .i_start    ( start    ),
        .o_done     ( done     ),
        .o_bus_err  ( bus_err  ),
        .o_scl_oen  ( scl_oen  ),
        .i_scl_in   ( scl_bus  ),
        .o_sda_oen  ( sda_oen  ),
        .i_sda_in   ( sda_bus  )
    );

    // The CH7301C's I2C address, as an ACK-only slave.
    i2c_slave u_slave (
        .i_clk         ( clk          ),
        .i_rst_n       ( rst_n        ),
        .i_dev_addr    ( 7'h76        ),
        .i_gen_call_en ( 1'b0         ),
        .i_scl         ( scl_bus      ),
        .i_sda         ( sda_bus      ),
        .o_scl_oen     ( /* unused */ ),
        .o_sda_oen     ( slv_sda_oen  ),
        .o_rx_valid    ( /* unused */ ),
        .o_rx_data     ( /* unused */ ),
        .o_tx_pop      ( /* unused */ ),
        .i_tx_data     ( 8'h00        ),
        .i_stall       ( 1'b0         ),
        .o_addr_match  ( /* unused */ ),
        .o_gen_call    ( /* unused */ )
    );

    //-----------------------------------------------------------------------------------
    // Event log: 'S'=START, 'P'=STOP, '0'/'1'=a bit sampled on an SCL rising
    // edge (includes ACK bits - the decode pass below knows to skip them).
    //-----------------------------------------------------------------------------------
    localparam int MAX_EVENTS = 512;
    reg [7:0] event_log [0:MAX_EVENTS-1];
    integer   event_cnt = 0;

    // Single clk-synchronized sampler, not multiple independent
    // negedge/posedge-triggered blocks racing on a shared array: SCL_DIV=250
    // means SCL/SDA are quasi-static relative to clk (10ns), so sampling
    // once per clk edge and comparing to the previous sample has ample
    // margin, and (unlike the multi-block version) has no delta-cycle
    // ordering hazard between independent triggers - the exact class of bug
    // that made the earlier reactive-BFM version of this testbench wrong.
    reg r_scl_prev, r_sda_prev;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_scl_prev <= 1'b1;
            r_sda_prev <= 1'b1;
        end
        else begin
            r_scl_prev <= scl_bus;
            r_sda_prev <= sda_bus;
            if (event_cnt < MAX_EVENTS) begin
                if (r_sda_prev && !sda_bus && scl_bus) begin
                    event_log[event_cnt] <= "S"; event_cnt <= event_cnt + 1;
                end
                else if (!r_sda_prev && sda_bus && scl_bus) begin
                    event_log[event_cnt] <= "P"; event_cnt <= event_cnt + 1;
                end
                else if (!r_scl_prev && scl_bus) begin
                    event_log[event_cnt] <= sda_bus ? "1" : "0"; event_cnt <= event_cnt + 1;
                end
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Test sequence + decode/check
    //-----------------------------------------------------------------------------------
    reg [7:0] exp_addr [0:4];
    reg [7:0] exp_data [0:4];
    integer   errors;
    integer   nacks;
    integer   i, txn, bitpos;
    reg [7:0] byte0, byte1, byte2;

    initial begin
        exp_addr[0] = 8'h49; exp_data[0] = 8'hC0;
        exp_addr[1] = 8'h21; exp_data[1] = 8'h09;
        exp_addr[2] = 8'h33; exp_data[2] = 8'h08;
        exp_addr[3] = 8'h34; exp_data[3] = 8'h16;
        exp_addr[4] = 8'h36; exp_data[4] = 8'h60;
        errors = 0;
        nacks  = 0;

        #1 rst_n = 1'b0;
        start = 1'b0;
        repeat (3) @(posedge clk);
        #1 rst_n = 1'b1;
        repeat (2) @(posedge clk);

        start = 1'b1;
        @(posedge clk);
        start = 1'b0;

        wait (done);
        @(posedge clk);

        if (bus_err) begin
            errors = errors + 1;
            $display("ch7301c_init_tb: DUT reported a bus error");
        end

        // Decode: expect exactly 5 transactions, each
        //   S <8 bits addr+W> <ack> <8 bits regaddr> <ack> <8 bits regdata> <ack> P
        i = 0;
        for (txn = 0; txn < 5; txn = txn + 1) begin
            if (i >= event_cnt || event_log[i] != "S") begin
                errors = errors + 1;
                $display("ch7301c_init_tb: txn %0d: expected START, got log[%0d]=%s (event_cnt=%0d)",
                          txn, i, event_log[i], event_cnt);
                i = i + 1;
            end
            else begin
                i = i + 1;
                // address+W byte
                byte0 = 8'd0;
                for (bitpos = 0; bitpos < 8; bitpos = bitpos + 1) begin
                    byte0 = {byte0[6:0], (event_log[i] == "1")};
                    i = i + 1;
                end
                if (event_log[i] != "0") nacks = nacks + 1;
                i = i + 1; // ACK bit
                // register address byte
                byte1 = 8'd0;
                for (bitpos = 0; bitpos < 8; bitpos = bitpos + 1) begin
                    byte1 = {byte1[6:0], (event_log[i] == "1")};
                    i = i + 1;
                end
                if (event_log[i] != "0") nacks = nacks + 1;
                i = i + 1; // ACK bit
                // register data byte
                byte2 = 8'd0;
                for (bitpos = 0; bitpos < 8; bitpos = bitpos + 1) begin
                    byte2 = {byte2[6:0], (event_log[i] == "1")};
                    i = i + 1;
                end
                if (event_log[i] != "0") nacks = nacks + 1;
                i = i + 1; // ACK bit
                // STOP setup drives SCL high one cycle before SDA actually
                // rises (real I2C: SCL low+SDA low -> SCL rises -> SDA
                // rises = STOP); that SCL rising edge looks like an SDA=0
                // "bit" to the capture logic above even though it isn't
                // one - skip it here rather than miscounting the STOP.
                i = i + 1;

                if (byte0 !== 8'hEC) begin // {7'h76, W=0}
                    errors = errors + 1;
                    $display("ch7301c_init_tb: txn %0d: address+W byte = %02h, expected ec", txn, byte0);
                end
                if (byte1 !== exp_addr[txn] || byte2 !== exp_data[txn]) begin
                    errors = errors + 1;
                    $display("ch7301c_init_tb: txn %0d: MISMATCH - expected [%02h]=%02h got [%02h]=%02h",
                              txn, exp_addr[txn], exp_data[txn], byte1, byte2);
                end

                if (i >= event_cnt || event_log[i] != "P") begin
                    errors = errors + 1;
                    $display("ch7301c_init_tb: txn %0d: expected STOP, got log[%0d]=%s", txn, i, event_log[i]);
                end
                i = i + 1;
            end
        end

        if (nacks != 0) begin
            errors = errors + 1;
            $display("ch7301c_init_tb: %0d byte(s) were NACKed", nacks);
        end

        if (errors == 0)
            $display("[ch7301c_init_tb] SIMULATION PASS - all 5 register writes verified");
        else
            $display("[ch7301c_init_tb] SIMULATION FAIL - %0d error(s)", errors);
        $finish;
    end

    // Safety timeout. SCL_DIV=250 in the DUT's i2c_master instance means
    // each SCL half-period is 250 clk cycles; 5 register writes (2 bytes
    // each, ~20 SCL half-periods per byte pair including START/ACKs/STOP)
    // need on the order of 60-70k clk cycles - budget generously above that.
    initial begin
        #2000000;
        $display("[ch7301c_init_tb] SIMULATION FAIL - timeout waiting for done");
        $finish;
    end

endmodule : ch7301c_init_tb
