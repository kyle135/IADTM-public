// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  APB SD-card SPI smoke controller
//  Purpose: Minimal SPI-mode probe path for microSD bring-up (slot 7 / 0x1000_01C0).
//  Notes:
//    - SPI mode wiring: CLK=o_sd_clk, MOSI=t_sd_cmd, MISO=t_sd_dat[0], CS#=t_sd_dat[3]
//    - DAT[1:2] are left high-Z.
//    - This is intentionally simple and intended for early hardware validation.
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_sdcard_spi_smoke
#(
    parameter integer D = 32,
    parameter integer A = 8,
    parameter integer O = 8,
    parameter integer I = 7
) (
    input  wire             i_pclk,
    input  wire             i_presetn,
    input  wire [A-1:0]     i_paddr,
    input  wire [2:0]       i_pprot,
    input  wire [O-1:0]     i_pselx,
    input  wire             i_penable,
    input  wire             i_pwrite,
    input  wire [D-1:0]     i_pwdata,
    input  wire [(D/8)-1:0] i_pstrb,
    output logic            o_pready,
    output logic [D-1:0]    o_prdata,
    output logic            o_pslverr,

    output logic            o_sd_clk,
    inout  wire             t_sd_cmd,
    inout  wire [3:0]       t_sd_dat,
    input  wire             i_sd_cd
);
    localparam logic [A-1:0] ADDR_CTRL   = 'h00;
    localparam logic [A-1:0] ADDR_DIV    = 'h04;
    localparam logic [A-1:0] ADDR_TXRX   = 'h08;
    localparam logic [A-1:0] ADDR_STATUS = 'h0C;
    localparam logic [A-1:0] ADDR_RX     = 'h10;

    logic        r_enable;
    logic        r_cs_n;
    logic [15:0] r_div;
    logic [15:0] r_div_cnt;
    logic [7:0]  r_tx;
    logic [7:0]  r_rx;
    logic [2:0]  r_bit;
    logic        r_busy;
    logic        r_done;
    logic        r_sd_clk;
    logic        r_mosi;

    logic [5:0]  w_reg_addr;
    logic        w_selected;
    logic        w_access_phase;
    logic        w_apb_write_en;
    logic        w_apb_read_en;
    logic        w_addr_valid;
    logic        w_miso;

    assign w_selected     = i_pselx[I];
    assign w_access_phase = w_selected & i_penable;
    assign w_apb_write_en = w_access_phase & i_pwrite;
    assign w_apb_read_en  = w_access_phase & ~i_pwrite;
    assign w_reg_addr     = i_paddr[5:0];

    assign w_addr_valid = (w_reg_addr == ADDR_CTRL[5:0])   ||
                          (w_reg_addr == ADDR_DIV[5:0])    ||
                          (w_reg_addr == ADDR_TXRX[5:0])   ||
                          (w_reg_addr == ADDR_STATUS[5:0]) ||
                          (w_reg_addr == ADDR_RX[5:0]);

    // SPI wiring over native microSD pins.
    assign w_miso      = t_sd_dat[0];
    assign t_sd_cmd    = r_enable ? r_mosi : 1'bz;
    assign t_sd_dat[3] = r_enable ? r_cs_n : 1'bz;
    assign t_sd_dat[2] = 1'bz;
    assign t_sd_dat[1] = 1'bz;
    assign t_sd_dat[0] = 1'bz;

    always_comb begin
        o_pready  = 1'b1;
        o_pslverr = 1'b0;
        o_prdata  = '0;

        if (w_selected && w_access_phase) begin
            if (!w_addr_valid)
                o_pslverr = 1'b1;

            if (w_apb_read_en) begin
                unique case (w_reg_addr)
                    ADDR_CTRL[5:0]: begin
                        o_prdata[0] = r_enable;
                        o_prdata[1] = r_cs_n;
                    end
                    ADDR_DIV[5:0]: begin
                        o_prdata[15:0] = r_div;
                    end
                    ADDR_TXRX[5:0]: begin
                        o_prdata[7:0] = r_tx;
                    end
                    ADDR_STATUS[5:0]: begin
                        o_prdata[0] = r_busy;
                        o_prdata[1] = r_done;
                        o_prdata[2] = i_sd_cd;
                        o_prdata[3] = w_miso;
                    end
                    ADDR_RX[5:0]: begin
                        o_prdata[7:0] = r_rx;
                    end
                    default: begin
                    end
                endcase
            end
        end
    end

    always_ff @(posedge i_pclk or negedge i_presetn) begin
        if (!i_presetn) begin
            r_enable  <= 1'b0;
            r_cs_n    <= 1'b1;
            r_div     <= 16'd200;
            r_div_cnt <= 16'd0;
            r_tx      <= 8'hFF;
            r_rx      <= 8'h00;
            r_bit     <= 3'd0;
            r_busy    <= 1'b0;
            r_done    <= 1'b0;
            r_sd_clk  <= 1'b0;
            r_mosi    <= 1'b1;
            o_sd_clk  <= 1'b0;
        end
        else begin
            r_done <= 1'b0;

            // Mirror the internal SCLK only when enabled.
            o_sd_clk <= (r_enable ? r_sd_clk : 1'b0);

            if (w_apb_write_en) begin
                unique case (w_reg_addr)
                    ADDR_CTRL[5:0]: begin
                        if (i_pstrb[0]) begin
                            r_enable <= i_pwdata[0];
                            r_cs_n   <= i_pwdata[1];
                        end
                    end
                    ADDR_DIV[5:0]: begin
                        if (i_pstrb[0] || i_pstrb[1])
                            r_div <= (i_pwdata[15:0] == 16'd0) ? 16'd1 : i_pwdata[15:0];
                    end
                    ADDR_TXRX[5:0]: begin
                        if (i_pstrb[0] && !r_busy) begin
                            r_tx      <= i_pwdata[7:0];
                            r_rx      <= 8'h00;
                            r_bit     <= 3'd7;
                            r_sd_clk  <= 1'b0;
                            r_div_cnt <= 16'd0;
                            r_mosi    <= i_pwdata[7];
                            r_busy    <= 1'b1;
                        end
                    end
                    default: begin
                    end
                endcase
            end

            // Byte transfer state machine: sample MISO on rising edge, update MOSI on falling edge.
            if (r_busy) begin
                if (r_div_cnt >= r_div) begin
                    r_div_cnt <= 16'd0;

                    if (!r_sd_clk) begin
                        r_sd_clk <= 1'b1;
                        r_rx <= {r_rx[6:0], w_miso};

                        if (r_bit == 3'd0) begin
                            r_busy <= 1'b0;
                            r_done <= 1'b1;
                        end
                        else begin
                            r_bit <= r_bit - 3'd1;
                        end
                    end
                    else begin
                        r_sd_clk <= 1'b0;
                        if (r_bit != 3'd0)
                            r_mosi <= r_tx[r_bit - 3'd1];
                    end
                end
                else begin
                    r_div_cnt <= r_div_cnt + 16'd1;
                end
            end
        end
    end

    // Sink unused APB inputs.
    wire w_unused_pprot = ^i_pprot;
    wire w_unused_pstrb = &{1'b0, i_pstrb[3:1]};

endmodule : apb_sdcard_spi_smoke
`default_nettype wire
