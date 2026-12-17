//---------------------------------------------------------------------------------------
// File Name: ps1_io.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 Controller / Memory Card / Serial I/O
//      SIO0 (JOY_*, 0x1F801040-0x1F80104F) talks to two ports, each shared
//      between a controller and a memory card (the first byte of a command picks one).
//      SIO1, the link-cable port at 0x1F801050-0x1F80105F, is still a stub: it reads 0
//      and drops writes.
//
//      Registers (per psx-spx):
//        40 JOY_DATA  write: the byte to send; read: the receive FIFO (8 bytes; the next
//                     three previewed in lanes 1-3; a word read takes four, others one)
//        44 JOY_STAT  0 transmit holding register empty, 1 a byte received, 2 transmitter
//                     idle, 7 /ACK is low, 9 interrupt, 31-11 the baud timer
//        48 JOY_MODE  1-0 the baud factor (0-1: 1, 2: 16, 3: 64); 8 bits, no parity and a
//                     clock high when idle whatever the other bits say
//        4A JOY_CTRL  0 TXEN, 1 select (low on the port of bit 13), 2 receive one byte
//                     though not selected, 4 acknowledge the interrupt, 6 reset, 9-8
//                     receive interrupt after 1, 2, 4 or 8 bytes, 10 transmit, 11 receive
//                     and 12 /ACK interrupt enables, 13 port 2
//        4E JOY_BAUD  clocks a bit, times the factor (0088h = 250 kHz)
//
//      A byte goes out LSB first. Command data changes at the falling clock edge, and the
//      peripheral's data is taken at the rising edge. Clock and command reach both ports,
//      attention only the selected one. A peripheral that wants another byte pulses /ACK.
//      Writing JOY_CTRL bit 6 clears every register and stops a transfer. The interrupt
//      (IRQ7) is set by the events the enables pick and stays until bit 4 clears it.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_io
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System bus clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // CPU system bus (slave)           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sel,          // Chip select (address decoded to this device)
    input  wire  [ 4:2] i_adr,          // Word offset from 0x1F801040
    input  wire  [31:0] i_wdat,         // Write data
    input  wire  [ 3:0] i_byte_en,      // Byte-lane enables (JOY_CTRL is lanes 2-3 of 0x48)
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [31:0] o_rdat,         // Read data
    output logic        o_ack,          // Access-complete strobe
    //----------------------------------//-----------------------------------------------
    // Controller / memory card port 1  // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_ctl1_cmd,     // Serial command data to peripheral
    input  wire         i_ctl1_dat,     // Serial data from peripheral
    output wire         o_ctl1_att_n,   // Attention/select (active low)
    output wire         o_ctl1_clk,     // Serial shift clock
    input  wire         i_ctl1_ack_n,   // Acknowledge from peripheral (active low)
    //----------------------------------//-----------------------------------------------
    // Controller / memory card port 2  // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_ctl2_cmd,     // Serial command data to peripheral
    input  wire         i_ctl2_dat,     // Serial data from peripheral
    output wire         o_ctl2_att_n,   // Attention/select (active low)
    output wire         o_ctl2_clk,     // Serial shift clock
    input  wire         i_ctl2_ack_n,   // Acknowledge from peripheral (active low)
    //----------------------------------//-----------------------------------------------
    // SIO1 (auxiliary serial port)     // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_sio1_tx,      // Serial transmit
    input  wire         i_sio1_rx,      // Serial receive
    //----------------------------------//-----------------------------------------------
    // Interrupts                       // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_irq_pad,      // Controller/memory-card interrupt (IRQ7)
    output wire         o_irq_sio1      // SIO1 interrupt (IRQ8)
);

    // Inputs not used: SIO1's, and JOY_CTRL and JOY_MODE bits that have no effect here
    wire w_unused = &{1'b0, i_sio1_rx};

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    localparam logic [15:0] CTRL_MASK = 16'h3F2F;   // Bits 4 and 6 are write-only

    logic [15:0] r_mode;                // JOY_MODE
    logic [15:0] r_ctrl;                // JOY_CTRL
    logic [15:0] r_baud;                // JOY_BAUD
    logic        r_irq;                 // JOY_STAT bit 9
    logic [ 7:0] r_tx;                  // Holding register
    logic        r_tx_full;             // It holds a byte
    logic        r_tx_go;               // TXEN was on when that byte was written
    logic [ 7:0] r_fifo [0:7];          // Receive FIFO, oldest byte first
    logic [ 3:0] r_count;               // Bytes in it, 0-8

    // Same registered acknowledgement as ps1_ram: high from the second cycle of an access,
    // which takes effect in its first
    wire         w_access = i_sel && (i_we || i_re);
    wire         w_commit = w_access && !o_ack;
    wire         w_write  = w_commit && i_we;
    wire         w_wr_dat = w_write && i_adr == 3'd0 && i_byte_en[0];
    wire         w_rd_dat = w_commit && i_re && i_adr == 3'd0;
    wire         w_wr_mc  = w_write && i_adr == 3'd2;
    wire         w_wr_bd  = w_write && i_adr == 3'd3 && (i_byte_en[2] || i_byte_en[3]);
    wire         w_reset  = w_wr_mc && i_byte_en[2] && i_wdat[22];
    wire         w_irqack = w_wr_mc && i_byte_en[2] && i_wdat[20];

    //-----------------------------------------------------------------------------------
    // The selected port's lines (the pins are asynchronous)
    //-----------------------------------------------------------------------------------
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_dat1, r_dat2, r_ack1, r_ack2;
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_dat1 <= 2'b11;
            r_dat2 <= 2'b11;
            r_ack1 <= 2'b11;
            r_ack2 <= 2'b11;
        end else begin
            r_dat1 <= {r_dat1[0], i_ctl1_dat};
            r_dat2 <= {r_dat2[0], i_ctl2_dat};
            r_ack1 <= {r_ack1[0], i_ctl1_ack_n};
            r_ack2 <= {r_ack2[0], i_ctl2_ack_n};
        end
    end
    wire         w_dat = r_ctrl[13] ? r_dat2[1] : r_dat1[1];
    wire         w_ack = r_ctrl[13] ? !r_ack2[1] : !r_ack1[1];      // 1 = /ACK is low
    logic        r_ack_q;

    //-----------------------------------------------------------------------------------
    // The baud timer: half a bit a pass
    //-----------------------------------------------------------------------------------
    logic [20:0] r_timer;
    logic [21:0] w_bit;                 // Clocks a bit
    always_comb begin
        unique case (r_mode[1:0])
            2'd2:    w_bit = {2'd0, r_baud, 4'd0};
            2'd3:    w_bit = {r_baud, 6'd0};
            default: w_bit = {6'd0, r_baud};
        endcase
    end
    wire  [20:0] w_half   = w_bit[21:1];
    wire  [20:0] w_reload = (w_half == 21'd0) ? 21'd0 : w_half - 21'd1;
    wire         w_tick   = (r_timer == 21'd0);

    //-----------------------------------------------------------------------------------
    // The shifter
    //-----------------------------------------------------------------------------------
    logic        r_busy;
    logic [ 2:0] r_bit;                 // Bit on the wire, 0-7
    logic        r_sck;                 // The clock line
    logic        r_cmd;                 // The command line
    logic [ 7:0] r_out;                 // Bits still to send, next one at bit 0
    logic [ 7:0] r_in;                  // Bits received, last one at bit 7
    wire         w_start = !r_busy && r_tx_full && (r_ctrl[0] || r_tx_go);
    wire         w_done  = r_busy && w_tick && r_sck && r_bit == 3'd7;
    wire         w_push  = w_done && (r_ctrl[1] || r_ctrl[2]);

    // FIFO count after this cycle's read and receive
    logic [ 3:0] w_taken, w_left;
    logic [ 7:0] w_fifo [0:7];          // The FIFO after the read
    always_comb begin
        w_taken = !w_rd_dat ? 4'd0 : (i_byte_en == 4'hF) ? 4'd4 : 4'd1;
        w_left  = (r_count > w_taken) ? r_count - w_taken : 4'd0;
        for (int i = 0; i < 8; i++)
            w_fifo[i] = (i + int'(w_taken) < 8) ? r_fifo[3'(i + int'(w_taken))] : 8'h00;
    end

    // The interrupt's events
    wire         w_tx_idle = !r_tx_full && !r_busy;
    logic        r_txirq_q;
    wire         w_txirq   = r_ctrl[10] && (!r_tx_full || w_tx_idle);
    wire  [ 3:0] w_rxlevel = 4'd1 << r_ctrl[9:8];
    wire         w_rxirq   = r_ctrl[11] && w_push && (w_left + 4'd1 == w_rxlevel);
    wire         w_ackirq  = r_ctrl[12] && w_ack && !r_ack_q;

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            o_ack     <= 1'b0;
            o_rdat    <= 32'd0;
            r_mode    <= 16'd0;
            r_ctrl    <= 16'd0;
            r_baud    <= 16'd0;
            r_irq     <= 1'b0;
            r_tx      <= 8'd0;
            r_tx_full <= 1'b0;
            r_tx_go   <= 1'b0;
            r_count   <= 4'd0;
            r_ack_q   <= 1'b0;
            r_txirq_q <= 1'b0;
            r_timer   <= 21'd0;
            r_busy    <= 1'b0;
            r_bit     <= 3'd0;
            r_sck     <= 1'b1;
            r_cmd     <= 1'b1;
            r_out     <= 8'd0;
            r_in      <= 8'd0;
            for (int i = 0; i < 8; i++) r_fifo[i] <= 8'h00;
        end else begin
            o_ack     <= w_access;
            r_ack_q   <= w_ack;
            r_txirq_q <= w_txirq;

            if (w_commit && i_re) begin
                unique case (i_adr)
                    3'd0:    o_rdat <= {r_fifo[3], r_fifo[2], r_fifo[1], r_fifo[0]};
                    3'd1:    o_rdat <= {r_timer, 1'b0, r_irq, 1'b0, w_ack, 4'd0, w_tx_idle,
                                        r_count != 4'd0, !r_tx_full};
                    3'd2:    o_rdat <= {r_ctrl, r_mode};
                    3'd3:    o_rdat <= {r_baud, 16'd0};
                    default: o_rdat <= 32'd0;                       // SIO1: stub
                endcase
            end

            // The timer, and the shifter a half bit at a time
            r_timer <= (w_tick || w_start) ? w_reload : r_timer - 21'd1;
            if (w_start) begin
                r_busy    <= 1'b1;
                r_bit     <= 3'd0;
                r_sck     <= 1'b0;
                r_cmd     <= r_tx[0];
                r_out     <= {1'b0, r_tx[7:1]};
                r_tx_full <= 1'b0;
            end else if (r_busy && w_tick) begin
                if (!r_sck) begin                                   // Rising edge: take a bit
                    r_sck <= 1'b1;
                    r_in  <= {w_dat, r_in[7:1]};
                end else if (r_bit == 3'd7) begin
                    r_busy <= 1'b0;
                    r_cmd  <= 1'b1;
                end else begin                                      // Falling edge: next bit
                    r_sck <= 1'b0;
                    r_cmd <= r_out[0];
                    r_out <= {1'b0, r_out[7:1]};
                    r_bit <= r_bit + 3'd1;
                end
            end

            // The FIFO: a received byte fills every free entry, as the hardware does, so
            // an empty FIFO still reads the last byte, then zeros. A full one loses its
            // newest byte.
            if (w_rd_dat || w_push) begin
                for (int i = 0; i < 8; i++)
                    r_fifo[i] <= (w_push && (i >= int'(w_left) || i == 7)) ? r_in : w_fifo[i];
                r_count <= (w_push && w_left != 4'd8) ? w_left + 4'd1 : w_left;
            end

            if (w_wr_dat) begin
                r_tx      <= i_wdat[7:0];
                r_tx_full <= 1'b1;
                r_tx_go   <= r_ctrl[0];
            end
            if (w_push) r_ctrl[2] <= 1'b0;
            if (w_wr_mc) begin
                if (i_byte_en[0]) r_mode[ 7:0] <= i_wdat[ 7:0] & 8'h3F;
                if (i_byte_en[1]) r_mode[15:8] <= i_wdat[15:8] & 8'h01;
                if (i_byte_en[2]) r_ctrl[ 7:0] <= i_wdat[23:16] & CTRL_MASK[ 7:0];
                if (i_byte_en[3]) r_ctrl[15:8] <= i_wdat[31:24] & CTRL_MASK[15:8];
            end
            if (w_wr_bd) begin
                if (i_byte_en[2]) r_baud[ 7:0] <= i_wdat[23:16];
                if (i_byte_en[3]) r_baud[15:8] <= i_wdat[31:24];
                if (!r_busy) r_timer <= 21'd0;                      // Reloaded a clock later
            end

            if (w_irqack) r_irq <= 1'b0;
            if (w_ackirq || w_rxirq || (w_txirq && !r_txirq_q)) r_irq <= 1'b1;

            if (w_reset) begin
                r_mode    <= 16'd0;
                r_ctrl    <= 16'd0;
                r_baud    <= 16'd0;
                r_irq     <= 1'b0;
                r_tx_full <= 1'b0;
                r_tx_go   <= 1'b0;
                r_count   <= 4'd0;
                r_txirq_q <= 1'b0;
                r_timer   <= 21'd0;
                r_busy    <= 1'b0;
                r_sck     <= 1'b1;
                r_cmd     <= 1'b1;
                for (int i = 0; i < 8; i++) r_fifo[i] <= 8'h00;
            end
        end
    end

    assign o_ctl1_cmd   = r_cmd;
    assign o_ctl1_clk   = r_sck;
    assign o_ctl1_att_n = !(r_ctrl[1] && !r_ctrl[13]);
    assign o_ctl2_cmd   = r_cmd;
    assign o_ctl2_clk   = r_sck;
    assign o_ctl2_att_n = !(r_ctrl[1] && r_ctrl[13]);
    assign o_irq_pad    = r_irq;

    // SIO1: idle
    assign o_sio1_tx    = 1'b1;
    assign o_irq_sio1   = 1'b0;

endmodule : ps1_io
`default_nettype wire
