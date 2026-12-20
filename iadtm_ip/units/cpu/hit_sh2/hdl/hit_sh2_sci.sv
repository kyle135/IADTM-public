//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        hit_sh2_sci.sv
//  Module:      hit_sh2_sci
//  Description:
//      SH7604 serial communication interface (HM section 13). Byte registers:
//
//          H'FFFFFE00 SMR  C/A CHR PE O/E STOP MP CKS1-0                      (H'00)
//          H'FFFFFE01 BRR  bit rate                                           (H'FF)
//          H'FFFFFE02 SCR  TIE RIE TE RE MPIE TEIE CKE1-0                     (H'00)
//          H'FFFFFE03 TDR  transmit data                                      (H'FF)
//          H'FFFFFE04 SSR  TDRE RDRF ORER FER PER (cleared by reading 1, then
//                          writing 0), TEND MPB (read only), MPBT             (H'84)
//          H'FFFFFE05 RDR  receive data, read only                            (H'00)
//
//      The baud rate generator divides phi (i_ce) by 4, 16, 64 or 256 (CKS), then by
//      BRR + 1, then by 2: one tick every 8 x 4^n x (N + 1) clocks. Asynchronous mode
//      takes 16 ticks a bit, 256 x 2^(2n-1) x (N + 1) clocks (HM 13.2.8), or 16 rising
//      edges of SCK with an external clock (CKE1 = 1). Clocked synchronous mode with the
//      internal clock gives SCK one tick low and one high a bit, 32 x 2^(2n-1) x (N + 1)
//      clocks; with CKE1 = 1 it takes SCK from the pin. RxD and SCK pass two flops, as
//      the DMAC's DREQ does.
//
//      Asynchronous (HM 13.3.2): start bit, 7 or 8 data bits LSB first, a parity or
//      multiprocessor bit, one or two stop bits. TDR goes to TSR as soon as TDRE is
//      cleared with the transmitter idle, and at the first stop bit of a frame in
//      progress; otherwise TEND sets there. The receiver waits for RxD low, checks it
//      again 8 ticks later and takes each bit at the middle; it checks the first stop
//      bit only and is idle again right after it, so a low second stop bit starts the
//      next character. Errors follow tables 13.12 and 13.14; while ORER, FER or PER is
//      set the receiver takes nothing. MPIE = 1 drops frames whose multiprocessor bit is
//      0; the first with 1 clears MPIE and is received.
//
//      Clocked synchronous (HM 13.3.4): eight bits LSB first, TxD changing on SCK's
//      falling edge, RxD taken on the rising one. After the MSB TxD holds it and the
//      internal clock stays high. TDRE is checked as the MSB goes out. While ORER is
//      set, or FER or PER from asynchronous mode, neither side runs.
//
//      Interrupts (HM 13.4): ERI = (ORER | FER | PER) & RIE, RXI = RDRF & RIE,
//      TXI = TDRE & TIE, TEI = TEND & TEIE, all levels. RXI and TXI are also the DMAC's
//      requests (HM table 9.6); a DMAC write to TDR clears TDRE and TEND, and a DMAC
//      read of RDR clears RDRF (i_pb_dma marks its accesses).
//
//      Choices the manual leaves open (VERIFY):
//        - Receiving alone on the internal clock (TE = 0, RE = 1, clocked synchronous)
//          clocks SCK without a pause until RE is cleared or a receive error flag sets.
//        - With TE = RE = 1 on the internal clock, SCK runs only while a frame is sent.
//        - The asynchronous clock output (CKE0 = 1) is low for the first half of each
//          16-tick period, the period the transmitter's bits start on.
//        - A start bit that is high again at its middle is ignored.
//        - The baud rate generator runs freely; a clocked synchronous transfer starts at
//          its next tick.
//  Date:        2026-12-20
//---------------------------------------------------------------------------------------
`default_nettype none
module hit_sh2_sci
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // CPU clock enable (phi)
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Peripheral port                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_pb_req,             // Access request
    input  wire  [8:0]    i_pb_adr,             // A8-A0
    input  wire           i_pb_we,              // Write
    input  wire  [3:0]    i_pb_be,              // Byte enables
    input  wire  [31:0]   i_pb_wdat,            // Write data
    input  wire           i_pb_dma,             // The access is the DMAC's
    output logic [31:0]   o_pb_rdat,            // Read data, by address alone (hit_sh2.sv)
    //------------------------------------------//---------------------------------------
    // Pins and interrupts                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_rxd,                // RxD
    input  wire           i_sck,                // SCK, as the pin reads
    output logic          o_txd,                // TxD
    output logic          o_sck,                // SCK out
    output logic          o_sck_oe,             // SCK driven
    output logic          o_eri,
    output logic          o_rxi,
    output logic          o_txi,
    output logic          o_tei
);
    logic [7:0]   r_smr, r_brr, r_scr, r_tdr, r_rdr;
    logic         r_tdre, r_rdrf, r_orer, r_fer, r_per, r_tend, r_mpb, r_mpbt;
    logic [4:0]   r_rd1;                        // TDRE RDRF ORER FER PER read as 1

    wire          w_sync = r_smr[7];
    wire          w_chr  = r_smr[6];
    wire          w_pe   = r_smr[5];
    wire          w_oe   = r_smr[4];
    wire          w_stop = r_smr[3];
    wire          w_mp   = r_smr[2];
    wire          w_te   = r_scr[5];
    wire          w_re   = r_scr[4];
    wire          w_mpie = r_scr[3];
    wire          w_ext  = r_scr[1];            // CKE1: external clock
    wire          w_err  = r_orer || r_fer || r_per;

    //-----------------------------------------------------------------------------------
    // Access
    //-----------------------------------------------------------------------------------
    wire  [6:0]   w_lw   = i_pb_adr[8:2];
    wire          w_sel0 = i_ce && i_pb_req && w_lw == 7'h00;
    wire          w_sel1 = i_ce && i_pb_req && w_lw == 7'h01;
    wire  [7:0]   w_ssr  = {r_tdre, r_rdrf, r_orer, r_fer, r_per, r_tend, r_mpb, r_mpbt};
    wire          w_ssr_rd  = w_sel1 && !i_pb_we && i_pb_be[3] && !i_pb_dma;
    wire          w_ssr_wr  = w_sel1 &&  i_pb_we && i_pb_be[3];
    wire          w_tdr_dma = w_sel0 &&  i_pb_we && i_pb_be[0] && i_pb_dma;
    wire          w_rdr_dma = w_sel1 && !i_pb_we && i_pb_be[2] && i_pb_dma;
    // a flag that software read as 1 and now writes 0
    wire  [4:0]   w_clr = w_ssr_wr ? (r_rd1 & ~i_pb_wdat[31:27]) : 5'h0;

    always_comb begin
        o_pb_rdat = 32'h0;
        if (w_lw == 7'h00)      o_pb_rdat = {r_smr, r_brr, r_scr, r_tdr};
        else if (w_lw == 7'h01) o_pb_rdat = {w_ssr, r_rdr, 16'h0};
    end

    //-----------------------------------------------------------------------------------
    // Pins in, baud rate generator
    //-----------------------------------------------------------------------------------
    logic [1:0]   r_rxd_s;
    logic [2:0]   r_sck_s;                      // two flops, then the last level
    wire          w_rxd  = r_rxd_s[1];
    wire          w_xrise = r_sck_s[1] && !r_sck_s[2];
    wire          w_xfall = !r_sck_s[1] && r_sck_s[2];

    logic [7:0]   r_pre;
    logic [7:0]   r_bcnt;
    logic         r_half;
    logic [7:0]   w_pre_end;
    always_comb begin
        unique case (r_smr[1:0])
            2'd0:    w_pre_end = 8'd3;
            2'd1:    w_pre_end = 8'd15;
            2'd2:    w_pre_end = 8'd63;
            default: w_pre_end = 8'd255;
        endcase
    end
    wire          w_pre_tc = r_pre >= w_pre_end;
    wire          w_bwrap  = w_pre_tc && r_bcnt >= r_brr;
    wire          w_tick   = i_ce && w_bwrap && r_half;      // the internal base tick

    // Asynchronous: 16 ticks a bit
    wire          w_t16 = w_sync ? 1'b0 : (w_ext ? (i_ce && w_xrise) : w_tick);
    logic [3:0]   r_t16;                        // the transmitter's and clock output's phase
    wire          w_bitend = w_t16 && r_t16 == 4'd15;

    // Clocked synchronous: SCK's edges, generated or from the pin
    logic         r_sck_o;                      // the generated SCK
    logic         w_srun;                       // the generated clock may start a bit
    wire          w_sfall = w_sync && (w_ext ? (i_ce && w_xfall) : (w_tick && r_sck_o && w_srun));
    wire          w_srise = w_sync && (w_ext ? (i_ce && w_xrise) : (w_tick && !r_sck_o));

    //-----------------------------------------------------------------------------------
    // Transmitter
    //-----------------------------------------------------------------------------------
    logic         r_tbusy;                      // a frame goes out
    logic         r_tpend;                      // TSR holds a frame not yet started
    logic         r_tnext;                      // ... loaded during the frame going out
    logic [7:0]   r_tsr;
    logic [3:0]   r_tidx;                       // element of the frame, or bit (sync)
    logic         r_tpar, r_tmpb;               // the loaded frame's parity, MP bit
    logic         r_txd;

    wire  [3:0]   w_nd   = w_chr ? 4'd7 : 4'd8;
    wire          w_np   = w_mp || w_pe;
    wire  [3:0]   w_t1st = 4'd1 + w_nd + {3'd0, w_np};       // the first stop bit
    wire  [3:0]   w_tlast = w_t1st + {3'd0, w_stop};          // the last
    // TSR may take TDR: idle, or at the first stop bit (async) or the MSB (sync)
    wire          w_tload_idle = w_te && !r_tdre && !r_tbusy && !r_tpend && !(w_sync && w_err);
    wire  [7:0]   w_tdat = w_chr && !w_sync ? {1'b0, r_tdr[6:0]} : r_tdr;
    wire          w_tparity = w_oe ^ (^w_tdat);

    assign w_srun = r_tbusy || r_tpend || (w_re && !w_te && !w_err);

    //-----------------------------------------------------------------------------------
    // Receiver
    //-----------------------------------------------------------------------------------
    logic         r_rbusy;
    logic [3:0]   r_rc;                         // ticks within the bit (async)
    logic [3:0]   r_ridx;                       // element, or bit (sync)
    logic [7:0]   r_rsr;
    logic         r_rpar, r_rmpb;
    wire  [3:0]   w_r1st = 4'd1 + w_nd + {3'd0, w_np};
    wire          w_ron  = w_re && !w_err;
    wire          w_rmid = w_t16 && r_rbusy && r_rc == 4'd7;     // the middle of a bit
    wire  [7:0]   w_rdat = w_chr ? {1'b0, r_rsr[7:1]} : r_rsr;  // 7 bits came in at the top

    //-----------------------------------------------------------------------------------
    // State
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_smr <= 8'h00; r_brr <= 8'hFF; r_scr <= 8'h00; r_tdr <= 8'hFF; r_rdr <= 8'h00;
            r_tdre <= 1'b1; r_rdrf <= 1'b0; r_orer <= 1'b0; r_fer <= 1'b0; r_per <= 1'b0;
            r_tend <= 1'b1; r_mpb <= 1'b0; r_mpbt <= 1'b0; r_rd1 <= '0;
            r_rxd_s <= 2'b11; r_sck_s <= 3'b111;
            r_pre <= '0; r_bcnt <= '0; r_half <= 1'b0; r_t16 <= '0; r_sck_o <= 1'b1;
            r_tbusy <= 1'b0; r_tpend <= 1'b0; r_tnext <= 1'b0; r_tsr <= '0; r_tidx <= '0;
            r_tpar <= 1'b0; r_tmpb <= 1'b0; r_txd <= 1'b1;
            r_rbusy <= 1'b0; r_rc <= '0; r_ridx <= '0; r_rsr <= '0; r_rpar <= 1'b0; r_rmpb <= 1'b0;
        end else if (i_ce) begin
            //---------------------------------------------------------------- pins, clock
            r_rxd_s <= {r_rxd_s[0], i_rxd};
            r_sck_s <= {r_sck_s[1:0], i_sck};
            r_pre <= w_pre_tc ? 8'd0 : r_pre + 8'd1;
            if (w_pre_tc) begin
                r_bcnt <= w_bwrap ? 8'd0 : r_bcnt + 8'd1;
                if (w_bwrap) r_half <= !r_half;
            end
            if (w_t16) r_t16 <= r_t16 + 4'd1;
            if (w_sfall && !w_ext) r_sck_o <= 1'b0;
            if (w_srise && !w_ext) r_sck_o <= 1'b1;

            //---------------------------------------------------------------- registers
            if (w_ssr_rd) r_rd1 <= r_rd1 | {r_tdre, r_rdrf, r_orer, r_fer, r_per};
            if (w_sel0 && i_pb_we) begin
                if (i_pb_be[3]) r_smr <= i_pb_wdat[31:24];
                if (i_pb_be[2]) r_brr <= i_pb_wdat[23:16];
                if (i_pb_be[1]) r_scr <= i_pb_wdat[15:8];
                if (i_pb_be[0]) r_tdr <= i_pb_wdat[7:0];
            end
            if (w_ssr_wr) begin
                r_rd1 <= '0;
                r_mpbt <= i_pb_wdat[24];
                if (w_clr[4]) begin r_tdre <= 1'b0; r_tend <= 1'b0; end
                if (w_clr[3]) r_rdrf <= 1'b0;
                if (w_clr[2]) r_orer <= 1'b0;
                if (w_clr[1]) r_fer  <= 1'b0;
                if (w_clr[0]) r_per  <= 1'b0;
            end
            if (w_tdr_dma) begin r_tdre <= 1'b0; r_tend <= 1'b0; end
            if (w_rdr_dma) r_rdrf <= 1'b0;

            //---------------------------------------------------------------- transmitter
            if (w_tload_idle) begin
                r_tsr <= w_tdat; r_tpar <= w_tparity; r_tmpb <= r_mpbt;
                r_tpend <= 1'b1; r_tdre <= 1'b1; r_tend <= 1'b0;
            end
            if (!w_sync) begin
                if (w_bitend) begin
                    if (r_tpend && !r_tbusy) begin
                        r_tbusy <= 1'b1; r_tpend <= 1'b0; r_tidx <= '0; r_txd <= 1'b0;
                    end else if (r_tbusy) begin
                        r_tidx <= r_tidx + 4'd1;
                        if (r_tidx + 4'd1 <= w_nd) begin                    // a data bit
                            r_txd <= r_tsr[0]; r_tsr <= {1'b0, r_tsr[7:1]};
                        end else if (w_np && r_tidx + 4'd1 == w_t1st - 4'd1) begin
                            r_txd <= w_mp ? r_tmpb : r_tpar;
                        end else if (r_tidx + 4'd1 == w_t1st) begin           // first stop bit
                            r_txd <= 1'b1;
                            if (!r_tdre && w_te) begin
                                r_tsr <= w_tdat; r_tpar <= w_tparity; r_tmpb <= r_mpbt;
                                r_tdre <= 1'b1; r_tnext <= 1'b1;
                            end else
                                r_tend <= 1'b1;
                        end else begin
                            r_txd <= 1'b1;
                        end
                        if (r_tidx == w_tlast) begin                         // the frame ends
                            if (r_tnext) begin
                                r_tnext <= 1'b0; r_tidx <= '0; r_txd <= 1'b0;
                            end else begin
                                r_tbusy <= 1'b0; r_txd <= 1'b1;
                            end
                        end
                    end
                end
            end else begin
                if (w_sfall) begin
                    if (r_tpend && !r_tbusy) begin
                        r_tbusy <= 1'b1; r_tpend <= 1'b0; r_tidx <= '0;
                        r_txd <= r_tsr[0]; r_tsr <= {1'b0, r_tsr[7:1]};
                    end else if (r_tbusy && r_tidx != 4'd7) begin
                        r_tidx <= r_tidx + 4'd1;
                        r_txd <= r_tsr[0]; r_tsr <= {1'b0, r_tsr[7:1]};
                        if (r_tidx == 4'd6) begin                             // the MSB goes out
                            if (!r_tdre && w_te && !w_err) begin
                                r_tsr <= w_tdat; r_tdre <= 1'b1; r_tnext <= 1'b1;
                            end else
                                r_tend <= 1'b1;
                        end
                    end
                end
                if (w_srise && r_tbusy && r_tidx == 4'd7) begin               // the frame ends
                    r_tbusy <= 1'b0;
                    if (r_tnext) begin r_tnext <= 1'b0; r_tpend <= 1'b1; end
                end
            end
            if (!w_te) begin
                r_tbusy <= 1'b0; r_tpend <= 1'b0; r_tnext <= 1'b0;
                r_tdre <= 1'b1; r_tend <= 1'b1; r_txd <= 1'b1;
            end

            //---------------------------------------------------------------- receiver
            if (!w_sync) begin
                if (w_t16) r_rc <= r_rc + 4'd1;
                if (w_t16 && !r_rbusy && w_ron && !w_rxd) begin             // a start bit
                    r_rbusy <= 1'b1; r_rc <= 4'd1; r_ridx <= '0;
                end
                if (w_rmid) begin
                    r_ridx <= r_ridx + 4'd1;
                    if (r_ridx == 4'd0) begin
                        if (w_rxd) r_rbusy <= 1'b0;                           // a false start
                    end else if (r_ridx <= w_nd) begin
                        r_rsr <= {w_rxd, r_rsr[7:1]};
                    end else if (w_np && r_ridx == w_r1st - 4'd1) begin
                        r_rpar <= w_rxd; r_rmpb <= w_rxd;
                    end else begin                                             // the stop bit
                        r_rbusy <= 1'b0;
                        if (w_mp && w_mpie && !r_rmpb) begin
                            // waiting for a frame with MPB = 1: this one is dropped
                        end else begin
                            if (w_mp) begin
                                r_mpb <= r_rmpb;
                                if (r_rmpb) r_scr[3] <= 1'b0;                 // MPIE
                            end
                            if (r_rdrf) begin
                                r_orer <= 1'b1;
                                if (!w_rxd) r_fer <= 1'b1;
                                if (w_pe && !w_mp && (r_rpar ^ w_oe ^ (^w_rdat))) r_per <= 1'b1;
                            end else begin
                                r_rdr <= w_rdat;
                                if (!w_rxd) r_fer <= 1'b1;
                                if (w_pe && !w_mp && (r_rpar ^ w_oe ^ (^w_rdat))) r_per <= 1'b1;
                                if (w_rxd && !(w_pe && !w_mp && (r_rpar ^ w_oe ^ (^w_rdat))))
                                    r_rdrf <= 1'b1;
                            end
                        end
                    end
                end
                if (!w_ron) r_rbusy <= 1'b0;
            end else begin
                if (w_srise && w_re && !w_err) begin
                    r_rsr <= {w_rxd, r_rsr[7:1]};
                    r_ridx <= r_ridx + 4'd1;
                    if (r_ridx == 4'd7) begin
                        r_ridx <= '0;
                        if (r_rdrf) r_orer <= 1'b1;
                        else begin r_rdr <= {w_rxd, r_rsr[7:1]}; r_rdrf <= 1'b1; end
                    end
                end
                if (!w_re) r_ridx <= '0;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Outputs
    //-----------------------------------------------------------------------------------
    assign o_txd    = r_txd;
    assign o_sck_oe = w_sync ? !w_ext : (!w_ext && r_scr[0]);
    assign o_sck    = w_sync ? r_sck_o : r_t16[3];
    assign o_eri    = w_err && r_scr[6];
    assign o_rxi    = r_rdrf && r_scr[6];
    assign o_txi    = r_tdre && r_scr[7];
    assign o_tei    = r_tend && r_scr[2];

    wire unused = &{1'b0, i_pb_adr[1:0]};
endmodule
`default_nettype wire
