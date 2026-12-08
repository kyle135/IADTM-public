//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital to Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        sdram_hy57v641620_controller_tb.sv
// Module:      sdram_hy57v641620_controller_tb
// Description: Directed, self-checking testbench for the SDR SDRAM controller.
//
//              Includes a lightweight functional SDRAM model that decodes the
//              ACTIVE/READ/WRITE commands off the {cs,ras,cas,we} pins, stores
//              writes into a memory array (honouring LDQM/UDQM byte masks) and
//              sources read data on the DQ bus after the controller's CAS
//              latency. Tests: init-done, word write/read-back on two banks, and
//              a byte-masked write. CLK_HZ is shrunk so the JEDEC init/refresh
//              counters finish quickly. Runs under Icarus Verilog.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module sdram_hy57v641620_controller_tb;

    localparam int CLK_HZ = 1_000_000;   // shrink init (INIT_WAIT = CLK_HZ/5000 = 200)

    logic         clk = 1'b0;
    logic         rst_n;
    logic         cmd_valid, cmd_write;
    logic [23:0]  cmd_addr;
    logic [15:0]  cmd_wdata;
    logic [1:0]   cmd_wstrb;
    wire          cmd_ready;
    wire          rsp_valid;
    wire  [15:0]  rsp_rdata;
    wire          init_done, busy;
    wire          sd_clk, sd_cke, sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n;
    wire          sd_ldqm, sd_udqm;
    wire  [1:0]   sd_bs;
    wire  [11:0]  sd_a;
    wire  [15:0]  sd_dq;

    int pass_count = 0, fail_count = 0;

    always #5 clk = ~clk;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    sdram_hy57v641620_controller #(.CLK_HZ(CLK_HZ)) dut (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_cmd_valid(cmd_valid), .i_cmd_write(cmd_write), .i_cmd_addr(cmd_addr),
        .i_cmd_wdata(cmd_wdata), .i_cmd_wstrb(cmd_wstrb), .o_cmd_ready(cmd_ready),
        .o_rsp_valid(rsp_valid), .o_rsp_rdata(rsp_rdata),
        .o_init_done(init_done), .o_busy(busy),
        .o_sd_clk(sd_clk), .o_sd_cke(sd_cke), .o_sd_cs_n(sd_cs_n),
        .o_sd_ras_n(sd_ras_n), .o_sd_cas_n(sd_cas_n), .o_sd_we_n(sd_we_n),
        .o_sd_ldqm(sd_ldqm), .o_sd_udqm(sd_udqm), .o_sd_bs(sd_bs), .o_sd_a(sd_a),
        .io_sd_dq(sd_dq)
    );

    //-----------------------------------------------------------------------------------
    // Functional SDRAM model
    //-----------------------------------------------------------------------------------
    localparam [3:0] CMD_ACT = 4'b0011;   // {cs,ras,cas,we}
    localparam [3:0] CMD_RD  = 4'b0101;
    localparam [3:0] CMD_WR  = 4'b0100;

    wire [3:0] m_cmd = {sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n};

    reg  [15:0] mem [0:4095];
    reg  [11:0] m_row;
    reg  [1:0]  m_bank;
    reg  [11:0] m_wr_idx, m_rd_idx;
    reg  [15:0] m_dq;
    reg         m_dq_oe;
    reg  [2:0]  m_rd_cnt;
    reg         m_rd_active;

    assign sd_dq = m_dq_oe ? m_dq : 16'hzzzz;

    function automatic [11:0] idx_of(input [11:0] row, input [1:0] bank, input [7:0] col);
        idx_of = {row[1:0], bank, col};
    endfunction

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_dq_oe <= 1'b0; m_rd_active <= 1'b0; m_rd_cnt <= 3'd0;
            m_row <= '0; m_bank <= '0;
        end else begin
            m_dq_oe <= 1'b0;   // default: release the bus
            if (sd_cke && !sd_cs_n) begin
                case (m_cmd)
                    CMD_ACT: begin
                        m_row  <= sd_a;
                        m_bank <= sd_bs;
                    end
                    CMD_WR: begin
                        m_wr_idx = idx_of(m_row, sd_bs, sd_a[7:0]);
                        if (!sd_ldqm) mem[m_wr_idx][7:0]  <= sd_dq[7:0];
                        if (!sd_udqm) mem[m_wr_idx][15:8] <= sd_dq[15:8];
                    end
                    CMD_RD: begin
                        m_rd_idx    <= idx_of(m_row, sd_bs, sd_a[7:0]);
                        m_rd_active <= 1'b1;
                        m_rd_cnt    <= 3'd0;
                    end
                    default: ; // NOP / PRECHARGE / REFRESH / LMR - ignored
                endcase
            end
            // Read-data pipeline: drive DQ across the controller's CAS-latency
            // window so it is valid when the controller latches it.
            if (m_rd_active) begin
                if (m_rd_cnt >= 3'd1) begin
                    m_dq_oe <= 1'b1;
                    m_dq    <= mem[m_rd_idx];
                end
                if (m_rd_cnt == 3'd4) m_rd_active <= 1'b0;
                m_rd_cnt <= m_rd_cnt + 3'd1;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    task automatic check(input string name, input logic cond);
        if (cond) begin pass_count++; $display("[PASS] %s", name); end
        else      begin fail_count++; $display("[FAIL] %s", name); end
    endtask

    task automatic do_write(input [23:0] a, input [15:0] d, input [1:0] strb);
        cmd_addr = a; cmd_wdata = d; cmd_wstrb = strb; cmd_write = 1'b1;
        cmd_valid = 1'b1;
        wait (rsp_valid == 1'b1);
        @(negedge clk); cmd_valid = 1'b0;
        @(negedge clk);
    endtask

    task automatic do_read(input [23:0] a, output [15:0] d);
        cmd_addr = a; cmd_write = 1'b0; cmd_wstrb = 2'b11;
        cmd_valid = 1'b1;
        wait (rsp_valid == 1'b1);
        d = rsp_rdata;
        @(negedge clk); cmd_valid = 1'b0;
        @(negedge clk);
    endtask

    logic [15:0] rd;

    initial begin
        rst_n = 1'b0; cmd_valid = 1'b0; cmd_write = 1'b0;
        cmd_addr = '0; cmd_wdata = '0; cmd_wstrb = 2'b11;
        repeat (4) @(negedge clk);
        rst_n = 1'b1;

        // T0 - init completes
        wait (init_done == 1'b1);
        check("T0 init_done asserted", init_done === 1'b1);
        @(negedge clk);

        // T1 - word write/read-back, bank 0
        do_write(24'h000010, 16'h1234, 2'b11);
        do_read (24'h000010, rd);
        check("T1 read-back A == 0x1234", rd === 16'h1234);

        // T2 - word write/read-back, bank 1 (exercises ACTIVE bank latch)
        do_write(24'h000125, 16'h5678, 2'b11);
        do_read (24'h000125, rd);
        check("T2 read-back B == 0x5678", rd === 16'h5678);
        do_read (24'h000010, rd);
        check("T2 A still == 0x1234 (no aliasing)", rd === 16'h1234);

        // T3 - byte-masked write (low byte only) over A
        do_write(24'h000010, 16'hFFFF, 2'b01);   // ldqm low enabled, high masked
        do_read (24'h000010, rd);
        check("T3 masked write: A == 0x12FF", rd === 16'h12FF);

        // T4 - controller returns to a ready/idle state (may briefly dip into
        // auto-refresh with the shrunk CLK_HZ, so wait for the ready window).
        wait (cmd_ready == 1'b1);
        check("T4 cmd_ready high when idle", cmd_ready === 1'b1);
        check("T4 busy low when ready",      busy === 1'b0);

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[sdram_hy57v641620_controller_tb] SIMULATION PASS");
        else                 $display("[sdram_hy57v641620_controller_tb] SIMULATION FAIL");
        if (fail_count != 0) $fatal(1, "sdram tb: %0d checks failed", fail_count);
        $finish;
    end

    initial begin
        #20000000;
        $fatal(1, "sdram tb: timeout (no completion)");
    end

endmodule : sdram_hy57v641620_controller_tb
`default_nettype wire
