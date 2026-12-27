//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mips32_1x4_irq_ctrl_tb.sv
//  Module:      mips32_1x4_irq_ctrl_tb
//  Description:
//      mips32_1x4_irq_ctrl driven by a pipelined AHB master against a reference model. An
//      external slave model stalls both address and data phases, as the GX150 glue does.
//      Directed checks cover reset values, each register, routing and the IPI line; a
//      random phase mixes window and external traffic. The monitor checks every cycle
//      that interrupt outputs and CORE_RUN match the model and that no window access
//      reaches the external port, and every external transfer is counted once on both sides.
//      Run control (START_PC at 0x80 + 4n, CORE_RUN at 0xC0) is in the model too, so the
//      random phase writes and reads it; the master issues word transfers.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module mips32_1x4_irq_ctrl_tb
#(  parameter bit IDLE_READY = 1'b0  // 1: the external slave is ready when idle, and the DUT relies on it
);
    localparam logic [31:0] BASE     = 32'h1FFE_0000;
    localparam int          IPI_LINE = 4;
    localparam logic [1:0]  IDLE     = 2'b00;
    localparam logic [1:0]  NONSEQ   = 2'b10;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;

    // Master side: address-phase signals change after the clock edge
    logic        m_HSEL = 1'b0;
    logic [31:0] m_HADDR = '0;
    logic        m_HWRITE = 1'b0;
    logic [1:0]  m_HTRANS = IDLE;
    logic [31:0] m_HWDATA = '0;
    wire  [31:0] m_HRDATA;
    wire         m_HREADY;
    logic [2:0]  m_HSIZE = 3'd2;        // Word transfers

    // External side
    wire         s_HSEL;
    wire  [1:0]  s_HTRANS;
    wire  [31:0] s_HRDATA;
    logic        s_HREADY = 1'b1;

    logic [5:0]  irq = '0;
    wire [3:0][5:0] core_irq;
    wire [3:0]      core_run;

    mips32_1x4_irq_ctrl #(.IDLE_READY(IDLE_READY)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_m_HSEL(m_HSEL), .i_m_HADDR(m_HADDR), .i_m_HWRITE(m_HWRITE), .i_m_HTRANS(m_HTRANS),
        .i_m_HWDATA(m_HWDATA), .o_m_HRDATA(m_HRDATA), .o_m_HREADY(m_HREADY),
        .o_s_HSEL(s_HSEL), .o_s_HTRANS(s_HTRANS), .i_s_HRDATA(s_HRDATA), .i_s_HREADY(s_HREADY),
        .i_m_HSIZE(m_HSIZE),
        .i_irq(irq), .o_core_irq(core_irq), .o_core_run(core_run));

    //-----------------------------------------------------------------------------------
    // Reference model and scoreboard
    //-----------------------------------------------------------------------------------
    logic [5:0] mdl_mask [4];
    logic [7:0] mdl_pend [4];
    logic [31:0] mdl_start [4];
    logic [3:0]  mdl_run;
    int pass_cnt = 0, fail_cnt = 0;
    int ext_sent = 0, ext_seen = 0, window_cnt = 0;
    bit monitor_on = 1'b0;

    task automatic check(input bit ok, input string name);
        if (ok) pass_cnt++;
        else begin
            fail_cnt++;
            $display("FAIL: %s (t=%0t)", name, $time);
        end
    endtask

    function automatic logic [5:0] mdl_irq(input int c);
        mdl_irq = irq & mdl_mask[c];
        if (mdl_pend[c] != 0) mdl_irq[IPI_LINE] = 1'b1;
    endfunction

    function automatic logic [31:0] mdl_read(input logic [7:0] off);
        int c = int'(off[7:4]);
        mdl_read = '0;
        if (c < 4) case (off[3:2])
            2'd0: mdl_read = 32'(mdl_mask[c]);
            2'd1: mdl_read = 32'(irq & mdl_mask[c]);
            2'd2: mdl_read = 32'(mdl_pend[c]);
            default: ;
        endcase
        if (off[7:4] == 4'h8) mdl_read = mdl_start[off[3:2]];
        if (off[7:2] == 6'h30) mdl_read = 32'(mdl_run);
    endfunction

    task automatic mdl_write(input logic [7:0] off, input logic [31:0] d);
        int c = int'(off[7:4]);
        if (off[1:0] != 2'b00) return;
        if (off[7:4] == 4'h8) mdl_start[off[3:2]] = {d[31:2], 2'b00};
        if (off[7:2] == 6'h30) mdl_run = d[3:0] | 4'b0001;
        if (c >= 4) return;
        case (off[3:2])
            2'd0: mdl_mask[c] = d[5:0];
            2'd2: mdl_pend[c] &= ~d[7:0];
            2'd3: mdl_pend[c] |= d[7:0];
            default: ;
        endcase
    endtask

    //-----------------------------------------------------------------------------------
    // External slave model: counts accepted address phases; data is the address inverted
    //-----------------------------------------------------------------------------------
    int stall_pct = 0;
    int int_pct [3] = '{0, 30, 75};     // Random-phase stall percentages
    logic ext_dp = 1'b0;
    logic [31:0] ext_dp_adr = '0;

    always @(posedge clk) begin
        if (rst_n && s_HSEL && s_HTRANS[1] && s_HREADY) ext_seen++;
        if (s_HREADY) begin
            ext_dp     <= s_HSEL && s_HTRANS[1];
            ext_dp_adr <= m_HADDR;
        end
    end
    // Read data is valid only in the cycle the slave completes, so a master that leaves
    // the data phase early gets junk.
    assign s_HRDATA = (ext_dp && s_HREADY) ? ~ext_dp_adr : 32'hDEAD_0000;

    always @(negedge clk) s_HREADY = ($urandom_range(99) >= stall_pct) || (IDLE_READY && !ext_dp);

    // Compared just before each rising edge, when everything has settled
    always @(negedge clk) begin
        #4;
        if (monitor_on) begin
            if (core_run !== mdl_run) begin
                fail_cnt++;
                $display("FAIL: CORE_RUN output %b, model %b (t=%0t)", core_run, mdl_run, $time);
            end
            for (int c = 0; c < 4; c++)
                if (core_irq[c] !== mdl_irq(c)) begin
                    fail_cnt++;
                    $display("FAIL: core %0d irq %b, model %b (t=%0t)", c, core_irq[c], mdl_irq(c), $time);
                end
            if (m_HSEL && m_HTRANS[1] && m_HADDR[31:8] == BASE[31:8] && (s_HSEL || s_HTRANS != IDLE)) begin
                fail_cnt++;
                $display("FAIL: window access reached the external port (t=%0t)", $time);
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Pipelined AHB master. Each transfer's data phase runs while the next one's address
    // phase is on the bus; the queue holds transfers that are in their data phase.
    //-----------------------------------------------------------------------------------
    typedef struct {
        logic [31:0] adr;
        logic        wr;
        logic [31:0] wdata;
    } xfer_t;
    xfer_t dphase_q [$];

    // Wait for the edge that ends the current cycle, sampling HREADY just before it.
    task automatic step(output bit ready, output logic [31:0] rdata);
        @(negedge clk);
        #4;
        ready = (m_HREADY === 1'b1);
        rdata = m_HRDATA;
        @(posedge clk);
        #1;
    endtask

    // One bus cycle's worth of work for the transfer in its data phase.
    task automatic finish_dphase(input xfer_t x, input logic [31:0] rdata);
        bit in_window = (x.adr[31:8] == BASE[31:8]);
        if (x.wr) begin
            if (in_window) mdl_write(x.adr[7:0], x.wdata);
        end else if (in_window) begin
            check(rdata === mdl_read(x.adr[7:0]),
                  $sformatf("read %h = %h, model %h", x.adr, rdata, mdl_read(x.adr[7:0])));
        end else begin
            check(rdata === ~x.adr, $sformatf("external read %h = %h", x.adr, rdata));
        end
    endtask

    // Present one transfer (or an idle cycle) until accepted, completing the prior data phase.
    task automatic bus_cycle(input bit valid, input logic [31:0] adr, input bit wr,
                             input logic [31:0] wdata);
        bit ready;
        logic [31:0] rdata;
        xfer_t pending, cur;
        bit has_pending = (dphase_q.size() != 0);

        if (has_pending) begin
            pending = dphase_q[0];
            m_HWDATA = pending.wr ? pending.wdata : 32'hBAD0_BAD0;
        end else begin
            m_HWDATA = 32'hBAD0_BAD0;
        end
        m_HSEL   = valid;
        m_HTRANS = valid ? NONSEQ : IDLE;
        m_HADDR  = valid ? adr : 32'hFFFF_FFFC;
        m_HWRITE = valid & wr;

        do begin
            step(ready, rdata);
        end while (!ready);

        if (has_pending) begin
            void'(dphase_q.pop_front());
            finish_dphase(pending, rdata);
        end
        if (valid) begin
            cur.adr = adr; cur.wr = wr; cur.wdata = wdata;
            dphase_q.push_back(cur);
            if (adr[31:8] != BASE[31:8]) ext_sent++;
            else window_cnt++;
        end
    endtask

    task automatic bus_flush();
        while (dphase_q.size() != 0) bus_cycle(1'b0, '0, 1'b0, '0);
        m_HSEL   = 1'b0;
        m_HTRANS = IDLE;
        m_HWRITE = 1'b0;
    endtask

    task automatic wr32(input logic [7:0] off, input logic [31:0] d);
        bus_cycle(1'b1, BASE | 32'(off), 1'b1, d);
        bus_flush();
    endtask

    task automatic rd32(input logic [7:0] off);
        bus_cycle(1'b1, BASE | 32'(off), 1'b0, '0);
        bus_flush();
    endtask

    task automatic settle();
        @(posedge clk);
        #1;
    endtask

    //-----------------------------------------------------------------------------------
    // Stimulus
    //-----------------------------------------------------------------------------------
    initial begin
        foreach (mdl_mask[i]) begin
            mdl_mask[i] = 6'h3F;
            mdl_pend[i] = 8'h00;
            mdl_start[i] = '0;
        end
        mdl_run = 4'hF;                 // CORE_RUN_RESET default: every core runs

        // Hold a window address and reset across two edges: no register may change.
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        #1;
        monitor_on = 1'b1;

        // Reset: every line reaches every core, nothing pending
        for (int c = 0; c < 4; c++) begin
            for (int r = 0; r < 4; r++) rd32(8'(c * 16 + r * 4));
        end
        irq = 6'b10_1010;
        settle();
        check(core_irq[0] === 6'b10_1010 && core_irq[3] === 6'b10_1010,
              "reset mask broadcasts external lines");
        for (int c = 0; c < 4; c++) rd32(8'(c * 16 + 4));   // IRQ_STATUS follows the line

        // Per-core masks route independently
        wr32(8'h00, 32'h0000_0001);
        wr32(8'h10, 32'h0000_0002);
        wr32(8'h20, 32'h0000_0020);
        wr32(8'h30, 32'h0000_0000);
        irq = 6'b00_0011;
        settle();
        check(core_irq[0] === 6'b00_0001, "core 0 gets line 0 only");
        check(core_irq[1] === 6'b00_0010, "core 1 gets line 1 only");
        check(core_irq[2] === 6'b00_0000, "core 2 line 5 quiet");
        check(core_irq[3] === 6'b00_0000, "core 3 fully masked");
        rd32(8'h04);
        rd32(8'h14);
        rd32(8'h24);
        rd32(8'h34);
        irq = 6'b00_0000;

        // IPI: sets accumulate, go only to the addressed core, clear bit by bit
        wr32(8'h1C, 32'h0000_0081);
        settle();
        check(core_irq[1][IPI_LINE] === 1'b1, "IPI raises target line");
        check(core_irq[0][IPI_LINE] === 1'b0 && core_irq[2][IPI_LINE] === 1'b0 &&
              core_irq[3][IPI_LINE] === 1'b0, "IPI reaches only the target");
        wr32(8'h1C, 32'h0000_0002);
        rd32(8'h18);
        rd32(8'h1C);    // IPI_SET reads as zero
        wr32(8'h18, 32'h0000_0001);
        settle();
        check(core_irq[1][IPI_LINE] === 1'b1, "line stays up while bits remain");
        wr32(8'h18, 32'h0000_0082);
        settle();
        check(core_irq[1][IPI_LINE] === 1'b0, "line drops with the last bit");
        rd32(8'h18);

        // IPI is independent of IRQ_MASK, and ORs with an external IPI_LINE
        wr32(8'h3C, 32'h0000_0004);
        settle();
        check(core_irq[3][IPI_LINE] === 1'b1, "IPI ignores IRQ_MASK");
        wr32(8'h38, 32'h0000_0004);
        wr32(8'h30, 32'h0000_0010);
        irq[IPI_LINE] = 1'b1;
        settle();
        check(core_irq[3][IPI_LINE] === 1'b1, "external IPI_LINE passes the mask");
        rd32(8'h38);    // Reads the IPI register, not the external line
        irq = '0;

        // Upper bits of a mask or message are ignored
        wr32(8'h00, 32'hFFFF_FFC5);
        rd32(8'h00);
        wr32(8'h0C, 32'hFFFF_FF00);
        rd32(8'h08);

        // A store that misses byte 0 changes nothing (address carries the offset)
        wr32(8'h01, 32'h0000_3F00);
        wr32(8'h02, 32'h003F_0000);
        wr32(8'h03, 32'h3F00_0000);
        wr32(8'h0D, 32'h0000_FF00);
        rd32(8'h00);
        rd32(8'h08);

        // Reserved addresses read as zero and do not alias a bank
        wr32(8'h40, 32'h0000_0000);
        wr32(8'h4C, 32'h0000_00FF);
        wr32(8'hF8, 32'h0000_00FF);
        rd32(8'h40);
        rd32(8'hF0);
        rd32(8'h00);
        for (int c = 0; c < 4; c++) rd32(8'(c * 16 + 8));

        // Run control: START_PC takes word stores (bits [1:0] read 0), CORE_RUN keeps bit 0
        for (int c = 0; c < 4; c++) rd32(8'(8'h80 + c * 4));
        rd32(8'hC0);
        wr32(8'h84, 32'hBFC0_0123);
        wr32(8'h88, 32'h8000_1000);
        wr32(8'h9C, 32'h1234_5678);     // beyond NUM_CORES: reserved
        for (int c = 0; c < 8; c++) rd32(8'(8'h80 + c * 4));
        wr32(8'hC0, 32'h0000_0000);     // bit 0 stays set
        rd32(8'hC0);
        wr32(8'hC0, 32'h0000_000A);
        rd32(8'hC0);
        wr32(8'hC1, 32'h0000_00FF);     // misses byte 0: no change
        rd32(8'hC0);
        wr32(8'hC0, 32'h0000_000F);
        rd32(8'hC0);

        // Adjacent addresses are external
        bus_cycle(1'b1, BASE - 32'd4, 1'b0, '0);
        bus_cycle(1'b1, BASE + 32'h100, 1'b0, '0);
        bus_flush();

        // Back-to-back: a write's value is visible to the read behind it
        bus_cycle(1'b1, BASE | 32'h2C, 1'b1, 32'h0000_0040);
        bus_cycle(1'b1, BASE | 32'h28, 1'b0, '0);
        bus_cycle(1'b1, BASE | 32'h28, 1'b1, 32'h0000_0040);
        bus_cycle(1'b1, BASE | 32'h28, 1'b0, '0);
        bus_flush();

        // Window access held behind a stalled external data phase, and a window write
        // whose data phase is stretched by an external address phase: exactly one commit.
        stall_pct = 70;
        repeat (40) begin
            bus_cycle(1'b1, 32'h0000_1000, 1'b0, '0);
            bus_cycle(1'b1, BASE | 32'h1C, 1'b1, 32'h0000_0010);
            bus_cycle(1'b1, 32'h0000_2000, 1'b1, 32'h1234_5678);
            bus_cycle(1'b1, BASE | 32'h18, 1'b0, '0);
            bus_cycle(1'b1, 32'h0000_3000, 1'b0, '0);
            bus_cycle(1'b1, BASE | 32'h18, 1'b1, 32'h0000_0010);
            bus_cycle(1'b1, 32'h0000_4000, 1'b0, '0);
            bus_flush();
        end
        stall_pct = 0;

        // A stalled external port with no transfer does not hold up the window (such a port
        // is not one for IDLE_READY = 1)
        @(negedge clk);
        if (!IDLE_READY) force s_HREADY = 1'b0;
        rd32(8'h00);
        wr32(8'h2C, 32'h0000_0001);
        wr32(8'h28, 32'h0000_0001);
        if (!IDLE_READY) release s_HREADY;

        // Random traffic
        foreach (int_pct[p]) begin
            stall_pct = int_pct[p];
            for (int i = 0; i < 20000; i++) begin
                automatic int kind = $urandom_range(99);
                automatic logic [31:0] adr;
                automatic logic [31:0] d = $urandom();
                if (i % 512 == 0) irq = 6'($urandom());
                if (kind < 10) begin
                    bus_cycle(1'b0, '0, 1'b0, '0);
                end else if (kind < 30) begin
                    adr = {$urandom_range(32'h0FFF_FFFF), 2'b00} & 32'h0FFF_FFFC;
                    bus_cycle(1'b1, adr, $urandom_range(1) == 1, d);
                end else begin
                    // Mostly word-aligned; some sub-word offsets and reserved space
                    adr = BASE | 32'($urandom_range(255));
                    if (kind < 90) adr[1:0] = 2'b00;
                    if (kind < 80) adr[7:6] = 2'b00;
                    bus_cycle(1'b1, adr, $urandom_range(1) == 1, d);
                end
            end
            bus_flush();
        end
        stall_pct = 0;
        irq = '0;

        // Read everything back at the end
        for (int a = 0; a < 256; a += 4) rd32(8'(a));
        repeat (3) settle();

        check(ext_seen == ext_sent, $sformatf("external transfers: sent %0d, seen %0d", ext_sent, ext_seen));
        check(window_cnt > 10000, $sformatf("random traffic reached the window (%0d)", window_cnt));
        check(ext_sent > 5000, $sformatf("random traffic reached the external port (%0d)", ext_sent));
        $display("INFO: %0d window, %0d external transfers", window_cnt, ext_sent);
        $display("---- %0d PASS, %0d FAIL ----", pass_cnt, fail_cnt);
        if (fail_cnt == 0) $display("PASS: mips32_1x4_irq_ctrl_tb");
        else               $fatal(1, "FAIL: mips32_1x4_irq_ctrl_tb");
        $finish;
    end

    initial begin
        #200ms;
        $fatal(1, "mips32_1x4_irq_ctrl_tb timeout");
    end
endmodule

`default_nettype wire
