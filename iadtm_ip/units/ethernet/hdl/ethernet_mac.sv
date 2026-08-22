//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        ethernet_mac.sv
// Module:      ethernet_mac
// Description: Behavioral Ethernet MAC (IEEE 802.3) - iverilog compatible.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module ethernet_mac
#(  parameter integer GMII   = 1,
    parameter integer CRC_EN = 1
)  (input  wire       clk,
    input  wire       rst_n,
    output reg  [7:0] gmii_txd,
    output reg        gmii_tx_en,
    output reg        gmii_tx_er,
    input  wire [7:0] gmii_rxd,
    input  wire       gmii_rx_dv,
    input  wire       gmii_rx_er,
    output reg        mdc,
    inout  wire       mdio,
    input  wire [7:0] axis_tx_tdata,
    input  wire       axis_tx_tvalid,
    output wire       axis_tx_tready,
    input  wire       axis_tx_tlast,
    output reg  [7:0] axis_rx_tdata,
    output reg        axis_rx_tvalid,
    input  wire       axis_rx_tready,
    output reg        axis_rx_tlast
);

    localparam [7:0]  PREAMBLE    = 8'h55;
    localparam [7:0]  SFD         = 8'hD5;
    localparam integer IFG_BYTES  = 12;
    localparam [31:0] CRC32_POLY  = 32'hEDB88320;

    localparam [2:0] TX_IDLE     = 3'd0;
    localparam [2:0] TX_PREAMBLE = 3'd1;
    localparam [2:0] TX_SFD      = 3'd2;
    localparam [2:0] TX_PAYLOAD  = 3'd3;
    localparam [2:0] TX_FCS      = 3'd4;
    localparam [2:0] TX_IFG      = 3'd5;

    reg [2:0]  tx_state;
    reg [2:0]  preamble_cnt;
    reg [4:0]  ifg_cnt;
    reg [31:0] tx_crc;
    reg [1:0]  fcs_byte_cnt;

    localparam [2:0] RX_IDLE     = 3'd0;
    localparam [2:0] RX_PREAMBLE = 3'd1;
    localparam [2:0] RX_PAYLOAD  = 3'd2;
    localparam [2:0] RX_DROP     = 3'd3;

    reg [2:0]  rx_state;
    reg [31:0] rx_crc;
    reg        rx_last_pending;

    reg [31:0] crc_tx_next;
    reg [31:0] crc_rx_next;
    integer    crc_i;

    always @* begin
        crc_tx_next = tx_crc ^ {24'h0, axis_tx_tdata};
        for (crc_i = 0; crc_i < 8; crc_i = crc_i + 1) begin
            if (crc_tx_next[0])
                crc_tx_next = (crc_tx_next >> 1) ^ CRC32_POLY;
            else
                crc_tx_next = crc_tx_next >> 1;
        end
    end

    always @* begin
        crc_rx_next = rx_crc ^ {24'h0, gmii_rxd};
        for (crc_i = 0; crc_i < 8; crc_i = crc_i + 1) begin
            if (crc_rx_next[0])
                crc_rx_next = (crc_rx_next >> 1) ^ CRC32_POLY;
            else
                crc_rx_next = crc_rx_next >> 1;
        end
    end

    assign axis_tx_tready = (tx_state == TX_PAYLOAD);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_state     <= TX_IDLE;
            gmii_txd     <= 8'h00;
            gmii_tx_en   <= 1'b0;
            gmii_tx_er   <= 1'b0;
            preamble_cnt <= 3'd0;
            ifg_cnt      <= 5'd0;
            fcs_byte_cnt <= 2'd0;
            tx_crc       <= 32'hFFFFFFFF;
        end else begin
            case (tx_state)
                TX_IDLE: begin
                    gmii_tx_en <= 1'b0;
                    gmii_tx_er <= 1'b0;
                    if (axis_tx_tvalid) begin
                        tx_state     <= TX_PREAMBLE;
                        preamble_cnt <= 3'd0;
                        tx_crc       <= 32'hFFFFFFFF;
                    end
                end
                TX_PREAMBLE: begin
                    gmii_tx_en   <= 1'b1;
                    gmii_txd     <= PREAMBLE;
                    preamble_cnt <= preamble_cnt + 1'b1;
                    if (preamble_cnt == 3'd6) tx_state <= TX_SFD;
                end
                TX_SFD: begin
                    gmii_txd <= SFD;
                    tx_state <= TX_PAYLOAD;
                end
                TX_PAYLOAD: begin
                    if (axis_tx_tvalid) begin
                        gmii_txd <= axis_tx_tdata;
                        if (CRC_EN)
                            tx_crc <= crc_tx_next;
                        if (axis_tx_tlast) begin
                            tx_state     <= CRC_EN ? TX_FCS : TX_IFG;
                            fcs_byte_cnt <= 2'd0;
                        end
                    end else begin
                        gmii_tx_en <= 1'b0;
                        tx_state   <= TX_IFG;
                    end
                end
                TX_FCS: begin
                    case (fcs_byte_cnt)
                        2'd0: gmii_txd <= ~tx_crc[7:0];
                        2'd1: gmii_txd <= ~tx_crc[15:8];
                        2'd2: gmii_txd <= ~tx_crc[23:16];
                        2'd3: gmii_txd <= ~tx_crc[31:24];
                    endcase
                    fcs_byte_cnt <= fcs_byte_cnt + 1'b1;
                    if (fcs_byte_cnt == 2'd3) begin
                        gmii_tx_en <= 1'b0;
                        tx_state   <= TX_IFG;
                        ifg_cnt    <= 5'd0;
                    end
                end
                TX_IFG: begin
                    gmii_tx_en <= 1'b0;
                    ifg_cnt    <= ifg_cnt + 1'b1;
                    if (ifg_cnt == IFG_BYTES[4:0] - 1)
                        tx_state <= TX_IDLE;
                end
                default: tx_state <= TX_IDLE;
            endcase
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_state        <= RX_IDLE;
            axis_rx_tdata   <= 8'h00;
            axis_rx_tvalid  <= 1'b0;
            axis_rx_tlast   <= 1'b0;
            rx_crc          <= 32'hFFFFFFFF;
            rx_last_pending <= 1'b0;
        end else begin
            axis_rx_tvalid <= 1'b0;
            axis_rx_tlast  <= 1'b0;
            case (rx_state)
                RX_IDLE: begin
                    if (gmii_rx_dv && gmii_rxd == PREAMBLE) begin
                        rx_state <= RX_PREAMBLE;
                        rx_crc   <= 32'hFFFFFFFF;
                    end
                end
                RX_PREAMBLE: begin
                    if (!gmii_rx_dv)
                        rx_state <= RX_IDLE;
                    else if (gmii_rxd == SFD)
                        rx_state <= RX_PAYLOAD;
                end
                RX_PAYLOAD: begin
                    if (!gmii_rx_dv) begin
                        if (axis_rx_tready) begin
                            axis_rx_tvalid <= 1'b0;
                            axis_rx_tlast  <= 1'b1;
                        end
                        rx_state <= RX_IDLE;
                    end else if (gmii_rx_er) begin
                        rx_state <= RX_DROP;
                    end else begin
                        if (axis_rx_tready) begin
                            axis_rx_tdata  <= gmii_rxd;
                            axis_rx_tvalid <= 1'b1;
                            if (CRC_EN)
                                rx_crc <= crc_rx_next;
                        end
                    end
                end
                RX_DROP: begin
                    if (!gmii_rx_dv) rx_state <= RX_IDLE;
                end
                default: rx_state <= RX_IDLE;
            endcase
        end
    end

    reg [5:0] mdc_div;
    reg       mdio_oe;
    reg       mdio_out;

    assign mdio = mdio_oe ? mdio_out : 1'bz;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mdc      <= 1'b0;
            mdc_div  <= 6'd0;
            mdio_oe  <= 1'b0;
            mdio_out <= 1'b1;
        end else begin
            mdc_div <= mdc_div + 1'b1;
            if (&mdc_div) mdc <= ~mdc;
        end
    end

endmodule
