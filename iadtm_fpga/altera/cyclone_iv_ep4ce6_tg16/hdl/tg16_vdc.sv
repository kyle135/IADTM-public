`timescale 1ns/1ps
`default_nettype none
module tg16_vdc (
    input  wire        i_clk,
    input  wire        i_rstn,
    input  wire        i_cs,
    input  wire        i_write,
    input  wire        i_addr,
    input  wire [7:0]  i_wdata,
    input  wire        i_vblank_stb,
    output logic [7:0] o_rdata,
    output logic       o_irq1_n
);
    localparam [4:0] REG_MAWR = 5'd0;
    localparam [4:0] REG_MARR = 5'd1;
    localparam [4:0] REG_VWR  = 5'd2;
    localparam [4:0] REG_VRR  = 5'd3;

    logic [15:0] vram [0:32767];
    logic [4:0]  r_reg_sel;
    logic [15:0] r_mawr;
    logic [15:0] r_marr;
    logic [15:0] r_vrr_prefetch;
    logic [7:0]  r_vwr_low_latch;
    logic [7:0]  r_vrr_rdata;
    logic        r_byte_phase;
    logic        r_vrr_phase;
    logic        r_vrr_first_read;
    logic        r_irq_pending;
    logic [7:0]  r_status;

    integer index;
    initial begin
        for (index = 0; index < 32768; index = index + 1)
            vram[index] = 16'h0000;
    end

    always_comb begin
        o_rdata = 8'h00;
        if (i_cs && !i_write) begin
            if (!i_addr)
                o_rdata = r_status;
            else begin
                case (r_reg_sel)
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
            r_vrr_phase <= 1'b0;
            r_vrr_first_read <= 1'b1;
            r_irq_pending <= 1'b0;
            r_status <= 8'h00;
        end
        else begin
            r_status[0] <= 1'b0;
            r_status[1] <= 1'b1;
            r_status[2] <= r_irq_pending;

            if (i_vblank_stb)
                r_irq_pending <= 1'b1;

            if (i_cs && !i_write && !i_addr) begin
                r_status[0] <= 1'b1;
                r_irq_pending <= 1'b0;
            end

            if (i_cs && i_write) begin
                if (!i_addr) begin
                    r_reg_sel <= i_wdata[4:0];
                    r_byte_phase <= 1'b0;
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
                                r_vrr_prefetch <= vram[{i_wdata, r_marr[7:0]}[14:0]];
                                r_vrr_first_read <= 1'b1;
                                r_vrr_phase <= 1'b0;
                            end
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_VWR: begin
                            if (!r_byte_phase)
                                r_vwr_low_latch <= i_wdata;
                            else begin
                                vram[r_mawr[14:0]] <= {i_wdata, r_vwr_low_latch};
                                r_mawr <= r_mawr + 16'd1;
                            end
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
                    r_vrr_prefetch <= vram[r_marr[14:0] + 15'd1];
                    r_vrr_phase <= 1'b0;
                end
                else begin
                    r_vrr_rdata <= r_vrr_prefetch[7:0];
                    r_vrr_phase <= 1'b1;
                end
            end
        end
    end

    assign o_irq1_n = ~r_irq_pending;
endmodule : tg16_vdc
`default_nettype wire
