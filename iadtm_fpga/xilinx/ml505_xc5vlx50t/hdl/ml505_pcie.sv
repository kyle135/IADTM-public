//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ml505_pcie.sv
//  Module:      ml505_pcie
//  Description:
//      The ML505's PCI Express x1 endpoint (edge connector P21, GTP0 of GTP_DUAL_X0Y1,
//      reference clock on MGTREFCLK_118). Xilinx's Endpoint Block Plus v1.12
//      (endpoint_blk_plus_v1_12x1, read from the ISE install: EDK's block_plus_v1_12_a
//      pcore) wraps the hard PCIE_EP block; ml505_pcie_tlp serves the BARs; this
//      module crosses its accesses from trn_clk (62.5 MHz) to the system clock, where
//      they are the second master on ml505_ahb_arb2.
//
//      Configuration: x1, 2.5 GT/s, 100 MHz reference clock, 64-bit TRN at 62.5 MHz,
//      128-byte max payload, class 0x058000 (memory controller, other). BAR0 64 KB,
//      BAR1 1 MB (32-bit, not prefetchable); BAR2/3 256 MB, 64-bit, prefetchable. No
//      expansion ROM, no interrupts used.
//
//      Resets: the core's trn_reset_n comes from a flip-flop on its 250 MHz core clock;
//      it is registered twice on trn_clk before it is used as the synchronous reset of
//      the TRN-side logic, so no reset path crosses between the two clocks.
//
//      Clock crossing: a request toggle and an acknowledge toggle, each synchronized
//      into the other clock. A side has nothing pending when its own toggle equals the
//      other's synchronized toggle, and while either side is in reset it copies the
//      other's toggle, so an endpoint reset (link down) cannot invent a request. The
//      request's fields are held in TRN-domain registers and are stable while it is
//      pending; the read data is held in a system-domain register, stable when the
//      acknowledge toggle is seen.
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_pcie
(   //------------------------------------------//---------------------------------------
    // PCIe pins                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_refclk_p,           // 100 MHz from the slot (AF4)
    input  wire           i_refclk_n,           // (AF3)
    input  wire           i_rxp,                // Lane 0 receive (AE1)
    input  wire           i_rxn,                // (AF1)
    output wire           o_txp,                // Lane 0 transmit (AD2)
    output wire           o_txn,                // (AE2)
    //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // System reset (active low, synchronous)
    input  wire           i_pcie_rst_n,         // Endpoint reset (active low)
    //------------------------------------------//---------------------------------------
    // System bus (to ml505_ahb_arb2)           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_req,                // Request (level) until i_done
    output wire  [31:0]   o_adr,                // Byte address
    output wire           o_wr,                 // 1 = write
    output wire  [2:0]    o_size,               // Size (HSIZE encoding)
    output wire  [31:0]   o_wdata,              // Write data
    input  wire           i_done,               // Transfer complete (pulse)
    input  wire  [31:0]   i_rdata,              // Read data, with i_done
    //------------------------------------------//---------------------------------------
    // Status (quasi-static; read over JTAG)    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [127:0]  o_status              // See the assignment below
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [7:0]  STATUS_SIG = 8'hE5;                    // Status signature
    localparam logic [63:0] DSN        = 64'h0000_0000_0000_0505;  // Device serial number

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals: TRN side
    logic [1:0]    r_t_rst_sync;                // trn_reset_n, registered on trn_clk
    logic          r_t_req_tog;                 // Toggles to launch a request
    logic          r_t_busy;                    // Launched, not yet acknowledged
    logic          r_t_ack;                     // One-cycle acknowledge to the engine
    logic [2:0]    r_t_ack_sync;                // System side's acknowledge toggle
    logic [31:0]   r_t_adr;                     // Request fields, held while pending
    logic [31:0]   r_t_wdata;
    logic          r_t_wr;
    logic [2:0]    r_t_size;
    // Registered signals: system side
    logic [2:0]    r_s_req_sync;                // TRN side's request toggle
    logic [2:0]    r_s_trst_sync;               // TRN reset, synchronized
    logic          r_s_ack_tog;                 // Equals the request toggle when served
    logic          r_s_busy;                    // Transfer on the bus
    logic [31:0]   r_s_rdata;                   // Read data (stable at acknowledge)

    // Combinational signals
    logic          c_t_rst_n;                   // TRN-side synchronous reset
    logic          c_s_trn_up;                  // TRN side out of reset (system clock)

    // Wire / connectivity signals: endpoint
    wire           w_refclk;                    // Reference clock from the IBUFDS
    wire           w_trn_clk;                   // 62.5 MHz TRN clock
    wire           w_trn_rst_n;                 // TRN reset (core clock domain)
    wire           w_trn_lnk_up_n;              // Link up (active low)
    wire  [63:0]   w_trn_rd;                    // Receive data
    wire  [7:0]    w_trn_rrem_n;                // Receive remainder
    wire           w_trn_rsof_n;                // Receive start of TLP
    wire           w_trn_reof_n;                // Receive end of TLP
    wire           w_trn_rsrc_rdy_n;            // Receive beat valid
    wire           w_trn_rsrc_dsc_n;            // Receive discontinue
    wire           w_trn_rerrfwd_n;             // Receive error forward (unused)
    wire           w_trn_rdst_rdy_n;            // We accept a receive beat
    wire  [6:0]    w_trn_rbar_hit_n;            // BAR hit
    wire  [63:0]   w_trn_td;                    // Transmit data
    wire  [7:0]    w_trn_trem_n;                // Transmit remainder
    wire           w_trn_tsof_n;                // Transmit start of TLP
    wire           w_trn_teof_n;                // Transmit end of TLP
    wire           w_trn_tsrc_rdy_n;            // Transmit beat valid
    wire           w_trn_tdst_rdy_n;            // Endpoint accepts the beat
    wire           w_trn_tdst_dsc_n;            // Endpoint discontinued
    wire  [3:0]    w_trn_tbuf_av;               // Transmit buffers available (unused)
    wire  [7:0]    w_trn_rfc_nph_av;            // Receive credits (unused)
    wire  [11:0]   w_trn_rfc_npd_av;
    wire  [7:0]    w_trn_rfc_ph_av;
    wire  [11:0]   w_trn_rfc_pd_av;
    wire  [31:0]   w_cfg_do;                    // Configuration read data (unused)
    wire           w_cfg_rd_wr_done_n;
    wire           w_cfg_err_cpl_rdy_n;
    wire           w_cfg_interrupt_rdy_n;
    wire  [7:0]    w_cfg_interrupt_do;
    wire  [2:0]    w_cfg_interrupt_mmenable;
    wire           w_cfg_interrupt_msienable;
    wire           w_cfg_to_turnoff_n;
    wire  [2:0]    w_cfg_pcie_link_state_n;     // Link power state
    wire  [7:0]    w_cfg_bus_number;            // Our bus, device and function
    wire  [4:0]    w_cfg_device_number;
    wire  [2:0]    w_cfg_function_number;
    wire  [15:0]   w_cfg_status;                // Configuration registers (status)
    wire  [15:0]   w_cfg_command;
    wire  [15:0]   w_cfg_dstatus;
    wire  [15:0]   w_cfg_dcommand;
    wire  [15:0]   w_cfg_lstatus;
    wire  [15:0]   w_cfg_lcommand;
    wire           w_gtpclk_bufg;               // Core clock outputs (unused)
    wire           w_refclk_out_bufg;
    wire           w_link_up;
    wire           w_clock_lock;                // Clocking locked
    wire           w_pll_lock;                  // Core PLL locked
    wire           w_core_clk;
    wire           w_user_clk;
    wire           w_refclkout;
    // Wire / connectivity signals: TLP engine
    wire           w_t_req;                     // Engine wants an access
    wire  [31:0]   w_t_adr;
    wire           w_t_wr;
    wire  [2:0]    w_t_size;
    wire  [31:0]   w_t_wdata;
    wire  [15:0]   w_wr_count;                  // Engine counters
    wire  [15:0]   w_rd_count;
    wire  [15:0]   w_ur_count;
    wire  [15:0]   w_drop_count;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_t_rst_n  = r_t_rst_sync[1];
    assign c_s_trn_up = r_s_trst_sync[2];
    assign o_adr      = r_t_adr;
    assign o_wr       = r_t_wr;
    assign o_size     = r_t_size;
    assign o_wdata    = r_t_wdata;

    // [0] link up, [1] TRN out of reset, [2] PLL locked, [3] clock locked,
    // [6:4] link power state (cfg_pcie_link_state_n), [7] bus master enabled,
    // [15:8] bus, [20:16] device, [23:21] function, [39:24] command register,
    // [55:40] link status, [71:56] memory writes, [87:72] memory reads,
    // [103:88] UR completions, [119:104] dropped TLPs, [127:120] 0xE5.
    assign o_status = {STATUS_SIG, w_drop_count, w_ur_count, w_rd_count, w_wr_count,
                       w_cfg_lstatus, w_cfg_command, w_cfg_function_number,
                       w_cfg_device_number, w_cfg_bus_number, w_cfg_command[2],
                       w_cfg_pcie_link_state_n, w_clock_lock, w_pll_lock, c_t_rst_n,
                       ~w_trn_lnk_up_n};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Synchronizers (no reset: CODING_STANDARDS.md §11's exception for the logic
    // that generates a reset or must track the other side through one). trn_reset_n
    // is driven from the core's 250 MHz clock; the acknowledge toggle keeps being
    // tracked during reset, so the reset can make this side match it.
    always_ff @(posedge w_trn_clk) begin : TRN_SYNC
        r_t_rst_sync <= {r_t_rst_sync[0], w_trn_rst_n};
        r_t_ack_sync <= {r_t_ack_sync[1:0], r_s_ack_tog};
    end : TRN_SYNC

    // TRN side of the crossing.
    always_ff @(posedge w_trn_clk) begin : TRN_CROSSING
        if (!c_t_rst_n) begin
            r_t_req_tog <= r_t_ack_sync[2];     // nothing pending
            r_t_busy    <= 1'b0;
            r_t_ack     <= 1'b0;
            r_t_adr     <= '0;
            r_t_wdata   <= '0;
            r_t_wr      <= 1'b0;
            r_t_size    <= '0;
        end
        else if (!r_t_busy) begin
            r_t_ack <= 1'b0;
            if (w_t_req && !r_t_ack) begin
                r_t_adr     <= w_t_adr;
                r_t_wdata   <= w_t_wdata;
                r_t_wr      <= w_t_wr;
                r_t_size    <= w_t_size;
                r_t_req_tog <= ~r_t_req_tog;
                r_t_busy    <= 1'b1;
            end
        end
        else begin
            r_t_ack <= 1'b0;
            if (r_t_ack_sync[2] == r_t_req_tog) begin
                r_t_busy <= 1'b0;
                r_t_ack  <= 1'b1;
            end
        end
    end : TRN_CROSSING

    // System side of the crossing.
    always_ff @(posedge i_clk) begin : SYS_CROSSING
        if (!i_rst_n) begin
            r_s_req_sync  <= '0;
            r_s_trst_sync <= '0;
            r_s_ack_tog   <= 1'b0;
            r_s_busy      <= 1'b0;
            o_req         <= 1'b0;
            r_s_rdata     <= '0;
        end
        else begin
            r_s_req_sync  <= {r_s_req_sync[1:0], r_t_req_tog};
            r_s_trst_sync <= {r_s_trst_sync[1:0], c_t_rst_n};
            if (r_s_busy) begin
                if (i_done) begin               // a started transfer always finishes
                    o_req       <= 1'b0;
                    r_s_busy    <= 1'b0;
                    r_s_rdata   <= i_rdata;
                    r_s_ack_tog <= r_s_req_sync[2];
                end
            end
            else if (!c_s_trn_up)
                r_s_ack_tog <= r_s_req_sync[2]; // abandon: nothing pending
            else if (r_s_req_sync[2] != r_s_ack_tog) begin
                o_req    <= 1'b1;
                r_s_busy <= 1'b1;
            end
        end
    end : SYS_CROSSING

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    IBUFDS u_refclk_ibuf
    (   .I                          ( i_refclk_p                ), // [I][1] Reference clock +
        .IB                         ( i_refclk_n                ), // [I][1] Reference clock -
        .O                          ( w_refclk                  )); // [O][1] To the GTP

    endpoint_blk_plus_v1_12x1
    #(  //---------------------------------------------------------//------------------------
        // Parameters                                              // Descriptions
        //---------------------------------------------------------//------------------------
        .C_XDEVICE                  ( "xc5vlx50t"               ), // Device
        .PCI_EXP_INT_FREQ           ( 0                         ), // 62.5 MHz TRN clock
        .PCI_EXP_REF_FREQ           ( 0                         ), // 100 MHz reference
        .VEN_ID_temp                ( 32'h0000_10EE             ), // Vendor ID
        .DEV_ID_temp                ( 32'h0000_0007             ), // Device ID
        .SUBSYS_VEN_ID_temp         ( 32'h0000_10EE             ), // Subsystem vendor ID
        .SUBSYS_ID_temp             ( 32'h0000_0505             ), // Subsystem ID: ML505
        .CLASS_CODE                 ( 24'h05_80_00              ), // Memory controller, other
        .BAR0                       ( 32'hFFFF_0000             ), // 64 KB, 32-bit memory
        .BAR1                       ( 32'hFFF0_0000             ), // 1 MB, 32-bit memory
        .BAR2                       ( 32'hF000_000C             ), // 256 MB, 64-bit, prefetchable
        .BAR3                       ( 32'hFFFF_FFFF             ), // ... upper half
        .BAR4                       ( 32'h0000_0000             ), // Unused
        .BAR5                       ( 32'h0000_0000             ), // Unused
        .XROM_BAR                   ( 32'h0000_0000             ), // No expansion ROM
        .MPS                        ( 3'b000                    )) // 128-byte max payload
    u_ep                                                           //------------------------
    (   //---------------------------------------------------------//------------------------
        // PCI Express pins                                        // Direction, size
        //---------------------------------------------------------//------------------------
        .pci_exp_txp                ( o_txp                     ), // [O][1]
        .pci_exp_txn                ( o_txn                     ), // [O][1]
        .pci_exp_rxp                ( i_rxp                     ), // [I][1]
        .pci_exp_rxn                ( i_rxn                     ), // [I][1]
        //---------------------------------------------------------//------------------------
        // Clocking status                                         // Direction, size
        //---------------------------------------------------------//------------------------
        .GTPCLK_bufg                ( w_gtpclk_bufg             ), // [O][1]
        .REFCLK_OUT_bufg            ( w_refclk_out_bufg         ), // [O][1]
        .LINK_UP                    ( w_link_up                 ), // [O][1]
        .clock_lock                 ( w_clock_lock              ), // [O][1]
        .pll_lock                   ( w_pll_lock                ), // [O][1]
        .core_clk                   ( w_core_clk                ), // [O][1]
        .user_clk                   ( w_user_clk                ), // [O][1]
        //---------------------------------------------------------//------------------------
        // Transaction (TRN) interface                             // Direction, size
        //---------------------------------------------------------//------------------------
        .trn_clk                    ( w_trn_clk                 ), // [O][1]
        .trn_reset_n                ( w_trn_rst_n               ), // [O][1]
        .trn_lnk_up_n               ( w_trn_lnk_up_n            ), // [O][1]
        .trn_td                     ( w_trn_td                  ), // [I][64]
        .trn_trem_n                 ( w_trn_trem_n              ), // [I][8]
        .trn_tsof_n                 ( w_trn_tsof_n              ), // [I][1]
        .trn_teof_n                 ( w_trn_teof_n              ), // [I][1]
        .trn_tsrc_rdy_n             ( w_trn_tsrc_rdy_n          ), // [I][1]
        .trn_tdst_rdy_n             ( w_trn_tdst_rdy_n          ), // [O][1]
        .trn_tdst_dsc_n             ( w_trn_tdst_dsc_n          ), // [O][1]
        .trn_tsrc_dsc_n             ( 1'b1                      ), // [I][1]
        .trn_terrfwd_n              ( 1'b1                      ), // [I][1]
        .trn_tbuf_av                ( w_trn_tbuf_av             ), // [O][4]
        .trn_rd                     ( w_trn_rd                  ), // [O][64]
        .trn_rrem_n                 ( w_trn_rrem_n              ), // [O][8]
        .trn_rsof_n                 ( w_trn_rsof_n              ), // [O][1]
        .trn_reof_n                 ( w_trn_reof_n              ), // [O][1]
        .trn_rsrc_rdy_n             ( w_trn_rsrc_rdy_n          ), // [O][1]
        .trn_rsrc_dsc_n             ( w_trn_rsrc_dsc_n          ), // [O][1]
        .trn_rdst_rdy_n             ( w_trn_rdst_rdy_n          ), // [I][1]
        .trn_rerrfwd_n              ( w_trn_rerrfwd_n           ), // [O][1]
        .trn_rnp_ok_n               ( 1'b0                      ), // [I][1]
        .trn_rbar_hit_n             ( w_trn_rbar_hit_n          ), // [O][7]
        .trn_rfc_nph_av             ( w_trn_rfc_nph_av          ), // [O][8]
        .trn_rfc_npd_av             ( w_trn_rfc_npd_av          ), // [O][12]
        .trn_rfc_ph_av              ( w_trn_rfc_ph_av           ), // [O][8]
        .trn_rfc_pd_av              ( w_trn_rfc_pd_av           ), // [O][12]
        .trn_rcpl_streaming_n       ( 1'b1                      ), // [I][1]
        //---------------------------------------------------------//------------------------
        // Configuration interface (not used: tied off)            // Direction, size
        //---------------------------------------------------------//------------------------
        .cfg_do                     ( w_cfg_do                  ), // [O][32]
        .cfg_rd_wr_done_n           ( w_cfg_rd_wr_done_n        ), // [O][1]
        .cfg_di                     ( 32'd0                     ), // [I][32]
        .cfg_byte_en_n              ( 4'hF                      ), // [I][4]
        .cfg_dwaddr                 ( 10'd0                     ), // [I][10]
        .cfg_wr_en_n                ( 1'b1                      ), // [I][1]
        .cfg_rd_en_n                ( 1'b1                      ), // [I][1]
        .cfg_err_cor_n              ( 1'b1                      ), // [I][1]
        .cfg_err_ur_n               ( 1'b1                      ), // [I][1]
        .cfg_err_ecrc_n             ( 1'b1                      ), // [I][1]
        .cfg_err_cpl_timeout_n      ( 1'b1                      ), // [I][1]
        .cfg_err_cpl_abort_n        ( 1'b1                      ), // [I][1]
        .cfg_err_cpl_unexpect_n     ( 1'b1                      ), // [I][1]
        .cfg_err_posted_n           ( 1'b1                      ), // [I][1]
        .cfg_err_tlp_cpl_header     ( 48'd0                     ), // [I][48]
        .cfg_err_cpl_rdy_n          ( w_cfg_err_cpl_rdy_n       ), // [O][1]
        .cfg_err_locked_n           ( 1'b1                      ), // [I][1]
        .cfg_interrupt_n            ( 1'b1                      ), // [I][1]
        .cfg_interrupt_rdy_n        ( w_cfg_interrupt_rdy_n     ), // [O][1]
        .cfg_interrupt_assert_n     ( 1'b1                      ), // [I][1]
        .cfg_interrupt_di           ( 8'd0                      ), // [I][8]
        .cfg_interrupt_do           ( w_cfg_interrupt_do        ), // [O][8]
        .cfg_interrupt_mmenable     ( w_cfg_interrupt_mmenable  ), // [O][3]
        .cfg_interrupt_msienable    ( w_cfg_interrupt_msienable ), // [O][1]
        .cfg_to_turnoff_n           ( w_cfg_to_turnoff_n        ), // [O][1]
        .cfg_pm_wake_n              ( 1'b1                      ), // [I][1]
        .cfg_pcie_link_state_n      ( w_cfg_pcie_link_state_n   ), // [O][3]
        .cfg_trn_pending_n          ( 1'b1                      ), // [I][1]
        .cfg_bus_number             ( w_cfg_bus_number          ), // [O][8]
        .cfg_device_number          ( w_cfg_device_number       ), // [O][5]
        .cfg_function_number        ( w_cfg_function_number     ), // [O][3]
        .cfg_dsn                    ( DSN                       ), // [I][64]
        .cfg_status                 ( w_cfg_status              ), // [O][16]
        .cfg_command                ( w_cfg_command             ), // [O][16]
        .cfg_dstatus                ( w_cfg_dstatus             ), // [O][16]
        .cfg_dcommand               ( w_cfg_dcommand            ), // [O][16]
        .cfg_lstatus                ( w_cfg_lstatus             ), // [O][16]
        .cfg_lcommand               ( w_cfg_lcommand            ), // [O][16]
        .fast_train_simulation_only ( 1'b0                      ), // [I][1]
        //---------------------------------------------------------//------------------------
        // System interface                                        // Direction, size
        //---------------------------------------------------------//------------------------
        .sys_clk                    ( w_refclk                  ), // [I][1]
        .refclkout                  ( w_refclkout               ), // [O][1]
        .sys_reset_n                ( i_pcie_rst_n              )); // [I][1]

    ml505_pcie_tlp u_tlp
    (   //---------------------------------------------------------//------------------------
        // Clocks and resets                                       // Direction, size
        //---------------------------------------------------------//------------------------
        .i_trn_clk                  ( w_trn_clk                 ), // [I][1]
        .i_trn_rst_n                ( c_t_rst_n                 ), // [I][1]
        .i_trn_lnk_up_n             ( w_trn_lnk_up_n            ), // [I][1]
        //---------------------------------------------------------//------------------------
        // TRN receive and transmit                                // Direction, size
        //---------------------------------------------------------//------------------------
        .i_trn_rd                   ( w_trn_rd                  ), // [I][64]
        .i_trn_rrem_n               ( w_trn_rrem_n              ), // [I][8]
        .i_trn_rsof_n               ( w_trn_rsof_n              ), // [I][1]
        .i_trn_reof_n               ( w_trn_reof_n              ), // [I][1]
        .i_trn_rsrc_rdy_n           ( w_trn_rsrc_rdy_n          ), // [I][1]
        .i_trn_rsrc_dsc_n           ( w_trn_rsrc_dsc_n          ), // [I][1]
        .i_trn_rbar_hit_n           ( w_trn_rbar_hit_n          ), // [I][7]
        .o_trn_rdst_rdy_n           ( w_trn_rdst_rdy_n          ), // [O][1]
        .o_trn_td                   ( w_trn_td                  ), // [O][64]
        .o_trn_trem_n               ( w_trn_trem_n              ), // [O][8]
        .o_trn_tsof_n               ( w_trn_tsof_n              ), // [O][1]
        .o_trn_teof_n               ( w_trn_teof_n              ), // [O][1]
        .o_trn_tsrc_rdy_n           ( w_trn_tsrc_rdy_n          ), // [O][1]
        .i_trn_tdst_rdy_n           ( w_trn_tdst_rdy_n          ), // [I][1]
        .i_trn_tdst_dsc_n           ( w_trn_tdst_dsc_n          ), // [I][1]
        //---------------------------------------------------------//------------------------
        // Configuration                                           // Direction, size
        //---------------------------------------------------------//------------------------
        .i_cfg_bus_number           ( w_cfg_bus_number          ), // [I][8]
        .i_cfg_device_number        ( w_cfg_device_number       ), // [I][5]
        .i_cfg_function_number      ( w_cfg_function_number     ), // [I][3]
        //---------------------------------------------------------//------------------------
        // Bus access and status                                   // Direction, size
        //---------------------------------------------------------//------------------------
        .o_req                      ( w_t_req                   ), // [O][1]
        .o_adr                      ( w_t_adr                   ), // [O][32]
        .o_wr                       ( w_t_wr                    ), // [O][1]
        .o_size                     ( w_t_size                  ), // [O][3]
        .o_wdata                    ( w_t_wdata                 ), // [O][32]
        .i_ack                      ( r_t_ack                   ), // [I][1]
        .i_rdata                    ( r_s_rdata                 ), // [I][32]
        .o_wr_count                 ( w_wr_count                ), // [O][16]
        .o_rd_count                 ( w_rd_count                ), // [O][16]
        .o_ur_count                 ( w_ur_count                ), // [O][16]
        .o_drop_count               ( w_drop_count              )); // [O][16]
endmodule : ml505_pcie
`default_nettype wire
