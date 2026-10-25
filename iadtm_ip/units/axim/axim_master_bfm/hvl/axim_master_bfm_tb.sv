//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2026 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:         axim_master_bfm_tb.sv
// Description:  Self-test for the AXI master BFM (`axi4_lite_memory_mapped_if`).
//               An AXI4 slave model (word memory, INCR bursts, random READY / VALID
//               stalls, an SLVERR address window, a dead write-address channel and an
//               early-RLAST fault) answers the BFM tasks. The bench checks the data the
//               BFM returns, what the slave saw on the bus (AxLEN, WLAST, BREADY after
//               the response), and the BFM's own pass / fail counts.
//-----------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module axim_master_bfm_tb;

    localparam logic [1:0] OKAY   = 2'b00;
    localparam logic [1:0] SLVERR = 2'b10;

    bit clk = 1'b0;
    bit rst = 1'b1;
    always #5 clk = ~clk;

    axi4_lite_memory_mapped_if bus (.axim_clk(clk), .axim_rst(rst));

    //-------------------------------------------------------------------------
    // Slave model
    //-------------------------------------------------------------------------
    int          stall_pct     = 0;      // percent of clocks a READY / VALID is held low
    bit          aw_dead       = 1'b0;   // never accept a write address
    bit          early_rlast   = 1'b0;   // assert RLAST one beat early on bursts
    logic [31:0] mem [0:255];            // word memory, address bits [9:2]
    int          last_awlen, last_arlen; // AxLEN of the last accepted address
    int          wlast_errs    = 0;      // WLAST missing or early
    int          bready_after  = 0;      // clocks BREADY stayed high after a B handshake

    function automatic bit err_addr(input logic [31:0] a);
        return (a[15:12] == 4'hE);       // 0x0000_E000 - 0x0000_EFFF answers SLVERR
    endfunction

    function automatic bit stall();
        return ($urandom_range(0, 99) < stall_pct);
    endfunction

    // Write channel: AW, then WLEN+1 beats, then B
    int          w_state = 0;
    logic [31:0] w_addr;
    int          w_beat;
    bit          b_done  = 1'b0;

    always @(posedge clk) begin
        if (rst) begin
            w_state <= 0;
            bus.axim_awready <= 1'b0;
            bus.axim_wready  <= 1'b0;
            bus.axim_bvalid  <= 1'b0;
            bus.axim_bresp   <= OKAY;
        end else begin
            case (w_state)
                0: begin
                    if (bus.axim_awvalid && bus.axim_awready) begin
                        w_addr     <= bus.axim_awaddr;
                        last_awlen <= bus.axim_awlen;
                        w_beat     <= 0;
                        bus.axim_awready <= 1'b0;
                        w_state    <= 1;
                    end else begin
                        bus.axim_awready <= !aw_dead && !stall();
                    end
                end
                1: begin
                    if (bus.axim_wvalid && bus.axim_wready) begin
                        mem[(w_addr[9:2] + w_beat) % 256] <= bus.axim_wdata;
                        if (bus.axim_wlast !== (w_beat == last_awlen)) wlast_errs <= wlast_errs + 1;
                        if (w_beat == last_awlen) begin
                            bus.axim_wready <= 1'b0;
                            bus.axim_bresp  <= err_addr(w_addr) ? SLVERR : OKAY;
                            w_state <= 2;
                        end else begin
                            w_beat <= w_beat + 1;
                            bus.axim_wready <= !stall();
                        end
                    end else begin
                        bus.axim_wready <= !stall();
                    end
                end
                2: begin
                    if (bus.axim_bvalid && bus.axim_bready) begin
                        bus.axim_bvalid <= 1'b0;
                        w_state <= 0;
                    end else begin
                        bus.axim_bvalid <= bus.axim_bvalid | !stall();
                    end
                end
                default: w_state <= 0;
            endcase
        end
    end

    // BREADY must drop after the response is taken
    bit b_hs_d = 1'b0;
    always @(posedge clk) begin
        b_hs_d <= bus.axim_bvalid && bus.axim_bready;
        if (b_hs_d && bus.axim_bready === 1'b1 && !bus.axim_bvalid) bready_after <= bready_after + 1;
    end

    // Read channel: AR, then ARLEN+1 beats with RLAST on the last
    int          r_state = 0;
    logic [31:0] r_addr;
    int          r_beat;

    function automatic logic [31:0] rd_word(input logic [31:0] a, input int beat);
        return mem[(a[9:2] + beat) % 256];
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            r_state <= 0;
            bus.axim_arready <= 1'b0;
            bus.axim_rvalid  <= 1'b0;
            bus.axim_rlast   <= 1'b0;
            bus.axim_rresp   <= OKAY;
            bus.axim_rdata   <= '0;
        end else begin
            case (r_state)
                0: begin
                    if (bus.axim_arvalid && bus.axim_arready) begin
                        r_addr     <= bus.axim_araddr;
                        last_arlen <= bus.axim_arlen;
                        r_beat     <= 0;
                        bus.axim_arready <= 1'b0;
                        r_state    <= 1;
                    end else begin
                        bus.axim_arready <= !stall();
                    end
                end
                1: begin
                    if (bus.axim_rvalid && bus.axim_rready) begin
                        bus.axim_rvalid <= 1'b0;
                        if (bus.axim_rlast) r_state <= 0;
                        else                r_beat  <= r_beat + 1;
                    end else if (!bus.axim_rvalid && !stall()) begin
                        bus.axim_rvalid <= 1'b1;
                        bus.axim_rdata  <= rd_word(r_addr, r_beat);
                        bus.axim_rresp  <= err_addr(r_addr) ? SLVERR : OKAY;
                        bus.axim_rlast  <= (r_beat == last_arlen) ||
                                           (early_rlast && last_arlen > 0 && r_beat == last_arlen - 1);
                    end
                end
                default: r_state <= 0;
            endcase
        end
    end

    //-------------------------------------------------------------------------
    // Checks
    //-------------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    task automatic check(input string lbl, input bit cond);
        if (cond) pass_count = pass_count + 1;
        else begin
            fail_count = fail_count + 1;
            $display("[FAIL] %s @%0t", lbl, $realtime);
        end
    endtask

    //-------------------------------------------------------------------------
    // Tests
    //-------------------------------------------------------------------------
    initial begin : MAIN
        logic [31:0] rd;
        logic [31:0] wbuf [];
        logic [31:0] rbuf [];
        int unsigned p0, f0;
        int          nbad;

        bus.initialize_interface();
        repeat (4) @(posedge clk);
        rst = 1'b0;
        repeat (2) @(posedge clk);

        // B1: single writes and reads, no stalls
        p0 = bus.bfm_pass_count;  f0 = bus.bfm_fail_count;
        bus.axi4_lite_single_register_write(32'h0000_0010, "CTRL", 32'hCAFE_0001);
        bus.axi4_lite_single_register_write(32'h0000_0014, "DATA", 32'hCAFE_0002);
        bus.axi4_lite_single_register_read (32'h0000_0010, "CTRL", rd);
        check("B1 read back CTRL", rd === 32'hCAFE_0001);
        bus.axi4_lite_single_register_read (32'h0000_0014, "DATA", rd);
        check("B1 read back DATA", rd === 32'hCAFE_0002);
        check("B1 single beats use AxLEN 0", last_awlen == 0 && last_arlen == 0);
        check("B1 four passes, no failures", bus.bfm_pass_count == p0 + 4 && bus.bfm_fail_count == f0);
        check("B1 last response OKAY", bus.bfm_last_resp === OKAY);

        // B2: random stalls on every slave channel
        stall_pct = 60;  bus.bfm_verbose = 1'b0;  nbad = 0;
        p0 = bus.bfm_pass_count;  f0 = bus.bfm_fail_count;
        for (int k = 0; k < 32; k++) bus.axi4_lite_single_register_write(32'h0000_0100 + 4 * k, "STALL", 32'h5A00_0000 + k);
        for (int k = 0; k < 32; k++) begin
            bus.axi4_lite_single_register_read(32'h0000_0100 + 4 * k, "STALL", rd);
            if (rd !== 32'h5A00_0000 + k) nbad++;
        end
        check("B2 data under stalls", nbad == 0);
        check("B2 64 passes, no failures", bus.bfm_pass_count == p0 + 64 && bus.bfm_fail_count == f0);
        stall_pct = 0;  bus.bfm_verbose = 1'b1;

        // B3: SLVERR is a failure unless it is expected
        p0 = bus.bfm_pass_count;  f0 = bus.bfm_fail_count;
        bus.axi4_lite_single_register_write(32'h0000_E000, "ERR_WR", 32'h0BAD_0001);
        bus.axi4_lite_single_register_read (32'h0000_E004, "ERR_RD", rd);
        check("B3 unexpected SLVERR counted as two failures", bus.bfm_fail_count == f0 + 2 && bus.bfm_pass_count == p0);
        check("B3 last response SLVERR", bus.bfm_last_resp === SLVERR);
        bus.bfm_expect_resp = SLVERR;
        bus.axi4_lite_single_register_write(32'h0000_E008, "ERR_WR", 32'h0BAD_0002);
        bus.axi4_lite_single_register_read (32'h0000_E00C, "ERR_RD", rd);
        bus.bfm_expect_resp = OKAY;
        check("B3 expected SLVERR counted as two passes", bus.bfm_pass_count == p0 + 2 && bus.bfm_fail_count == f0 + 2);

        // B4: 8-beat bursts, with and without stalls
        for (int pass = 0; pass < 2; pass++) begin
            stall_pct = (pass == 0) ? 0 : 50;
            p0 = bus.bfm_pass_count;  f0 = bus.bfm_fail_count;
            wbuf = new[8];
            for (int k = 0; k < 8; k++) wbuf[k] = 32'hB000_0000 + pass * 32'h100 + k;
            bus.axi4_burst_write(32'h0000_0200 + pass * 32'h40, 8, "BURST", wbuf);
            check($sformatf("B4.%0d AWLEN = beats - 1", pass), last_awlen == 7);
            bus.axi4_burst_read (32'h0000_0200 + pass * 32'h40, 8, "BURST", rbuf);
            check($sformatf("B4.%0d ARLEN = beats - 1", pass), last_arlen == 7);
            nbad = 0;
            for (int k = 0; k < 8; k++) if (rbuf[k] !== wbuf[k]) nbad++;
            check($sformatf("B4.%0d burst data", pass), rbuf.size() == 8 && nbad == 0);
            check($sformatf("B4.%0d two passes", pass), bus.bfm_pass_count == p0 + 2 && bus.bfm_fail_count == f0);
        end
        stall_pct = 0;
        check("B4 WLAST only on the last beat", wlast_errs == 0);

        // B5: single-beat bursts
        p0 = bus.bfm_pass_count;
        wbuf = new[1];  wbuf[0] = 32'h1111_2222;
        bus.axi4_burst_write(32'h0000_0300, 1, "BURST1", wbuf);
        bus.axi4_burst_read (32'h0000_0300, 1, "BURST1", rbuf);
        check("B5 one-beat burst", last_awlen == 0 && last_arlen == 0 && rbuf[0] === 32'h1111_2222 &&
                                   bus.bfm_pass_count == p0 + 2);

        // B6: RLAST one beat early is a failure, and the bus recovers
        early_rlast = 1'b1;
        f0 = bus.bfm_fail_count;
        bus.axi4_burst_read(32'h0000_0200, 4, "EARLY_RLAST", rbuf);
        check("B6 early RLAST counted as a failure", bus.bfm_fail_count == f0 + 1);
        early_rlast = 1'b0;
        repeat (4) @(posedge clk);
        bus.axi4_lite_single_register_read(32'h0000_0010, "CTRL", rd);
        check("B6 bus usable after the framing error", rd === 32'hCAFE_0001);

        // B7: a dead write-address channel times out instead of hanging
        aw_dead = 1'b1;  bus.bfm_timeout_cycles = 50;
        f0 = bus.bfm_fail_count;
        bus.axi4_lite_single_register_write(32'h0000_0020, "DEAD", 32'hDEAD_DEAD);
        check("B7 AWREADY timeout counted as a failure", bus.bfm_fail_count == f0 + 1);
        @(negedge clk);
        check("B7 AWVALID released after the timeout", bus.axim_awvalid === 1'b0);
        aw_dead = 1'b0;  bus.bfm_timeout_cycles = 10_000;
        repeat (4) @(posedge clk);
        p0 = bus.bfm_pass_count;
        bus.axi4_lite_single_register_write(32'h0000_0020, "ALIVE", 32'hA11E_0001);
        bus.axi4_lite_single_register_read (32'h0000_0020, "ALIVE", rd);
        check("B7 bus usable after the timeout", rd === 32'hA11E_0001 && bus.bfm_pass_count == p0 + 2);

        // B8: invalid arguments fail without touching the bus
        f0 = bus.bfm_fail_count;
        wbuf = new[2];
        bus.axi4_burst_write(32'h0000_0400, 0, "ZERO_LEN", wbuf);
        bus.axi4_burst_write(32'h0000_0400, 4, "SHORT_BUF", wbuf);
        check("B8 zero-length and short-buffer bursts fail", bus.bfm_fail_count == f0 + 2);

        // Bus-level checks over the whole run
        check("BREADY drops after every response", bready_after == 0);
        check("BFM totals: 79 passed, 6 failed", bus.bfm_pass_count == 79 && bus.bfm_fail_count == 6);
        bus.bfm_report();

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "[axim_master_bfm_tb] SIMULATION FAIL");
        $display("[axim_master_bfm_tb] SIMULATION PASS");
        $finish;
    end : MAIN

    initial begin : TIMEOUT
        #5ms;
        $fatal(1, "[axim_master_bfm_tb] SIMULATION FAIL: timeout @%0t", $realtime);
    end : TIMEOUT

endmodule : axim_master_bfm_tb
`default_nettype wire
