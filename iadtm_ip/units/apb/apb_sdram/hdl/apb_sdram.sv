//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        apb_sdram.sv
//  Module:      apb_sdram
//  Description:
//      APB wrapper for HY57V641620 SDR SDRAM controller.
//
//      Register map (offset from APB slot base):
//        0x00 ID      [RO] 0x5344_524D ("SDRM")
//        0x04 STATUS  [RO] bit0=init_done, bit1=busy, bit2=rsp_valid, bit3=cmd_pending
//        0x08 CTRL    [RW] bit0=start pulse, bit1=write(1)/read(0)
//        0x0C ADDR    [RW] bits[23:0] SDRAM word address
//        0x10 WDATA   [RW] bits[15:0] write data
//        0x14 WSTRB   [RW] bits[1:0] byte enables
//        0x18 RDATA   [RO] last read data
//
//  Date:        2026-06-03
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_sdram
#(
    parameter integer CLK_HZ = 25_000_000,
    parameter integer D      = 32,
    parameter integer A      = 8,
    parameter integer O      = 8,
    parameter integer I      = 5
) (
    input  wire            i_pclk,
    input  wire            i_presetn,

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
    output wire [1:0]      o_sd_bs,
    output wire [11:0]     o_sd_a,
    inout  wire [15:0]     io_sd_dq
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
    logic [23:0] r_cmd_addr;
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

    logic        w_issue_cmd;
    logic        w_unused_pprot;

    assign w_selected  = i_pselx[I];
    assign w_access    = w_selected & i_penable;
    assign w_write_en  = w_access & i_pwrite;
    assign w_read_en   = w_access & ~i_pwrite;
    assign w_issue_cmd = r_cmd_pending & w_sdram_cmd_ready;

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
                        o_prdata[0] = w_sdram_init_done;
                        o_prdata[1] = w_sdram_busy;
                        o_prdata[2] = r_rsp_valid;
                        o_prdata[3] = r_cmd_pending;
                    end

                    ADDR_CTRL: begin
                        o_prdata[1] = r_cmd_write;
                    end

                    ADDR_ADDR: begin
                        o_prdata[23:0] = r_cmd_addr;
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
            r_cmd_addr    <= 24'd0;
            r_cmd_wdata   <= 16'd0;
            r_cmd_wstrb   <= 2'b11;
            r_cmd_pending <= 1'b0;
            r_last_rdata  <= 16'd0;
            r_rsp_valid   <= 1'b0;
        end
        else begin
            if (w_issue_cmd)
                r_cmd_pending <= 1'b0;

            if (w_sdram_rsp_valid) begin
                r_rsp_valid  <= 1'b1;
                r_last_rdata <= w_sdram_rsp_rdata;
            end

            if (w_read_en && (i_paddr == ADDR_STATUS || i_paddr == ADDR_RDATA))
                r_rsp_valid <= 1'b0;

            if (w_write_en) begin
                unique case (i_paddr)
                    ADDR_CTRL: begin
                        if (i_pstrb[0]) begin
                            r_cmd_write <= i_pwdata[1];
                            if (i_pwdata[0])
                                r_cmd_pending <= 1'b1;
                        end
                    end

                    ADDR_ADDR: begin
                        if (i_pstrb[0] || i_pstrb[1] || i_pstrb[2])
                            r_cmd_addr <= i_pwdata[23:0];
                    end

                    ADDR_WDATA: begin
                        if (i_pstrb[0] || i_pstrb[1])
                            r_cmd_wdata <= i_pwdata[15:0];
                    end

                    ADDR_WSTRB: begin
                        if (i_pstrb[0])
                            r_cmd_wstrb <= i_pwdata[1:0];
                    end

                    default: begin
                    end
                endcase
            end
        end
    end : REGS

    sdram_hy57v641620_controller #(
        .CLK_HZ        ( CLK_HZ          )
    ) u_sdram_ctrl (
        .i_clk         ( i_pclk          ),
        .i_rstn        ( i_presetn       ),
        .i_cmd_valid   ( w_issue_cmd     ),
        .i_cmd_write   ( r_cmd_write     ),
        .i_cmd_addr    ( r_cmd_addr      ),
        .i_cmd_wdata   ( r_cmd_wdata     ),
        .i_cmd_wstrb   ( r_cmd_wstrb     ),
        .o_cmd_ready   ( w_sdram_cmd_ready ),
        .o_rsp_valid   ( w_sdram_rsp_valid ),
        .o_rsp_rdata   ( w_sdram_rsp_rdata ),
        .o_init_done   ( w_sdram_init_done ),
        .o_busy        ( w_sdram_busy    ),
        .o_sd_clk      ( o_sd_clk        ),
        .o_sd_cke      ( o_sd_cke        ),
        .o_sd_cs_n     ( o_sd_cs_n       ),
        .o_sd_ras_n    ( o_sd_ras_n      ),
        .o_sd_cas_n    ( o_sd_cas_n      ),
        .o_sd_we_n     ( o_sd_we_n       ),
        .o_sd_ldqm     ( o_sd_ldqm       ),
        .o_sd_udqm     ( o_sd_udqm       ),
        .o_sd_bs       ( o_sd_bs         ),
        .o_sd_a        ( o_sd_a          ),
        .io_sd_dq      ( io_sd_dq        )
    );

endmodule : apb_sdram
`default_nettype wire
