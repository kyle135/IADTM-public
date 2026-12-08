//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sms_cpu_map.sv
//  Module:      sms_cpu_map
//  Description:
//      Sega Master System CPU-facing map for Z80 integration. Provides the memory
//      decode, 8 KB mirrored WRAM, the three-slot Sega paging mapper, and the
//      VDP/PSG/joypad I/O port decode with single-cycle strobe generation.
//
// CPU address-space map (SMS/Z80-facing)
// =======================================
//
//   0000-03FF : fixed ROM  -- always page 0 (keeps the reset/IRQ vectors mapped)
//   0400-3FFF : slot0 window -- remainder of the 16 KB page selected by $FFFD
//   4000-7FFF : slot1 window -- 16 KB page selected by $FFFE
//   8000-BFFF : slot2 window -- 16 KB page selected by $FFFF
//   C000-FFF7 : WRAM (mirrored by 13-bit address)
//   FFFC-FFFF : mapper control registers
//
//   The BIOS table and figures below reproduce the Sega Mk3 manual for reference
//   only. This module implements no BIOS/OS ROM and no port $3E memory control;
//   the real behavior is the address map above (first 1 KB fixed; slots banked).
//
//
//   BIOS Entry Points (v1.3)
// .---------.----------------------------------------------------.
// | Address | Routine                                            |
// :---------+----------------------------------------------------:
// | $0000   | Soft reset → Sega splash & checksum                |
// | $00A8   | PSG mute / init                                    |
// | $0150   | Card detect loop                                   |
// | $0200   | Hidden game “Snail Maze” (activate ↑+1+2 at logo)  |
// '---------'----------------------------------------------------'
//            
//      ┌───────────┐         ┌───────────┐
//      ├───────────┤         ├───────────┤ ◄── $FFFF sets bank ────┐
//      │ Duplicate │         │ Duplicate │                         │
//      │ 8K RAM    │         │ 8K RAM    │                         ▼
// E000 ├───────────┤         ├───────────┤              ┌───────────┐
//      ├───────────┤         ├───────────┤              │         07│
//      │           │         │           │             ┌┴──────────┐│
//      │ 8K RAM    │         │ 8K RAM    │             │         06││
//      │           │         │           │            ┌┴──────────┐││
// C000 ├───────────┤         └───────────┘            │         05│││
//      │           │                                 ┌┴──────────┐││┘
//      │           │                                 │         04│││
//      │           │                                ┌┴──────────┐││┘
//      │           │                                │         03│││
//      │           │                               ┌┴──────────┐││┘
//      │           │                               │         02│││
//      │           │                               │           ││┘
//      │           │                               │ six       ││
//      │           │                               │ 16K Byte  │┘
//      │           │                               │ Banks     │
//      │           │                               │           │
//      │           │                               └───────────┘
// 8000 ├───────────┤         ┌───────────┐         ┌───────────┐                                  
//      │           │         │           │         │           │
//      │           │         │           │         │           │
//      │           │         │           │         │           │
//      │           │         │           │         │           │
//      │           │         │           │         │           │
// 4000 ├───────────┤         │ 32K Byte  │         │ 32K Byte  │
//      │           │         │ CARD      │         │ FIXED     │
//      │           │         │           │         │           │
//      │           │         │           │         │           │
//      ├───────────┤         │           │         │           │
//      │           │         │           │         │           │
//      │ O.S.      │         │           │         │           │
//      │ ROM       │         │           │         │           │
//      │ 8K        │         │           │         │           │
//      │           │         │           │         │           │
// 0000 └───────────┘    0000 └───────────┘    0000 └───────────┘
//
//            
//      ┌───────────┐         ┌───────────┐         ┌───────────┐
//      │  PWR ON   │         │ CARD (32K)│         │ CARTRIDGE │
//      │           │         │           │         │ (128K)    │
//      └───────────┘         └───────────┘         └───────────┘
//      PORT $3E=$E0          PORT $3E=$C0          PORT $3E=$A8
//        Figure M-1            Figure M-2             1Megabit
//                                                    Figure M-3
//---------------------------------------------------------------------------------------
`default_nettype none
module sms_cpu_map
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int ROM_DEPTH = 524288,           // Cart ROM depth in bytes (default 512 KB)
    parameter int ROM_ADDR_BITS = 19            // Address width for the default 512 KB ROM
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_clk,                   // System clock
    input  wire        i_rst_n,                 // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // CPU memory and I/O bus                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [15:0] i_cpu_addr,             // CPU address bus
    input  wire [7:0]  i_cpu_wdata,            // CPU write data bus
    input  wire        i_cpu_mreq_n,           // Memory request (active-low)
    input  wire        i_cpu_iorq_n,           // I/O request (active-low)
    input  wire        i_cpu_rd_n,             // Read strobe (active-low)
    input  wire        i_cpu_wr_n,             // Write strobe (active-low)
    output logic [7:0] o_cpu_rdata,            // CPU read data bus
    //------------------------------------------//---------------------------------------
    // Joypad and VDP sideband                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [7:0]  i_joypad1_state,        // $DC port byte (P1 + P2 up/down), pre-packed by caller
    input  wire [7:0]  i_joypad2_state,        // $DD port byte (P2 rest + reset/TH), pre-packed by caller
    input  wire [7:0]  i_vdp_data_rdata,       // VDP data port read data
    input  wire [7:0]  i_vdp_ctrl_rdata,       // VDP control port read data
    input  wire        i_vdp_int_n,            // VDP interrupt (active-low)
    //------------------------------------------//---------------------------------------
    // VDP/PSG outgoing control                 // Descriptions
    //------------------------------------------//---------------------------------------
    output wire        o_vdp_data_wr,          // VDP data port write pulse
    output wire        o_vdp_data_rd,          // VDP data port read pulse
    output wire        o_vdp_ctrl_wr,          // VDP control port write pulse
    output wire        o_vdp_ctrl_rd,          // VDP control port read pulse
    output wire [7:0]  o_vdp_wdata,            // VDP write data
    output wire        o_psg_wr,               // PSG write pulse
    output wire [7:0]  o_psg_wdata,            // PSG write data
    output wire        o_cpu_int_n             // CPU interrupt output (active-low)
`ifdef SMS_EXTERNAL_ROM
    //------------------------------------------//---------------------------------------
    // Cartridge ROM on the board (SMS_EXTERNAL_ROM) // Descriptions
    //------------------------------------------//---------------------------------------
    ,output wire [18:0] o_ext_rom_adr,         // ROM byte address (after the Sega mapper)
    input  wire [7:0]   i_ext_rom_rdat         // ROM byte at o_ext_rom_adr
