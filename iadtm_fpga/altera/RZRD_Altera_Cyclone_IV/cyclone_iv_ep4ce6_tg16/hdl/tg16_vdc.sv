`timescale 1ns/1ps
`default_nettype none
module tg16_vdc #(
    parameter integer VRAM_ADDR_WIDTH = 15
) (
    input  wire        i_clk,
    input  wire        i_rstn,
    input  wire        i_cs,
    input  wire        i_write,
    input  wire        i_addr,
    input  wire [7:0]  i_wdata,
    input  wire        i_hsync_stb,
    input  wire        i_vblank_stb,
    output logic [7:0] o_rdata,
    output logic       o_irq1_n
);
    localparam [4:0] REG_MAWR = 5'd0;
    localparam [4:0] REG_MARR = 5'd1;
    localparam [4:0] REG_VWR  = 5'd2;
    localparam [4:0] REG_VRR  = 5'd3;
    localparam [4:0] REG_RR   = 5'd4;
    localparam [4:0] REG_CR   = 5'd5;
    localparam [4:0] REG_RCR  = 5'd6;
    localparam [4:0] REG_DVSSR = 5'd7;
    localparam [4:0] REG_DCR  = 5'd8;
    localparam [4:0] REG_SOUR = 5'd9;
    localparam [4:0] REG_DESR = 5'd10;
    localparam [4:0] REG_LENR = 5'd11;

    localparam [7:0] DCR_SATB_START = 8'h01;
    localparam [7:0] DCR_VRAM_START = 8'h02;
    localparam [5:0] SATB_DMA_CYCLES = 6'd32;

    localparam integer VRAM_WORDS = 1 << VRAM_ADDR_WIDTH;

    logic [15:0] vram [0:VRAM_WORDS-1];
    logic [4:0]  r_reg_sel;
    logic [15:0] r_mawr;
    logic [15:0] r_marr;
    logic [15:0] r_vrr_prefetch;
    logic [7:0]  r_vwr_low_latch;
    logic [7:0]  r_vrr_rdata;
    logic        r_byte_phase;
    logic        r_read_phase;
    logic        r_vrr_phase;
    logic        r_vrr_first_read;
    logic        r_irq_pending;
    logic [7:0]  r_status;
    logic [7:0]  r_cr;
    logic [8:0]  r_raster;
    logic [8:0]  r_rcr;
    logic [15:0] r_dvssr;
    logic [7:0]  r_dcr;
    logic [15:0] r_dma_src;
    logic [15:0] r_dma_dst;
    logic [15:0] r_dma_len;
    logic        r_satb_dma_busy;
    logic [5:0]  r_satb_dma_count;
    logic        r_vram_dma_busy;

    function automatic [VRAM_ADDR_WIDTH-1:0] vram_index(
        input logic [14:0] address
    );
        vram_index = address[VRAM_ADDR_WIDTH-1:0];
    endfunction

    integer index;
