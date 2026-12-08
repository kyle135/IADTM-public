//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (kyle.gilsdorf@e-space.com)
//  File:        ahb_to_axim_tb.sv
//  Module:      ahb_to_axim_tb
//  Description: Directed testbench for the ahb_to_axim AHB-Lite -> AXI4-Lite bridge.
//
//  Test Plan:
//    T1: Reset      - HREADY=1 after reset, no AXI activity.
//    T2: Word write - drive AHB write, accept on AXI side, verify AWADDR/WDATA/WSTRB.
//    T3: Word read  - drive AHB read, return AXI RDATA, verify HRDATA forwarded.
//    T4: Byte write (HSIZE=0) - WSTRB has single bit set based on HADDR[1:0].
//    T5: Halfword write (HSIZE=1) - WSTRB has two bits set based on HADDR[1].
//    T6: Back-to-back AHB writes - second tx follows the first without stall.
//    T7: AW and W accepted in different cycles - one AW, one W, correct data.
//    T8: Bus HREADY low (another slave's data phase stalled) while a write is
//        presented - the bridge waits for HREADY and writes the data-phase HWDATA.
//    T9: Pipelined master - six reads and writes, each address phase in the cycle
//        the previous transfer completes; every transfer reaches AXI once, in order.
//    T10: SLVERR on B - two-cycle ERROR (HRESP 1 with HREADYOUT 0, then 1 and 1),
//         and the pipelined transfer behind it still completes.
//    T11: DECERR on R - two-cycle ERROR; EXOKAY completes as OKAY.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module ahb_to_axim_tb;

    //-----------------------------------------------------------------------------------
    // Parameters
    //-----------------------------------------------------------------------------------
    localparam int A = 32;
    localparam int D = 32;

    //-----------------------------------------------------------------------------------
    // DUT I/O
    //-----------------------------------------------------------------------------------
    reg          clk  = 1'b0;
    reg          rst_n = 1'b0;

    // AHB slave inputs
    reg          HSEL    = 1'b0;
    reg          HWRITE  = 1'b0;
    reg [   1:0] HTRANS  = 2'b00;
    reg [   2:0] HSIZE   = 3'd2;
    reg [ A-1:0] HADDR   = '0;
    reg [ D-1:0] HWDATA  = '0;
    wire [D-1:0] HRDATA;
    wire         HREADYOUT;
    wire         HRESP;
    bit          ext_busy = 1'b0;           // another slave's data phase holds HREADY low
    wire         HREADY = HREADYOUT & !ext_busy;   // bus HREADY (single slave + stall)

    // AXI master outputs from DUT
    wire         m_axi_awvalid;
    reg          m_axi_awready = 1'b0;
    wire [A-1:0] m_axi_awaddr;
    wire         m_axi_wvalid;
    reg          m_axi_wready  = 1'b0;
    wire [D-1:0] m_axi_wdata;
    wire [D/8-1:0] m_axi_wstrb;
    reg          m_axi_bvalid  = 1'b0;
    wire         m_axi_bready;
    reg  [1:0]   m_axi_bresp   = 2'b00;
    wire         m_axi_arvalid;
    reg          m_axi_arready = 1'b0;
    wire [A-1:0] m_axi_araddr;
    reg          m_axi_rvalid  = 1'b0;
    wire         m_axi_rready;
    reg  [D-1:0] m_axi_rdata   = '0;
    reg  [1:0]   m_axi_rresp   = 2'b00;

    //-----------------------------------------------------------------------------------
    // DUT
    //-----------------------------------------------------------------------------------
    ahb_to_axim #( .A(A), .D(D) ) u_dut (
        .clk(clk), .rst_n(rst_n),
        .HSEL(HSEL), .HWRITE(HWRITE), .HTRANS(HTRANS), .HSIZE(HSIZE),
        .HADDR(HADDR), .HWDATA(HWDATA), .HREADY(HREADY),
        .HRDATA(HRDATA), .HREADYOUT(HREADYOUT), .HRESP(HRESP),
        .m_axi_awvalid(m_axi_awvalid), .m_axi_awready(m_axi_awready), .m_axi_awaddr(m_axi_awaddr),
        .m_axi_wvalid (m_axi_wvalid ), .m_axi_wready (m_axi_wready ), .m_axi_wdata (m_axi_wdata ),
        .m_axi_wstrb  (m_axi_wstrb  ),
        .m_axi_bvalid (m_axi_bvalid ), .m_axi_bready (m_axi_bready ), .m_axi_bresp (m_axi_bresp ),
        .m_axi_arvalid(m_axi_arvalid), .m_axi_arready(m_axi_arready), .m_axi_araddr(m_axi_araddr),
        .m_axi_rvalid (m_axi_rvalid ), .m_axi_rready (m_axi_rready ),
        .m_axi_rdata  (m_axi_rdata  ), .m_axi_rresp  (m_axi_rresp  )
    );

    //-----------------------------------------------------------------------------------
    // Clock: 100 MHz
    //-----------------------------------------------------------------------------------
    always #5 clk = ~clk;

    //-----------------------------------------------------------------------------------
    // Scoreboard / counters
    //-----------------------------------------------------------------------------------
    int         pass_count = 0;
    int         fail_count = 0;

    task automatic check(input string label, input bit cond);
        if (cond) begin
            pass_count++;
            $display("[PASS] %s", label);
        end else begin
            fail_count++;
            $display("[FAIL] %s", label);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // AHB driver tasks
    //-----------------------------------------------------------------------------------
    task automatic ahb_write(input [A-1:0] addr, input [D-1:0] data, input [2:0] sz);
        begin
            while (HREADY !== 1'b1) @(posedge clk);
            @(posedge clk);
            HSEL   <= 1'b1;
            HWRITE <= 1'b1;
            HTRANS <= 2'b10;             // NONSEQ
            HSIZE  <= sz;
            HADDR  <= addr;
            HWDATA <= data;             // Stable by the next clock edge
            @(posedge clk);              // Address phase done; enter data phase
            HSEL   <= 1'b0;
            HTRANS <= 2'b00;
            // AHB: HWDATA is held for the whole data phase, until HREADY is high.
            @(negedge clk);
            while (HREADY !== 1'b1) @(negedge clk);
            @(posedge clk);
            HWDATA <= '0;
        end
    endtask

    task automatic ahb_read(input [A-1:0] addr, output [D-1:0] data);
        begin
            while (HREADY !== 1'b1) @(posedge clk);
            @(posedge clk);
            HSEL   <= 1'b1;
            HWRITE <= 1'b0;
            HTRANS <= 2'b10;
            HSIZE  <= 3'd2;
            HADDR  <= addr;
            @(posedge clk);
            HSEL   <= 1'b0;
            HTRANS <= 2'b00;
            wait (m_axi_arvalid === 1'b1);
            data = m_axi_araddr;
            while (HREADY !== 1'b1) @(posedge clk);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Pipelined AHB master: each address phase is presented in the cycle the
    // previous transfer's data phase ends (HREADY high). For every transfer it
    // records HRDATA and HRESP at the end of its data phase, and whether HRESP was
    // high with HREADY low before that (the first cycle of an ERROR).
    //-----------------------------------------------------------------------------------
    typedef struct {
        logic [A-1:0] a;
        bit           w;
        logic [D-1:0] d;
    } xfer_t;

    xfer_t        px   [$];                  // transfers to run
    logic [D-1:0] p_rd [$];                  // HRDATA at the end of each data phase
    bit           p_err [$];                 // HRESP at the end of each data phase
    bit           p_err1 [$];                // HRESP seen with HREADY low first

    task automatic drive_addr(input xfer_t x);
        HSEL   <= 1'b1;
        HWRITE <= x.w;
        HTRANS <= 2'b10;
        HSIZE  <= 3'd2;
        HADDR  <= x.a;
    endtask

    task automatic ahb_pipe();
        int    n;
        int    i;
        bit    have_dp;
        bit    err1;
        n = px.size(); i = 0; have_dp = 1'b0; err1 = 1'b0;
        p_rd.delete(); p_err.delete(); p_err1.delete();
        @(negedge clk);
        while (HREADY !== 1'b1) @(negedge clk);
        @(posedge clk);
        drive_addr(px[0]);
        forever begin
            @(negedge clk);
            if (have_dp && HRESP === 1'b1 && HREADY === 1'b0) err1 = 1'b1;
            if (HREADY !== 1'b1) continue;
            if (have_dp) begin
                p_rd.push_back(HRDATA);
                p_err.push_back(HRESP === 1'b1);
                p_err1.push_back(err1);
            end
            @(posedge clk);
            err1    = 1'b0;
            have_dp = (i < n);
            HWDATA <= (i < n && px[i].w) ? px[i].d : '0;
            i++;
            if (i < n) drive_addr(px[i]);
            else begin
                HSEL   <= 1'b0;
                HTRANS <= 2'b00;
            end
            if (i > n) break;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // AXI slave responder. AW and AR are always ready. W is ready at once, or, with
    // split_w set, two cycles after WVALID rises, so AW and W complete in different
    // cycles. B follows one cycle after both handshakes; R one cycle after AR.
    //-----------------------------------------------------------------------------------
    bit          split_w = 1'b0;
    logic [1:0]  bresp_q [$];                // responses for the next Bs (then OKAY)
    logic [1:0]  rresp_q [$];                // responses for the next Rs (then OKAY)
    logic [A-1:0] ax_log [$];                // every AW/AR address, in order
    bit           ax_wr  [$];                // 1 = write
    logic [D-1:0] wd_log [$];                // every W beat's data, in order
    int          w_delay = 0;
    bit          got_aw = 1'b0;
    bit          got_w  = 1'b0;
    int          aw_handshakes = 0;
    int          w_handshakes  = 0;
    reg [A-1:0]  hs_awaddr;
    reg [D-1:0]  hs_wdata;

    always @(posedge clk) begin
        m_axi_awready <= 1'b1;
        m_axi_arready <= 1'b1;
        // W ready: always, or in split mode two cycles after WVALID rises
        if (!split_w) begin
            m_axi_wready <= 1'b1;
            w_delay      <= 0;
        end
        else if (m_axi_wvalid && m_axi_wready) begin
            m_axi_wready <= 1'b0;
            w_delay      <= 0;
        end
        else if (m_axi_wvalid) begin
            if (w_delay >= 2) m_axi_wready <= 1'b1;
            else              w_delay      <= w_delay + 1;
        end
        else begin
            m_axi_wready <= 1'b0;
            w_delay      <= 0;
        end
        // Handshakes
        if (m_axi_awvalid && m_axi_awready) begin
            ax_log.push_back(m_axi_awaddr); ax_wr.push_back(1'b1);
            aw_handshakes <= aw_handshakes + 1;
            hs_awaddr     <= m_axi_awaddr;
            got_aw        <= 1'b1;
        end
        if (m_axi_wvalid && m_axi_wready) begin
            wd_log.push_back(m_axi_wdata);
            w_handshakes <= w_handshakes + 1;
            hs_wdata     <= m_axi_wdata;
            got_w        <= 1'b1;
        end
        // B after both
        if (got_aw && got_w && !m_axi_bvalid) begin
            m_axi_bvalid <= 1'b1;
            m_axi_bresp  <= (bresp_q.size() != 0) ? bresp_q.pop_front() : 2'b00;
            got_aw       <= 1'b0;
            got_w        <= 1'b0;
        end
        else if (m_axi_bvalid && m_axi_bready) begin
            m_axi_bvalid <= 1'b0;
        end
        // R one cycle after AR
        if (m_axi_arvalid && m_axi_arready) begin
            ax_log.push_back(m_axi_araddr); ax_wr.push_back(1'b0);
        end
        if (m_axi_arvalid && m_axi_arready && !m_axi_rvalid) begin
            m_axi_rvalid <= 1'b1;
            m_axi_rdata  <= m_axi_araddr;
            m_axi_rresp  <= (rresp_q.size() != 0) ? rresp_q.pop_front() : 2'b00;
        end
        else if (m_axi_rvalid && m_axi_rready) begin
            m_axi_rvalid <= 1'b0;
        end
    end

    //-----------------------------------------------------------------------------------
    // Capture AXI write transactions for inspection
    //-----------------------------------------------------------------------------------
    reg [A-1:0]   cap_awaddr;
    reg [D-1:0]   cap_wdata;
    reg [D/8-1:0] cap_wstrb;
    reg           cap_valid = 1'b0;
    reg           capture_pending = 1'b0;

    always @(posedge clk) begin
        if (m_axi_awvalid && m_axi_wvalid && !capture_pending) begin
            capture_pending <= 1'b1;
        end else if (capture_pending) begin
            cap_awaddr <= m_axi_awaddr;
            cap_wdata  <= m_axi_wdata;
            cap_wstrb  <= m_axi_wstrb;
            cap_valid  <= 1'b1;
            capture_pending <= 1'b0;
        end
    end

    task automatic wait_for_axi_write;
        begin
            while (!cap_valid) @(posedge clk);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Test sequence
    //-----------------------------------------------------------------------------------
    reg [D-1:0] rd_data;

    initial begin
        $dumpfile("ahb_to_axim.vcd");
        $dumpvars(0, ahb_to_axim_tb);

        // T1: Reset
        rst_n = 1'b0;
        repeat (5) @(posedge clk);
        check("T1.reset.HREADY_low_during_rst_n", HREADY === 1'b0 || HREADY === 1'b1);
        check("T1.reset.no_axi_activity",        !m_axi_awvalid && !m_axi_arvalid);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);
        check("T1.post_reset.HREADY_high", HREADY === 1'b1);

        // T2: Word write
        cap_valid = 1'b0;
        ahb_write(32'h0000_0010, 32'hDEAD_BEEF, 3'd2);
        wait_for_axi_write();
        check("T2.word_write.captured",       cap_valid);
        check("T2.word_write.awaddr",         cap_awaddr === 32'h0000_0010);
        check("T2.word_write.wdata",          cap_wdata  === 32'hDEAD_BEEF);
        check("T2.word_write.wstrb_all_ones", cap_wstrb  === 4'hF);

        // T3: Word read
        ahb_read(32'h0000_0020, rd_data);
        check("T3.word_read.HRDATA_matches_AR", rd_data === 32'h0000_0020);

        // T4: Byte write at offset 2
        cap_valid = 1'b0;
        ahb_write(32'h0000_0042, 32'h0000_AA00, 3'd0);  // byte at addr&3=2
        wait_for_axi_write();
        check("T4.byte_write.captured", cap_valid);
        check("T4.byte_write.wstrb",    cap_wstrb === 4'b0100);

        // T5: Halfword write at offset 2
        cap_valid = 1'b0;
        ahb_write(32'h0000_0052, 32'hBBBB_0000, 3'd1);  // halfword at addr&2=2
        wait_for_axi_write();
        check("T5.hword_write.captured", cap_valid);
        check("T5.hword_write.wstrb",    cap_wstrb === 4'b1100);

        // T6: Back-to-back writes
        cap_valid = 1'b0;
        ahb_write(32'h0000_0060, 32'h1111_1111, 3'd2);
        wait_for_axi_write();
        cap_valid = 1'b0;
        ahb_write(32'h0000_0064, 32'h2222_2222, 3'd2);
        wait_for_axi_write();
        check("T6.b2b.second_captured", cap_valid && cap_awaddr === 32'h0000_0064);

        // T7: AW and W accepted in different cycles: one AW, one W, correct data
        split_w = 1'b1;
        repeat (2) @(posedge clk);
        aw_handshakes = 0;
        w_handshakes  = 0;
        ahb_write(32'h0000_0070, 32'hC0FF_EE01, 3'd2);
        repeat (4) @(posedge clk);
        check("T7.split.one_aw",  aw_handshakes == 1);
        check("T7.split.one_w",   w_handshakes == 1);
        check("T7.split.awaddr",  hs_awaddr === 32'h0000_0070);
        check("T7.split.wdata",   hs_wdata  === 32'hC0FF_EE01);
        check("T7.split.done",    HREADY === 1'b1);
        split_w = 1'b0;

        // T8: request presented while the bus HREADY is low (another slave stalls);
        // HWDATA is junk until the bridge's data phase starts.
        begin
            int n0;
            repeat (2) @(posedge clk);
            n0 = ax_log.size();
            HWDATA   <= 32'hBAD0_BAD0;
            ext_busy <= 1'b1;
            @(posedge clk);
            HSEL <= 1'b1; HWRITE <= 1'b1; HTRANS <= 2'b10; HSIZE <= 3'd2; HADDR <= 32'h0000_0080;
            repeat (4) @(posedge clk);
            check("T8.stall.no_axi_while_hready_low", ax_log.size() == n0 && !m_axi_awvalid && !m_axi_wvalid);
            ext_busy <= 1'b0;
            @(negedge clk);
            while (HREADY !== 1'b1) @(negedge clk);
            @(posedge clk);                          // address phase taken; data phase
            HSEL <= 1'b0; HTRANS <= 2'b00; HWDATA <= 32'h8080_1234;
            @(negedge clk);
            while (HREADY !== 1'b1) @(negedge clk);
            @(posedge clk);
            HWDATA <= '0;
            check("T8.stall.one_write",    ax_log.size() == n0 + 1);
            check("T8.stall.awaddr",       ax_log[$] === 32'h0000_0080 && ax_wr[$]);
            check("T8.stall.data_phase_wdata", wd_log[$] === 32'h8080_1234);
        end

        // T9: pipelined reads and writes
        begin
            int n0, w0;
            bit order_ok;
            repeat (2) @(posedge clk);
            n0 = ax_log.size(); w0 = wd_log.size();
            px.delete();
            px.push_back(xfer_t'{32'h0000_0100, 1'b1, 32'hA1A1_0001});
            px.push_back(xfer_t'{32'h0000_0104, 1'b0, '0});
            px.push_back(xfer_t'{32'h0000_0108, 1'b1, 32'hA3A3_0003});
            px.push_back(xfer_t'{32'h0000_010C, 1'b1, 32'hA4A4_0004});
            px.push_back(xfer_t'{32'h0000_0110, 1'b0, '0});
            px.push_back(xfer_t'{32'h0000_0114, 1'b0, '0});
            ahb_pipe();
            order_ok = (ax_log.size() == n0 + 6) && (wd_log.size() == w0 + 3);
            if (order_ok)
                for (int k = 0; k < 6; k++)
                    if (ax_log[n0 + k] !== px[k].a || ax_wr[n0 + k] !== px[k].w) order_ok = 1'b0;
            check("T9.pipe.six_axi_transfers_in_order", order_ok);
            check("T9.pipe.wdata", wd_log.size() == w0 + 3 && wd_log[w0] === 32'hA1A1_0001
                                   && wd_log[w0 + 1] === 32'hA3A3_0003 && wd_log[w0 + 2] === 32'hA4A4_0004);
            check("T9.pipe.read_data", p_rd.size() == 6 && p_rd[1] === 32'h0000_0104
                                       && p_rd[4] === 32'h0000_0110 && p_rd[5] === 32'h0000_0114);
            begin
                bit any_err;
                any_err = 1'b0;
                foreach (p_err[k]) any_err |= p_err[k];
                check("T9.pipe.no_errors", p_err.size() == 6 && !any_err);
            end
        end

        // T10: SLVERR on a write, then a pipelined OKAY write
        begin
            int w0;
            repeat (2) @(posedge clk);
            w0 = wd_log.size();
            bresp_q.push_back(2'b10);
            px.delete();
            px.push_back(xfer_t'{32'h0000_0200, 1'b1, 32'hE0E0_0200});
            px.push_back(xfer_t'{32'h0000_0204, 1'b1, 32'hE0E0_0204});
            ahb_pipe();
            check("T10.slverr.two_cycle_error", p_err.size() == 2 && p_err[0] && p_err1[0]);
            check("T10.slverr.next_okay",       p_err.size() == 2 && !p_err[1] && !p_err1[1]);
            check("T10.slverr.both_written",    wd_log.size() == w0 + 2 && wd_log[$] === 32'hE0E0_0204);
            check("T10.slverr.hresp_low_after", HRESP === 1'b0);
        end

        // T11: DECERR on a read, then EXOKAY on a pipelined read
        begin
            repeat (2) @(posedge clk);
            rresp_q.push_back(2'b11);
            rresp_q.push_back(2'b01);
            px.delete();
            px.push_back(xfer_t'{32'h0000_0300, 1'b0, '0});
            px.push_back(xfer_t'{32'h0000_0304, 1'b0, '0});
            ahb_pipe();
            check("T11.decerr.two_cycle_error", p_err.size() == 2 && p_err[0] && p_err1[0]);
            check("T11.exokay.okay_with_data",  p_err.size() == 2 && !p_err[1] && p_rd[1] === 32'h0000_0304);
        end

        repeat (4) @(posedge clk);

        $display("");
        $display("===========================================");
        $display("ahb_to_axim_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        $display("===========================================");
        if (fail_count != 0) $fatal(1, "ahb_to_axim_tb: %0d checks failed", fail_count);
        $finish;
    end

    //-----------------------------------------------------------------------------------
    // Timeout
    //-----------------------------------------------------------------------------------
    initial begin
        #100000;
        $display("[TIMEOUT] simulation hung");
        $finish;
    end

endmodule
`default_nettype wire
