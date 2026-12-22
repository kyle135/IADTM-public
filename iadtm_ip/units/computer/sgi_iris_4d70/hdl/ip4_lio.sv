//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ip4_lio.sv
//  Module:      ip4_lio
//  Description:
//      The SGI IP4 board's local I/O registers (Professional IRIS 4D/50 and 4D/70) and its
//      CPU interrupt lines. Behaviour follows the reference model, tools/ip4sim.py, which
//      runs the CPU PROM; addresses are in doc/prom_analysis.md, "Hardware Map".
//
//      Window 0x1F80_0000-0x1FBF_FFFF, offsets from 0x1F80_0000:
//        00_0001  lane 1  SYSTEM ID: bit 1 = no FPU, bit 0 = the serial SYSTEM ID PROM, one
//                         bit per read (LSB of byte 0 first); any write starts it again
//        04_0003  lane 3  VME interrupt status        04_000B lane 3  VME interrupt mask
//        08_0002  half    CPU config                  18_0003 lane 3  local I/O status, active low
//        1A_0002  half    switches                    20_0000 read    acknowledge timer 1 (int 4)
//        22_0000  read    acknowledge timer 0 (int 2) 24_0000 read    error address (word), ack int 5
//        28_0000  read    SCSI reset release (nothing) 28_0004 read   SCSI master reset
//        2A_000x  R/W     clear parity error          2A_0005 lane 1  parity error register
//        2E_0000-1F       ID PROM, 32 bytes
//      Anything else in the window reads 0 and takes writes, as an unmapped local address
//      does (no bus error): the other devices' read data is muxed outside.
//
//      Byte lanes are big-endian: lane k is the byte at address offset k, i_be[k], and data
//      bits [31-8k -: 8]. CPU interrupt n is o_hw_irq[n] (Cause.IP[n+2]); n = 3 is the FPU,
//      inside the core, and n = 0 is not driven here.
//
//  Date:        2026-12-21
//---------------------------------------------------------------------------------------
`default_nettype none
module ip4_lio
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter logic [255:0] SYSID_PROM = '0,    // SYSTEM ID PROM, bit n = byte n/8 bit n%8
    parameter logic [255:0] ID_PROM    = '0,    // ID PROM, byte k in bits [255-8k -: 8]
    parameter int           SCSI_RESET_CLOCKS = 8 // Length of the WD33C93 master reset pulse
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Power-on reset, active low, synchronous
    input  wire           i_soft_rst,           // Board reset from SIN: CPU config and the
                                                //   interrupt latches clear, the rest stays
    //------------------------------------------//---------------------------------------
    // Register bus                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr,                 // Write strobe, one clock an access
    input  wire           i_rd,                 // Read strobe, one clock an access
    input  wire  [21:2]   i_adr,                // Word address in the window
    input  wire  [3:0]    i_be,                 // Byte lanes of the access (big-endian)
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [31:0]   i_wdat,               // Write data (no register is wider than 16 bits)
    /* verilator lint_on UNUSEDSIGNAL */
    output logic [31:0]   o_rdat,               // Read data, combinational; take it with i_rd
    //------------------------------------------//---------------------------------------
    // Interrupt sources                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [2:0]    i_duart_irq_n,        // DUARTs 2-0, local I/O bits 2-0
    input  wire           i_scsi_irq,           // WD33C93 INTRQ, local I/O bit 4
    input  wire           i_mail,               // A VME master wrote the mailbox (one clock)
    input  wire           i_acfail_n,           // VME ACFAIL, local I/O bit 7
    input  wire  [1:0]    i_timer_out,          // 8254 OUT1, OUT0: a rising edge latches int 4, 2
    input  wire           i_par_err,            // A read found bad parity (one clock)...
    input  wire  [7:0]    i_par_bits,           // ... bits to set: bytes 7-4, source 3-0
    input  wire  [31:0]   i_par_adr,            // ... and its word address
    input  wire           i_err,                // Another error: latch int 5 (one clock)...
    input  wire  [31:0]   i_err_adr,            // ... with this address
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_no_fpu,             // SYSTEM ID bit 1
    input  wire  [15:0]   i_switches,           // Front panel switches
    output logic [5:0]    o_hw_irq,             // CPU interrupts 5-0
    output logic [15:0]   o_cpucfg,             // CPU config
    output logic          o_sysreset,           // SIN written: reset the VME crate and board (one clock)
    output logic          o_scsi_rst            // WD33C93 master reset
);

    //-----------------------------------------------------------------------------------
    // Local parameters: word offsets (i_adr) in the window
    //-----------------------------------------------------------------------------------
    localparam logic [21:2] A_SYSID   = 20'h00000;
    localparam logic [21:2] A_VME_ISR = 20'h10000;
    localparam logic [21:2] A_VME_IMR = 20'h10002;
    localparam logic [21:2] A_CPUCFG  = 20'h20000;
    localparam logic [21:2] A_LIO_ISR = 20'h60000;
    localparam logic [21:2] A_SWITCH  = 20'h68000;
    localparam logic [21:2] A_ACK_T1  = 20'h80000;
    localparam logic [21:2] A_ACK_T0  = 20'h88000;
    localparam logic [21:2] A_ERRADR  = 20'h90000;
    // 0x28_0000 releases the SCSI reset: the reset is a pulse here, so it does nothing
    localparam logic [21:2] A_SCSI_AS = 20'hA0001;
    localparam logic [21:2] A_PAR_CLR = 20'hA8000;
    localparam logic [21:2] A_PAR_REG = 20'hA8001;
    localparam logic [21:7] A_IDPROM  = 15'h5C00;           // 0x2E_0000-1F: eight words
    localparam int          CPUCFG_MAIL = 8;
    localparam int          CPUCFG_SIN  = 9;
    localparam int          CPUCFG_SLA  = 11;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [15:0] r_cpucfg;
    logic [ 7:0] r_vme_isr, r_vme_imr;
    logic [ 7:0] r_parerr;                      // Bytes 7-4, sources 3-0, as latched
    logic [31:0] r_erradr;
    logic [ 7:0] r_sysid_pos;                   // Next SYSTEM ID PROM bit
    logic        r_mail_n;                      // Local I/O bit 6, active low
    logic [ 1:0] r_timer_q;                     // Timer outputs, a clock ago
    logic        r_irq2, r_irq4, r_irq5;        // Timer 0, timer 1 and error latches
    logic [$clog2(SCSI_RESET_CLOCKS+1)-1:0] r_scsi_cnt;
    logic [ 7:0] w_lio_isr;
    logic [ 7:0] w_parerr_rd;
    logic [ 1:0] w_low_lane;                    // The access's first byte offset
    logic [15:0] w_cpucfg_next;
    logic        w_sysid_bit;

    wire w_hit_sysid  = (i_adr == A_SYSID);
    wire w_hit_cfg    = (i_adr == A_CPUCFG);
    wire w_hit_parclr = (i_adr == A_PAR_CLR);

    assign w_low_lane = i_be[0] ? 2'd0 : i_be[1] ? 2'd1 : i_be[2] ? 2'd2 : 2'd3;
    assign w_lio_isr  = {i_acfail_n, r_mail_n, 1'b1, ~i_scsi_irq, 1'b1, i_duart_irq_n};
    // Bits 7-4 read active low while an error is latched; a cleared register reads 0
    assign w_parerr_rd = (|r_parerr[3:0]) ? (r_parerr ^ 8'hF0) : r_parerr;
    assign w_sysid_bit = SYSID_PROM[r_sysid_pos];
    assign w_cpucfg_next = {i_be[2] ? i_wdat[15:8] : r_cpucfg[15:8],
                            i_be[3] ? i_wdat[ 7:0] : r_cpucfg[ 7:0]};

    //-----------------------------------------------------------------------------------
    // Read data
    //-----------------------------------------------------------------------------------
    always_comb begin : p_read
        o_rdat = 32'd0;
        if (i_adr[21:7] == A_IDPROM)
            o_rdat = ID_PROM[255 - 32 * i_adr[4:2] -: 32];
        else case (i_adr)
            A_SYSID:   o_rdat[23:16] = {6'd0, i_no_fpu, w_sysid_bit};
            A_VME_ISR: o_rdat[ 7: 0] = r_vme_isr;
            A_VME_IMR: o_rdat[ 7: 0] = r_vme_imr;
            A_CPUCFG:  o_rdat[15: 0] = r_cpucfg;
            A_LIO_ISR: o_rdat[ 7: 0] = w_lio_isr;
            A_SWITCH:  o_rdat[15: 0] = i_switches;
            A_ERRADR:  o_rdat        = (&i_be) ? r_erradr : 32'd0;   // a word read only
            A_PAR_REG: o_rdat[23:16] = w_parerr_rd;
            default:   o_rdat = 32'd0;
        endcase
    end : p_read

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : p_regs
        if (!i_rst_n) begin
            r_cpucfg    <= '0;
            r_vme_isr   <= '0;
            r_vme_imr   <= '0;
            r_parerr    <= '0;
            r_erradr    <= '0;
            r_sysid_pos <= '0;
            r_mail_n    <= 1'b1;
            r_timer_q   <= '0;
            r_irq2      <= 1'b0;
            r_irq4      <= 1'b0;
            r_irq5      <= 1'b0;
            r_scsi_cnt  <= SCSI_RESET_CLOCKS[$bits(r_scsi_cnt)-1:0];  // reset at power-on
            o_sysreset  <= 1'b0;
        end else begin
            o_sysreset <= 1'b0;
            r_timer_q  <= i_timer_out;
            if (r_scsi_cnt != 0) r_scsi_cnt <= r_scsi_cnt - 1'b1;

            // Sources: the timers latch on a rising edge, an error latches int 5
            if (i_timer_out[0] && !r_timer_q[0]) r_irq2 <= 1'b1;
            if (i_timer_out[1] && !r_timer_q[1]) r_irq4 <= 1'b1;
            if (i_err) begin
                r_irq5   <= 1'b1;
                r_erradr <= i_err_adr;
            end
            if (i_par_err) begin
                r_parerr <= r_parerr | i_par_bits;
                r_erradr <= i_par_adr;
            end
            if (i_mail && r_cpucfg[CPUCFG_SLA] && r_cpucfg[CPUCFG_MAIL])
                r_mail_n <= 1'b0;

            // Reads with side effects
            if (i_rd) begin
                if (w_hit_sysid && i_be[1]) r_sysid_pos <= r_sysid_pos + 1'b1;
                if (i_adr == A_ACK_T1) r_irq4 <= 1'b0;
                if (i_adr == A_ACK_T0) r_irq2 <= 1'b0;
                if (i_adr == A_ERRADR) r_irq5 <= 1'b0;
                if (i_adr == A_SCSI_AS)
                    r_scsi_cnt <= SCSI_RESET_CLOCKS[$bits(r_scsi_cnt)-1:0];
            end

            // Writes
            if (i_wr) begin
                if (w_hit_sysid && i_be[1]) r_sysid_pos <= '0;
                if (i_adr == A_VME_ISR && i_be[3]) r_vme_isr <= i_wdat[7:0];
                if (i_adr == A_VME_IMR && i_be[3]) r_vme_imr <= i_wdat[7:0];
                if (w_hit_cfg) begin
                    r_cpucfg <= w_cpucfg_next;
                    if (r_cpucfg[CPUCFG_MAIL] && !w_cpucfg_next[CPUCFG_MAIL])
                        r_mail_n <= 1'b1;               // disabling the mailbox clears it
                    if (w_cpucfg_next[CPUCFG_SIN])
                        o_sysreset <= 1'b1;
                end
            end

            // Clearing the parity error, by a read or a write: the byte bits and the
            // source bit numbered by the first lane of the access (as the model does)
            if ((i_rd || i_wr) && w_hit_parclr)
                r_parerr <= r_parerr & ~(8'hF0 | (8'd1 << w_low_lane));

            // The board reset SIN causes
            if (i_soft_rst) begin
                r_cpucfg <= '0;
                r_irq2   <= 1'b0;
                r_irq4   <= 1'b0;
                r_irq5   <= 1'b0;
            end
        end
    end : p_regs

    assign o_cpucfg   = r_cpucfg;
    assign o_scsi_rst = (r_scsi_cnt != 0);
    assign o_hw_irq   = {r_irq5, r_irq4, 1'b0, r_irq2, (w_lio_isr != 8'hFF), 1'b0};

endmodule : ip4_lio
`default_nettype wire