`endif
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int WRAM_DEPTH    = 8192;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
`ifndef SMS_EXTERNAL_ROM
    logic [ 7:0] r_cart_rom [0:ROM_DEPTH-1];    // Cartridge ROM image
`endif
    wire  [ 7:0] r_wram_rdata;                  // Registered WRAM read data
    // Mapper and I/O registers                 //---------------------------------------
    logic [ 7:0] r_mapper_ram_ctrl;             // Mapper RAM control register
    logic [ 7:0] r_mapper_slot0;                // Mapper slot 0 register
    logic [ 7:0] r_mapper_slot1;                // Mapper slot 1 register
    logic [ 7:0] r_mapper_slot2;                // Mapper slot 2 register
    // VDP control registers                    //---------------------------------------
    logic        r_vdp_data_wr;                 // VDP data port write pulse
    logic        r_vdp_data_rd;                 // VDP data port read pulse
    logic        r_vdp_ctrl_wr;                 // VDP control port write pulse
    logic        r_vdp_ctrl_rd;                 // VDP control port read pulse
    logic [ 7:0] r_vdp_wdata;                   // VDP write data
    // PSG control registers                    //---------------------------------------
    logic        r_psg_wr;                      // PSG write pulse
    logic [ 7:0] r_psg_wdata;                   // PSG write data
    // I/O read/write previous state registers  //---------------------------------------
    logic        r_io_wr_prev;                  // Previous state of I/O write pulse
    logic        r_io_rd_prev;                  // Previous state of I/O read pulse
    // ROM hex file path for simulation purposes//---------------------------------------
`ifndef SYNTHESIS
    reg [8191:0] r_rom_hex_path;                // Path to the ROM hex file for simulation purposes
