//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital to Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        spi_nor_model.sv
// Module:      spi_nor_model
// Description: Pin-level SPI NOR flash model for spi_master's extended-SPI reads
//              (1-1-1, 1-1-4, 1-4-4, with dummy clocks) and its writes, in SPI mode 0 or 3.
//
//              The flash latches its inputs on rising SCLK and shifts data out on falling
//              SCLK. The bench gives it each transaction's protocol on the cfg_* inputs
//              before CS falls (the master does not decode opcodes): address lanes (0 = no
//              address, 1 or 4; 32-bit address), data lanes (0 = no data phase, 1 or 4),
//              dummy clocks, and whether the data phase is a write (master to flash on
//              DQ0). Read data is the byte stream mem_byte(address), mem_byte(address + 1),
//              ... for as long as CS stays low, so a held burst continues it.
//
//              The master's lanes come in as values and output enables (m_io, m_oe); the
//              flash's go out the same way (f_io, f_oe), and the bench resolves them. The
//              model counts as a violation:
//                - the master and the flash driving the same lane (contention);
//                - the flash sampling a lane that the master does not drive;
//                - W#/HOLD# (DQ2/DQ3) not driven high while the flash samples during a
//                  single-lane phase (command, single-lane address, the dummy clocks and
//                  data phase of a single-lane command);
//                - on the dummy clocks: a lane not driven high (DQ0, DQ2, DQ3, and DQ1 too
//                  after a quad address: the mode bits / XIP confirmation must be 1s),
//                  except on the last dummy clock of a quad read, where every master lane
//                  must be released (a full clock before the flash drives);
//                - a sampled master lane changing within MARGIN of the sampling edge
//                  (setup/hold), and SCLK rising within MARGIN of CS falling or rising;
//                - a command other than cfg_cmd.
//              Read data is valid on the bus only from TV after the falling edge until
//              MARGIN after the next rising edge, and inverted outside that window, so a
//              master that samples on the wrong edge reads wrong data. The flash stops
//              driving TDIS after CS rises.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module spi_nor_model
#(  parameter real HALF = 30.0,             // SCLK half period (ns); the margins scale with it
    parameter real TDIS = 1.0               // output disable time after CS rises (ns)
)  (
    input  wire        sclk,
    input  wire        cs_n,
    input  wire [3:0]  m_io,                // master lane values
    input  wire [3:0]  m_oe,                // master lane output enables
    output logic [3:0] f_io,                // flash lane values
    output logic [3:0] f_oe,                // flash lane output enables
    //-----------------------------------------------------------------------------------
    // Protocol of the next transaction (set while CS is high)
    //-----------------------------------------------------------------------------------
    input  wire [7:0]  cfg_cmd,             // expected command
    input  wire [2:0]  cfg_adr_lanes,       // 0 = no address, 1 or 4
    input  wire [2:0]  cfg_dat_lanes,       // 0 = no data phase, 1 or 4
    input  wire [4:0]  cfg_dummy,           // dummy clocks before the data phase
    input  wire        cfg_write,           // data phase is a write on DQ0
    //-----------------------------------------------------------------------------------
    // Observations
    //-----------------------------------------------------------------------------------
    output int           n_cs,              // CS assertions so far
    output int           n_rise,            // rising SCLK edges in the latest transaction
    output logic [7:0]   rx_cmd,            // command received
    output logic [31:0]  rx_adr,            // address received
    output logic [127:0] rx_wdata,          // last 128 write-data bits (DQ0), latest in [0]
    output int           n_viol             // violations so far
);
    localparam real     MARGIN = HALF / 4.0;    // stability around each sampling edge
    localparam real     TV     = HALF / 10.0;   // output delay after the falling edge
    localparam realtime SETTLE = 0.001;         // observe 1 ps after an event

    function automatic logic [7:0] mem_byte(input logic [31:0] a);
        return (a[7:0] * 8'd37) ^ a[15:8] ^ {a[18:16], 5'b10101} ^ 8'h3C;
    endfunction

    //-----------------------------------------------------------------------------------
    // State
    //-----------------------------------------------------------------------------------
    logic       cs_s       = 1'b1;          // settled CS
    int         adr_clks   = 0;             // address clocks of this command
    int         dat_start  = 1 << 30;       // rising edge index where the data phase begins
    logic       sampled    = 1'b0;          // a rising edge has been sampled since CS fell
    realtime    t_rise     = 0;             // latest rising edge
    realtime    t_cs_fall  = 0;
    logic [3:0] samp_mask  = '0;            // master lanes sampled at the latest rising edge
    logic [1:0] lane_s [4];                 // settled {oe, value} of each master lane
    realtime    t_chg  [4];                 // when each master lane last changed
    logic [3:0] f_unit     = '0;            // value being output (before the validity window)

    initial begin
        f_io = '0; f_oe = '0; n_cs = 0; n_rise = 0; n_viol = 0;
        rx_cmd = '0; rx_adr = '0; rx_wdata = '0;
        for (int i = 0; i < 4; i++) begin
            lane_s[i] = 2'b00;
            t_chg[i]  = 0;
        end
    end

    task automatic violation(input string what);
        n_viol++;
        if (n_viol <= 5) $display("[VIOL] spi_nor_model (half %0.1f ns): %s @%0t", HALF, what, $realtime);
    endtask

    // Master lanes: record settled changes and check hold against the latest sample
    always @(m_io or m_oe) begin
        #(SETTLE);
        for (int i = 0; i < 4; i++) begin
            if ({m_oe[i], m_oe[i] & m_io[i]} !== lane_s[i]) begin
                lane_s[i] = {m_oe[i], m_oe[i] & m_io[i]};
                t_chg[i]  = $realtime - SETTLE;
                if (!cs_s && sampled && samp_mask[i] && (t_chg[i] - t_rise) < MARGIN)
                    violation($sformatf("DQ%0d hold", i));
            end
        end
    end

    // Contention
    always @(m_oe or f_oe) begin
        #(SETTLE);
        if ((m_oe & f_oe) != 4'b0000) violation($sformatf("contention on DQ %b", m_oe & f_oe));
    end

    // CS
    always @(cs_n) begin
        #(SETTLE);
        if (cs_n !== cs_s) begin
            cs_s = cs_n;
            if (!cs_n) begin
                n_cs++;
                n_rise    = 0;
                sampled   = 1'b0;
                t_cs_fall = $realtime - SETTLE;
                rx_cmd    = '0;
                rx_adr    = '0;
                adr_clks  = 0;
                dat_start = 1 << 30;
            end
            else begin
                if (sampled && ($realtime - SETTLE - t_rise) < MARGIN) violation("CS hold");
                f_oe <= #(TDIS) 4'b0000;
            end
        end
    end

    // Check that a lane the flash samples is driven, and its setup time
    task automatic sample_lane(input int i, input realtime t);
        if (!m_oe[i])                 violation($sformatf("DQ%0d sampled while undriven", i));
        else if ((t - t_chg[i]) < MARGIN) violation($sformatf("DQ%0d setup", i));
        samp_mask[i] = 1'b1;
    endtask

    task automatic need_wp_hold_high();
        if (m_oe[3:2] !== 2'b11 || m_io[3:2] !== 2'b11) violation("W#/HOLD# not driven high");
    endtask

    // Rising SCLK: the flash latches its inputs
    always @(posedge sclk) begin
        realtime t;
        int      k;
        t = $realtime;
        #(SETTLE);
        if (cs_n === 1'b0) begin
            k = n_rise;                                         // index of this edge
            samp_mask = '0;
            if (k == 0 && (t - t_cs_fall) < MARGIN) violation("CS setup");
            if (k < 8) begin                                    // command
                sample_lane(0, t);
                need_wp_hold_high();
                rx_cmd = {rx_cmd[6:0], m_io[0]};
                if (k == 7) begin
                    if (rx_cmd !== cfg_cmd) violation($sformatf("command %h, expected %h", rx_cmd, cfg_cmd));
                    adr_clks  = (cfg_adr_lanes == 0) ? 0 : 32 / int'(cfg_adr_lanes);
                    dat_start = 8 + adr_clks + int'(cfg_dummy);
                end
            end
            else if (k < 8 + adr_clks) begin                    // address
                if (cfg_adr_lanes == 4) begin
                    for (int i = 0; i < 4; i++) sample_lane(i, t);
                    rx_adr = {rx_adr[27:0], m_io};
                end
                else begin
                    sample_lane(0, t);
                    need_wp_hold_high();
                    rx_adr = {rx_adr[30:0], m_io[0]};
                end
            end
            else if (k < dat_start) begin                       // dummy clocks
                if (k == dat_start - 1 && cfg_dat_lanes == 4 && !cfg_write) begin
                    if (m_oe != 4'b0000)
                        violation($sformatf("DQ %b still driven at the last dummy clock", m_oe));
                end
                else begin
                    need_wp_hold_high();
                    if (m_oe[0] !== 1'b1 || m_io[0] !== 1'b1) violation("DQ0 not driven high on a dummy clock");
                    if (cfg_adr_lanes == 4 && (m_oe[1] !== 1'b1 || m_io[1] !== 1'b1))
                        violation("DQ1 not driven high on a dummy clock after a quad address");
                end
            end
            else if (cfg_dat_lanes != 0) begin                  // data
                if (cfg_write) begin
                    sample_lane(0, t);
                    need_wp_hold_high();
                    rx_wdata = {rx_wdata[126:0], m_io[0]};
                end
                else begin
                    if (cfg_dat_lanes == 1) need_wp_hold_high();
                    // the master sampled the unit on this edge: end its validity window
                    f_io <= #(MARGIN) ~f_unit;
                end
            end
            n_rise  = k + 1;
            sampled = 1'b1;
            t_rise  = t;
        end
    end

    // Falling SCLK: the flash shifts out the next read unit
    always @(negedge sclk) begin
        int         u;
        logic [7:0] b;
        #(SETTLE);
        if (cs_n === 1'b0 && !cfg_write && cfg_dat_lanes != 0 && n_rise >= dat_start) begin
            u = n_rise - dat_start;                             // unit index in the stream
            if (cfg_dat_lanes == 4) begin
                b      = mem_byte(rx_adr + 32'(u / 2));
                f_unit = (u % 2 == 0) ? b[7:4] : b[3:0];
                f_oe <= #(TV) 4'b1111;
            end
            else begin
                b      = mem_byte(rx_adr + 32'(u / 8));
                f_unit = {2'b00, b[7 - (u % 8)], 1'b0};
                f_oe <= #(TV) 4'b0010;
            end
            f_io <= #(TV) f_unit;
        end
    end

endmodule : spi_nor_model
`default_nettype wire
