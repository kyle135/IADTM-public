//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        apb_sdram.sv
//  Module:      apb_sdram
//  Description:
//      APB wrapper for an SDR SDRAM controller. The engine is chosen by parameter
//      (mutually exclusive):
//        default    -> HY57V641620   (64 Mbit,  A[11:0], 24-bit addr)
//        SD_256M16  -> 256 Mbit 16x16 (32 MB,   A[12:0], 24-bit addr)
//        SD_512M16  -> 512 Mbit 16x16 dual-die (64 MB,   A[12:0], 25-bit addr;
//                      Sipeed TANG SDRAM V1.1 -- A9 = die-select)
//      All share the same command/response interface. Single 16-bit word access via regs.
//      SD_ASYNC=1 runs the controller on a separate clock (i_sdclk) via a toggle-handshake
//      CDC while the APB register file stays on i_pclk; SD_ASYNC=0 = single clock (i_pclk).
//
//      Register map (offset from APB slot base):
//        0x00 ID      [RO] 0x5344_524D ("SDRM")
//        0x04 STATUS  [RO] bit0=init_done, bit1=busy, bit2=rsp_valid, bit3=cmd_pending
//        0x08 CTRL    [RW] bit0=start pulse, bit1=write(1)/read(0)
//        0x0C ADDR    [RW] bits[24:0] SDRAM halfword address (24-bit used by 32 MB parts)
//        0x10 WDATA   [RW] bits[15:0] write data
//        0x14 WSTRB   [RW] bits[1:0] byte enables
//        0x18 RDATA   [RO] last read data
//
//  Date:        2026-06-03
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_sdram
#(  //----------------------------------------------//-----------------------------------
    // Parameters                                   // Descriptions
    //----------------------------------------------//-----------------------------------
    parameter integer CLK_HZ       = 25_000_000,    // SDRAM controller clock frequency (for timing calculations)
    parameter integer D            = 32,            // APB data width (must be 32)
    parameter integer A            = 8,             // APB address width (must be 8)
    parameter integer O            = 8,             // APB select width (must be 8)
    parameter integer I            = 5,             // APB select index for this slave (0..O-1)
    parameter bit     SD_256M16    = 1'b0,          // 1 = 256 Mbit 16x16 (32 MB, A[12:0], 24-bit addr)
    parameter bit     SD_512M16    = 1'b0,          // 1 = 512 Mbit 16x16 dual-die (64 MB, 25-bit addr; TANG SDRAM V1.1)
    parameter bit     SD_ASYNC     = 1'b0,          // 1 = run the SDRAM controller on i_sdclk (own clock domain) via a CDC
    parameter integer SD_ADR_B = (SD_256M16 || SD_512M16)
                                        ? 13 :      // HY57V641620 
                                          12        // sd_a width (default = 12)
) (//-----------------------------------------------//-----------------------------------
    // Global Signals                               // Descriptons
    //----------------------------------------------//-----------------------------------
    input  wire                i_pclk,              // APB clock (register-file domain)
    input  wire                i_presetn,           // APB active-low reset
    //----------------------------------------------//-----------------------------------
    // APB Interface                                //  Descriptons
    //----------------------------------------------//-----------------------------------
    input  wire [       A-1:0] i_paddr,             // APB address
    input  wire [         2:0] i_pprot,             // APB protection (unused)
    input  wire [       O-1:0] i_pselx,             // APB select for this slave (one-hot)
    input  wire                i_penable,           // APB enable
    input  wire                i_pwrite,            // APB write (1) / read (0)
    input  wire [       D-1:0] i_pwdata,            // APB write data
    input  wire [   (D/8)-1:0] i_pstrb,             // APB write strobes (byte enables)
    output logic               o_pready,            // APB ready (always 1)
    output logic [      D-1:0] o_prdata,            // APB read data
    output logic               o_pslverr,           // APB slave error (1 = invalid address)
    //----------------------------------------------//-----------------------------------
    // SDRAM Controller Interface                   // Descriptons
    //----------------------------------------------//-----------------------------------
    input  wire                i_sdclk,             // SDRAM controller clock; used only when SD_ASYNC=1 (tie to i_pclk otherwise)
    output wire                o_sd_clk,            // SDRAM clock output (to SDRAM chip)
    output wire                o_sd_cke,            // SDRAM clock enable
    output wire                o_sd_cs_n,           // SDRAM chip select (active low)
    output wire                o_sd_ras_n,          // SDRAM row address strobe (active low)
    output wire                o_sd_cas_n,          // SDRAM column address strobe (active low)
    output wire                o_sd_we_n,           // SDRAM write enable (active low)
    output wire                o_sd_ldqm,           // SDRAM lower byte data mask (active high)
    output wire                o_sd_udqm,           // SDRAM upper byte data mask (active high)
    output wire [         1:0] o_sd_bs,             // SDRAM bank select
    output wire [SD_ADR_B-1:0] o_sd_a,              // SDRAM address bus
    inout  wire [        15:0] io_sd_dq             // SDRAM data bus (bidirectional, 16-bit)
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [A-1:0] ADDR_ID     = 'h00;    // 0x5344_524D ("SDRM")
    localparam logic [A-1:0] ADDR_STATUS = 'h04;    // bit0=init_done, bit1=busy, bit2=rsp_valid, bit3=cmd_pending
    localparam logic [A-1:0] ADDR_CTRL   = 'h08;    // bit0=start pulse, bit1=write(1)/read(0)
    localparam logic [A-1:0] ADDR_ADDR   = 'h0C;    // bits[24:0] SDRAM halfword address (24-bit used by 32 MB parts)
    localparam logic [A-1:0] ADDR_WDATA  = 'h10;    // bits[15:0] write data
    localparam logic [A-1:0] ADDR_WSTRB  = 'h14;    // bits[1:0] byte enables
    localparam logic [A-1:0] ADDR_RDATA  = 'h18;    // last read data

    localparam logic [31:0] REG_ID       = 32'h5344_524D;

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    // Command/response registers (APB domain)      //-----------------------------------
    logic        r_cmd_write;                       // 1=write, 0=read
    logic [24:0] r_cmd_addr;                        // halfword address; 25-bit for 64 MB, low 24 used for 32 MB
    logic [15:0] r_cmd_wdata;                       // write data
    logic [1:0]  r_cmd_wstrb;                       // write strobes (byte enables)
    logic        r_cmd_pending;                     // 1=command pending (start accepted, not yet completed); cleared on completion
    // Response registers (APB domain)              //-----------------------------------
    logic [15:0] r_last_rdata;                      // last read data (valid at r_rsp_valid)
    logic        r_rsp_valid;                       // 1=read response valid (cleared on next read of STATUS or RDATA)
    // APB access decoding (APB domain)             //-----------------------------------
    logic        w_selected;                        // 1=APB slave selected (i_pselx[I])
    logic        w_access;                          // 1=APB access (selected + i_penable)
    logic        w_write_en;                        // 1=APB write access (selected + i_penable + i_pwrite)
    logic        w_read_en;                         // 1=APB read access (selected + i_penable + ~i_pwrite)
    logic        w_addr_valid;                      // 1=APB address is valid (one of the defined register offsets)
    // SDRAM controller interface                   //-----------------------------------
    logic        w_sdram_cmd_ready;                 // 1=controller ready to accept a command (start pulse)
    logic        w_sdram_rsp_valid;                 // 1=controller has a valid response (read data)
    logic [15:0] w_sdram_rsp_rdata;                 // read data from controller (valid at w_sdram_rsp_valid)
    logic        w_sdram_init_done;                 // 1=controller has completed initialization (in i_pclk domain)
    logic        w_sdram_busy;                      // 1=controller is busy (in i_pclk domain)
    // Unused APB signals (APB domain)              //-----------------------------------
    logic        w_unused_pprot;                    // 1=unused i_pprot is non-zero (error)
    logic        w_unused_pwdata;                   // Upper APB write-data bits are unused by this register map
    logic        w_unused_sdclk;                    // i_sdclk is intentionally unused when SD_ASYNC=0
    // Controller clock/reset + cmd-valid (domain depends on SD_ASYNC) and completion/status
    // brought back into the i_pclk (APB) domain -- all driven by the CDC generate below.
    wire         w_ctrl_clk;                        // controller clock (i_pclk or i_sdclk)
    wire         w_ctrl_rst_n;                       // controller reset (i_presetn or i_sdclk-synced)
    wire         w_ctrl_cmd_valid;                  // 1=controller command valid (start pulse accepted, in controller domain)
    wire         w_cmd_done;                        // 1-cycle in the i_pclk domain: transaction complete
    wire [15:0]  w_done_rdata;                      // read data, valid at w_cmd_done (i_pclk domain)
    wire         w_init_done_p;                     // controller o_init_done, in the i_pclk domain
    wire         w_busy_p;                          // controller o_busy,      in the i_pclk domain
    wire         w_start_ok;                        // accepted CTRL.start pulse (i_pclk)

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign w_selected  = i_pselx[I];                // 1=APB slave selected (one-hot)
    assign w_access    = w_selected & i_penable;    // 1=APB access (selected + i_penable)
    assign w_write_en  = w_access & i_pwrite;       // 1=APB write access (selected + i_penable + i_pwrite)
    assign w_read_en   = w_access & ~i_pwrite;      // 1=APB read access (selected + i_penable + ~i_pwrite)
    assign w_start_ok  = w_write_en &&              // accepted CTRL.start pulse
                        (i_paddr == ADDR_CTRL) &&   // CTRL.start
                         i_pstrb[0] &&              // byte 0 strobe
                         i_pwdata[0] &&             // start pulse
                         ~r_cmd_pending;            // not already pending (start pulse is ignored if a command is already pending)
    assign w_addr_valid = (i_paddr == ADDR_ID)    ||
                          (i_paddr == ADDR_STATUS)||
                          (i_paddr == ADDR_CTRL)  ||
                          (i_paddr == ADDR_ADDR)  ||
                          (i_paddr == ADDR_WDATA) ||
                          (i_paddr == ADDR_WSTRB) ||
                          (i_paddr == ADDR_RDATA);

    assign w_unused_pprot  = ^i_pprot;
    assign w_unused_pwdata = ^i_pwdata[D-1:25];

    always_comb begin : APB_READ_MUX
        o_pready  = 1'b1;
        o_pslverr = 1'b0;
        o_prdata  = '0;

        if (w_access) begin
            if (!w_addr_valid)
                o_pslverr = 1'b1;

            if (w_read_en) begin
                unique case (i_paddr)
                    ADDR_ID: begin
                        o_prdata = REG_ID;
                    end

                    ADDR_STATUS: begin
                        o_prdata[0] = w_init_done_p;
                        o_prdata[1] = w_busy_p;
                        o_prdata[2] = r_rsp_valid;
                        o_prdata[3] = r_cmd_pending;
                    end

                    ADDR_CTRL: begin
                        o_prdata[1] = r_cmd_write;
                    end

                    ADDR_ADDR: begin
                        o_prdata[24:0] = r_cmd_addr;
                    end

                    ADDR_WDATA: begin
                        o_prdata[15:0] = r_cmd_wdata;
                    end

                    ADDR_WSTRB: begin
                        o_prdata[1:0] = r_cmd_wstrb;
                    end

                    ADDR_RDATA: begin
                        o_prdata[15:0] = r_last_rdata;
                    end

                    default: begin
                    end
                endcase
            end
        end
    end : APB_READ_MUX

    always_ff @(posedge i_pclk or negedge i_presetn) begin : REGS
        if (!i_presetn) begin
            r_cmd_write   <= 1'b0;
            r_cmd_addr    <= 25'd0;
            r_cmd_wdata   <= 16'd0;
            r_cmd_wstrb   <= 2'b11;
            r_cmd_pending <= 1'b0;
            r_last_rdata  <= 16'd0;
            r_rsp_valid   <= 1'b0;
        end
        else begin
            // Command lifetime: set pending on an accepted start, clear on completion
            // (w_cmd_done); w_start_ok already gates on ~r_cmd_pending so they can't
            // collide. Works identically for the sync and async (CDC) paths.
            if (w_start_ok) r_cmd_pending <= 1'b1;
            if (w_cmd_done) begin
                r_cmd_pending <= 1'b0;
                r_rsp_valid   <= 1'b1;
                r_last_rdata  <= w_done_rdata;
            end

            if (w_read_en && (i_paddr == ADDR_STATUS || i_paddr == ADDR_RDATA))
                r_rsp_valid <= 1'b0;

            if (w_write_en) begin
                unique case (i_paddr)
                    // CTRL.start is handled via w_start_ok above; here just latch write dir.
                    ADDR_CTRL:  if (i_pstrb[0]) r_cmd_write <= i_pwdata[1];
                    ADDR_ADDR:  if (|i_pstrb)   r_cmd_addr  <= i_pwdata[24:0];
                    ADDR_WDATA: if (i_pstrb[0] || i_pstrb[1]) r_cmd_wdata <= i_pwdata[15:0];
                    ADDR_WSTRB: if (i_pstrb[0]) r_cmd_wstrb <= i_pwdata[1:0];
                    default: ;
                endcase
            end
        end
    end : REGS

    //-----------------------------------------------------------------------------------
    // Clock-domain handling. SYNC (SD_ASYNC=0): controller shares i_pclk -- passthrough.
    // ASYNC (SD_ASYNC=1): controller runs on i_sdclk; a toggle-handshake CDC crosses the
    // command (payload regs are stable across the crossing = MCP) and the response. The
    // APB register file always stays in the i_pclk domain.
    //-----------------------------------------------------------------------------------
    generate
    if (!SD_ASYNC) begin : g_cdc_sync
        assign w_ctrl_clk       = i_pclk;
        assign w_ctrl_rst_n      = i_presetn;
        assign w_ctrl_cmd_valid = r_cmd_pending & w_sdram_cmd_ready; // issue while pending
        assign w_cmd_done       = w_sdram_rsp_valid;
        assign w_done_rdata     = w_sdram_rsp_rdata;
        assign w_init_done_p    = w_sdram_init_done;
        assign w_busy_p         = w_sdram_busy;
        assign w_unused_sdclk   = i_sdclk;
    end
    else begin : g_cdc_async
        // Reset synchronizer into the i_sdclk domain.
        logic [1:0] r_srst;
        always_ff @(posedge i_sdclk or negedge i_presetn)
            if (!i_presetn) r_srst <= 2'b00; else r_srst <= {r_srst[0], 1'b1};
        wire w_sdrst_n = r_srst[1];

        // APB -> SD: toggle a request bit on each accepted start.
        logic r_req_tgl;
        always_ff @(posedge i_pclk or negedge i_presetn)
            if (!i_presetn)      r_req_tgl <= 1'b0;
            else if (w_start_ok) r_req_tgl <= ~r_req_tgl;
        logic [2:0] r_req_sync;
        always_ff @(posedge i_sdclk or negedge w_sdrst_n)
            if (!w_sdrst_n) r_req_sync <= 3'b000; else r_req_sync <= {r_req_sync[1:0], r_req_tgl};
        wire w_sd_req_edge = r_req_sync[2] ^ r_req_sync[1];

        // SD-domain: hold "go" until the controller accepts the command.
        logic r_sd_go;
        always_ff @(posedge i_sdclk or negedge w_sdrst_n)
            if (!w_sdrst_n)                        r_sd_go <= 1'b0;
            else if (w_sd_req_edge)               r_sd_go <= 1'b1;
            else if (r_sd_go & w_sdram_cmd_ready) r_sd_go <= 1'b0;

        // SD -> APB: latch read data and toggle an ack on each completion.
        logic [15:0] r_sd_rdata;
        logic        r_ack_tgl;
        always_ff @(posedge i_sdclk or negedge w_sdrst_n)
            if (!w_sdrst_n) begin r_sd_rdata <= 16'd0; r_ack_tgl <= 1'b0; end
            else if (w_sdram_rsp_valid) begin r_sd_rdata <= w_sdram_rsp_rdata; r_ack_tgl <= ~r_ack_tgl; end
        logic [2:0] r_ack_sync;
        always_ff @(posedge i_pclk or negedge i_presetn)
            if (!i_presetn) r_ack_sync <= 3'b000; else r_ack_sync <= {r_ack_sync[1:0], r_ack_tgl};

        // Status levels synced into the APB domain.
        logic [1:0] r_init_sync, r_busy_sync;
        always_ff @(posedge i_pclk or negedge i_presetn)
            if (!i_presetn) begin r_init_sync <= 2'b00; r_busy_sync <= 2'b00; end
            else begin r_init_sync <= {r_init_sync[0], w_sdram_init_done};
                       r_busy_sync <= {r_busy_sync[0], w_sdram_busy}; end

        assign w_ctrl_clk       = i_sdclk;
        assign w_ctrl_rst_n      = w_sdrst_n;
        assign w_ctrl_cmd_valid = r_sd_go & w_sdram_cmd_ready;
        assign w_cmd_done       = r_ack_sync[2] ^ r_ack_sync[1];  // i_pclk pulse per completion
        assign w_done_rdata     = r_sd_rdata;                     // stable at ack (MCP, qualified)
        assign w_init_done_p    = r_init_sync[1];
        assign w_busy_p         = r_busy_sync[1];
        assign w_unused_sdclk   = 1'b0;
    end
    endgenerate

    // Controller engine: all three variants share the same cmd/rsp interface; they differ
    // only in o_sd_a width, command-address width (24 vs 25), and DQ port name. Clock,
    // reset, and cmd-valid come from the CDC generate above (i_pclk or i_sdclk domain).
    generate
    if (SD_512M16) begin : g_ctrl
        sdram_512m16_controller
        #(  //---------------------------------//----------------------------------------
            // Parameters                      // Size & Descriptions
            //---------------------------------//----------------------------------------
            .CLK_HZ     ( CLK_HZ            )) // Frequency of i_sdclk (for timing calculations)
        u_sdram_ctrl                           //----------------------------------------
        (   //---------------------------------//----------------------------------------
            // Global Signals                  // Size & Descriptions
            //---------------------------------//----------------------------------------
            .i_clk      ( w_ctrl_clk        ), // [ 1] Controller clock (i_pclk or i_sdclk domain)
            .i_rst_n     ( w_ctrl_rst_n       ), // [ 1] Controller reset (i_presetn or i_sdclk-synced)
            //---------------------------------//----------------------------------------
            // Command/Response Interface      // Size & Descriptions
            //---------------------------------//----------------------------------------
            .i_cmd_valid( w_ctrl_cmd_valid  ), // [ 1] Command valid (start pulse accepted, in controller domain)
            .i_cmd_write( r_cmd_write       ), // [ 1] Command write (1) / read (0)
            .i_cmd_addr ( r_cmd_addr[24:0]  ), // [25] Command address (halfword address; 25-bit for 64 MB, low 24 used for 32 MB)
            .i_cmd_wdata( r_cmd_wdata       ), // [16] Command write data
            .i_cmd_wstrb( r_cmd_wstrb       ), // [ 2] Command write strobes (byte enables)
            .o_cmd_ready( w_sdram_cmd_ready ), // [ 1] Command ready (controller ready to accept a command)
            .o_rsp_valid( w_sdram_rsp_valid ), // [ 1] Response valid (controller has a valid response)
            .o_rsp_rdata( w_sdram_rsp_rdata ), // [16] Response read data (valid at o_rsp_valid)
            //---------------------------------//----------------------------------------
            // Status Interface                // Size & Descriptions
            //---------------------------------//----------------------------------------
            .o_init_done( w_sdram_init_done ), // [ 1] Initialization done (controller has completed initialization)
            .o_busy     ( w_sdram_busy      ), // [ 1] Busy (controller is busy)
            //---------------------------------//----------------------------------------            
            // SDRAM Chip Interface            // Size & Descriptions
            //---------------------------------//----------------------------------------
            .o_sd_clk   ( o_sd_clk          ), // [ 1] SDRAM clock output (to SDRAM chip)
            .o_sd_cke   ( o_sd_cke          ), // [ 1] SDRAM clock enable
            .o_sd_cs_n  ( o_sd_cs_n         ), // [ 1] SDRAM chip select (active low)
            .o_sd_ras_n ( o_sd_ras_n        ), // [ 1] SDRAM row address strobe (active low)
            .o_sd_cas_n ( o_sd_cas_n        ), // [ 1] SDRAM column address strobe (active low)
            .o_sd_we_n  ( o_sd_we_n         ), // [ 1] SDRAM write enable (active low)
            .o_sd_ldqm  ( o_sd_ldqm         ), // [ 1] SDRAM lower byte data mask (active high)
            .o_sd_udqm  ( o_sd_udqm         ), // [ 1] SDRAM upper byte data mask (active high) 
            .o_sd_bs    ( o_sd_bs           ), // [ 2] SDRAM bank select
            .o_sd_a     ( o_sd_a            ), // [13] SDRAM address bus
            .t_sd_dq    ( io_sd_dq          ));// [16] SDRAM data bus (bidirectional, 16-bit)
    end
    else if (SD_256M16) begin : g_ctrl
        sdram_256m16_controller
        #(  //---------------------------------//----------------------------------------
            // Parameters                      // Size & Descriptions
            //---------------------------------//----------------------------------------
            .CLK_HZ     ( CLK_HZ            )) // Frequency of i_sdclk (for timing calculations)
        u_sdram_ctrl                           //----------------------------------------
        (   //---------------------------------//----------------------------------------
            // Global Signals                  // Size & Descriptions
            //---------------------------------//----------------------------------------
            .i_clk      ( w_ctrl_clk        ), // [ 1] Controller clock (i_pclk or i_sdclk domain)
            .i_rst_n     ( w_ctrl_rst_n       ), // [ 1] Controller reset (i_presetn or i_sdclk-synced)
            //---------------------------------//----------------------------------------
            // Command/Response Interface      // Size & Descriptions
            //---------------------------------//----------------------------------------
            .i_cmd_valid( w_ctrl_cmd_valid  ), // [ 1] Command valid (start pulse accepted, in controller domain)
            .i_cmd_write( r_cmd_write       ), // [ 1] Command write (1) / read (0)
            .i_cmd_addr ( r_cmd_addr[23:0]  ), // [24] Command address (halfword address; 25-bit for 64 MB, low 24 used for 32 MB)
            .i_cmd_wdata( r_cmd_wdata       ), // [16] Command write data
            .i_cmd_wstrb( r_cmd_wstrb       ), // [ 2] Command write strobes (byte enables)
            .o_cmd_ready( w_sdram_cmd_ready ), // [ 1] Command ready (controller ready to accept a command)
            .o_rsp_valid( w_sdram_rsp_valid ), // [ 1] Response valid (controller has a valid response)
            .o_rsp_rdata( w_sdram_rsp_rdata ), // [16] Response read data (valid at o_rsp_valid)
            //---------------------------------//----------------------------------------
            // Status Interface                // Size & Descriptions
            //---------------------------------//----------------------------------------
            .o_init_done( w_sdram_init_done ), // [ 1] Initialization done (controller has completed initialization)
            .o_busy     ( w_sdram_busy      ), // [ 1] Busy (controller is busy)
            //---------------------------------//----------------------------------------
            // SDRAM Chip Interface            // Size & Descriptions
            //---------------------------------//----------------------------------------
            .o_sd_clk  ( o_sd_clk           ), // [ 1] SDRAM clock output (to SDRAM chip)
            .o_sd_cke  ( o_sd_cke           ), // [ 1] SDRAM clock enable
            .o_sd_cs_n ( o_sd_cs_n          ), // [ 1] SDRAM chip select (active low)
            .o_sd_ras_n( o_sd_ras_n         ), // [ 1] SDRAM row address strobe (active low)
            .o_sd_cas_n( o_sd_cas_n         ), // [ 1] SDRAM column address strobe (active low)
            .o_sd_we_n ( o_sd_we_n          ), // [ 1] SDRAM write enable (active low)
            .o_sd_ldqm ( o_sd_ldqm          ), // [ 1] SDRAM lower byte data mask (active high)
            .o_sd_udqm ( o_sd_udqm          ), // [ 1] SDRAM upper byte data mask (active high)
            .o_sd_bs   ( o_sd_bs            ), // [ 2] SDRAM bank select
            .o_sd_a    ( o_sd_a             ), // [13] SDRAM address bus
            .t_sd_dq   ( io_sd_dq           ));// [16] SDRAM data bus (bidirectional, 16-bit)
    end
    else begin : g_ctrl
        sdram_hy57v641620_controller
        #(  //---------------------------------//----------------------------------------
            // Parameters                      // Size & Descriptions
            //---------------------------------//----------------------------------------
            .CLK_HZ     ( CLK_HZ            )) // Frequency of i_sdclk (for timing calculations)
        u_sdram_ctrl                           //----------------------------------------
        (   //---------------------------------//----------------------------------------
            // Global Signals                  // Size & Descriptions
            //---------------------------------//----------------------------------------
            .i_clk      ( w_ctrl_clk        ), // [ 1] Controller clock (i_pclk or i_sdclk domain)
            .i_rst_n     ( w_ctrl_rst_n       ), // [ 1] Controller reset (i_presetn or i_sdclk-synced)
            //---------------------------------//----------------------------------------
            // Command/Response Interface      // Size & Descriptions
            //---------------------------------//----------------------------------------
            .i_cmd_valid( w_ctrl_cmd_valid  ), // [ 1] Command valid (start pulse accepted, in controller domain)
            .i_cmd_write( r_cmd_write       ), // [ 1] Command write (1) / read (0)
            .i_cmd_addr ( r_cmd_addr[23:0]  ), // [24] Command address (halfword address; 25-bit for 64 MB, low 24 used for 32 MB)
            .i_cmd_wdata( r_cmd_wdata       ), // [16] Command write data
            .i_cmd_wstrb( r_cmd_wstrb       ), // [ 2] Command write strobes (byte enables)
            .o_cmd_ready( w_sdram_cmd_ready ), // [ 1] Command ready (controller ready to accept a command)
            .o_rsp_valid( w_sdram_rsp_valid ), // [ 1] Response valid (controller has a valid response)
            .o_rsp_rdata( w_sdram_rsp_rdata ), // [16] Response read data (valid at o_rsp_valid)
            //---------------------------------//----------------------------------------
            // Status                          // Size & Descriptions
            //---------------------------------//----------------------------------------
            .o_init_done( w_sdram_init_done ), // [ 1] Initialization done (controller has completed initialization)
            .o_busy     ( w_sdram_busy      ), // [ 1] Busy (controller is busy)
            .o_sd_clk   ( o_sd_clk          ), // [ 1] SDRAM clock output (to SDRAM chip)
            .o_sd_cke   ( o_sd_cke          ), // [ 1] SDRAM clock enable
            .o_sd_cs_n  ( o_sd_cs_n         ), // [ 1] SDRAM chip select (active low)
            .o_sd_ras_n ( o_sd_ras_n        ), // [ 1] SDRAM row address strobe (active low)
            .o_sd_cas_n ( o_sd_cas_n        ), // [ 1] SDRAM column address strobe (active low)
            .o_sd_we_n  ( o_sd_we_n         ), // [ 1] SDRAM write enable (active low)
            .o_sd_ldqm  ( o_sd_ldqm         ), // [ 1] SDRAM lower byte data mask (active high)
            .o_sd_udqm  ( o_sd_udqm         ), // [ 1] SDRAM upper byte data mask (active high)
            .o_sd_bs    ( o_sd_bs           ), // [ 2] SDRAM bank select
            .o_sd_a     ( o_sd_a            ), // [12] SDRAM address bus
            .io_sd_dq   ( io_sd_dq          ));// [16] SDRAM data bus (bidirectional, 16-bit)
    end
    endgenerate

endmodule : apb_sdram
`default_nettype wire
