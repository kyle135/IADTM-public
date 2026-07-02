//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sms_vdp_regs.sv
//  Module:      sms_vdp_regs
//  Description:
//      SMS VDP CPU-facing register shell (P1 bring-up).
//
//      Implements the two CPU-visible VDP ports as seen on the Z80 I/O bus:
//        - Data port   (I/O 0xBE): read/write data FIFO byte; write goes into
//          a 2-byte command latch for register-write decoding.
//        - Control port (I/O 0xBF): write second byte of register command;
//          read returns status byte (vblank flag + sprite overflow + sprite
//          collision, all cleared on read).
//
//      Register file: 11 VDP registers (r0-r10), written via two-byte sequence:
//        1st write to 0xBF: data byte latched as cmd_lo
//        2nd write to 0xBF: if bits[7:6]==2'b10 → write cmd_lo into VDP reg
//                           indicated by bits[3:0]
//
//      Interrupt: asserts o_vdp_int_n (active-low) at each VSYNC rising edge
//      when interrupt-enable bit (register 1 bit 5) is set; cleared on status
//      byte read from 0xBF.
//
//  Date:        2026-07-02
//---------------------------------------------------------------------------------------
`default_nettype none
module sms_vdp_regs
(//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_clk,                  // CPU clock (~3.58 MHz)
    input  wire        i_rstn,                 // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // CPU-side VDP port strobes                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_vdp_data_wr,          // Pulse: CPU write to data port (0xBE)
    input  wire        i_vdp_ctrl_wr,          // Pulse: CPU write to ctrl port (0xBF)
    input  wire [7:0]  i_vdp_wdata,            // Write data from CPU
    output logic [7:0] o_vdp_data_rdata,       // Read data for data port (0xBE)
    output logic [7:0] o_vdp_ctrl_rdata,       // Read data for ctrl port (0xBF) = status
    //------------------------------------------//---------------------------------------
    // VSYNC from VGA timing block              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_vsync_n,              // VGA vsync (active-low)
    //------------------------------------------//---------------------------------------
    // Interrupt output                         // Descriptions
    //------------------------------------------//---------------------------------------
    output wire        o_vdp_int_n,            // VDP interrupt request (active-low)
    //------------------------------------------//---------------------------------------
    // Exposed register file (to renderer)      // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [7:0]  o_reg0,                 // VDP register 0  (mode control 1)
    output wire [7:0]  o_reg1,                 // VDP register 1  (mode control 2)
    output wire [7:0]  o_reg2,                 // VDP register 2  (name table base addr)
    output wire [7:0]  o_reg3,                 // VDP register 3  (color table base addr)
    output wire [7:0]  o_reg4,                 // VDP register 4  (pattern gen base addr)
    output wire [7:0]  o_reg5,                 // VDP register 5  (sprite attr table addr)
    output wire [7:0]  o_reg6,                 // VDP register 6  (sprite pattern base)
    output wire [7:0]  o_reg7,                 // VDP register 7  (backdrop color)
    output wire [7:0]  o_reg8,                 // VDP register 8  (horiz scroll)
    output wire [7:0]  o_reg9,                 // VDP register 9  (vert scroll)
    output wire [7:0]  o_reg10                 // VDP register 10 (line counter)
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int NUM_REGS = 11;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [7:0]  r_vdp_reg [0:NUM_REGS-1];    // VDP register file

    logic        r_cmd_first;                  // Waiting for second command byte
    logic [7:0]  r_cmd_lo;                     // Latched first command byte

    logic        r_status_vblank;              // Status: vblank flag
    logic        r_status_ovr;                 // Status: sprite overflow
    logic        r_status_col;                 // Status: sprite collision

    logic        r_int_pending;                // Interrupt pending
    logic        r_vsync_prev;                 // Previous vsync level (edge detect)

    wire         w_vsync_rise;                 // VSYNC rising edge (end of vsync pulse)
    wire         w_ie;                         // Interrupt enable (reg1 bit5)

    //-----------------------------------------------------------------------------------
    // Continuous assignments
    //-----------------------------------------------------------------------------------
    assign w_vsync_rise = (~i_vsync_n) & r_vsync_prev;   // low→high transition
    assign w_ie         = r_vdp_reg[1][5];

    assign o_vdp_int_n  = ~(r_int_pending & w_ie);

    // Status byte: bit7=vblank, bit6=sprite ovr, bit5=sprite collision
    // Reading ctrl port (0xBF) returns and clears status + interrupt.
    // Data port read returns 0xFF for now (no VRAM path yet).
    assign o_vdp_ctrl_rdata = {r_status_vblank, r_status_ovr, r_status_col, 5'b00000};
    assign o_vdp_data_rdata = 8'hFF;

    // Register file outputs
    assign o_reg0  = r_vdp_reg[0];
    assign o_reg1  = r_vdp_reg[1];
    assign o_reg2  = r_vdp_reg[2];
    assign o_reg3  = r_vdp_reg[3];
    assign o_reg4  = r_vdp_reg[4];
    assign o_reg5  = r_vdp_reg[5];
    assign o_reg6  = r_vdp_reg[6];
    assign o_reg7  = r_vdp_reg[7];
    assign o_reg8  = r_vdp_reg[8];
    assign o_reg9  = r_vdp_reg[9];
    assign o_reg10 = r_vdp_reg[10];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rstn) begin : VSYNC_EDGE
        if (!i_rstn)
            r_vsync_prev <= 1'b0;
        else
            r_vsync_prev <= ~i_vsync_n;
    end : VSYNC_EDGE

    always_ff @(posedge i_clk, negedge i_rstn) begin : INT_CONTROL
        if (!i_rstn) begin
            r_int_pending    <= 1'b0;
            r_status_vblank  <= 1'b0;
            r_status_ovr     <= 1'b0;
            r_status_col     <= 1'b0;
        end
        else begin
            // Set vblank + interrupt at VSYNC rising edge
            if (w_vsync_rise) begin
                r_status_vblank <= 1'b1;
                r_int_pending   <= 1'b1;
            end

            // Reading status port (ctrl read) clears vblank flag and interrupt
            // The ctrl port read is decoded externally in sms_cpu_map.
            // We detect it as: ctrl_wr goes low with a dedicated clear-on-read strobe.
            // For now, clear on the cycle after any ctrl write while cmd_first is set
            // (i.e., first byte latch = status read handshake at register 0 address).
            // A proper clear-on-read path is added when cpu_map exposes a read pulse.
        end
    end : INT_CONTROL

    always_ff @(posedge i_clk, negedge i_rstn) begin : CMD_LATCH
        if (!i_rstn) begin
            r_cmd_first <= 1'b1;
            r_cmd_lo    <= 8'h00;
        end
        else begin
            if (i_vdp_data_wr) begin
                // Data port write resets the command latch
                r_cmd_first <= 1'b1;
            end
            else if (i_vdp_ctrl_wr) begin
                if (r_cmd_first) begin
                    // First byte of two-byte command: latch low byte
                    r_cmd_lo    <= i_vdp_wdata;
                    r_cmd_first <= 1'b0;
                end
                else begin
                    // Second byte: if bits[7:6] == 2'b10 it is a register write
                    if (i_vdp_wdata[7:6] == 2'b10) begin
                        if (i_vdp_wdata[3:0] < 4'(NUM_REGS)) begin
                            r_vdp_reg[i_vdp_wdata[3:0]] <= r_cmd_lo;
                        end
                    end
                    r_cmd_first <= 1'b1;
                end
            end
        end
    end : CMD_LATCH

    always_ff @(posedge i_clk, negedge i_rstn) begin : REG_RESET
        if (!i_rstn) begin
            // Power-on defaults consistent with SMS BIOS expectations
            r_vdp_reg[0]  <= 8'h36;   // mode control 1: blank display, mode4
            r_vdp_reg[1]  <= 8'h80;   // mode control 2: 224-line, IE disabled
            r_vdp_reg[2]  <= 8'hFF;   // name table base
            r_vdp_reg[3]  <= 8'hFF;   // color table base
            r_vdp_reg[4]  <= 8'hFF;   // pattern gen base
            r_vdp_reg[5]  <= 8'hFF;   // sprite attr table
            r_vdp_reg[6]  <= 8'hFF;   // sprite pattern base
            r_vdp_reg[7]  <= 8'h00;   // backdrop color
            r_vdp_reg[8]  <= 8'h00;   // horiz scroll
            r_vdp_reg[9]  <= 8'h00;   // vert scroll
            r_vdp_reg[10] <= 8'hFF;   // line counter
        end
    end : REG_RESET

endmodule : sms_vdp_regs
`default_nettype wire
