//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sms_vdp_regs.sv
//  Module:      sms_vdp_regs
//  Description:
//      SMS VDP CPU-facing register shell (P1 bring-up).
//
//      Implements the two CPU-visible VDP ports as seen on the Z80 I/O bus:
//        - Data port    (I/O 0xBE): read/write one VRAM/CRAM byte at the current
//          auto-incrementing address (per the last command's mode). Any data-port
//          access re-arms the command sequencer to expect a fresh command byte 1.
//        - Control port (I/O 0xBF): write the two command bytes (byte 1 latched as
//          cmd_lo, byte 2 = mode/index/high-addr); read returns the status byte
//          (vblank + sprite overflow + sprite collision), cleared on read.
//
//      Register file: 11 VDP registers (r0-r10), written via two-byte sequence:
//        1st write to 0xBF: data byte latched as cmd_lo
//        2nd write to 0xBF: if bits[7:6]==2'b10 -> write cmd_lo into VDP reg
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
(//--------------------------------------------//----------------------------------------
    // Clocks and resets                       // Descriptions
    //-----------------------------------------//----------------------------------------
    input  wire        i_clk,                  // CPU clock (~3.58 MHz)
    input  wire        i_rst_n,                 // Active-low asynchronous reset
    //-----------------------------------------//---------------------------------------
    // CPU-side VDP port strobes               // Descriptions
    //-----------------------------------------//---------------------------------------
    input  wire        i_vdp_data_wr,          // Pulse: CPU write to data port (0xBE)
    input  wire        i_vdp_data_rd,          // Pulse: CPU read from data port (0xBE)
    input  wire        i_vdp_ctrl_wr,          // Pulse: CPU write to ctrl port (0xBF)
    input  wire        i_vdp_ctrl_rd,          // Pulse: CPU read from ctrl port (0xBF)
    input  wire [7:0]  i_vdp_wdata,            // Write data from CPU
    output wire  [7:0] o_vdp_data_rdata,       // Read data for data port (0xBE)
    output wire  [7:0] o_vdp_ctrl_rdata,       // Read data for ctrl port (0xBF) = status
    //-----------------------------------------//---------------------------------------
    // VRAM CPU access path                    // Descriptions
    //-----------------------------------------//---------------------------------------
    output wire  [13:0] o_vram_cpu_rd_addr,    // VRAM read address for CPU
    input  wire  [7:0]  i_vram_cpu_rdata,      // VRAM read data for CPU
    output logic        o_vram_wr,             // VRAM write enable
    output logic [13:0] o_vram_addr,           // VRAM write address
    output logic [7:0]  o_vram_wdata,          // VRAM write data
    output logic        o_cram_wr,             // CRAM write enable
    output logic [4:0]  o_cram_addr,           // CRAM write address
    output logic [7:0]  o_cram_wdata,          // CRAM write data
    //-----------------------------------------//----------------------------------------
    // VSYNC from VGA timing block             // Descriptions
    //-----------------------------------------//----------------------------------------
    input  wire        i_vsync_n,              // VGA vsync (active-low)
    input  wire        i_sprite_ovr,           // Sticky sprite overflow status from renderer
    input  wire        i_sprite_col,           // Sticky sprite collision status from renderer
    //-----------------------------------------//----------------------------------------
    // Interrupt output                        // Descriptions
    //-----------------------------------------//----------------------------------------
    output wire        o_vdp_int_n,            // VDP interrupt request (active-low)
    //-----------------------------------------//----------------------------------------
    // Exposed register file (to renderer)     // Descriptions
    //-----------------------------------------//----------------------------------------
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

    localparam logic [1:0] MODE_VRAM_RD = 2'b00;
    localparam logic [1:0] MODE_VRAM_WR = 2'b01;
    localparam logic [1:0] MODE_REG_WR  = 2'b10;
    localparam logic [1:0] MODE_CRAM_WR = 2'b11;

    // VDP command-register protocol (Sega Mk3 manual, VDP section)
    // ===========================================================
    // The Z80 sees the VDP through two I/O ports:
    //   $BE : DATA    -- read/write a VRAM or CRAM byte (address auto-incs)
    //   $BF : COMMAND on write; STATUS on read (a read also clears the
    //         pending VDP interrupt)
    //
    // Every command is two bytes written in succession to $BF. Bits [7:6] of
    // the second byte pick the operation, [5:0] supply the high address bits,
    // and the first byte (cmd_lo) supplies the low address byte:
    //
    //   [7:6]  Operation
    //   -----  --------------------------------
    //    00    Read  16 KB VRAM
    //    01    Write 16 KB VRAM
    //    10    Write VDP register (index = [3:0])
    //    11    Write Color RAM (CRAM)
    //
    // Command-byte formats (bit 7 .. bit 0):
    //
    //   Read  VRAM   byte1: A7 A6  A5  A4  A3  A2 A1 A0
    //                byte2:  0  0 A13 A12 A11 A10 A9 A8
    //   Write VRAM   byte1: A7 A6  A5  A4  A3  A2 A1 A0
    //                byte2:  0  1 A13 A12 A11 A10 A9 A8
    //   Write reg    byte1: d7 d6  d5  d4  d3  d2 d1 d0   (register data)
    //                byte2:  1  0   0   0  r3  r2 r1 r0   (register 0..10)
    //   Write CRAM   byte1:  0  0   0  A4  A3  A2 A1 A0
    //                byte2:  1  1   0   0   0   0  0  0
    //
    // A register write carries its data in byte1 (cmd_lo) - there is no
    // following $BE write. For VRAM/CRAM the data bytes then move through $BE
    // and the address auto-increments; switching read<->write needs a fresh
    // command pair. CRAM data byte at $BE is 0 0 b1 b0 g1 g0 r1 r0 (2-bit BGR).
    //
    // Bus timing: the VDP needs >=16 Z80 T-states (VBLANK) / 29 (active video)
    // between accesses, so back-to-back IN/OUT must be spaced (e.g. a NOP), and
    // a DI should bracket the command pair so an interrupt's $BF status read
    // cannot break the two-byte sequence.

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [7:0]  r_vdp_reg [0:NUM_REGS-1];    // VDP register file
    logic [13:0] r_vdp_addr;                   // VRAM/CRAM address register
    logic [1:0]  r_vdp_mode;                   // Access mode

    logic        r_cmd_first;                  // Waiting for second command byte
    logic [7:0]  r_cmd_lo;                     // Latched first command byte

    logic        r_status_vblank;              // Status: vblank flag
    logic        r_status_ovr;                 // Status: sprite overflow
    logic        r_status_col;                 // Status: sprite collision
    logic [7:0]  r_last_ctrl_status_read;      // Status byte latched by the last ctrl read (the CPU reads it)
    logic [7:0]  r_data_rd_byte;               // Data byte latched by the last data-port read (the CPU reads it)

    logic        r_int_pending;                // Interrupt pending
    logic        r_vsync_prev;                 // Previous vsync level
    logic        r_ctrl_wr_prev;               // Prior-cycle ctrl write level

    wire         w_vsync_rise;                 // VSYNC rising edge
    wire         w_ie;                         // Interrupt enable (reg1 bit5)
    wire         w_ctrl_wr_pulse;              // Ctrl write edge-qualified to one pulse per command byte

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Protocol overview
    // =================
    //
    // CPU-visible ports:
    //
    //   0xBE DATA PORT
    //     write: sends data to VRAM/CRAM based on current mode, then addr++
    //     read : returns VRAM byte only in MODE_VRAM_RD (latched), then addr++
    //
    //   0xBF CTRL PORT
    //     write #1: latch cmd_lo
    //     write #2: decode mode/address, optional register write
    //     read    : latch status for the CPU, clear sticky status/interrupt bits
    //
    // Command-sequence timing sketch:
    //
    //   ctrl_wr #1           ctrl_wr #2
    //      |                     |
    //      v                     v
    //   cmd_lo <= data      mode <= data[7:6]
    //   cmd_first=0         addr <= {data[5:0], cmd_lo}
    //                       if mode==REG_WR: reg[data[3:0]] <= cmd_lo
    //
    // Data-path selection:
    //
    //                   r_vdp_mode
    //                      |
    //          +-----------+------------+
    //          |                        |
    //   MODE_VRAM_RD             other modes
    //          |                        |
    //   r_data_rd_byte         r_data_rd_byte
    //   <= i_vram_cpu_rdata    <= 8'hFF       (on the data-port read pulse)
    // VSYNC rising edge: vblank active this cycle and inactive last cycle.
    assign w_vsync_rise = (~i_vsync_n) & ~r_vsync_prev;     // VSYNC rising edge detected this cycle
    assign w_ie         = r_vdp_reg[1][5];                  // Interrupt enable (reg1 bit5)
    assign w_ctrl_wr_pulse = i_vdp_ctrl_wr & ~r_ctrl_wr_prev;// Ctrl write edge-qualified to one pulse per command byte

    assign o_vdp_int_n      = ~(r_int_pending & w_ie);  // Active-low VDP interrupt output
    assign o_vdp_ctrl_rdata = r_last_ctrl_status_read;   // Status byte the read pulse latched
    assign o_vram_cpu_rd_addr = r_vdp_addr; // Read address for CPU access to VRAM

    // Status register bit map (returned on ctrl-port read):
    //
    //   bit7 : vblank seen since last status read
    //   bit6 : sprite overflow sticky flag
    //   bit5 : sprite collision sticky flag
    //   bit4:0 : zero in this bring-up shell

    // Port reads are atomic. sms_cpu_map raises i_vdp_ctrl_rd / i_vdp_data_rd one clock
    // after IORQ and RD go low, but the Z80 takes the byte only at the end of the
    // I/O cycle (T4), after the side effect has happened. So the read pulse latches
    // the byte being returned and does the side effect in the same clock: a status
    // read clears what it returned, a data read moves to the next address. The port
    // then shows the latched byte until the Z80 takes it. (Reading the live flags
    // gave the CPU an already-cleared status byte, so a vblank poll never ended, and
    // a VRAM read returned the byte after the one addressed.)
    // VRAM read data must be valid for r_vdp_addr in the clock of the read pulse;
    // the address is stable for the whole I/O cycle before it.
    assign o_vdp_data_rdata = r_data_rd_byte;

    // VDP Registers
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    //     |VScroll|HScroll| LEFT  |       |Sprite |       |       |       |
    // R0  |Inhibit|Inhibit| Col   |  IE1  |Shift  |   1   |   1   |   0   |
    //     |Bit    |Bit    | Blank |       |Bit    |       |  (M3) |       |
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    assign o_reg0  = r_vdp_reg[0];
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    //     |       |Screen |       |       |       |       |Sprite |Sprite |
    // R1  |   1   |Enable |  IE   |   0   |   0   |   0   | Size  |Mag Bit|
    //     |       |Bit    |       |  (M1) |  (M2) |       | 8/16  |       |
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    assign o_reg1  = r_vdp_reg[1];
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    //     |       |       |       |       | SCRN  | SCRN  | SCRN  |       |
    // R2  |   1   |   1   |   1   |   1   | BASE  | BASE  | BASE  |   1   | $FF(Screen Base at $3800)
    //     |       |       |       |       | 2     | 1     | 0     |       |
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    assign o_reg2  = r_vdp_reg[2];
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    //     |       |       |       |       |       |       |       |       |
    // R3  |   1   |   1   |   1   |   1   |   1   |   1   |   1   |   1   | $FF
    //     |       |       |       |       |       |       |       |       |
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    assign o_reg3  = r_vdp_reg[3];
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    //     |       |       |       |       |       |       |       |       |
    // R4  |   1   |   1   |   1   |   1   |   1   |   1   |   1   |   1   | $FF
    //     |       |       |       |       |       |       |       |       |
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    assign o_reg4  = r_vdp_reg[4];
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    //     |       |  SAT  |  SAT  |  SAT  |  SAT  |  SAT  |  SAT  |       | $FF (SAT at $3F00)
    // R5  |   1   |  BASE |  BASE |  BASE |  BASE |  BASE |  BASE |   1   | SAT=Sprite Attribute
    //     |       |5      |4      |3      |2      |1      |0      |       |     Table
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    assign o_reg5  = r_vdp_reg[5];
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    //     |       |       |       |       |       |  CGEN |       |       | $FB (CG at $0000)
    // R6  |   1   |   1   |   1   |   1   |   1   |  BANK |   1   |   1   | CGEN=Character
    //     |       |       |       |       |       |   0   |       |       |      Generator
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    assign o_reg6  = r_vdp_reg[6];
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    //     |       |       |       |       |       |       |       |       |
    // R7  |   1   |   1   |   1   |   1   |BORDER |BORDER |BORDER |BORDER |   Border Color
    //     |       |       |       |       |3      |2      |1      |0      |
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    assign o_reg7  = r_vdp_reg[7];
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    //     |       |       |       |       |       |       |       |       | $00 Horizontal
    // R8  |HSCROLL|HSCROLL|HSCROLL|HSCROLL|HSCROLL|HSCROLL|HSCROLL|HSCROLL|     Scroll
    //     |7      |6      |5      |4      |3      |2      |1      |0      |     <-----
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    assign o_reg8  = r_vdp_reg[8];
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    //     |       |       |       |       |       |       |       |       | $00 Vertical
    // R9  |VSCROLL|VSCROLL|VSCROLL|VSCROLL|VSCROLL|VSCROLL|VSCROLL|VSCROLL|     Scroll
    //     |7      |6      |5      |4      |3      |2      |1      |0      |
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    assign o_reg9  = r_vdp_reg[9];
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    //     |       |       |       |       |       |       |       |       | $FF Horizontal
    // R10 |  HLI  |  HLI  |  HLI  |  HLI  |  HLI  |  HLI  |  HLI  |  HLI  |     Line Interrupt
    //     |7      |6      |5      |4      |3      |2      |1      |0      | ($C1-$FF=Disable)
    //     +-------+-------+-------+-------+-------+-------+-------+-------+
    assign o_reg10 = r_vdp_reg[10];

    //-----------------------------------------------------------------------------------
    // Sequential logic - single always_ff owns all VDP register state
    //-----------------------------------------------------------------------------------
    // Single-process ownership model
    // ==============================
    // A single always_ff block owns all mutable VDP shell state. This keeps
    // write pulse generation, command decoding, and sticky status behavior
    // synchronized to one clock domain and avoids split ownership hazards.
    //
    // Internal state groups:
    //
    //   +----------------------+-------------------------------------------+
    //   | Group                | Signals                                   |
    //   +----------------------+-------------------------------------------+
    //   | register file        | r_vdp_reg[0..10]                          |
    //   | command/address      | r_cmd_first, r_cmd_lo, r_vdp_mode, addr   |
    //   | write pulse outputs  | o_vram_wr/addr/wdata, o_cram_wr/addr/wdat |
    //   | status/interrupt     | r_status_*, r_int_pending, r_vsync_prev   |
    //   +----------------------+-------------------------------------------+
    //
    // VSYNC/status/interrupt flow:
    //
    //   VSYNC rising edge --> set vblank status + set interrupt pending
    //            |
    //            v
    //      ctrl-port read --> return status, clear sticky flags + r_int_pending
    //                         (so reading status also deasserts o_vdp_int_n)
    always_ff @(posedge i_clk) begin : VDP_REGS_FF
        if (!i_rst_n) begin
            // VDP register power-on defaults (Sega Mk3 manual values):
            //   R0=$36 mode1    R1=$A0 mode2*   R2=$FF screen-map base
            //   R3=$FF (always) R4=$FF (always) R5=$FF sprite-attr base
            //   R6=$FB sprite-pattern base      R7=$00 border color
            //   R8=$00 h-scroll R9=$00 v-scroll R10=$FF H-line int (off)
            // *manual lists R1=$A0 (VBLANK interrupt enabled); this shell resets R1 to
            //  $80 (interrupts disabled) so nothing fires until software sets the IE bit.
            r_vdp_reg[0]  <= 8'h36;
            r_vdp_reg[1]  <= 8'h80;
            r_vdp_reg[2]  <= 8'hFF;
            r_vdp_reg[3]  <= 8'hFF;
            r_vdp_reg[4]  <= 8'hFF;
            r_vdp_reg[5]  <= 8'hFF;
            r_vdp_reg[6]  <= 8'hFB;
            r_vdp_reg[7]  <= 8'h00;
            r_vdp_reg[8]  <= 8'h00;
            r_vdp_reg[9]  <= 8'h00;
            r_vdp_reg[10] <= 8'hFF;
            // VRAM access state
            r_vdp_addr   <= 14'd0;
            r_vdp_mode   <= MODE_VRAM_RD;
            r_cmd_first  <= 1'b1;
            r_cmd_lo     <= 8'h00;
            // Write pulse outputs
            o_vram_wr    <= 1'b0;
            o_vram_addr  <= 14'd0;
            o_vram_wdata <= 8'h00;
            o_cram_wr    <= 1'b0;
            o_cram_addr  <= 5'd0;
            o_cram_wdata <= 8'h00;
            // Status and interrupt
            r_status_vblank <= 1'b0;
            r_status_ovr    <= 1'b0;
            r_status_col    <= 1'b0;
            r_last_ctrl_status_read <= 8'h00;
            r_data_rd_byte  <= 8'hFF;
            r_int_pending   <= 1'b0;
            r_vsync_prev    <= 1'b0;
            r_ctrl_wr_prev  <= 1'b0;
        end
        else begin
            // Default: clear single-cycle write pulses
            o_vram_wr <= 1'b0;
            o_cram_wr <= 1'b0;
            r_ctrl_wr_prev <= i_vdp_ctrl_wr;

            // Status + interrupt clear on ctrl port read: latch the byte the CPU will
            // take, and clear the flags it reports
            if (i_vdp_ctrl_rd) begin
                r_last_ctrl_status_read <= {r_status_vblank, r_status_ovr, r_status_col, 5'b0};
                r_status_vblank <= 1'b0;
                r_status_ovr    <= 1'b0;
                r_status_col    <= 1'b0;
                r_int_pending   <= 1'b0;
            end

            // VSYNC edge detection and vblank interrupt. After the clear above, so an
            // event in the same clock as a status read stays set for the next read.
            r_vsync_prev <= ~i_vsync_n;
            if (w_vsync_rise) begin
                r_status_vblank <= 1'b1;
                r_int_pending   <= 1'b1;
            end

            if (i_sprite_ovr)
                r_status_ovr <= 1'b1;
            if (i_sprite_col)
                r_status_col <= 1'b1;

            // A $BE access means the CPU has left the command phase, so re-arm the $BF
            // sequencer to treat its next write as command byte 1. Priority: a data-port
            // access in the same cycle takes precedence over a ctrl-port write.
            // Data port write
            if (i_vdp_data_wr) begin
                r_cmd_first <= 1'b1;    // any data port access resets cmd latch
                case (r_vdp_mode)
                    MODE_VRAM_WR: begin
                        o_vram_wr    <= 1'b1;
                        o_vram_addr  <= r_vdp_addr;
                        o_vram_wdata <= i_vdp_wdata;
                        r_vdp_addr   <= r_vdp_addr + 14'd1;
                    end
                    MODE_CRAM_WR: begin
                        o_cram_wr    <= 1'b1;
                        o_cram_addr  <= r_vdp_addr[4:0];
                        o_cram_wdata <= i_vdp_wdata;
                        r_vdp_addr   <= r_vdp_addr + 14'd1;
                    end
                    default: r_vdp_addr <= r_vdp_addr + 14'd1;
                endcase
            end
            // Data port read: latch the byte for the CPU, then auto-increment address
            else if (i_vdp_data_rd) begin
                r_cmd_first    <= 1'b1;
                r_data_rd_byte <= (r_vdp_mode == MODE_VRAM_RD) ? i_vram_cpu_rdata : 8'hFF;
                r_vdp_addr     <= r_vdp_addr + 14'd1;
            end
            // Ctrl port write: two-byte command protocol
            else if (w_ctrl_wr_pulse) begin
                if (r_cmd_first) begin
                    // Byte 1/2: latch low byte for addr or register payload.
                    r_cmd_lo    <= i_vdp_wdata;
                    r_cmd_first <= 1'b0;
                end
                else begin
                    // Byte 2/2: commit mode/address and optional register write.
                    r_vdp_mode  <= i_vdp_wdata[7:6];
                    r_vdp_addr  <= {i_vdp_wdata[5:0], r_cmd_lo};
                    r_cmd_first <= 1'b1;
                    // synthesis translate_off
                    if (i_vdp_wdata[7:6] == MODE_REG_WR)
                        $display("INFO: VDP reg write r%0d <= 0x%02h", i_vdp_wdata[3:0], r_cmd_lo);
                    else if (i_vdp_wdata[7:6] == MODE_VRAM_WR)
                        $display("INFO: VDP VRAM write addr=0x%04h", {i_vdp_wdata[5:0], r_cmd_lo});
                    else if (i_vdp_wdata[7:6] == MODE_CRAM_WR)
                        $display("INFO: VDP CRAM write addr=0x%02h", r_cmd_lo[4:0]);
                    // synthesis translate_on
                    if (i_vdp_wdata[7:6] == MODE_REG_WR) begin
                        // Register index is bits[3:0] of command byte #2.
                        if (i_vdp_wdata[3:0] < 4'(NUM_REGS))
                            r_vdp_reg[i_vdp_wdata[3:0]] <= r_cmd_lo;
                    end
                end
            end
        end
    end : VDP_REGS_FF

endmodule : sms_vdp_regs
`default_nettype wire