`endif     
    integer     r_rom_idx;                      // Index for iterating through the ROM hex file during simulation
    // Memory control signals                   //---------------------------------------
    wire        w_mem_rd;                       // Memory read enable
    wire        w_mem_wr;                       // Memory write enable
    // I/O control signals                      //---------------------------------------
    wire        w_io_rd;                        // I/O read enable
    wire        w_io_wr;                        // I/O write enable
    wire [ 7:0] w_io_port;                      // I/O port number
    wire        w_io_wr_pulse;                  // I/O write pulse
    wire        w_io_rd_pulse;                  // I/O read pulse    
    // WRAM control signals                     //---------------------------------------
    wire        w_wram_sel;                     // WRAM select signal
    wire [12:0] w_wram_addr;                    // WRAM address

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Bus strobe decode
    // =================
    // Active-low Z80 bus strobes are converted into active-high local enables.
    //
    //    w_mem_rd = MREQ & RD
    //    w_mem_wr = MREQ & WR
    //    w_io_rd  = IORQ & RD
    //    w_io_wr  = IORQ & WR
    assign w_mem_rd = (~i_cpu_mreq_n) & (~i_cpu_rd_n); // Memory read enable
    assign w_mem_wr = (~i_cpu_mreq_n) & (~i_cpu_wr_n); // Memory write enable
    assign w_io_rd  = (~i_cpu_iorq_n) & (~i_cpu_rd_n); // I/O read enable
    assign w_io_wr  = (~i_cpu_iorq_n) & (~i_cpu_wr_n); // I/O write enable

    // Z80 I/O port number is carried in the low byte of the address.
    assign w_io_port   = i_cpu_addr[7:0]; // I/O port number
    // 8 KB WRAM at C000-DFFF, mirrored at E000-FFxx: addr[12:0] drops bit 13 so
    // E000 aliases C000. Select stops at FFF7 so the mapper regs FFFC-FFFF (and the
    // FFF8-FFFB gap, which falls through to slot2 ROM) are not shadowed by the mirror.
    assign w_wram_sel  = (i_cpu_addr >= 16'hC000) && (i_cpu_addr <= 16'hFFF7); // WRAM select
    assign w_wram_addr = i_cpu_addr[12:0]; // WRAM address

    // Edge-detect the I/O strobes: one clock-wide pulse per Z80 I/O cycle, so a
    // level-held IORQ writes the VDP/PSG once rather than on every cycle it is high.
    assign w_io_wr_pulse = w_io_wr & ~r_io_wr_prev; // I/O write pulse (one clock-wide)
    assign w_io_rd_pulse = w_io_rd & ~r_io_rd_prev; // I/O read pulse (one clock-wide)

    // I/O port decode summary
    // =======================
    //   $7F : PSG          -- write
    //   $BE : VDP data     -- read / write
    //   $BF : VDP control  -- read = status, write = command
    //   $DC : joypad 1     -- read
    //   $DD : joypad 2     -- read

    assign o_vdp_data_wr = r_vdp_data_wr;   // VDP data write enable
    assign o_vdp_data_rd = r_vdp_data_rd;   // VDP data read enable
    assign o_vdp_ctrl_wr = r_vdp_ctrl_wr;   // VDP control write enable
    assign o_vdp_ctrl_rd = r_vdp_ctrl_rd;   // VDP control read enable
    assign o_vdp_wdata   = r_vdp_wdata;     // VDP write data

    assign o_psg_wr    = r_psg_wr;          // PSG write enable
    assign o_psg_wdata = r_psg_wdata;       // PSG write data

    // Interrupts
    // ==========
    // The VDP VBLANK and H-Line interrupts are gated by the IE (R1 bit 5)
    // and IE1 (R0 bit 4) enable bits:
    //
    //   IE  IE1   Interrupt source
    //   --  ---   -----------------
    //    0   1    H-Line only
    //    1   1    H-Line and VBLANK
    //
    // Accepting an INT disables further interrupts (as if a DI executed), so
    // an interrupt handler must restore registers, execute EI, and return.
    // This module only forwards the VDP interrupt line to the CPU.
    assign o_cpu_int_n = i_vdp_int_n;


    // Mapper translation helper
    // =========================
    // Convert a 16-bit CPU address to a physical ROM byte index using SMS paging.
    //
    //              +-------------------------------+
    // CPU address  | window                        | physical mapping
    // ------------ +-------------------------------+-----------------------------
    // 0000-03FF    | fixed bootstrap window        | page 0, addr[9:0]
    // 0400-3FFF    | slot0                         | {slot0[4:0], addr[13:0]}
    // 4000-7FFF    | slot1                         | {slot1[4:0], addr[13:0]}
    // 8000-BFFF    | slot2                         | {slot2[4:0], addr[13:0]}
    //
    // Physical byte = (page << 14) | (addr & 0x3FFF): the slot register's low 5
    // bits are the 16 KB page number and addr[13:0] is the offset within the page.
    // The first 1 KB bypasses paging (always page 0) so the reset/IRQ vectors can
    // never be banked out. The page field is 5 bits, so at most 32 x 16 KB = 512 KB
    // of ROM is reachable regardless of ROM_DEPTH.
    // Out-of-range physical addresses return 8'hFF.
`ifdef SMS_EXTERNAL_ROM
    // SMS_EXTERNAL_ROM: the same mapping as f_cart_rom_byte, as a continuous
    // address out to the board's ROM; its byte comes back on i_ext_rom_rdat. The
    // board decides what lies past the cartridge's size (mirrors, for a loader that
    // repeats the image).
    assign o_ext_rom_adr = (i_cpu_addr < 16'h0400) ? {9'b0, i_cpu_addr[9:0]} :
                           (i_cpu_addr < 16'h4000) ? {r_mapper_slot0[4:0], i_cpu_addr[13:0]} :
                           (i_cpu_addr < 16'h8000) ? {r_mapper_slot1[4:0], i_cpu_addr[13:0]} :
                                                     {r_mapper_slot2[4:0], i_cpu_addr[13:0]};

    function automatic [7:0] f_cart_rom_byte;
        input [15:0] i_addr;
        f_cart_rom_byte = i_ext_rom_rdat;
    endfunction
`else
    function automatic [7:0] f_cart_rom_byte;
        input [15:0] i_addr;
        // Sega mapper: first 1 KB always from page 0; slots select 16 KB pages.
        reg [ROM_ADDR_BITS-1:0] phys;
        integer unsigned phys_u;
        begin
            if (i_addr < 16'h0400)      phys = {9'b0, i_addr[9:0]};         // 
            else if (i_addr < 16'h4000) phys = {r_mapper_slot0[4:0], i_addr[13:0]};
            else if (i_addr < 16'h8000) phys = {r_mapper_slot1[4:0], i_addr[13:0]};
            else                        phys = {r_mapper_slot2[4:0], i_addr[13:0]};
            phys_u = phys;
            f_cart_rom_byte = (phys_u < ROM_DEPTH) ? r_cart_rom[phys] : 8'hFF;
        end
    endfunction

`endif

`ifndef SMS_EXTERNAL_ROM
    initial begin : CART_ROM_INIT
`ifndef SYNTHESIS
        for (r_rom_idx = 0; r_rom_idx < ROM_DEPTH; r_rom_idx = r_rom_idx + 1) begin
            r_cart_rom[r_rom_idx] = 8'h00;
        end
`endif

        // Default staged bring-up stub: JP 0x0000.
        r_cart_rom[ROM_ADDR_BITS'(16'h0000)] = 8'hC3; // JP instruction opcode
        r_cart_rom[ROM_ADDR_BITS'(16'h0001)] = 8'h00; // JP target address low byte
        r_cart_rom[ROM_ADDR_BITS'(16'h0002)] = 8'h00; // JP target address high byte

`ifndef SYNTHESIS
        if ($value$plusargs("rom_hex=%s", r_rom_hex_path)) begin
            $display("INFO: sms_cpu_map loading ROM image from %0s", r_rom_hex_path);
            $readmemh(r_rom_hex_path, r_cart_rom);
        end
`endif
    end : CART_ROM_INIT
`endif

    // CPU read mux behavior
    // =====================
    // Priority order:
    //   1) memory read path (WRAM, mapper regs, cart ROM)
    //   2) I/O read path (VDP, joypads)
    //   3) default open-bus style value 8'hFF
    //
    // Mapper registers are memory-mapped at FFFC-FFFF and readable here.
    always @(w_mem_rd or w_wram_sel or r_wram_rdata or i_cpu_addr or
             r_mapper_ram_ctrl or r_mapper_slot0 or r_mapper_slot1 or
             r_mapper_slot2 or w_io_rd or w_io_port or i_vdp_data_rdata or
             i_vdp_ctrl_rdata or i_joypad1_state or i_joypad2_state) begin : CPU_READ_MUX
        o_cpu_rdata = 8'hFF;

        if (w_mem_rd) begin
            if (w_wram_sel) begin
                o_cpu_rdata = r_wram_rdata;
            end
            else begin
                unique case (i_cpu_addr)                    
                    16'hFFFC: o_cpu_rdata = r_mapper_ram_ctrl;
                    16'hFFFD: o_cpu_rdata = r_mapper_slot0;
                    16'hFFFE: o_cpu_rdata = r_mapper_slot1;
                    16'hFFFF: o_cpu_rdata = r_mapper_slot2;
                    default:  o_cpu_rdata = f_cart_rom_byte(i_cpu_addr);
                endcase
            end
        end
        else if (w_io_rd) begin
            unique case (w_io_port)
                //      +-------┬-------┬-------┬-------┬-------┬-------┬-------┬-------┐
                //      │       │       │       │       │       │       │       |       │
                // $BE  │   -   │   -   │   -   │   -   │   -   │   -   │   -   |   -   │ Read: VDP Data
                //      │       │       │       │       │       │       │       |       │
                //      └-------┴-------┴-------┴-------┴-------┴-------┴-------┴-------┘
                8'hBE:   o_cpu_rdata = i_vdp_data_rdata;

                //      +-------┬-------┬-------┬-------┬-------┬-------┬-------┬-------┐
                //      │INTER- │SPRITE │SPRITE │       │       │       │       │       │
                // $BF  │RUPT   │OVER-  │COLLIS-│   X   │   X   │   X   │   X   │   X   │  Read:  VDP Status
                //      │SOURCE │FLOW   │ION    │       │       │       │       │       │
                //      └-------┴-------┴-------┴-------┴-------┴-------+-------+-------┘
                //          |       |       |
                //          |       |       └______ 1: Two sprites touched.        -┐
                //          |       └______________ 1: Too many sprites on a line.  |_____ Latched at HBlank time,
                //          └______________________ 0: Line interrupt.              |      cleared by reading $BF.
                //                                      1: Vertical interrupt.     -+                            
                8'hBF:   o_cpu_rdata = i_vdp_ctrl_rdata;
                //      +-------┬-------┬-------┬-------┬-------┬-------┬-------┬-------┐
                //      |       |       |       |       |       |       |       |       |
                // $DC  | P2 DN | P2 UP | P1 S2 | P1 S1 | P1 RT | P1 LF | P1 DN | P1 UP | -┐
                //      |       |       |       | (TRG) |       |       |       |       |  |
                //      +-------+-------+-------+-------+-------+-------+-------+-------+  |
                //                                                                             +--- Read: Joystick Ports
                //      +-------+-------+-------+-------+-------+-------+-------+-------┐  |
                //      | P2 TH | P1 TH |       | _____ |       |       |       |       |  |
                // $DD  |(L.Gun |(L.Gun |   X   | RESET | P2 S2 | P2 S1 | P2 RT | P2 LF | -+
                //      | Synch)| Synch)|       |       |       | (TRG) |       |       |
                //      +-------+-------+-------+-------+-------+-------+-------+-------+
                8'hDC:   o_cpu_rdata = i_joypad1_state;
                8'hDD:   o_cpu_rdata = i_joypad2_state;
                default: o_cpu_rdata = 8'hFF;
            endcase
        end
    end : CPU_READ_MUX

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Write path + registered WRAM read
    // =================================
    //
    // This block performs five jobs each cycle:
    //   1) register WRAM read data (r_wram_rdata) for inference-friendly BRAM timing
    //   2) handle WRAM writes in C000-FFF7
    //   3) handle mapper register writes at FFFC-FFFF
    //   4) edge-detect the I/O strobes (r_io_wr_prev / r_io_rd_prev)
    //   5) emit the one-cycle VDP data/ctrl + PSG read/write pulses and latch write data
    //
    // Mapper registers (reset values match the system-ROM power-on defaults):
    //   FFFC: RAM/control flags  (= 0)
    //   FFFD: slot0 bank select  (= 0)
    //   FFFE: slot1 bank select  (= 1)
    //   FFFF: slot2 bank select  (= 2)
    // FFFC bit 7 is the ROM-board write-protect bit, development board only
    // (0 = read/write, 1 = read-only).
    always_ff @(posedge i_clk, negedge i_rst_n) begin : CPU_WRITE_PATH
        if (!i_rst_n) begin
            r_mapper_ram_ctrl <= 8'h00;
            r_mapper_slot0    <= 8'h00;
            r_mapper_slot1    <= 8'h01;
            r_mapper_slot2    <= 8'h02;
            r_vdp_data_wr     <= 1'b0;
            r_vdp_data_rd     <= 1'b0;
            r_vdp_ctrl_wr     <= 1'b0;
            r_vdp_ctrl_rd     <= 1'b0;
            r_vdp_wdata       <= 8'h00;
            r_psg_wr          <= 1'b0;
            r_psg_wdata       <= 8'h00;
            r_io_wr_prev      <= 1'b0;
            r_io_rd_prev      <= 1'b0;
        end
        else begin
            r_vdp_data_wr <= 1'b0;
            r_vdp_data_rd <= 1'b0;
            r_vdp_ctrl_wr <= 1'b0;
            r_vdp_ctrl_rd <= 1'b0;
            r_psg_wr      <= 1'b0;

            r_io_wr_prev  <= w_io_wr;
            r_io_rd_prev  <= w_io_rd;

            if (w_io_rd_pulse) begin
                unique case (w_io_port)
                    8'hBE: r_vdp_data_rd <= 1'b1;
                    8'hBF: r_vdp_ctrl_rd <= 1'b1;
                    default: begin
                    end
                endcase
            end

            if (w_io_wr_pulse) begin
                unique case (w_io_port)
                    8'hBE: begin
                        r_vdp_data_wr <= 1'b1;
                        r_vdp_wdata   <= i_cpu_wdata;
                    end
                    8'hBF: begin
                        r_vdp_ctrl_wr <= 1'b1;
                        r_vdp_wdata   <= i_cpu_wdata;
                    end
                    8'h7F: begin
                        r_psg_wr    <= 1'b1;
                        r_psg_wdata <= i_cpu_wdata;
                    end
                    default: begin
                    end
                endcase
            end

            if (w_mem_wr) begin
                unique case (i_cpu_addr)
                    // *  $FFFC - Frame 2 RAM Control Register                    
                    //  msb  7           4   3   2   1   0  lsb
                    //     +---+---+---+---+---+---+---+---+
                    //     |   | 0 | 0 |   |   |   |   |   |
                    //     +---+---+---+---+---+---+---+---+
                    //       |           |   |   | \___ ___/
                    //       |           |   |   |     +---- Bank Number Shift
                    //       |           |   |   +---------- Ext RAM Bank Number
                    //       |           |   +-------------- ROM/RAM SW. 0=ROM, 1=RAM
                    //       |           +------------------ RAM Write Protect Sw.?
                    //       +------------------------------ Dev Brd Write Protect Sw.?                    
                    16'hFFFC: r_mapper_ram_ctrl <= i_cpu_wdata;
                    // *  $FFFD - Frame 0 Control Register
                    //  msb                               lsb
                    //    +---+---+---+---+---+---+---+---+
                    //    | 0 | 0 | 0 |   |   |   |   |   |
                    //    +---+---+---+---+---+---+---+---+
                    //                |___________________|
                    //                          |
                    //               ROM Page Number for Frame 0   
                    16'hFFFD: r_mapper_slot0    <= i_cpu_wdata;
                    // *  $FFFE - Frame 1 Control Register
                    // msb                         lsb
                    //   +---+---+---+---+---+---+---+---+
                    //   | 0 | 0 | 0 |   |   |   |   |   |
                    //   +---+---+---+---+---+---+---+---+
                    //               |___________________|
                    //                        |
                    //            ROM Page Number for Frame 1                      
                    16'hFFFE: r_mapper_slot1    <= i_cpu_wdata;
                    // *  $FFFF - Frame 2 Control Register
                    // msb                         lsb
                    //   +---+---+---+---+---+---+---+---+
                    //   | 0 | 0 | 0 |   |   |   |   |   |
                    //   +---+---+---+---+---+---+---+---+
                    //               |___________________|
                    //                        |
                    //            ROM Page Number for Frame 2                      
                    16'hFFFF: r_mapper_slot2    <= i_cpu_wdata;
                    default: begin
                    end
                endcase
            end
        end
    end : CPU_WRITE_PATH

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    sms_wram u_wram
    (   //
        .i_clk(i_clk),
        .i_addr(w_wram_addr),
        .i_write(w_mem_wr && w_wram_sel),
        .i_wdata(i_cpu_wdata),
        .o_rdata(r_wram_rdata)
    );

endmodule : sms_cpu_map
`default_nettype wire

// (2)   Memory Control Registers


 

 




// NOTE:  When power is applied, the following data is set
//        by the system ROM program:

//            $FFFF = 2
//            $FFFE = 1
//            $FFFD = 0
//            $FFFC = 0

//        Bit 7 of $FFFC is write protect bit for ROM Board
//        (Just for development board only)
           
//            0 = R/W
//            1 = Read Only