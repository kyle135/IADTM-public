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
#(
    parameter integer CLK_HZ       = 25_000_000,
    parameter integer D            = 32,
    parameter integer A            = 8,
    parameter integer O            = 8,
    parameter integer I            = 5,
    parameter bit     SD_256M16    = 1'b0,               // 1 = 256 Mbit 16x16 (32 MB, A[12:0], 24-bit addr)
    parameter bit     SD_512M16    = 1'b0,               // 1 = 512 Mbit 16x16 dual-die (64 MB, 25-bit addr; TANG SDRAM V1.1)
    parameter bit     SD_ASYNC     = 1'b0,               // 1 = run the SDRAM controller on i_sdclk (own clock domain) via a CDC
    parameter integer SD_ADDR_BITS = (SD_256M16 || SD_512M16) ? 13 : 12 // sd_a width (HY57V641620 default = 12)
) (
    input  wire            i_pclk,       // APB clock (register-file domain)
    input  wire            i_presetn,    // APB active-low reset
    input  wire            i_sdclk,      // SDRAM controller clock; used only when SD_ASYNC=1 (tie to i_pclk otherwise)

    input  wire [A-1:0]    i_paddr,
    input  wire [2:0]      i_pprot,
    input  wire [O-1:0]    i_pselx,
    input  wire            i_penable,
    input  wire            i_pwrite,
    input  wire [D-1:0]    i_pwdata,
    input  wire [(D/8)-1:0] i_pstrb,
    output logic           o_pready,
    output logic [D-1:0]   o_prdata,
    output logic           o_pslverr,

    output wire            o_sd_clk,
    output wire            o_sd_cke,
    output wire            o_sd_cs_n,
    output wire            o_sd_ras_n,
    output wire            o_sd_cas_n,
    output wire            o_sd_we_n,
    output wire            o_sd_ldqm,
    output wire            o_sd_udqm,
    output wire [1:0]           o_sd_bs,
    output wire [SD_ADDR_BITS-1:0] o_sd_a,
    inout  wire [15:0]          io_sd_dq
);

    localparam logic [A-1:0] ADDR_ID     = 'h00;
    localparam logic [A-1:0] ADDR_STATUS = 'h04;
    localparam logic [A-1:0] ADDR_CTRL   = 'h08;
    localparam logic [A-1:0] ADDR_ADDR   = 'h0C;
    localparam logic [A-1:0] ADDR_WDATA  = 'h10;
    localparam logic [A-1:0] ADDR_WSTRB  = 'h14;
    localparam logic [A-1:0] ADDR_RDATA  = 'h18;

    localparam logic [31:0] REG_ID       = 32'h5344_524D;

    logic        r_cmd_write;
    logic [24:0] r_cmd_addr;   // halfword address; 25-bit for 64 MB, low 24 used for 32 MB
    logic [15:0] r_cmd_wdata;
    logic [1:0]  r_cmd_wstrb;
    logic        r_cmd_pending;

    logic [15:0] r_last_rdata;
    logic        r_rsp_valid;

    logic        w_selected;
    logic        w_access;
    logic        w_write_en;
    logic        w_read_en;
    logic        w_addr_valid;

    logic        w_sdram_cmd_ready;
    logic        w_sdram_rsp_valid;
    logic [15:0] w_sdram_rsp_rdata;
    logic        w_sdram_init_done;
    logic        w_sdram_busy;

    logic        w_unused_pprot;

    // Controller clock/reset + cmd-valid (domain depends on SD_ASYNC) and completion/status
    // brought back into the i_pclk (APB) domain -- all driven by the CDC generate below.
    wire         w_ctrl_clk;
    wire         w_ctrl_rstn;
    wire         w_ctrl_cmd_valid;
    wire         w_cmd_done;      // 1-cycle in the i_pclk domain: transaction complete
    wire [15:0]  w_done_rdata;    // read data, valid at w_cmd_done (i_pclk domain)
    wire         w_init_done_p;   // controller o_init_done, in the i_pclk domain
    wire         w_busy_p;        // controller o_busy,      in the i_pclk domain
    wire         w_start_ok;      // accepted CTRL.start pulse (i_pclk)

    assign w_selected  = i_pselx[I];
    assign w_access    = w_selected & i_penable;
    assign w_write_en  = w_access & i_pwrite;
    assign w_read_en   = w_access & ~i_pwrite;
    assign w_start_ok  = w_write_en && (i_paddr == ADDR_CTRL) && i_pstrb[0]
                         && i_pwdata[0] && ~r_cmd_pending;

    assign w_addr_valid = (i_paddr == ADDR_ID)     ||
                          (i_paddr == ADDR_STATUS) ||
                          (i_paddr == ADDR_CTRL)   ||
                          (i_paddr == ADDR_ADDR)   ||
                          (i_paddr == ADDR_WDATA)  ||
                          (i_paddr == ADDR_WSTRB)  ||
                          (i_paddr == ADDR_RDATA);

    assign w_unused_pprot = ^i_pprot;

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
        assign w_ctrl_rstn      = i_presetn;
        assign w_ctrl_cmd_valid = r_cmd_pending & w_sdram_cmd_ready; // issue while pending
        assign w_cmd_done       = w_sdram_rsp_valid;
        assign w_done_rdata     = w_sdram_rsp_rdata;
        assign w_init_done_p    = w_sdram_init_done;
        assign w_busy_p         = w_sdram_busy;
    end
    else begin : g_cdc_async
        // Reset synchronizer into the i_sdclk domain.
        logic [1:0] r_srst;
        always_ff @(posedge i_sdclk or negedge i_presetn)
            if (!i_presetn) r_srst <= 2'b00; else r_srst <= {r_srst[0], 1'b1};
        wire w_sdrstn = r_srst[1];

        // APB -> SD: toggle a request bit on each accepted start.
        logic r_req_tgl;
        always_ff @(posedge i_pclk or negedge i_presetn)
            if (!i_presetn)      r_req_tgl <= 1'b0;
            else if (w_start_ok) r_req_tgl <= ~r_req_tgl;
        logic [2:0] r_req_sync;
        always_ff @(posedge i_sdclk or negedge w_sdrstn)
            if (!w_sdrstn) r_req_sync <= 3'b000; else r_req_sync <= {r_req_sync[1:0], r_req_tgl};
        wire w_sd_req_edge = r_req_sync[2] ^ r_req_sync[1];

        // SD-domain: hold "go" until the controller accepts the command.
        logic r_sd_go;
        always_ff @(posedge i_sdclk or negedge w_sdrstn)
            if (!w_sdrstn)                        r_sd_go <= 1'b0;
            else if (w_sd_req_edge)               r_sd_go <= 1'b1;
            else if (r_sd_go & w_sdram_cmd_ready) r_sd_go <= 1'b0;

        // SD -> APB: latch read data and toggle an ack on each completion.
        logic [15:0] r_sd_rdata;
        logic        r_ack_tgl;
        always_ff @(posedge i_sdclk or negedge w_sdrstn)
            if (!w_sdrstn) begin r_sd_rdata <= 16'd0; r_ack_tgl <= 1'b0; end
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
        assign w_ctrl_rstn      = w_sdrstn;
        assign w_ctrl_cmd_valid = r_sd_go & w_sdram_cmd_ready;
        assign w_cmd_done       = r_ack_sync[2] ^ r_ack_sync[1];  // i_pclk pulse per completion
        assign w_done_rdata     = r_sd_rdata;                     // stable at ack (MCP, qualified)
        assign w_init_done_p    = r_init_sync[1];
        assign w_busy_p         = r_busy_sync[1];
    end
    endgenerate

    // Controller engine: all three variants share the same cmd/rsp interface; they differ
    // only in o_sd_a width, command-address width (24 vs 25), and DQ port name. Clock,
    // reset, and cmd-valid come from the CDC generate above (i_pclk or i_sdclk domain).
    generate
    if (SD_512M16) begin : g_ctrl
        sdram_512m16_controller #(
            .CLK_HZ    ( CLK_HZ            )
        ) u_sdram_ctrl (
            .i_clk     ( w_ctrl_clk        ),
            .i_rstn    ( w_ctrl_rstn       ),
            .i_cmd_valid ( w_ctrl_cmd_valid ),
            .i_cmd_write ( r_cmd_write     ),
            .i_cmd_addr  ( r_cmd_addr[24:0]),
            .i_cmd_wdata ( r_cmd_wdata     ),
            .i_cmd_wstrb ( r_cmd_wstrb     ),
            .o_cmd_ready ( w_sdram_cmd_ready ),
            .o_rsp_valid ( w_sdram_rsp_valid ),
            .o_rsp_rdata ( w_sdram_rsp_rdata ),
            .o_init_done ( w_sdram_init_done ),
            .o_busy    ( w_sdram_busy      ),
            .o_sd_clk  ( o_sd_clk          ),
            .o_sd_cke  ( o_sd_cke          ),
            .o_sd_cs_n ( o_sd_cs_n         ),
            .o_sd_ras_n( o_sd_ras_n        ),
            .o_sd_cas_n( o_sd_cas_n        ),
            .o_sd_we_n ( o_sd_we_n         ),
            .o_sd_ldqm ( o_sd_ldqm         ),
            .o_sd_udqm ( o_sd_udqm         ),
            .o_sd_bs   ( o_sd_bs           ),
            .o_sd_a    ( o_sd_a            ),
            .t_sd_dq   ( io_sd_dq          ));
    end
    else if (SD_256M16) begin : g_ctrl
        sdram_256m16_controller #(
            .CLK_HZ    ( CLK_HZ            )
        ) u_sdram_ctrl (
            .i_clk     ( w_ctrl_clk        ),
            .i_rstn    ( w_ctrl_rstn       ),
            .i_cmd_valid ( w_ctrl_cmd_valid ),
            .i_cmd_write ( r_cmd_write     ),
            .i_cmd_addr  ( r_cmd_addr[23:0]),
            .i_cmd_wdata ( r_cmd_wdata     ),
            .i_cmd_wstrb ( r_cmd_wstrb     ),
            .o_cmd_ready ( w_sdram_cmd_ready ),
            .o_rsp_valid ( w_sdram_rsp_valid ),
            .o_rsp_rdata ( w_sdram_rsp_rdata ),
            .o_init_done ( w_sdram_init_done ),
            .o_busy    ( w_sdram_busy      ),
            .o_sd_clk  ( o_sd_clk          ),
            .o_sd_cke  ( o_sd_cke          ),
            .o_sd_cs_n ( o_sd_cs_n         ),
            .o_sd_ras_n( o_sd_ras_n        ),
            .o_sd_cas_n( o_sd_cas_n        ),
            .o_sd_we_n ( o_sd_we_n         ),
            .o_sd_ldqm ( o_sd_ldqm         ),
            .o_sd_udqm ( o_sd_udqm         ),
            .o_sd_bs   ( o_sd_bs           ),
            .o_sd_a    ( o_sd_a            ),
            .t_sd_dq   ( io_sd_dq          ));
    end
    else begin : g_ctrl
        sdram_hy57v641620_controller #(
            .CLK_HZ    ( CLK_HZ            )
        ) u_sdram_ctrl (
            .i_clk     ( w_ctrl_clk        ),
            .i_rstn    ( w_ctrl_rstn       ),
            .i_cmd_valid ( w_ctrl_cmd_valid ),
            .i_cmd_write ( r_cmd_write     ),
            .i_cmd_addr  ( r_cmd_addr[23:0]),
            .i_cmd_wdata ( r_cmd_wdata     ),
            .i_cmd_wstrb ( r_cmd_wstrb     ),
            .o_cmd_ready ( w_sdram_cmd_ready ),
            .o_rsp_valid ( w_sdram_rsp_valid ),
            .o_rsp_rdata ( w_sdram_rsp_rdata ),
            .o_init_done ( w_sdram_init_done ),
            .o_busy    ( w_sdram_busy      ),
            .o_sd_clk  ( o_sd_clk          ),
            .o_sd_cke  ( o_sd_cke          ),
            .o_sd_cs_n ( o_sd_cs_n         ),
            .o_sd_ras_n( o_sd_ras_n        ),
            .o_sd_cas_n( o_sd_cas_n        ),
            .o_sd_we_n ( o_sd_we_n         ),
            .o_sd_ldqm ( o_sd_ldqm         ),
            .o_sd_udqm ( o_sd_udqm         ),
            .o_sd_bs   ( o_sd_bs           ),
            .o_sd_a    ( o_sd_a            ),
            .io_sd_dq  ( io_sd_dq          ));
    end
    endgenerate

endmodule : apb_sdram
`default_nettype wire
