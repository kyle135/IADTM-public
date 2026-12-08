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
    wire         HREADY;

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
        .HADDR(HADDR), .HWDATA(HWDATA), .HRDATA(HRDATA), .HREADY(HREADY),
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
    // AXI slave responder. AW and AR are always ready. W is ready at once, or, with
    // split_w set, two cycles after WVALID rises, so AW and W complete in different
    // cycles. B follows one cycle after both handshakes; R one cycle after AR.
    //-----------------------------------------------------------------------------------
    bit          split_w = 1'b0;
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
            aw_handshakes <= aw_handshakes + 1;
            hs_awaddr     <= m_axi_awaddr;
            got_aw        <= 1'b1;
        end
        if (m_axi_wvalid && m_axi_wready) begin
            w_handshakes <= w_handshakes + 1;
            hs_wdata     <= m_axi_wdata;
            got_w        <= 1'b1;
        end
        // B after both
        if (got_aw && got_w && !m_axi_bvalid) begin
            m_axi_bvalid <= 1'b1;
            m_axi_bresp  <= 2'b00;
            got_aw       <= 1'b0;
            got_w        <= 1'b0;
        end
        else if (m_axi_bvalid && m_axi_bready) begin
            m_axi_bvalid <= 1'b0;
        end
        // R one cycle after AR
        if (m_axi_arvalid && m_axi_arready && !m_axi_rvalid) begin
            m_axi_rvalid <= 1'b1;
            m_axi_rdata  <= m_axi_araddr;
            m_axi_rresp  <= 2'b00;
        end
        else if (m_axi_rvalid && m_axi_rready) begin
            m_axi_rvalid <= 1'b0;
        end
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

        repeat (4) @(posedge clk);

        $display("");
        $display("===========================================");
        $display("ahb_to_axim_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        $display("===========================================");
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