`ifdef VERILATOR
    initial begin
        for (index = 0; index < VRAM_WORDS; index = index + 1)
            vram[index] = 16'h0000;
    end
`endif

    always_comb begin
        o_rdata = 8'h00;
        if (i_cs && !i_write) begin
            if (!i_addr)
                o_rdata = r_status;
            else begin
                case (r_reg_sel)
                    REG_RR: begin
                        if (!r_read_phase)
                            o_rdata = r_raster[7:0];
                        else
                            o_rdata = {7'd0, r_raster[8]};
                    end
                    REG_VRR: o_rdata = r_vrr_rdata;
                    default: o_rdata = 8'h00;
                endcase
            end
        end
    end

    always_ff @(posedge i_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            r_reg_sel <= 5'd0;
            r_mawr <= 16'h0000;
            r_marr <= 16'h0000;
            r_vrr_prefetch <= 16'h0000;
            r_vwr_low_latch <= 8'h00;
            r_vrr_rdata <= 8'h00;
            r_byte_phase <= 1'b0;
            r_read_phase <= 1'b0;
            r_vrr_phase <= 1'b0;
            r_vrr_first_read <= 1'b1;
            r_irq_pending <= 1'b0;
            r_status <= 8'h00;
            r_cr <= 8'h01;
            r_raster <= 9'd0;
            r_rcr <= 9'd0;
            r_dvssr <= 16'h0000;
            r_dcr <= 8'h00;
            r_dma_src <= 16'h0000;
            r_dma_dst <= 16'h0000;
            r_dma_len <= 16'h0000;
            r_satb_dma_busy <= 1'b0;
            r_satb_dma_count <= 6'd0;
            r_vram_dma_busy <= 1'b0;
        end
        else begin
            if (i_hsync_stb)
                r_raster <= r_raster + 9'd1;

            if (i_vblank_stb)
                r_raster <= 9'd0;

            if (r_satb_dma_busy) begin
                if (r_satb_dma_count == 6'd0)
                    r_satb_dma_busy <= 1'b0;
                else
                    r_satb_dma_count <= r_satb_dma_count - 6'd1;
            end

            if (r_vram_dma_busy) begin
                if (r_dma_len != 16'd0) begin
                    vram[r_dma_dst[VRAM_ADDR_WIDTH-1:0]] <=
                        vram[r_dma_src[VRAM_ADDR_WIDTH-1:0]];
                    r_dma_src <= r_dma_src + 16'd1;
                    r_dma_dst <= r_dma_dst + 16'd1;
                    r_dma_len <= r_dma_len - 16'd1;
                end

                if (r_dma_len == 16'd1)
                    r_vram_dma_busy <= 1'b0;
            end

            r_status[0] <= 1'b0;
            r_status[1] <= ~(r_satb_dma_busy | r_vram_dma_busy);
            r_status[2] <= r_irq_pending;
            r_status[3] <= r_satb_dma_busy;
            r_status[4] <= r_vram_dma_busy;
            r_status[7:5] <= 3'b000;

            if (i_vblank_stb && r_cr[0])
                r_irq_pending <= 1'b1;

            if (i_hsync_stb && (r_raster == r_rcr) && r_cr[1])
                r_irq_pending <= 1'b1;

            if (i_cs && !i_write && !i_addr) begin
                r_status[0] <= 1'b1;
                r_irq_pending <= 1'b0;
            end

            if (i_cs && i_write) begin
                if (!i_addr) begin
                    r_reg_sel <= i_wdata[4:0];
                    r_byte_phase <= 1'b0;
                    r_read_phase <= 1'b0;
                    r_vrr_phase <= 1'b0;
                    r_vrr_first_read <= 1'b1;
                end
                else begin
                    case (r_reg_sel)
                        REG_MAWR: begin
                            if (!r_byte_phase)
                                r_mawr[7:0] <= i_wdata;
                            else
                                r_mawr[15:8] <= i_wdata;
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_MARR: begin
                            if (!r_byte_phase)
                                r_marr[7:0] <= i_wdata;
                            else begin
                                r_marr[15:8] <= i_wdata;
                                r_vrr_prefetch <=
                                    vram[vram_index({i_wdata[6:0], r_marr[7:0]})];
                                r_vrr_first_read <= 1'b1;
                                r_vrr_phase <= 1'b0;
                            end
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_VWR: begin
                            if (!r_byte_phase)
                                r_vwr_low_latch <= i_wdata;
                            else begin
                                vram[r_mawr[VRAM_ADDR_WIDTH-1:0]] <=
                                    {i_wdata, r_vwr_low_latch};
                                r_mawr <= r_mawr + 16'd1;
                            end
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_CR: begin
                            r_cr <= i_wdata;
                            r_byte_phase <= 1'b0;
                        end

                        REG_RCR: begin
                            if (!r_byte_phase)
                                r_rcr[7:0] <= i_wdata;
                            else
                                r_rcr[8] <= i_wdata[0];
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_DVSSR: begin
                            if (!r_byte_phase)
                                r_dvssr[7:0] <= i_wdata;
                            else
                                r_dvssr[15:8] <= i_wdata;
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_DCR: begin
                            r_dcr <= i_wdata;
                            if ((i_wdata & DCR_SATB_START) != 8'h00 && !r_satb_dma_busy) begin
                                r_satb_dma_busy <= 1'b1;
                                r_satb_dma_count <= SATB_DMA_CYCLES;
                            end

                            if ((i_wdata & DCR_VRAM_START) != 8'h00 && !r_vram_dma_busy && (r_dma_len != 16'd0)) begin
                                r_vram_dma_busy <= 1'b1;
                            end
                            r_byte_phase <= 1'b0;
                        end

                        REG_SOUR: begin
                            if (!r_byte_phase)
                                r_dma_src[7:0] <= i_wdata;
                            else
                                r_dma_src[15:8] <= i_wdata;
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_DESR: begin
                            if (!r_byte_phase)
                                r_dma_dst[7:0] <= i_wdata;
                            else
                                r_dma_dst[15:8] <= i_wdata;
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_LENR: begin
                            if (!r_byte_phase)
                                r_dma_len[7:0] <= i_wdata;
                            else
                                r_dma_len[15:8] <= i_wdata;
                            r_byte_phase <= ~r_byte_phase;
                        end

                        default: begin
                            r_byte_phase <= 1'b0;
                        end
                    endcase
                end
            end

            if (i_cs && !i_write && i_addr && r_reg_sel == REG_VRR) begin
                if (r_vrr_first_read) begin
                    r_vrr_rdata <= r_vrr_prefetch[7:0];
                    r_vrr_first_read <= 1'b0;
                    r_vrr_phase <= 1'b1;
                end
                else if (r_vrr_phase) begin
                    r_vrr_rdata <= r_vrr_prefetch[15:8];
                    r_marr <= r_marr + 16'd1;
                    r_vrr_prefetch <=
                        vram[r_marr[VRAM_ADDR_WIDTH-1:0] + 1'b1];
                    r_vrr_phase <= 1'b0;
                end
                else begin
                    r_vrr_rdata <= r_vrr_prefetch[7:0];
                    r_vrr_phase <= 1'b1;
                end
            end

            if (i_cs && !i_write && i_addr && r_reg_sel == REG_RR)
                r_read_phase <= ~r_read_phase;
        end
    end

    assign o_irq1_n = ~r_irq_pending;
endmodule : tg16_vdc
`default_nettype wire
