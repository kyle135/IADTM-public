//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        pcie_link_tb.v
//  Module:      pcie_link_tb
//  Description:
//      The PCIe-only image as built (Xilinx's core, with the encrypted models of the hard
//      block and the GTP) connected over the serial lane to a root port, which is the same
//      hard block facing the other way (scripts/pcie_root_port.py). Plain Verilog, run in
//      Questa by `make link_check` (`make link_check_isim` for a licensed ISim). It trains the link, then does what a PC does: the
//      Set_Slot_Power_Limit message, a configuration read of the IDs, the BARs and the
//      command register, one memory write and the read back.
//
//      Both sides carry pcie_probe. Their memories go to link_ep.txt and link_rp.txt in
//      the form host/pcie_probe.py --load reads, so the same tool shows the simulated link
//      and the board's.
//
//      Limits: root port and endpoint are one design, so a fault both share does not show;
//      a PC's root port may order or time things differently.
//
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`timescale 1ps/1ps
module pcie_link_tb;
    reg  clk100 = 1'b0, ref_clk = 1'b0, rst_n = 1'b0, rp_rst_n = 1'b0;
    always #5000 clk100 = ~clk100;              // the board's oscillator
    always #4999 ref_clk = ~ref_clk;            // the slot's clock, 200 ppm away
    wire dn_p, dn_n, up_p, up_n;                // downstream (root to endpoint), upstream
    wire [7:0] led;
    integer errors, limit_us;

    pcie_only_top dut
    (   .i_clk_100 ( clk100 ), .i_rst_n ( rst_n ), .o_led ( led ),
        .i_pcie_clk_p ( ref_clk ), .i_pcie_clk_n ( ~ref_clk ),
        .i_pcie_rxp ( dn_p ), .i_pcie_rxn ( dn_n ), .o_pcie_txp ( up_p ), .o_pcie_txn ( up_n ));

    // The root port and its transaction interface
    wire         trn_clk, trn_reset_n, lnk_up_n, tdst_rdy_n, rsof_n, reof_n, rsrc_rdy_n;
    reg  [63:0]  td;
    reg  [7:0]   trem_n;
    reg          tsof_n, teof_n, tsrc_rdy_n;
    wire [63:0]  rd;
    wire [7:0]   rrem_n;
    root_port_x1 #(.PCI_EXP_INT_FREQ(0), .PCI_EXP_REF_FREQ(0), .MPS(3'b000)) rp
    (   .pci_exp_txp ( dn_p ), .pci_exp_txn ( dn_n ), .pci_exp_rxp ( up_p ), .pci_exp_rxn ( up_n ),
        .trn_clk ( trn_clk ), .trn_reset_n ( trn_reset_n ), .trn_lnk_up_n ( lnk_up_n ),
        .trn_td ( td ), .trn_trem_n ( trem_n ), .trn_tsof_n ( tsof_n ), .trn_teof_n ( teof_n ),
        .trn_tsrc_rdy_n ( tsrc_rdy_n ), .trn_tdst_rdy_n ( tdst_rdy_n ), .trn_tdst_dsc_n ( ),
        .trn_tsrc_dsc_n ( 1'b1 ), .trn_terrfwd_n ( 1'b1 ), .trn_tbuf_av ( ),
        .trn_rd ( rd ), .trn_rrem_n ( rrem_n ), .trn_rsof_n ( rsof_n ), .trn_reof_n ( reof_n ),
        .trn_rsrc_rdy_n ( rsrc_rdy_n ), .trn_rsrc_dsc_n ( ), .trn_rdst_rdy_n ( 1'b0 ),
        .trn_rerrfwd_n ( ), .trn_rnp_ok_n ( 1'b0 ), .trn_rbar_hit_n ( ), .trn_rfc_nph_av ( ),
        .trn_rfc_npd_av ( ), .trn_rfc_ph_av ( ), .trn_rfc_pd_av ( ), .trn_rcpl_streaming_n ( 1'b1 ),
        .cfg_do ( ), .cfg_rd_wr_done_n ( ), .cfg_di ( 32'd0 ), .cfg_byte_en_n ( 4'hF ), .cfg_dwaddr ( 10'd0 ),
        .cfg_wr_en_n ( 1'b1 ), .cfg_rd_en_n ( 1'b1 ), .cfg_err_cor_n ( 1'b1 ), .cfg_err_ur_n ( 1'b1 ),
        .cfg_err_ecrc_n ( 1'b1 ), .cfg_err_cpl_timeout_n ( 1'b1 ), .cfg_err_cpl_abort_n ( 1'b1 ),
        .cfg_err_cpl_unexpect_n ( 1'b1 ), .cfg_err_posted_n ( 1'b1 ), .cfg_err_tlp_cpl_header ( 48'd0 ),
        .cfg_err_cpl_rdy_n ( ), .cfg_err_locked_n ( 1'b1 ), .cfg_interrupt_n ( 1'b1 ), .cfg_interrupt_rdy_n ( ),
        .cfg_interrupt_assert_n ( 1'b1 ), .cfg_interrupt_di ( 8'd0 ), .cfg_interrupt_do ( ),
        .cfg_interrupt_mmenable ( ), .cfg_interrupt_msienable ( ), .cfg_to_turnoff_n ( ), .cfg_pm_wake_n ( 1'b1 ),
        .cfg_pcie_link_state_n ( ), .cfg_trn_pending_n ( 1'b1 ), .cfg_bus_number ( ), .cfg_device_number ( ),
        .cfg_function_number ( ), .cfg_dsn ( 64'd0 ), .cfg_status ( ), .cfg_command ( ), .cfg_dstatus ( ),
        .cfg_dcommand ( ), .cfg_lstatus ( ), .cfg_lcommand ( ), .fast_train_simulation_only ( 1'b0 ),
        .sys_clk ( ref_clk ), .refclkout ( ), .sys_reset_n ( rp_rst_n ));

`define EP dut.u_pcie.u_ep.pcie_ep0.pcie_blk
`define RP rp.pcie_ep0.pcie_blk

    // What each side's link and data link state do
    always @(`EP.l0_ltssm_state or `EP.l0_dl_up_down or `EP.w_probe_vc_status or `EP.llk_tc_status)
        $display("%9d ns  EP  ltssm %h  DL %h  VC %h  TL %h", $time / 1000, `EP.l0_ltssm_state, `EP.l0_dl_up_down,
                 `EP.w_probe_vc_status, `EP.llk_tc_status);
    always @(`RP.l0_ltssm_state or `RP.l0_dl_up_down or `RP.w_probe_vc_status or `RP.llk_tc_status)
        $display("%9d ns  RP  ltssm %h  DL %h  VC %h  TL %h", $time / 1000, `RP.l0_ltssm_state, `RP.l0_dl_up_down,
                 `RP.w_probe_vc_status, `RP.llk_tc_status);

    // Completions the root port receives: header and first data word, by tag
    reg  [31:0] cpl_data [0:255];
    reg  [2:0]  cpl_status [0:255];
    reg         cpl_seen [0:255];
    reg         cpl_has_data [0:255];       // CplD rather than Cpl
    reg         r_cpl, r_second, r_has_data;
    reg  [2:0]  r_status;
    integer     n;
    initial begin r_cpl = 0; r_second = 0; for (n = 0; n < 256; n = n + 1) cpl_seen[n] = 1'b0; end
    always @(posedge trn_clk) if (!rsrc_rdy_n) begin
        if (!rsof_n) begin
            r_cpl      <= (rd[60:56] == 5'h0A);
            r_has_data <= rd[62];
            r_status   <= rd[15:13];
            r_second <= 1'b1;
        end
        else if (r_second) begin
            r_second <= 1'b0;
            if (r_cpl) begin
                cpl_seen[rd[47:40]]     <= 1'b1;
                cpl_has_data[rd[47:40]] <= r_has_data;
                cpl_status[rd[47:40]]   <= r_status;
                cpl_data[rd[47:40]]   <= {rd[7:0], rd[15:8], rd[23:16], rd[31:24]};
            end
        end
    end

    task beat(input [63:0] v, input sof, input eof, input [7:0] rem);
        begin
            td <= #100 v; tsof_n <= #100 ~sof; teof_n <= #100 ~eof; trem_n <= #100 rem; tsrc_rdy_n <= #100 1'b0;
            @(posedge trn_clk);
            while (tdst_rdy_n) @(posedge trn_clk);
            tsrc_rdy_n <= #100 1'b1; tsof_n <= #100 1'b1; teof_n <= #100 1'b1;
        end
    endtask
    // A request of three header words, with one data word if has_data
    task request(input [31:0] h0, input [31:0] h1, input [31:0] h2, input has_data, input [31:0] data);
        begin
            beat({h0, h1}, 1'b1, 1'b0, 8'h00);
            beat({h2, data[7:0], data[15:8], data[23:16], data[31:24]}, 1'b0, 1'b1, has_data ? 8'h00 : 8'h0F);
        end
    endtask
    reg ok;
    task completion(input [7:0] tag, input [511:0] what);
        integer k;
        begin
            k = 0;
            while (!cpl_seen[tag] && k < 1250) begin @(posedge trn_clk); k = k + 1; end     // 20 us
            ok = cpl_seen[tag];
            if (ok && cpl_has_data[tag])
                $display("%9d ns  %0s: status %0d data %h", $time / 1000, what, cpl_status[tag], cpl_data[tag]);
            else if (ok)
                $display("%9d ns  %0s: status %0d, no data", $time / 1000, what, cpl_status[tag]);
            else begin $display("[FAIL] %9d ns  %0s: no completion", $time / 1000, what); errors = errors + 1; end
        end
    endtask
    task check(input good, input [511:0] what);
        if (!good) begin errors = errors + 1; $display("[FAIL] %0s", what); end
    endtask
    localparam [15:0] CARD = 16'h0100;          // the card is 01:00.0
    task cfg_read(input [7:0] tag, input [11:0] register, input [511:0] what);
        begin
            request(32'h0400_0001, {16'd0, tag, 8'h0F}, {CARD, 4'd0, register}, 1'b0, 32'd0);
            completion(tag, what);
        end
    endtask
    task cfg_write(input [7:0] tag, input [11:0] register, input [31:0] v, input [511:0] what);
        begin
            request(32'h4400_0001, {16'd0, tag, 8'h0F}, {CARD, 4'd0, register}, 1'b1, v);
            completion(tag, what);
        end
    endtask

    initial begin
        errors = 0;
        if (!$value$plusargs("LIMIT_US=%d", limit_us)) limit_us = 600;
        td = 0; trem_n = 8'h00; tsof_n = 1'b1; teof_n = 1'b1; tsrc_rdy_n = 1'b1;
        #500000 rst_n = 1'b1; #500000 rp_rst_n = 1'b1;
        while ((lnk_up_n !== 1'b0 || !dut.w_status[0]) && $time / 1000000 < limit_us) #100000;
        if (lnk_up_n !== 1'b0 || !dut.w_status[0]) begin
            $display("[FAIL] link up: root port %b, endpoint %b after %0d us", ~lnk_up_n, dut.w_status[0], limit_us);
            errors = errors + 1;
        end
        else begin
            $display("%9d ns  both sides report the link up", $time / 1000);
            @(posedge trn_clk);
            // MsgD Set_Slot_Power_Limit: a four-word header, 25 W
            beat({32'h7400_0001, 32'h0000_0050}, 1'b1, 1'b0, 8'h00);
            beat(64'd0, 1'b0, 1'b0, 8'h00);
            beat({32'h1900_0000, 32'd0}, 1'b0, 1'b1, 8'h0F);
            cfg_read(8'd1, 12'h000, "config read 000 (IDs)");
            check(ok && cpl_data[1] === 32'h0007_10EE, "vendor and device");
            cfg_write(8'd2, 12'h010, 32'hFFFF_FFFF, "config write 010");
            cfg_read(8'd3, 12'h010, "config read 010 (BAR0 size)");
            check(ok && cpl_data[3] === 32'hFFFF_0000, "BAR0 size");
            cfg_write(8'd4, 12'h010, 32'hF000_0000, "config write 010 (BAR0)");
            cfg_write(8'd5, 12'h014, 32'hF010_0000, "config write 014 (BAR1)");
            cfg_write(8'd6, 12'h004, 32'h0000_0006, "config write 004 (memory, bus master)");
            request(32'h4000_0001, 32'h0000_000F, 32'hF000_0010, 1'b1, 32'hCAFE_F00D);
            request(32'h0000_0001, 32'h0000_070F, 32'hF000_0010, 1'b0, 32'd0);
            completion(8'd7, "memory read F0000010");
            check(ok && cpl_data[7] === 32'hCAFE_F00D, "memory read back");
        end
        finish_up;
    end

    integer fd;
`define DUMP(SIDE, NAME) \
            fd = $fopen(NAME, "w"); \
            $fdisplay(fd, "STATUS %h", SIDE.u_probe.w_status); \
            for (n = 0; n < SIDE.u_probe.u_rx.r_all_ptr; n = n + 1) $fdisplay(fd, "ENTRY %h", {4'd0, n[11:0], 36'd0, SIDE.u_probe.u_rx.r_mem_all[n]}); \
            for (n = 0; n < SIDE.u_probe.u_rx.r_tlp_ptr; n = n + 1) $fdisplay(fd, "ENTRY %h", {4'd1, n[11:0], 36'd0, SIDE.u_probe.u_rx.r_mem_tlp[n]}); \
            for (n = 0; n < SIDE.u_probe.u_tx.r_all_ptr; n = n + 1) $fdisplay(fd, "ENTRY %h", {4'd2, n[11:0], 36'd0, SIDE.u_probe.u_tx.r_mem_all[n]}); \
            for (n = 0; n < SIDE.u_probe.u_tx.r_tlp_ptr; n = n + 1) $fdisplay(fd, "ENTRY %h", {4'd3, n[11:0], 36'd0, SIDE.u_probe.u_tx.r_mem_tlp[n]}); \
            for (n = 0; n < SIDE.u_probe.r_log_ptr; n = n + 1) $fdisplay(fd, "ENTRY %h", {4'd4, n[11:0], SIDE.u_probe.r_log[n]}); \
            $fclose(fd);
    task finish_up;
        begin
            #5000000;
            `DUMP(`EP, "link_ep.txt")
            `DUMP(`RP, "link_rp.txt")
            if (errors == 0) $display("SIMULATION PASS: pcie_link_tb");
            else $display("SIMULATION FAIL: %0d errors", errors);
            $finish;
        end
    endtask
endmodule
