// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  apb_sdram_tb.sv - APB register smoke test for apb_sdram.
//  Exercises reset defaults, APB register read/write plumbing, and APB error behavior,
//  then a WRITE/READ round trip through each engine: HY57V641620 (single-clock and
//  SD_ASYNC=1), SD_256M16 and SD_512M16.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module apb_sdram_tb;
    localparam int D = 32;
    localparam int A = 8;
    localparam int O = 8;
    localparam int I = 5;

    localparam logic [A-1:0] ADDR_ID     = 'h00;
    localparam logic [A-1:0] ADDR_STATUS = 'h04;
    localparam logic [A-1:0] ADDR_CTRL   = 'h08;
    localparam logic [A-1:0] ADDR_ADDR   = 'h0C;
    localparam logic [A-1:0] ADDR_WDATA  = 'h10;
    localparam logic [A-1:0] ADDR_WSTRB  = 'h14;
    localparam logic [A-1:0] ADDR_RDATA  = 'h18;
    localparam logic [31:0]  REG_ID      = 32'h5344_524D;

    logic               pclk, presetn;
    logic [A-1:0]       paddr;
    logic [2:0]         pprot;
    logic [O-1:0]       pselx;
    logic               penable, pwrite;
    logic [D-1:0]       pwdata;
    logic [(D/8)-1:0]   pstrb;
    logic               pready;
    logic [D-1:0]       prdata;
    logic               pslverr;

    logic               sdclk;
    wire                sd_clk;
    wire                sd_cke;
    wire                sd_cs_n;
    wire                sd_ras_n;
    wire                sd_cas_n;
    wire                sd_we_n;
    wire                sd_ldqm;
    wire                sd_udqm;
    wire [1:0]          sd_bs;
    wire [11:0]         sd_a;
    tri  [15:0]         sd_dq;

    int pass_count = 0;
    int fail_count = 0;

    apb_sdram #(.D(D), .A(A), .O(O), .I(I), .SD_ASYNC(1'b0)) dut (
        .i_pclk(pclk), .i_presetn(presetn),
        .i_paddr(paddr), .i_pprot(pprot), .i_pselx(pselx),
        .i_penable(penable), .i_pwrite(pwrite), .i_pwdata(pwdata), .i_pstrb(pstrb),
        .o_pready(pready), .o_prdata(prdata), .o_pslverr(pslverr),
        .i_mem_valid(1'b0), .o_mem_ready(), .i_mem_write(1'b0), .i_mem_addr(25'd0),
        .i_mem_wdata(16'd0), .i_mem_wstrb(2'b00), .o_mem_done(), .o_mem_rdata(),
        .i_sdclk(sdclk), .o_sd_clk(sd_clk), .o_sd_cke(sd_cke), .o_sd_cs_n(sd_cs_n),
        .o_sd_ras_n(sd_ras_n), .o_sd_cas_n(sd_cas_n), .o_sd_we_n(sd_we_n),
        .o_sd_ldqm(sd_ldqm), .o_sd_udqm(sd_udqm), .o_sd_bs(sd_bs), .o_sd_a(sd_a),
        .io_sd_dq(sd_dq)
    );

    initial pclk = 1'b0;
    always #5 pclk = ~pclk;

    initial sdclk = 1'b0;
    always #5 sdclk = ~sdclk;

    //-------------------------------------------------------------------------------
    // Minimal DQ bus model: captures the word the controller drives during a
    // write command pulse (CS#/CAS#/WE# all asserted) and replays it on the
    // bus for a few cycles after any read command pulse (CS#/CAS# asserted,
    // WE# released), long enough to cover the controller's CAS-latency
    // sampling cycle. Not a timing-accurate SDRAM part - just enough to close
    // the write/read loop for an APB-level regression.
    //-------------------------------------------------------------------------------
    logic [15:0] tb_mem;
    logic [3:0]  tb_rd_hold = 4'd0;      // starts 0: X here drove X onto DQ under four-state xsim (VER-025)
    always @(negedge pclk) begin
        if (sd_ras_n && !sd_cs_n && !sd_cas_n && !sd_we_n) begin
            tb_mem <= sd_dq;
        end
        else if (sd_ras_n && !sd_cs_n && !sd_cas_n && sd_we_n) begin
            tb_rd_hold <= 4'd6;
        end
        else if (tb_rd_hold != 0) begin
            tb_rd_hold <= tb_rd_hold - 4'd1;
        end
    end
    assign sd_dq = (tb_rd_hold != 0) ? tb_mem : 16'bz;

    //-------------------------------------------------------------------------------
    // Engine regression: one DUT per burst-capable engine (SD_256M16, SD_512M16), on the
    // same APB bus as dut at slave index I+1+g, each with the minimal DQ bus model above.
    // The model also records {bank, row} at ACTIVE and the column at WRITE, so the check
    // covers the 24-bit (256m16) and 25-bit (512m16) command address.
    //-------------------------------------------------------------------------------
    localparam int NE = 2;                                  // g = 0: SD_256M16, 1: SD_512M16
    logic [D-1:0] prdata_e  [NE];
    logic         pready_e  [NE];
    logic         pslverr_e [NE];
    logic [24:0]  wr_addr_e [NE];                           // halfword address of the last WRITE
    for (genvar g = 0; g < NE; g++) begin : g_eng
        localparam int COL_BITS = (g == 1) ? 10 : 9;
        wire         e_clk, e_cke, e_cs_n, e_ras_n, e_cas_n, e_we_n, e_ldqm, e_udqm;
        wire  [1:0]  e_bs;
        wire  [12:0] e_a;
        tri   [15:0] e_dq;
        logic [15:0] e_mem;
        logic [3:0]  e_rd_hold = 4'd0;                  // starts 0 (see tb_rd_hold)
        logic [14:0] e_act;                                 // {bank, row} of the last ACTIVE
        logic [24:0] e_wr_addr;

        apb_sdram #(.D(D), .A(A), .O(O), .I(I + 1 + g), .SD_ASYNC(1'b0),
                    .SD_256M16(g == 0), .SD_512M16(g == 1)) u_dut (
            .i_pclk(pclk), .i_presetn(presetn),
            .i_paddr(paddr), .i_pprot(pprot), .i_pselx(pselx),
            .i_penable(penable), .i_pwrite(pwrite), .i_pwdata(pwdata), .i_pstrb(pstrb),
            .o_pready(pready_e[g]), .o_prdata(prdata_e[g]), .o_pslverr(pslverr_e[g]),
            .i_mem_valid(1'b0), .o_mem_ready(), .i_mem_write(1'b0), .i_mem_addr(25'd0),
            .i_mem_wdata(16'd0), .i_mem_wstrb(2'b00), .o_mem_done(), .o_mem_rdata(),
            .i_sdclk(sdclk), .o_sd_clk(e_clk), .o_sd_cke(e_cke), .o_sd_cs_n(e_cs_n),
            .o_sd_ras_n(e_ras_n), .o_sd_cas_n(e_cas_n), .o_sd_we_n(e_we_n),
            .o_sd_ldqm(e_ldqm), .o_sd_udqm(e_udqm), .o_sd_bs(e_bs), .o_sd_a(e_a),
            .io_sd_dq(e_dq)
        );

        always @(negedge pclk) begin
            if (!e_cs_n && !e_ras_n && e_cas_n && e_we_n) begin
                e_act <= {e_bs, e_a};
            end
            if (e_ras_n && !e_cs_n && !e_cas_n && !e_we_n) begin
                e_mem     <= e_dq;
                e_wr_addr <= 25'({e_act, e_a[COL_BITS-1:0]});
            end
            else if (e_ras_n && !e_cs_n && !e_cas_n && e_we_n) begin
                e_rd_hold <= 4'd6;
            end
            else if (e_rd_hold != 0) begin
                e_rd_hold <= e_rd_hold - 4'd1;
            end
        end
        assign e_dq         = (e_rd_hold != 0) ? e_mem : 16'bz;
        assign wr_addr_e[g] = e_wr_addr;
    end : g_eng

    // APB slave the tasks below address: I (dut) or I+1+g (g_eng[g].u_dut)
    int unsigned sel = I;

    task automatic apb_write(input logic [A-1:0] a, input logic [D-1:0] d, input logic [(D/8)-1:0] st = '1);
        begin
            @(posedge pclk);
            paddr <= a; pwdata <= d; pstrb <= st; pwrite <= 1'b1; pselx <= (O'(1) << sel); penable <= 1'b0;
            @(posedge pclk);
            penable <= 1'b1;
            @(posedge pclk);
            penable <= 1'b0; pselx <= '0; pwrite <= 1'b0; pstrb <= '0;
        end
    endtask

    task automatic apb_read(input logic [A-1:0] a, output logic [D-1:0] d);
        begin
            @(posedge pclk);
            paddr <= a; pwrite <= 1'b0; pselx <= (O'(1) << sel); penable <= 1'b0;
            @(posedge pclk);
            penable <= 1'b1;
            @(posedge pclk);
            d = (sel == I) ? prdata : prdata_e[sel - I - 1];
            penable <= 1'b0; pselx <= '0;
        end
    endtask

    task automatic check_eq(input string name, input logic [31:0] got, exp);
        begin
            if (got === exp) begin
                pass_count++;
                $display("[PASS] %s = 0x%08x", name, got);
            end else begin
                fail_count++;
                $display("[FAIL] %s = 0x%08x (exp 0x%08x)", name, got, exp);
            end
        end
    endtask

    task automatic check_bit(input string name, input logic got, exp);
        begin
            if (got === exp) begin
                pass_count++;
                $display("[PASS] %s = %0d", name, got);
            end else begin
                fail_count++;
                $display("[FAIL] %s = %0d (exp %0d)", name, got, exp);
            end
        end
    endtask

    // Poll STATUS.cmd_pending until clear. Also drains any stale pending
    // command left over from an earlier register-smoke write, since the
    // controller cannot clear cmd_pending until it reaches IDLE post-init.
    // Polls STATUS until cmd_pending clears. rsp_valid is read-to-clear, so the
    // STATUS that showed the completion is kept in idle_status for the caller.
    logic [D-1:0] idle_status;
    task automatic wait_cmd_idle;
        logic [D-1:0] status;
        int to;
        begin
            to = 20000;
            apb_read(ADDR_STATUS, status);
            while (status[3] === 1'b1 && to > 0) begin
                repeat (8) @(posedge pclk);
                apb_read(ADDR_STATUS, status);
                to = to - 1;
            end
            if (to == 0) $fatal(1, "wait_cmd_idle TIMEOUT");
            idle_status = status;
        end
    endtask

    logic [D-1:0] rd;
    logic         cdc_test_done = 1'b0;

    // Per engine (g_eng[g]): name, write data, and the halfword address the engine should
    // put on the bus for ADDR = 0x01C3_5A55 (24 bits for 256m16, 25 for 512m16)
    string        eng_name  [NE] = '{"SD_256M16", "SD_512M16"};
    logic [15:0]  eng_wdata [NE] = '{16'h2561, 16'h5121};
    logic [31:0]  eng_addr  [NE] = '{32'h00C3_5A55, 32'h01C3_5A55};
    initial begin
        presetn = 1'b0;
        paddr = '0;
        pprot = '0;
        pselx = '0;
        penable = 1'b0;
        pwrite = 1'b0;
        pwdata = '0;
        pstrb = '0;

        repeat (5) @(posedge pclk);
        presetn = 1'b1;
        repeat (2) @(posedge pclk);

        apb_read(ADDR_ID, rd);       check_eq("ID", rd, REG_ID);
        apb_read(ADDR_CTRL, rd);     check_eq("CTRL reset", rd[1], 1'b0);
        apb_read(ADDR_ADDR, rd);     check_eq("ADDR reset", rd[24:0], 25'd0);
        apb_read(ADDR_WDATA, rd);    check_eq("WDATA reset", rd[15:0], 16'd0);
        apb_read(ADDR_WSTRB, rd);    check_eq("WSTRB reset", rd[1:0], 2'b11);
        apb_read(ADDR_RDATA, rd);    check_eq("RDATA reset", rd[15:0], 16'd0);

        apb_write(ADDR_CTRL, 32'h0000_0002);
        apb_read (ADDR_CTRL, rd);    check_eq("CTRL write/read", rd[1], 1'b1);

        apb_write(ADDR_ADDR, 32'h0012_3456);
        apb_read (ADDR_ADDR, rd);    check_eq("ADDR write/read", rd[24:0], 25'h0123456);

        apb_write(ADDR_WDATA, 32'h0000_ABCD);
        apb_read (ADDR_WDATA, rd);   check_eq("WDATA write/read", rd[15:0], 16'hABCD);

        apb_write(ADDR_WSTRB, 32'h0000_0001);
        apb_read (ADDR_WSTRB, rd);   check_eq("WSTRB write/read", rd[1:0], 2'b01);

        // WSTRB update is gated by pstrb[0]; byte-1-only write must not update.
        apb_write(ADDR_WSTRB, 32'h0000_0002, 4'b0010);
        apb_read (ADDR_WSTRB, rd);   check_eq("WSTRB pstrb gating", rd[1:0], 2'b01);

        // ADDR update requires any byte strobe; zero strobe must not update.
        apb_write(ADDR_ADDR, 32'h0012_00AA, 4'b0000);
        apb_read (ADDR_ADDR, rd);    check_eq("ADDR pstrb zero no-op", rd[24:0], 25'h0123456);

        // Start pulse should set cmd_pending in STATUS.
        apb_write(ADDR_CTRL, 32'h0000_0001, 4'b0001);
        apb_read (ADDR_STATUS, rd);  check_bit("STATUS cmd_pending set", rd[3], 1'b1);

        // Invalid register offset should raise APB slave error in access phase.
        apb_write(8'h2C, 32'h0);
        check_bit("PSLVERR invalid addr", pslverr, 1'b1);

        // ------------------------------------------------------------------
        // Protocol-level regression: a real WRITE then READ command through
        // the APB register file, backed by the minimal DQ bus model above.
        // ------------------------------------------------------------------
        $display("--- Protocol: WRITE then READ through the SDRAM command interface ---");
        wait_cmd_idle;                                 // drain the smoke test's stale pending command + controller init

        apb_write(ADDR_ADDR,  32'h0000_0005);
        apb_write(ADDR_WDATA, 32'h0000_BEEF);
        apb_write(ADDR_WSTRB, 32'h0000_0003);
        apb_write(ADDR_CTRL,  32'h0000_0003);          // write=1, start=1
        wait_cmd_idle;

        apb_write(ADDR_CTRL,  32'h0000_0001);          // write=0 (read), start=1
        wait_cmd_idle;

        check_bit("PROTO_rsp_valid", idle_status[2], 1'b1);
        apb_read(ADDR_RDATA, rd);  check_eq ("PROTO_rdata_readback", rd[15:0], 32'h0000_BEEF);

        // ------------------------------------------------------------------
        // Engine regression: WRITE then READ through g_eng[0] (SD_256M16) and
        // g_eng[1] (SD_512M16). ADDR bit 24 reaches only the 512m16 engine.
        // ------------------------------------------------------------------
        foreach (eng_name[g]) begin
            sel = I + 1 + g;
            $display("--- Engine (%s): WRITE then READ ---", eng_name[g]);
            apb_write(ADDR_ADDR,  32'h01C3_5A55);
            apb_write(ADDR_WDATA, 32'(eng_wdata[g]));
            apb_write(ADDR_WSTRB, 32'h0000_0003);
            apb_write(ADDR_CTRL,  32'h0000_0003);      // write=1, start=1 (deferred past init)
            wait_cmd_idle;
            check_eq({eng_name[g], "_write_addr"}, 32'(wr_addr_e[g]), eng_addr[g]);

            apb_write(ADDR_CTRL,  32'h0000_0001);      // write=0 (read), start=1
            wait_cmd_idle;
            check_bit({eng_name[g], "_rsp_valid"}, idle_status[2], 1'b1);
            apb_read(ADDR_RDATA, rd);  check_eq({eng_name[g], "_rdata_readback"}, rd[15:0], 32'(eng_wdata[g]));
        end
        sel = I;

        wait (cdc_test_done === 1'b1);

        $display("[apb_sdram_tb] pass=%0d fail=%0d", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "apb_sdram_tb FAILED");
        $finish;
    end

    //-------------------------------------------------------------------------------
    // CDC regression: a second DUT with SD_ASYNC=1, running its SDRAM controller on
    // a separate, non-integer-ratio clock domain, proving the toggle-handshake CDC
    // carries a write+read command round trip across the crossing correctly.
    //-------------------------------------------------------------------------------
    logic               pclk_b, presetn_b, sdclk_b;
    logic [A-1:0]       paddr_b;
    logic [2:0]         pprot_b;
    logic [O-1:0]       pselx_b;
    logic               penable_b, pwrite_b;
    logic [D-1:0]       pwdata_b;
    logic [(D/8)-1:0]   pstrb_b;
    logic               pready_b;
    logic [D-1:0]       prdata_b;
    logic               pslverr_b;

    wire                sd_clk_b, sd_cke_b, sd_cs_n_b, sd_ras_n_b, sd_cas_n_b, sd_we_n_b;
    wire                sd_ldqm_b, sd_udqm_b;
    wire [1:0]          sd_bs_b;
    wire [11:0]         sd_a_b;
    tri  [15:0]         sd_dq_b;

    apb_sdram #(.D(D), .A(A), .O(O), .I(I), .SD_ASYNC(1'b1)) dut_async (
        .i_pclk(pclk_b), .i_presetn(presetn_b),
        .i_paddr(paddr_b), .i_pprot(pprot_b), .i_pselx(pselx_b),
        .i_penable(penable_b), .i_pwrite(pwrite_b), .i_pwdata(pwdata_b), .i_pstrb(pstrb_b),
        .o_pready(pready_b), .o_prdata(prdata_b), .o_pslverr(pslverr_b),
        .i_mem_valid(1'b0), .o_mem_ready(), .i_mem_write(1'b0), .i_mem_addr(25'd0),
        .i_mem_wdata(16'd0), .i_mem_wstrb(2'b00), .o_mem_done(), .o_mem_rdata(),
        .i_sdclk(sdclk_b), .o_sd_clk(sd_clk_b), .o_sd_cke(sd_cke_b), .o_sd_cs_n(sd_cs_n_b),
        .o_sd_ras_n(sd_ras_n_b), .o_sd_cas_n(sd_cas_n_b), .o_sd_we_n(sd_we_n_b),
        .o_sd_ldqm(sd_ldqm_b), .o_sd_udqm(sd_udqm_b), .o_sd_bs(sd_bs_b), .o_sd_a(sd_a_b),
        .io_sd_dq(sd_dq_b)
    );

    initial pclk_b = 1'b0;
    always #5 pclk_b = ~pclk_b;     // same 100 MHz APB clock as the sync DUT

    initial sdclk_b = 1'b0;
    always #3 sdclk_b = ~sdclk_b;   // ~167 MHz controller clock, deliberately async to pclk_b

    // Same minimal DQ bus model as the sync DUT, on the sdclk_b domain.
    logic [15:0] tb_mem_b;
    logic [3:0]  tb_rd_hold_b = 4'd0;    // starts 0 (see tb_rd_hold)
    always @(negedge sdclk_b) begin
        if (sd_ras_n_b && !sd_cs_n_b && !sd_cas_n_b && !sd_we_n_b) begin
            tb_mem_b <= sd_dq_b;
        end
        else if (sd_ras_n_b && !sd_cs_n_b && !sd_cas_n_b && sd_we_n_b) begin
            tb_rd_hold_b <= 4'd6;
        end
        else if (tb_rd_hold_b != 0) begin
            tb_rd_hold_b <= tb_rd_hold_b - 4'd1;
        end
    end
    assign sd_dq_b = (tb_rd_hold_b != 0) ? tb_mem_b : 16'bz;

    task automatic apb_write_b(input logic [A-1:0] a, input logic [D-1:0] d, input logic [(D/8)-1:0] st = '1);
        begin
            @(posedge pclk_b);
            paddr_b <= a; pwdata_b <= d; pstrb_b <= st; pwrite_b <= 1'b1; pselx_b <= (O'(1) << I); penable_b <= 1'b0;
            @(posedge pclk_b);
            penable_b <= 1'b1;
            @(posedge pclk_b);
            penable_b <= 1'b0; pselx_b <= '0; pwrite_b <= 1'b0; pstrb_b <= '0;
        end
    endtask

    task automatic apb_read_b(input logic [A-1:0] a, output logic [D-1:0] d);
        begin
            @(posedge pclk_b);
            paddr_b <= a; pwrite_b <= 1'b0; pselx_b <= (O'(1) << I); penable_b <= 1'b0;
            @(posedge pclk_b);
            penable_b <= 1'b1;
            @(posedge pclk_b);
            d = prdata_b;
            penable_b <= 1'b0; pselx_b <= '0;
        end
    endtask

    logic [D-1:0] idle_status_b;                      // STATUS that showed the completion
    task automatic wait_cmd_idle_b;
        logic [D-1:0] status;
        int to;
        begin
            to = 20000;
            apb_read_b(ADDR_STATUS, status);
            while (status[3] === 1'b1 && to > 0) begin
                repeat (8) @(posedge pclk_b);
                apb_read_b(ADDR_STATUS, status);
                to = to - 1;
            end
            if (to == 0) $fatal(1, "wait_cmd_idle_b TIMEOUT");
            idle_status_b = status;
        end
    endtask

    logic [D-1:0] rd_b;
    initial begin
        presetn_b = 1'b0;
        paddr_b = '0;
        pprot_b = '0;
        pselx_b = '0;
        penable_b = 1'b0;
        pwrite_b = 1'b0;
        pwdata_b = '0;
        pstrb_b = '0;

        repeat (5) @(posedge pclk_b);
        presetn_b = 1'b1;
        repeat (2) @(posedge pclk_b);

        $display("--- CDC (SD_ASYNC=1): WRITE then READ across the toggle-handshake crossing ---");
        wait_cmd_idle_b;

        apb_write_b(ADDR_ADDR,  32'h0000_0009);
        apb_write_b(ADDR_WDATA, 32'h0000_CAFE);
        apb_write_b(ADDR_WSTRB, 32'h0000_0003);
        apb_write_b(ADDR_CTRL,  32'h0000_0003);        // write=1, start=1
        wait_cmd_idle_b;

        apb_write_b(ADDR_CTRL,  32'h0000_0001);        // write=0 (read), start=1
        wait_cmd_idle_b;

        check_bit("CDC_rsp_valid", idle_status_b[2], 1'b1);
        apb_read_b(ADDR_RDATA, rd_b);  check_eq ("CDC_rdata_readback", rd_b[15:0], 32'h0000_CAFE);

        cdc_test_done = 1'b1;
    end

    initial begin
        #1000000 $fatal(1, "apb_sdram_tb TIMEOUT");
    end
endmodule
`default_nettype wire
