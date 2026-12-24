//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ddr3_mig_model.sv
//  Module:      ddr3_mig
//  Description:
//      Simulation stand-in for the DDR3 controller that Vivado generates from
//      mig/ddr3_mig.prj, at its user port only: the DDR3 pins stay idle. It has the
//      generated module's ports. The port behaves as UG586 describes it at 4:1: a
//      command is taken when app_en and app_rdy are high, write data when app_wdf_wren
//      and app_wdf_rdy are; the two are separate queues, a write's data may come before
//      its command or up to two clocks after; read data comes back in command order.
//      app_rdy and app_wdf_rdy drop at random, and in bursts as for a refresh; the read
//      latency varies.
//      Checks: data too late or never sent for a write, a command or data dropped or
//      changed while waiting for ready, app_wdf_end missing, an address not on a burst.
//      Each failure counts in `errors`.
//      Faults (fault, set by the bench) stand for what a bad board would do:
//        1 data line 5 stuck at 0        4 a cell loses one bit
//        2 address bit 9 of the burst     5 the port stops answering
//          address stuck (aliases)        6 calibration never ends
//        3 DM ignored: masked bytes       7 data lines 2 and 3 shorted (wired-and)
//          are written
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ddr3_mig
(   inout  wire  [15:0]   ddr3_dq,
    inout  wire  [1:0]    ddr3_dqs_n,
    inout  wire  [1:0]    ddr3_dqs_p,
    output wire  [13:0]   ddr3_addr,
    output wire  [2:0]    ddr3_ba,
    output wire           ddr3_ras_n,
    output wire           ddr3_cas_n,
    output wire           ddr3_we_n,
    output wire           ddr3_reset_n,
    output wire  [0:0]    ddr3_ck_p,
    output wire  [0:0]    ddr3_ck_n,
    output wire  [0:0]    ddr3_cke,
    output wire  [1:0]    ddr3_dm,
    output wire  [0:0]    ddr3_odt,
    input  wire           sys_clk_i,
    input  wire           sys_rst,              // Active low
    output logic          ui_clk,
    output logic          ui_clk_sync_rst,
    output logic          init_calib_complete,
    output wire  [11:0]   device_temp,
    input  wire  [27:0]   app_addr,
    input  wire  [2:0]    app_cmd,
    input  wire           app_en,
    output logic          app_rdy,
    input  wire  [127:0]  app_wdf_data,
    input  wire  [15:0]   app_wdf_mask,
    input  wire           app_wdf_wren,
    input  wire           app_wdf_end,
    output logic          app_wdf_rdy,
    output logic [127:0]  app_rd_data,
    output logic          app_rd_data_end,
    output logic          app_rd_data_valid,
    input  wire           app_sr_req,
    input  wire           app_ref_req,
    input  wire           app_zq_req,
    output wire           app_sr_active,
    output wire           app_ref_ack,
    output wire           app_zq_ack
);
    typedef struct { logic [127:0] data; logic [15:0] mask; } wr_t;
    typedef struct { logic [127:0] data; longint due; } rd_t;

    int            fault  = 0;                  // Set by the bench
    int            errors = 0;                  // Protocol failures
    int            commands = 0;                // Commands taken
    longint        now    = 0;                  // ui_clk count
    logic [127:0]  mem [logic [23:0]];          // The memory, by burst
    wr_t           wr_data_q [$];               // Data waiting for its command
    logic [23:0]   wr_adr_q  [$];               // Writes waiting for their data
    longint        wr_due_q  [$];               // Last clock their data may come
    rd_t           rd_q      [$];               // Reads on their way back
    int            calib_count;                 // Clocks to the end of calibration
    int            busy;                        // Clocks app_rdy stays low (a refresh)
    longint        last_due;                    // Keeps read data in order
    logic          r_en_wait, r_wren_wait;      // Offered and not taken last clock
    logic [30:0]   r_cmd_wait;                  // What was offered
    logic [143:0]  r_wdf_wait;

    assign ddr3_dq = 'z;  assign ddr3_dqs_p = 'z;  assign ddr3_dqs_n = 'z;
    assign ddr3_addr = '0;  assign ddr3_ba = '0;  assign ddr3_dm = '0;
    assign {ddr3_ras_n, ddr3_cas_n, ddr3_we_n} = '1;
    assign ddr3_reset_n = 1'b0;  assign ddr3_cke = 1'b0;  assign ddr3_odt = 1'b0;
    assign ddr3_ck_p = 1'b0;     assign ddr3_ck_n = 1'b1;
    assign device_temp   = 12'h9C4;             // 34.5 C
    assign app_sr_active = 1'b0;  assign app_ref_ack = 1'b0;  assign app_zq_ack = 1'b0;

    // Always on time here; the real one is 100 MHz from its own MMCM
    initial ui_clk = 1'b0;
    always #5 ui_clk = ~ui_clk;

    function automatic void fail(input string what);
        errors++;
        if (errors <= 10) $display("[FAIL] ddr3_mig_model: %s at %0t", what, $time);
    endfunction

    function automatic logic [23:0] cell_adr(input logic [27:0] adr);
        cell_adr = adr[26:3];
        if (fault == 2) cell_adr[9] = 1'b0;
    endfunction

    function automatic logic [127:0] wires(input logic [127:0] data);
        wires = data;
        for (int b = 0; b < 8; b++) begin
            if (fault == 1) wires[16*b + 5] = 1'b0;
            if (fault == 7) begin
                wires[16*b + 2] = data[16*b + 2] & data[16*b + 3];
                wires[16*b + 3] = data[16*b + 2] & data[16*b + 3];
            end
        end
    endfunction

    function automatic void do_write(input logic [23:0] adr, input wr_t w);
        logic [127:0] old, d;
        old = mem.exists(adr) != 0 ? mem[adr] : 128'hDEAD_BEEF_DEAD_BEEF_DEAD_BEEF_DEAD_BEEF;
        d   = wires(w.data);
        for (int i = 0; i < 16; i++)
            if (!w.mask[i] || fault == 3) old[8*i +: 8] = d[8*i +: 8];
        if (fault == 4 && adr == 24'h00_0123) old[77] = 1'b0;
        mem[adr] = old;
    endfunction

    always @(posedge ui_clk) begin : PORT
        automatic wr_t w;
        automatic rd_t r;
        now <= now + 1;
        if (!sys_rst) begin
            ui_clk_sync_rst     <= 1'b1;
            init_calib_complete <= 1'b0;
            app_rdy             <= 1'b0;
            app_wdf_rdy         <= 1'b0;
            app_rd_data_valid   <= 1'b0;
            app_rd_data_end     <= 1'b0;
            app_rd_data         <= '0;
            calib_count         <= 200;
            busy                <= 0;
            last_due            <= 0;
            r_en_wait           <= 1'b0;
            r_wren_wait         <= 1'b0;
            wr_data_q.delete();  wr_adr_q.delete();  wr_due_q.delete();  rd_q.delete();
        end
        else begin
            ui_clk_sync_rst <= (calib_count > 190);
            if (calib_count > 0) calib_count <= calib_count - 1;
            if (calib_count == 1 && fault != 6) init_calib_complete <= 1'b1;

            // What is offered must stay until it is taken
            if (r_en_wait && !(app_en && {app_addr, app_cmd} == r_cmd_wait) && !ui_clk_sync_rst)
                fail("a command changed or left before app_rdy");
            r_en_wait   <= app_en & ~app_rdy;
            r_cmd_wait  <= {app_addr, app_cmd};
            if (r_wren_wait && !(app_wdf_wren && {app_wdf_data, app_wdf_mask} == r_wdf_wait)
                && !ui_clk_sync_rst)
                fail("write data changed or left before app_wdf_rdy");
            r_wren_wait <= app_wdf_wren & ~app_wdf_rdy;
            r_wdf_wait  <= {app_wdf_data, app_wdf_mask};

            // Write data
            if (app_wdf_wren && app_wdf_rdy) begin
                if (!app_wdf_end) fail("app_wdf_end low with write data");
                w.data = app_wdf_data;
                w.mask = app_wdf_mask;
                wr_data_q.push_back(w);
            end

            // Commands
            if (app_en && app_rdy) begin
                commands <= commands + 1;
                if (!init_calib_complete) fail("a command before calibration");
                if (app_addr[2:0] != 3'd0 || app_addr[27]) fail("a bad address");
                if (app_cmd == 3'd0) begin
                    wr_adr_q.push_back(cell_adr(app_addr));
                    wr_due_q.push_back(now + 2);
                end
                else if (app_cmd != 3'd1) fail("an unknown command");
            end

            // Writes with their data reach the memory, in order, before any later read
            while (wr_adr_q.size() > 0 && wr_data_q.size() > 0) begin
                do_write(wr_adr_q.pop_front(), wr_data_q.pop_front());
                void'(wr_due_q.pop_front());
            end
            if (wr_due_q.size() > 0 && now >= wr_due_q[0]) begin
                fail("write data more than 2 clocks after its command");
                void'(wr_due_q.pop_front());
                void'(wr_adr_q.pop_front());
            end

            if (app_en && app_rdy && app_cmd == 3'd1) begin
                if (wr_adr_q.size() > 0) fail("a read with a write's data missing");
                r.data = wires(mem.exists(cell_adr(app_addr)) != 0 ? mem[cell_adr(app_addr)] : '1);
                r.due  = now + 18 + longint'($urandom_range(0, 14));
                if (r.due <= last_due) r.due = last_due + 1;
                last_due <= r.due;
                rd_q.push_back(r);
            end

            // Read data
            app_rd_data_valid <= 1'b0;
            app_rd_data_end   <= 1'b0;
            if (rd_q.size() > 0 && now >= rd_q[0].due && fault != 5) begin
                r = rd_q.pop_front();
                app_rd_data       <= r.data;
                app_rd_data_valid <= 1'b1;
                app_rd_data_end   <= 1'b1;
            end

            // Ready: random gaps, and now and then a longer one
            if (busy > 0)                              busy <= busy - 1;
            else if ($urandom_range(0, 779) == 0)      busy <= 20;
            app_rdy     <= init_calib_complete && busy == 0 && rd_q.size() < 40
                           && $urandom_range(0, 7) != 0;
            app_wdf_rdy <= init_calib_complete && wr_data_q.size() < 14
                           && $urandom_range(0, 9) != 0;
        end
    end : PORT
endmodule : ddr3_mig
`default_nettype wire
