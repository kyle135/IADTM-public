//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        pcie_blk_plus_model.sv
//  Module:      endpoint_blk_plus_v1_13x1 (simulation only)
//
//  Description:
//      Stand-in for Xilinx's Endpoint Block Plus for PCI Express v1.13 (x1 top), which
//      is Xilinx-licensed and not in the repository, for Verilator benches of the ML505
//      fpga_top (VER-068). It has the core's port list and the parameters ml505_pcie
//      sets, and plays both the link and the root port:
//
//        Link:  trn_clk runs at 62.5 MHz once sys_clk toggles; trn_reset_n and
//               trn_lnk_up_n release LINK_CYCLES trn_clk cycles after sys_reset_n.
//               link_reset() takes the link down and up again; the configuration
//               space is reset with it, so the bench enumerates again.
//        Configuration space: a type-0 header built from the parameters (IDs, class,
//               BARs). cfg_rd()/cfg_wr() access it as a root port's configuration
//               requests would: BARs size by writing all ones, the first write sets the
//               bus and device numbers (cfg_bus_number...), the command register gates
//               BAR decoding (memory space enable) as in the hard block.
//        Receive (root port to endpoint): mem_wr()/mem_rd_req() build memory TLPs
//               (3-DW headers below 4 GB, else 4-DW), decode the BAR as the hard block
//               does, and send them on trn_r* in the core's format (first DW in 63:32,
//               payload byte 0 in bits 31:24 of its DW). A request that hits no BAR
//               never reaches the TRN side: a read gets an Unsupported Request
//               completion from the model, a write is dropped. send_tlp() sends any
//               TLP (for requests the user logic must reject). For a 64-bit BAR both
//               hit bits of the pair are asserted.
//        Transmit (endpoint to root port): every TLP on trn_t* is collected and
//               checked for framing; completions are kept by tag for cpl_wait().
//               cpl_wait()'s timeout (CPL_TIMEOUT) starts when the request has been
//               taken on trn_r*, not when it was queued behind earlier TLPs.
//               mem_rd() = mem_rd_req() + cpl_wait(), with the completion's header
//               checked against the request (CplD, length, byte count, lower
//               address, requester and completer IDs, tag, status).
//        THROTTLE (0-100): percentage of cycles with no receive beat offered and with
//               trn_tdst_rdy_n high, to exercise the user logic's handshakes.
//
//      Failures print "[FAIL] pcie_model: ..." and count in `errors`.
//      Not modelled: flow-control credits, the configuration interface (cfg_di...),
//      interrupts, power management, error reporting, data poisoning, the GTP.
//
//  Date:        2026-12-18
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module endpoint_blk_plus_v1_13x1
#(  //--------------------------------------//-------------------------------------------
    // Parameters (those ml505_pcie sets)   // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter string       C_XDEVICE          = "xc5vlx50t",
    parameter integer      PCI_EXP_INT_FREQ   = 0,            // 0: 62.5 MHz trn_clk
    parameter integer      PCI_EXP_REF_FREQ   = 0,            // 0: 100 MHz sys_clk
    parameter logic [31:0] VEN_ID_temp        = 32'h0000_10EE,
    parameter logic [31:0] DEV_ID_temp        = 32'h0000_0007,
    parameter logic [31:0] SUBSYS_VEN_ID_temp = 32'h0000_10EE,
    parameter logic [31:0] SUBSYS_ID_temp     = 32'h0000_0007,
    parameter logic [23:0] CLASS_CODE         = 24'h05_80_00,
    parameter logic [31:0] BAR0               = 32'hFFFF_0000,
    parameter logic [31:0] BAR1               = 32'h0000_0000,
    parameter logic [31:0] BAR2               = 32'h0000_0000,
    parameter logic [31:0] BAR3               = 32'h0000_0000,
    parameter logic [31:0] BAR4               = 32'h0000_0000,
    parameter logic [31:0] BAR5               = 32'h0000_0000,
    parameter logic [31:0] XROM_BAR           = 32'h0000_0000,
    parameter logic [2:0]  MPS                = 3'b000,       // 128 bytes
    //--------------------------------------//-------------------------------------------
    // Model parameters                     // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter integer      LINK_CYCLES        = 64,           // trn_clk cycles to link up
    parameter integer      CPL_TIMEOUT        = 20000         // trn_clk cycles per completion
)  (//--------------------------------------//-------------------------------------------
    // PCI Express pins                     //
    //--------------------------------------//-------------------------------------------
    output wire         pci_exp_txp, pci_exp_txn,
    input  wire         pci_exp_rxp, pci_exp_rxn,
    //--------------------------------------//-------------------------------------------
    // Transaction (TRN) interface          //
    //--------------------------------------//-------------------------------------------
    output logic        trn_clk = 1'b0,
    output logic        trn_reset_n = 1'b0,
    output logic        trn_lnk_up_n = 1'b1,
    input  wire  [63:0] trn_td,
    input  wire  [7:0]  trn_trem_n,
    input  wire         trn_tsof_n, trn_teof_n, trn_tsrc_rdy_n,
    output logic        trn_tdst_rdy_n = 1'b1,
    output wire         trn_tdst_dsc_n,
    input  wire         trn_tsrc_dsc_n, trn_terrfwd_n,
    output wire  [3:0]  trn_tbuf_av,
    output logic [63:0] trn_rd = '0,
    output logic [7:0]  trn_rrem_n = '0,
    output logic        trn_rsof_n = 1'b1, trn_reof_n = 1'b1, trn_rsrc_rdy_n = 1'b1,
    output wire         trn_rsrc_dsc_n,
    input  wire         trn_rdst_rdy_n,
    output wire         trn_rerrfwd_n,
    input  wire         trn_rnp_ok_n,
    output logic [6:0]  trn_rbar_hit_n = 7'h7F,
    output wire  [7:0]  trn_rfc_nph_av, trn_rfc_ph_av,
    output wire  [11:0] trn_rfc_npd_av, trn_rfc_pd_av,
    input  wire         trn_rcpl_streaming_n,
    //--------------------------------------//-------------------------------------------
    // Configuration interface              //
    //--------------------------------------//-------------------------------------------
    output wire  [31:0] cfg_do,
    output wire         cfg_rd_wr_done_n,
    input  wire  [31:0] cfg_di,
    input  wire  [3:0]  cfg_byte_en_n,
    input  wire  [9:0]  cfg_dwaddr,
    input  wire         cfg_wr_en_n, cfg_rd_en_n,
    input  wire         cfg_err_cor_n, cfg_err_ur_n, cfg_err_ecrc_n, cfg_err_cpl_timeout_n,
    input  wire         cfg_err_cpl_abort_n, cfg_err_cpl_unexpect_n, cfg_err_posted_n,
    input  wire  [47:0] cfg_err_tlp_cpl_header,
    output wire         cfg_err_cpl_rdy_n,
    input  wire         cfg_err_locked_n,
    input  wire         cfg_interrupt_n,
    output wire         cfg_interrupt_rdy_n,
    input  wire         cfg_interrupt_assert_n,
    input  wire  [7:0]  cfg_interrupt_di,
    output wire  [7:0]  cfg_interrupt_do,
    output wire  [2:0]  cfg_interrupt_mmenable,
    output wire         cfg_interrupt_msienable,
    output wire         cfg_to_turnoff_n,
    input  wire         cfg_pm_wake_n,
    output wire  [2:0]  cfg_pcie_link_state_n,
    input  wire         cfg_trn_pending_n,
    output logic [7:0]  cfg_bus_number = '0,
    output logic [4:0]  cfg_device_number = '0,
    output logic [2:0]  cfg_function_number = '0,
    input  wire  [63:0] cfg_dsn,
    output wire  [15:0] cfg_status, cfg_command, cfg_dstatus, cfg_dcommand,
    output wire  [15:0] cfg_lstatus, cfg_lcommand,
    input  wire         fast_train_simulation_only,
    //--------------------------------------//-------------------------------------------
    // System interface                     //
    //--------------------------------------//-------------------------------------------
    input  wire         sys_clk,
    output wire         refclkout,
    input  wire         sys_reset_n
);
    //-----------------------------------------------------------------------------------
    // State visible to the bench
    //-----------------------------------------------------------------------------------
    int          errors   = 0;                  // Model-detected failures
    int          THROTTLE = 0;                  // Percent of idle/back-pressure cycles
    int          rx_tlps  = 0;                  // TLPs delivered on trn_r*
    int          tx_tlps  = 0;                  // TLPs taken from trn_t*
    int          ur_local = 0;                  // URs answered by the model (no BAR hit)
    logic [31:0] cfg [0:15];                    // Type-0 header, DW 0-15
    logic [15:0] tx_req_ids [$];                // Requester IDs seen on non-completion TX TLPs
    // Received completions, by tag: header DWs 0-2 and the payload (TRN byte order)
    logic [31:0] cpl_h0 [int], cpl_h1 [int], cpl_h2 [int];
    logic [31:0] cpl_data [int][$];

    //-----------------------------------------------------------------------------------
    // Clock, reset, link
    //-----------------------------------------------------------------------------------
    logic r_sys_seen = 1'b0;
    logic r_force_down = 1'b0;
    int   r_up_cnt = 0;
    always @(posedge sys_clk) r_sys_seen <= 1'b1;
    initial begin
        wait (r_sys_seen);
        forever #8.0 trn_clk = ~trn_clk;
    end
    always @(posedge trn_clk) begin
        if (!sys_reset_n || r_force_down) begin
            r_up_cnt     <= 0;
            trn_reset_n  <= 1'b0;
            trn_lnk_up_n <= 1'b1;
        end
        else if (r_up_cnt < LINK_CYCLES) r_up_cnt <= r_up_cnt + 1;
        else begin
            trn_reset_n  <= 1'b1;
            trn_lnk_up_n <= 1'b0;
        end
    end

    // The link goes down (DL_Down): the function's configuration space is reset as by a
    // hot reset, so the root port enumerates it again once the link is back.
    task automatic link_reset(input int cycles);
        @(posedge trn_clk) r_force_down <= 1'b1;
        repeat (cycles) @(posedge trn_clk);
        cfg_init();
        r_force_down <= 1'b0;
        wait (!trn_lnk_up_n);
    endtask

    assign pci_exp_txp      = 1'b0;
    assign pci_exp_txn      = 1'b1;
    assign refclkout        = sys_clk;
    assign trn_tdst_dsc_n   = 1'b1;
    assign trn_tbuf_av      = 4'hF;
    assign trn_rsrc_dsc_n   = 1'b1;
    assign trn_rerrfwd_n    = 1'b1;
    assign trn_rfc_nph_av   = 8'd8;
    assign trn_rfc_ph_av    = 8'd8;
    assign trn_rfc_npd_av   = 12'd0;
    assign trn_rfc_pd_av    = 12'd64;
    assign cfg_do           = 32'd0;
    assign cfg_rd_wr_done_n = 1'b1;
    assign cfg_err_cpl_rdy_n       = 1'b0;
    assign cfg_interrupt_rdy_n     = 1'b1;
    assign cfg_interrupt_do        = 8'd0;
    assign cfg_interrupt_mmenable  = 3'd0;
    assign cfg_interrupt_msienable = 1'b0;
    assign cfg_to_turnoff_n        = 1'b1;
    assign cfg_pcie_link_state_n   = trn_lnk_up_n ? 3'b111 : 3'b110;   // L0 when up
    assign cfg_command   = cfg[1][15:0];
    assign cfg_status    = cfg[1][31:16];
    assign cfg_dstatus   = 16'h0000;
    assign cfg_dcommand  = {1'b0, 3'b010, 4'b0000, MPS, 5'b00000};   // MRRS 512, MPS
    assign cfg_lstatus   = trn_lnk_up_n ? 16'h0000 : 16'h1011;       // x1, 2.5 GT/s
    assign cfg_lcommand  = 16'h0000;

    //-----------------------------------------------------------------------------------
    // Configuration space
    //-----------------------------------------------------------------------------------
    function automatic logic [31:0] bar_param(input int n);
        case (n)
            0: return BAR0; 1: return BAR1; 2: return BAR2;
            3: return BAR3; 4: return BAR4; default: return BAR5;
        endcase
    endfunction
    // BAR n is a 64-bit memory BAR (its pair is n, n + 1)
    function automatic bit bar_is64(input int n);
        logic [31:0] p = bar_param(n);
        return (n < 5) && !p[0] && (p[2:1] == 2'b10);
    endfunction
    // BAR n is the upper half of a 64-bit pair
    function automatic bit bar_is_upper(input int n);
        return (n > 0) && bar_is64(n - 1);
    endfunction
    // Writable bits of BAR n (the upper half of a 64-bit pair is all writable mask bits)
    function automatic logic [31:0] bar_wmask(input int n);
        logic [31:0] p = bar_param(n);
        if (bar_is_upper(n)) return p;
        return p[0] ? (p & 32'hFFFF_FFFC) : (p & 32'hFFFF_FFF0);
    endfunction
    function automatic logic [31:0] bar_attr(input int n);
        logic [31:0] p = bar_param(n);
        if (bar_is_upper(n)) return 32'd0;
        return p[0] ? {30'd0, p[1:0]} : {28'd0, p[3:0]};
    endfunction

    function automatic void cfg_init();
        for (int i = 0; i < 16; i++) cfg[i] = 32'd0;
        cfg[0]  = {DEV_ID_temp[15:0], VEN_ID_temp[15:0]};
        cfg[1]  = {16'h0010, 16'h0000};         // capabilities list; command 0
        cfg[2]  = {CLASS_CODE, 8'h00};
        cfg[3]  = 32'h0000_0000;
        for (int n = 0; n < 6; n++) cfg[4 + n] = bar_attr(n);
        cfg[11] = {SUBSYS_ID_temp[15:0], SUBSYS_VEN_ID_temp[15:0]};
        cfg[12] = 32'd0;                        // no expansion ROM (XROM_BAR 0)
        cfg[13] = 32'h0000_0040;                // capabilities pointer
        cfg_bus_number = '0; cfg_device_number = '0; cfg_function_number = '0;
    endfunction
    initial cfg_init();

    function automatic logic [31:0] cfg_rd(input int dw);
        return (dw < 16) ? cfg[dw] : 32'd0;
    endfunction

    // A configuration write, as a type-0 request to bus/device; the first one sets
    // the endpoint's bus and device numbers (PCIe base spec 2.2.6.2).
    task automatic cfg_wr(input logic [7:0] bus, input logic [4:0] dev, input int dw,
                          input logic [31:0] data);
        cfg_bus_number    = bus;
        cfg_device_number = dev;
        if (dw == 1)
            cfg[1][15:0] = data[15:0] & 16'h0546;   // memory, bus master, parity, SERR, INTx disable
        else if (dw >= 4 && dw <= 9)
            cfg[dw] = (data & bar_wmask(dw - 4)) | bar_attr(dw - 4);
    endtask

    // BAR n's base (64-bit for a pair) and size mask
    function automatic logic [63:0] bar_base(input int n);
        if (bar_is64(n)) return {cfg[5 + n], cfg[4 + n] & 32'hFFFF_FFF0};
        return {32'd0, cfg[4 + n] & bar_wmask(n)};
    endfunction
    function automatic logic [63:0] bar_mask(input int n);
        if (bar_is64(n)) return {bar_param(n + 1), bar_wmask(n)};
        return {32'hFFFF_FFFF, bar_wmask(n)};
    endfunction

    // The hard block's BAR decode: active-high hit bits, 0 if none or memory disabled
    function automatic logic [6:0] bar_hit(input logic [63:0] addr);
        logic [6:0]  h = '0;
        logic [31:0] p;
        if (!cfg[1][1]) return '0;
        for (int n = 0; n < 6; n++) begin
            p = bar_param(n);
            if (p == 32'd0 || p[0] || bar_is_upper(n)) continue;
            if ((addr & bar_mask(n)) == bar_base(n)) begin
                h[n] = 1'b1;
                if (bar_is64(n)) h[n + 1] = 1'b1;
            end
        end
        return h;
    endfunction

    //-----------------------------------------------------------------------------------
    // Receive side: TLPs queued for trn_r*
    //-----------------------------------------------------------------------------------
    logic [31:0] rx_dw  [$];                    // DWs of all queued TLPs, in order
    int          rx_len [$];                    // DWs per queued TLP
    logic [6:0]  rx_bar [$];                    // BAR hit per queued TLP
    int          rx_tag [$];                    // Tag of a queued non-posted request, else -1
    int          r_rx_left = 0;                 // DWs of the current TLP still to send
    logic        r_rx_first;                    // Next beat starts the TLP
    int          r_rx_tag = -1;                 // Tag of the TLP being sent
    bit          delivered [int];               // Requests whose last beat was taken, by tag

    // Queue a TLP. A non-posted request (no data, or a configuration/I/O write) is
    // tracked by its tag: cpl_wait() starts its timer once the TLP has been taken.
    task automatic send_tlp(input logic [31:0] dws [$], input logic [6:0] bar);
        logic [31:0] h0 = dws[0];
        bit np = (h0[30] == 1'b0 && h0[28:27] != 2'b10) ||           // reads; messages are posted
                 (h0[28:24] == 5'b00010) || (h0[28:25] == 4'b0010);  // I/O and configuration
        foreach (dws[i]) rx_dw.push_back(dws[i]);
        rx_len.push_back(dws.size());
        rx_bar.push_back(bar);
        rx_tag.push_back((np && h0[28:24] != 5'b01010) ? int'(dws[1][15:8]) : -1);
    endtask

    // Idle: nothing queued or on the receive bus
    function automatic bit rx_idle();
        return rx_len.size() == 0 && r_rx_left == 0 && trn_rsrc_rdy_n;
    endfunction

    always @(posedge trn_clk) begin
        if (!trn_reset_n) begin
            trn_rsrc_rdy_n <= 1'b1;
            trn_rsof_n     <= 1'b1;
            trn_reof_n     <= 1'b1;
            r_rx_left       = 0;
            rx_dw.delete(); rx_len.delete(); rx_bar.delete(); rx_tag.delete();   // link down
        end
        else begin
            // The beat on the bus moves when trn_rdst_rdy_n is low
            if (!trn_rsrc_rdy_n && !trn_rdst_rdy_n) begin
                trn_rsrc_rdy_n <= 1'b1;
                trn_rsof_n     <= 1'b1;
                trn_reof_n     <= 1'b1;
                if (!trn_reof_n) begin
                    rx_tlps <= rx_tlps + 1;
                    if (r_rx_tag >= 0) delivered[r_rx_tag] = 1'b1;
                end
            end
            if ((trn_rsrc_rdy_n || !trn_rdst_rdy_n) && ($urandom_range(99) >= THROTTLE)) begin
                if (r_rx_left == 0 && rx_len.size() != 0) begin
                    r_rx_left       = rx_len.pop_front();
                    trn_rbar_hit_n <= ~rx_bar.pop_front();
                    r_rx_tag        = rx_tag.pop_front();
                    r_rx_first      = 1'b1;
                end
                if (r_rx_left != 0) begin
                    logic [31:0] d0, d1;
                    d0 = rx_dw.pop_front();
                    d1 = (r_rx_left > 1) ? rx_dw.pop_front() : 32'd0;
                    trn_rd         <= {d0, d1};
                    trn_rrem_n     <= (r_rx_left == 1) ? 8'h0F : 8'h00;
                    trn_rsof_n     <= !r_rx_first;
                    trn_reof_n     <= !(r_rx_left <= 2);
                    trn_rsrc_rdy_n <= 1'b0;
                    r_rx_first      = 1'b0;
                    r_rx_left       = (r_rx_left > 2) ? r_rx_left - 2 : 0;
                end
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Transmit side: TLPs from trn_t*
    //-----------------------------------------------------------------------------------
    logic [31:0] r_tx [$];
    logic        r_tx_in = 1'b0;                // Inside a TLP

    function automatic void fail(input string msg);
        errors++;
        $display("[FAIL] pcie_model: %s (t=%0t)", msg, $time);
    endfunction

    always @(posedge trn_clk) begin
        if (!trn_reset_n) begin
            trn_tdst_rdy_n <= 1'b1;
            r_tx_in        <= 1'b0;
            r_tx.delete();
        end
        else begin
            if (!trn_tsrc_rdy_n && !trn_tdst_rdy_n) begin
                if (!trn_tsof_n) begin
                    if (r_tx_in) fail("TX start of TLP inside a TLP");
                    r_tx.delete();
                    r_tx_in <= 1'b1;
                end
                else if (!r_tx_in) fail("TX beat outside a TLP");
                if (trn_teof_n && trn_trem_n != 8'h00) fail("TX trem_n on a middle beat");
                if (!trn_teof_n && trn_trem_n != 8'h00 && trn_trem_n != 8'h0F)
                    fail($sformatf("TX trem_n %h", trn_trem_n));
                r_tx.push_back(trn_td[63:32]);
                if (trn_teof_n || trn_trem_n == 8'h00) r_tx.push_back(trn_td[31:0]);
                if (!trn_teof_n) begin
                    r_tx_in <= 1'b0;
                    tx_done(r_tx);
                end
            end
            trn_tdst_rdy_n <= ($urandom_range(99) < THROTTLE);
        end
    end

    function automatic void tx_done(input logic [31:0] t [$]);
        int  len, hdw;
        logic [31:0] h0 = t[0];
        tx_tlps++;
        hdw = h0[29] ? 4 : 3;
        len = (h0[9:0] == 10'd0) ? 1024 : int'(h0[9:0]);
        if (h0[30] && t.size() != hdw + len)
            fail($sformatf("TX TLP %h: %0d DWs for length %0d", h0, t.size(), len));
        if (!h0[30] && t.size() != hdw)
            fail($sformatf("TX TLP %h without data has %0d DWs", h0, t.size()));
        if (h0[28:24] == 5'b01010) begin           // completion: keep by tag
            int tag = int'(t[2][15:8]);
            if (cpl_h0.exists(tag)) fail($sformatf("second completion for tag %0d", tag));
            cpl_h0[tag] = t[0];
            cpl_h1[tag] = t[1];
            cpl_h2[tag] = t[2];
            cpl_data[tag] = {};
            for (int i = hdw; i < t.size(); i++) cpl_data[tag].push_back(t[i]);
        end
        else begin
            tx_req_ids.push_back(t[1][31:16]);
            fail($sformatf("endpoint sent a request TLP %h (target only)", h0));
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Root-port requests
    //-----------------------------------------------------------------------------------
    localparam logic [15:0] RP_ID = 16'h0000;   // Requester ID: root port 00:00.0
    function automatic logic [31:0] swap32(input logic [31:0] v);
        return {v[7:0], v[15:8], v[23:16], v[31:24]};
    endfunction

    // Header DWs for a memory request; data words are little-endian (byte 0 in 7:0).
    function automatic void mem_hdr(input logic wr, input logic [63:0] addr, input int ndw,
                                    input logic [7:0] tag, input logic [3:0] fbe,
                                    input logic [3:0] lbe, ref logic [31:0] q [$]);
        logic       a64 = (addr[63:32] != 32'd0);
        logic [9:0] l   = 10'(ndw);
        q.push_back({1'b0, wr, a64, 5'b00000, 1'b0, 3'b000, 4'b0000, 1'b0, 1'b0, 2'b00, 2'b00, l});
        q.push_back({RP_ID, tag, (ndw == 1) ? 4'b0000 : lbe, fbe});
        if (a64) q.push_back(addr[63:32]);
        q.push_back({addr[31:2], 2'b00});
    endfunction

    task automatic mem_wr(input logic [63:0] addr, input logic [31:0] data [$],
                          input logic [3:0] fbe, input logic [3:0] lbe);
        logic [31:0] q [$];
        logic [6:0]  h = bar_hit(addr);
        mem_hdr(1'b1, addr, data.size(), 8'd0, fbe, lbe, q);
        foreach (data[i]) q.push_back(swap32(data[i]));
        if (h != 7'd0) send_tlp(q, h);          // no hit: the hard block drops it
    endtask

    int r_tag = 0;
    task automatic mem_rd_req(input logic [63:0] addr, input int ndw, input logic [3:0] fbe,
                              input logic [3:0] lbe, output int tag);
        logic [31:0] q [$];
        logic [6:0]  h = bar_hit(addr);
        tag   = r_tag;
        r_tag = (r_tag + 1) % 32;
        if (cpl_h0.exists(tag)) fail($sformatf("tag %0d reused before its completion", tag));
        mem_hdr(1'b0, addr, ndw, 8'(tag), fbe, lbe, q);
        if (h != 7'd0) send_tlp(q, h);
        else begin                              // the hard block answers UR itself
            ur_local++;
            cpl_h0[tag] = {1'b0, 2'b00, 5'b01010, 24'd0};
            cpl_h1[tag] = {16'd0, 3'b001, 1'b0, 12'd4};
            cpl_h2[tag] = {RP_ID, 8'(tag), 8'd0};
            cpl_data[tag] = {};
            delivered[tag] = 1'b1;
        end
    endtask

    // Wait for the completion with this tag; returns its status and payload (little-endian).
    // The timeout runs from when the request was taken by the user logic, as a
    // requester's completion timer starts when the request is sent.
    task automatic cpl_wait(input int tag, output logic [2:0] status, output logic [31:0] data [$],
                            output logic [31:0] h0, output logic [31:0] h1, output logic [31:0] h2);
        int t = 0;
        while (!delivered.exists(tag) && !cpl_h0.exists(tag)) @(posedge trn_clk);
        delivered.delete(tag);
        while (!cpl_h0.exists(tag) && t < CPL_TIMEOUT) begin @(posedge trn_clk); t++; end
        data = {};
        if (!cpl_h0.exists(tag)) begin
            fail($sformatf("completion timeout, tag %0d", tag));
            status = 3'b111; h0 = '0; h1 = '0; h2 = '0;
            return;
        end
        h0 = cpl_h0[tag]; h1 = cpl_h1[tag]; h2 = cpl_h2[tag];
        status = h1[15:13];
        foreach (cpl_data[tag][i]) data.push_back(swap32(cpl_data[tag][i]));
        cpl_h0.delete(tag); cpl_h1.delete(tag); cpl_h2.delete(tag); cpl_data.delete(tag);
    endtask

    // PCIe base spec 2.3.1.1: byte count and lower address of a read's completion
    function automatic int exp_bytes(input int ndw, input logic [3:0] fbe, input logic [3:0] lbe);
        int lo = fbe[0] ? 0 : fbe[1] ? 1 : fbe[2] ? 2 : fbe[3] ? 3 : 0;
        int hi;
        if (ndw == 1) begin
            hi = fbe[3] ? 3 : fbe[2] ? 2 : fbe[1] ? 1 : 0;
            return (fbe == 4'd0) ? 1 : hi - lo + 1;
        end
        hi = lbe[3] ? 3 : lbe[2] ? 2 : lbe[1] ? 1 : 0;
        return ndw * 4 - lo - (3 - hi);
    endfunction

    // A memory read, with its completion checked. ok is 0 if the completion is wrong.
    task automatic mem_rd(input logic [63:0] addr, input int ndw, input logic [3:0] fbe,
                          input logic [3:0] lbe, output logic [31:0] data [$], output bit ok);
        int          tag;
        logic [2:0]  st;
        logic [31:0] h0, h1, h2;
        int          lo = fbe[0] ? 0 : fbe[1] ? 1 : fbe[2] ? 2 : fbe[3] ? 3 : 0;
        int          e0 = errors;
        mem_rd_req(addr, ndw, fbe, lbe, tag);
        cpl_wait(tag, st, data, h0, h1, h2);
        if (st != 3'b000) fail($sformatf("read %h: completion status %0d", addr, st));
        else begin
            if (h0[31:24] != 8'h4A)  fail($sformatf("read %h: completion fmt/type %h", addr, h0[31:24]));
            if (int'(h0[9:0]) != ndw || data.size() != ndw)
                fail($sformatf("read %h: completion length %0d, %0d DWs, want %0d", addr, h0[9:0], data.size(), ndw));
            if (h1[31:16] != {cfg_bus_number, cfg_device_number, cfg_function_number})
                fail($sformatf("read %h: completer ID %h", addr, h1[31:16]));
            if (int'(h1[11:0]) != exp_bytes(ndw, fbe, lbe))
                fail($sformatf("read %h: byte count %0d, want %0d", addr, h1[11:0], exp_bytes(ndw, fbe, lbe)));
            if (h2[31:16] != RP_ID || int'(h2[15:8]) != tag)
                fail($sformatf("read %h: requester %h tag %0d", addr, h2[31:16], h2[15:8]));
            if (h2[6:0] != {addr[6:2], 2'(lo)})
                fail($sformatf("read %h: lower address %h", addr, h2[6:0]));
        end
        ok = (errors == e0);
    endtask

    wire unused = &{1'b0, pci_exp_rxp, pci_exp_rxn, trn_tsrc_dsc_n, trn_terrfwd_n, trn_rnp_ok_n,
                    trn_rcpl_streaming_n, cfg_di, cfg_byte_en_n, cfg_dwaddr, cfg_wr_en_n,
                    cfg_rd_en_n, cfg_err_cor_n, cfg_err_ur_n, cfg_err_ecrc_n,
                    cfg_err_cpl_timeout_n, cfg_err_cpl_abort_n, cfg_err_cpl_unexpect_n,
                    cfg_err_posted_n, cfg_err_tlp_cpl_header, cfg_err_locked_n,
                    cfg_interrupt_n, cfg_interrupt_assert_n, cfg_interrupt_di, cfg_pm_wake_n,
                    cfg_trn_pending_n, cfg_dsn, fast_train_simulation_only, XROM_BAR};
endmodule : endpoint_blk_plus_v1_13x1
`default_nettype wire
