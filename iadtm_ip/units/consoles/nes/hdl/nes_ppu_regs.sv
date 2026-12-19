//---------------------------------------------------------------------------------------
// File Name: nes_ppu_regs.sv
// Module:      nes_ppu_regs
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   NES FPGA
// Description:
//      Basic CPU-visible PPU register bank skeleton for NES integration.
//      Implements register decode and latch behavior for CPU addresses
//      $2000-$2007 (mirrored externally by CPU map).
//
// PPU Memory Map
// --------------------------------------- $4000
//  Empty
// --------------------------------------- $3F20
//  Sprite Palette
// --------------------------------------- $3F10
//  Image Palette
// --------------------------------------- $3F00
//  Empty
// --------------------------------------- $3000
//  Attribute Table 3
// --------------------------------------- $2FC0
//  Name Table 3 (32x30 tiles)
// --------------------------------------- $2C00
//  Attribute Table 2
// --------------------------------------- $2BC0
//  Name Table 2 (32x30 tiles)
// --------------------------------------- $2800
//  Attribute Table 1
// --------------------------------------- $27C0
//  Name Table 1 (32x30 tiles)
// --------------------------------------- $2400
//  Attribute Table 0
// --------------------------------------- $23C0
//  Name Table 0 (32x30 tiles)
// --------------------------------------- $2000
//  Pattern Table 1 (256x2x8, may be VROM)
// --------------------------------------- $1000
//  Pattern Table 0 (256x2x8, may be VROM)
// --------------------------------------- $0000
//
// Architecture Note:
// This block models CPU-visible PPU registers ($2000-$2007) and key
// side-effects that software depends on, including:
//   - PPUSCROLL two-write latch behavior
//   - PPUADDR two-write latch behavior
//   - PPUSTATUS vblank/sprite status bits and vblank clear on read
//   - NMI generation policy from PPUCTRL[7] and status vblank bit
//
// It is intentionally a register-semantic model, not a full PPU datapath.
//---------------------------------------------------------------------------------------
`default_nettype none
module nes_ppu_regs
(   //-------------------------------------------------//--------------------------------
    // Global Signals                                  // Descriptions
    //-------------------------------------------------//--------------------------------
    input  wire        i_clk,                          // Clock
    input  wire        i_rst_n,                        // Reset (active low)
    //-------------------------------------------------//--------------------------------
    // CPU Interface Signals                           // Descriptions
    //-------------------------------------------------//--------------------------------
    input  wire        i_cpu_rd,                       // CPU read enable
    input  wire        i_cpu_wr,                       // CPU write enable
    input  wire  [2:0] i_cpu_reg_adr,                  // CPU register address
    input  wire  [7:0] i_cpu_wdat,                     // CPU write data
    input  wire  [7:0] i_cpu_open_bus,                 // CPU open-bus value for read-only/status low bits
    output logic [7:0] o_cpu_rdat,                     // CPU read data
    output logic       o_nmi_n,                        // NMI output (active low)
    //-------------------------------------------------//--------------------------------
    // PPU Interface Signals                           // Descriptions
    //-------------------------------------------------//--------------------------------
    input  wire        i_ppu_vblank,                   // PPU vblank signal
    input  wire        i_ppu_vbl_first_dot,            // vblank began in the first dot of a CPU cycle
    input  wire        i_ppu_vblend_first_dot,         // vblank ended in the first dot of a CPU cycle
    input  wire        i_ppu_sprite0_hit,               // PPU sprite 0 hit status
    input  wire        i_ppu_sprite_overflow,           // PPU sprite overflow status
    input  wire  [7:0] i_ppu_dat_in,                   // PPU data input
    input  wire  [7:0] i_ppu_dat_underlay,             // PPU data underlay
    output logic [7:0] o_ppu_ctrl,                     // PPU control register
    output logic [7:0] o_ppu_mask,                     // PPU mask register
    output logic [7:0] o_ppu_scroll_x,                 // PPU scroll X
    output logic [7:0] o_ppu_scroll_y,                 // PPU scroll Y
    output logic [7:0] o_ppu_adr_hi,                   // PPU address high byte
    output logic [7:0] o_ppu_adr_lo,                   // PPU address low byte
    output logic [7:0] o_ppu_dat_out,                  // PPU data output
    output logic       o_ppu_dat_wr,                   // PPU data write enable
    output logic       o_ppu_bus_a12,                  // v[12]: A12 on the PPU bus when not rendering
    input  wire  [4:0] i_ppu_scroll_ev,                // What the 2C02's dots did to v in this CPU cycle:
                                                       // [0] coarse X step, [1] Y step, [2] horizontal and
                                                       // [3] vertical bits copied from t; [4] rendering
    output logic [14:0] o_ppu_v,                       // v: yyy NN YYYYY XXXXX while rendering
    //-------------------------------------------------//--------------------------------
    // OAM (Object Attribute Memory) Interface Signals // Descriptions
    //-------------------------------------------------//--------------------------------
    output logic [7:0] o_oam_adr,                      // OAM address
    output logic [7:0] o_oam_dat,                      // OAM data
    output logic       o_oam_wr,                       // OAM write enable
    input  wire        i_dma_oam_wr,                   // $4014 DMA write into OAM, so $2004 reads see it
    input  wire  [7:0] i_dma_oam_adr,                  // $4014 DMA OAM address
    input  wire  [7:0] i_dma_oam_dat                   // $4014 DMA OAM data
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    logic        r_sts_vblank;              // Vblank status flag
    logic        r_adr_latch;               // Write toggle shared by $2005 and $2006 (w)
    logic [14:0] r_v;                       // PPU address register (v): the PPUDATA address, and
                                            // the scroll counter the 2C02 steps while rendering
    logic [14:0] r_t;                       // t: what $2000, $2005 and $2006 write
    wire  [13:0] r_ppu_adr = r_v[13:0];     // v as an address
    logic        r_ppu_inc_pending;         // Pending increment flag
    logic [ 7:0] r_ppu_dat_rd_buf;          // PPU data read buffer
    logic        r_prev_ppu_vblank;         // Previous vblank level for rising-edge detect
    logic        r_vbl_set_late;            // flag set at the last edge, in that cycle's last two dots
    logic        r_oam_inc_pending;         // A $2004 write steps OAMADDR next cycle
    wire  [7:0]  w_oam_adr_now;             // OAMADDR with that step applied
    logic [7:0]  r_oam_mem [0:255];         // Object attribute memory backing store for OAMDATA reads/writes
    wire  [7:0]  w_oam_rdat;                // OAM byte at the current OAM address
    wire  [14:0] w_v_next;                  // v after this cycle's dots and any PPUDATA step
    // PPU decay register (the PPU's own open bus, separate from the CPU's). Writing any PPU
    // register loads it; reads refresh the bits the PPU drives (see o_cpu_rdat). A bit not
    // refreshed decays to 0 after 64 ticks of 16,384 CPU cycles (about 585 ms at NTSC; a
    // 2C02 takes about 600 ms, ppu_open_bus needs under one second).
    logic [ 7:0] r_io_db;
    logic [13:0] r_decay_tick;
    logic [ 5:0] r_decay_age [0:7];
    logic [ 7:0] w_io_refresh;                // bits a register access drives this cycle
    logic [ 7:0] w_io_value;                  // and their values


    //-----------------------------------------------------------------------------------
    // Tasks and Functions
    //-----------------------------------------------------------------------------------
    // The 2C02's coarse X step: 32 tiles, then the other horizontal nametable.
    function automatic [14:0] f_v_inc_x;
        input [14:0] i_v;
        begin
            f_v_inc_x = i_v;
            f_v_inc_x[4:0] = i_v[4:0] + 5'd1;
            if (i_v[4:0] == 5'd31)
                f_v_inc_x[10] = !i_v[10];
        end
    endfunction

    // The 2C02's Y step: fine Y, then coarse Y, which wraps after row 29 into the other
    // vertical nametable and after row 31 (a scroll into the attributes) without it.
    function automatic [14:0] f_v_inc_y;
        input [14:0] i_v;
        begin
            f_v_inc_y = i_v;
            f_v_inc_y[14:12] = i_v[14:12] + 3'd1;
            if (i_v[14:12] == 3'd7) begin
                f_v_inc_y[9:5] = (i_v[9:5] == 5'd29) ? 5'd0 : (i_v[9:5] + 5'd1);
                if (i_v[9:5] == 5'd29)
                    f_v_inc_y[11] = !i_v[11];
            end
        end
    endfunction

    // v after one CPU cycle: the dots' own steps (i_ev), and a PPUDATA access's (i_access).
    // While rendering an access steps coarse X and Y together, whatever PPUCTRL bit 2 says,
    // and one that meets the dots' step of the same counter does not step it twice
    // (nesdev "PPU scrolling"). Otherwise it adds 1 or 32.
    function automatic [14:0] f_v_next;
        input [14:0] i_v;
        input [14:0] i_t;
        input [ 4:0] i_ev;
        input        i_access;
        input        i_inc32;
        reg   [14:0] v;
        begin
            v = i_v;
            if (i_access && !i_ev[4])
                v = v + (i_inc32 ? 15'd32 : 15'd1);
            if (i_ev[0] || (i_access && i_ev[4])) v = f_v_inc_x(v);
            if (i_ev[1] || (i_access && i_ev[4])) v = f_v_inc_y(v);
            if (i_ev[2]) {v[10], v[4:0]}    = {i_t[10], i_t[4:0]};
            if (i_ev[3]) {v[14:11], v[9:5]} = {i_t[14:11], i_t[9:5]};
            f_v_next = v;
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // v and what it drives. It changes only on CPU clock edges, so the cycle after a $2007
    // write, which carries its strobe, still has the address the write was made to.
    assign w_v_next      = f_v_next(r_v, r_t, i_ppu_scroll_ev, r_ppu_inc_pending, o_ppu_ctrl[2]);
    assign o_ppu_v       = r_v;
    assign o_ppu_adr_hi  = {2'b00, r_v[13:8]};
    assign o_ppu_adr_lo  = r_v[7:0];
    assign o_ppu_bus_a12 = r_v[12];
    // Compute the NMI signal based on PPU control and vblank status
    // NMI line: PPUCTRL[7] AND the vblank flag. The flag and PPUCTRL change on CPU
    // edges, but the 6502 samples NMI partway through each cycle (during phi2) and
    // the 2C02 changes the flag on an exact dot, so the line is corrected for where
    // in the CPU cycle each change falls (ppu_vbl_nmi 05-08):
    //   - a set in a cycle's first dot is seen in that same cycle (05), unless a
    //     $2000 write clears bit 7 in that cycle (08);
    //   - after a set in the previous cycle's last two dots, a $2002 read (06) or
    //     a $2000 write clearing bit 7 (08) in this cycle lands before the CPU
    //     samples the line, so the NMI is suppressed;
    //   - a $2000 write setting bit 7 while the flag is set raises NMI from the
    //     write point in this cycle, unless vblank ended in this cycle's first dot,
    //     before the write (07).
    wire w_sts_rd       = i_cpu_rd && (i_cpu_reg_adr == 3'd2);
    wire w_ctrl_wr      = i_cpu_wr && (i_cpu_reg_adr == 3'd0);
    wire w_vbl_rise_now = !r_prev_ppu_vblank &&  i_ppu_vblank;
    wire w_vbl_fall_now =  r_prev_ppu_vblank && !i_ppu_vblank;
    wire w_nmi_line =
        (o_ppu_ctrl[7] & r_sts_vblank & ~((w_sts_rd | (w_ctrl_wr & ~i_cpu_wdat[7])) & r_vbl_set_late)) |
        (o_ppu_ctrl[7] & w_vbl_rise_now & i_ppu_vbl_first_dot & ~w_sts_rd & ~(w_ctrl_wr & ~i_cpu_wdat[7])) |
        (w_ctrl_wr & i_cpu_wdat[7] & r_sts_vblank & ~(w_vbl_fall_now & i_ppu_vblend_first_dot));
    assign o_nmi_n = ~w_nmi_line;


    // OAMDATA is read in a continuous assignment: XST rejects a memory read inside
    // a combinational always block (Xst:902, the array in its sensitivity list).
    // Attribute bytes (each sprite's third) have no bits 2-4 in a 2C02's OAM: they read 0.
    // OAMADDR as software sees it: a $2004 write's step is held one cycle so the strobe
    // carries the written address, and a write or read in that cycle sees the step.
    assign w_oam_adr_now = r_oam_inc_pending ? (o_oam_adr + 8'd1) : o_oam_adr;
    assign w_oam_rdat = r_oam_mem[w_oam_adr_now] & ((w_oam_adr_now[1:0] == 2'd2) ? 8'hE3 : 8'hFF);

    always_comb begin
        // Read-data mux for CPU reads into mirrored $2000-$3FFF region.
        // Undriven bits come from the PPU decay register, not the CPU's open bus.
        o_cpu_rdat   = r_io_db;
        w_io_refresh = 8'h00;
        unique case (i_cpu_reg_adr)                     // CPU register address decoding
            3'd2: begin                                 // PPUSTATUS: bits 7-5 driven
                o_cpu_rdat   = {r_sts_vblank, i_ppu_sprite0_hit, i_ppu_sprite_overflow, r_io_db[4:0]};
                w_io_refresh = 8'hE0;
            end
            3'd4: begin                                 // OAMDATA: all bits driven
                o_cpu_rdat   = w_oam_rdat;
                w_io_refresh = 8'hFF;
            end
            3'd7: begin
                if ((r_ppu_adr >= 14'h3F00) && (r_ppu_adr <= 14'h3FFF)) begin
                    o_cpu_rdat   = {r_io_db[7:6], i_ppu_dat_in[5:0]};   // palette: bits 5-0 driven
                    w_io_refresh = 8'h3F;
                end else begin
                    o_cpu_rdat   = r_ppu_dat_rd_buf;
                    w_io_refresh = 8'hFF;
                end
            end
            default: begin                              // Write-only registers read the decay register
                o_cpu_rdat = r_io_db;
            end
        endcase
        w_io_value = o_cpu_rdat;
        if (i_cpu_wr) begin                             // a write loads every bit
            w_io_refresh = 8'hFF;
            w_io_value   = i_cpu_wdat;
        end else if (!i_cpu_rd)
            w_io_refresh = 8'h00;
    end


    //-----------------------------------------------------------------------------------    
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            // Reset all PPU and OAM registers to their default states on reset.
            o_ppu_ctrl    <= 8'h00;
            o_ppu_mask    <= 8'h00;
            o_ppu_scroll_x <= 8'h00;
            o_ppu_scroll_y <= 8'h00;
            o_ppu_dat_out <= 8'h00;
            o_ppu_dat_wr <= 1'b0;
            r_v           <= 15'h0000;
            r_t           <= 15'h0000;
            r_ppu_inc_pending <= 1'b0;
            r_ppu_dat_rd_buf <= 8'h00;
            r_prev_ppu_vblank <= 1'b0;
            // OAM (Object Attribute Memory) registers
            o_oam_adr    <= 8'h00;
            r_oam_inc_pending <= 1'b0;
            o_oam_dat    <= 8'h00;
            o_oam_wr      <= 1'b0;
            for (int i = 0; i < 256; i++) begin
                r_oam_mem[i] <= 8'h00;
            end
            r_sts_vblank <= 1'b0;
            r_adr_latch  <= 1'b0;
            r_vbl_set_late <= 1'b0;
            r_io_db      <= 8'h00;
            r_decay_tick <= 14'd0;
            for (int b = 0; b < 8; b++)
                r_decay_age[b] <= 6'd0;
        end else begin
            // PPUDATA write strobe is a one-cycle pulse when CPU writes $2007.
            o_ppu_dat_wr <= 1'b0;
            o_oam_wr      <= 1'b0;

            // Defer PPUDATA-driven address increment by one cycle so downstream
            // memory sees the current address during the write/read pulse cycle.
            if (r_oam_inc_pending) begin
                o_oam_adr         <= o_oam_adr + 8'd1;
                r_oam_inc_pending <= 1'b0;
            end

            r_v               <= w_v_next;          // a second $2006 write, below, overrides it
            r_ppu_inc_pending <= 1'b0;

            // Vblank flag (PPUSTATUS bit 7). A $2002 read returns the flag as it
            // stood at the start of the read cycle (o_cpu_rdat is combinational
            // and the CPU latches it at this edge), so updates here are seen by
            // the next read. The flag:
            //   - sets when vblank begins (scanline 241, dot 1). If that dot is the
            //     first of a $2002 read cycle, the read came one PPU clock before
            //     the set: it reads 0 and the flag stays clear for the whole frame
            //     (ppu_vbl_nmi/02-vbl_set_time row 04). A set later in the read
            //     cycle stands; the read still returns 0.
            //   - clears when vblank ends (pre-render line, dot 1);
            //   - clears at the end of a $2002 read cycle.
            r_prev_ppu_vblank <= i_ppu_vblank;
            r_vbl_set_late    <= !r_prev_ppu_vblank && i_ppu_vblank && !i_ppu_vbl_first_dot;

            if (!r_prev_ppu_vblank && i_ppu_vblank) begin
                if (!(w_sts_rd && i_ppu_vbl_first_dot))
                    r_sts_vblank <= 1'b1;
            end else if (r_prev_ppu_vblank && !i_ppu_vblank) begin
                r_sts_vblank <= 1'b0;
            end else if (w_sts_rd) begin
                r_sts_vblank <= 1'b0;
            end

            if (i_cpu_wr) begin
                unique case (i_cpu_reg_adr)
                    3'd0: begin                    // $2000 PPUCTRL
                        o_ppu_ctrl <= i_cpu_wdat;
                        r_t[11:10] <= i_cpu_wdat[1:0];        // nametable select
                    end
                    3'd1: o_ppu_mask <= i_cpu_wdat; // $2001 PPUMASK
                    3'd3: begin                    // $2003 OAMADDR
                        o_oam_adr         <= i_cpu_wdat;
                        r_oam_inc_pending <= 1'b0;
                    end
                    3'd4: begin                     // $2004 OAMDATA
                        r_oam_mem[w_oam_adr_now] <= i_cpu_wdat;
                        o_oam_adr  <= w_oam_adr_now;
                        o_oam_dat <= i_cpu_wdat;
                        o_oam_wr   <= 1'b1;     // OAMADDR steps after the strobe, so
                        r_oam_inc_pending <= 1'b1; // the PPU's OAM sees this address
                    end
                    3'd5: begin                    // $2005 PPUSCROLL
                        // First write targets X scroll, second write targets Y. $2005
                        // and $2006 share one write toggle (the 2C02's w), and a
                        // PPUSTATUS read resets it.
                        // They set t: coarse X (t[4:0]), then fine Y (t[14:12]) and coarse Y
                        // (t[9:5]). The dots copy them to v while rendering, and a later lone
                        // second $2006 write copies them too (ppu_read_buffer TEST_VADDR).
                        if (!r_adr_latch) begin
                            o_ppu_scroll_x <= i_cpu_wdat;
                            r_t[4:0]       <= i_cpu_wdat[7:3];
                        end else begin
                            o_ppu_scroll_y <= i_cpu_wdat;
                            r_t[14:12]     <= i_cpu_wdat[2:0];
                            r_t[9:5]       <= i_cpu_wdat[7:3];
                        end
                        r_adr_latch <= ~r_adr_latch;
                    end
                    3'd6: begin                    // $2006 PPUADDR
                        // First write is high byte, second write is low byte.
                        // This forms the effective PPU address consumed by PPUDATA.
                        // The 2C02 holds the first write in t and copies t to v (the
                        // address PPUDATA uses, and the address bus) only on the
                        // second write: a single write leaves the PPUDATA address
                        // alone (cpu_exec_space, cpu_dummy_writes_ppumem), and bus A12
                        // (the MMC3 IRQ clock) changes here, not on the first write.
                        if (!r_adr_latch) begin
                            r_t[14:8] <= {1'b0, i_cpu_wdat[5:0]};   // and clears t[14]
                        end else begin
                            r_t[7:0] <= i_cpu_wdat;
                            r_v      <= {r_t[14:8], i_cpu_wdat};
                        end
                        r_adr_latch <= ~r_adr_latch;
                    end
                    3'd7: begin                    // $2007 PPUDATA
                        // Data path handoff: register model emits value and pulse;
                        // downstream memory model performs the actual memory update.
                        o_ppu_dat_out <= i_cpu_wdat;
                        o_ppu_dat_wr  <= 1'b1;
                        r_ppu_inc_pending <= 1'b1;
                    end
                    default: begin
                    end
                endcase
            end

            if (w_sts_rd) begin
                r_adr_latch   <= 1'b0;
            end

            // $4014 DMA writes OAM directly (not through a $2004 write strobe here); keep this
            // copy, which serves $2004 reads, in step with the PPU's.
            if (i_dma_oam_wr)
                r_oam_mem[i_dma_oam_adr] <= i_dma_oam_dat;

            // Decay register: refresh the driven bits, age the rest.
            r_decay_tick <= r_decay_tick + 14'd1;
            for (int b = 0; b < 8; b++) begin
                if (w_io_refresh[b]) begin
                    r_io_db[b]     <= w_io_value[b];
                    r_decay_age[b] <= 6'd0;
                end else if (r_decay_tick == 14'h3FFF) begin
                    if (r_decay_age[b] == 6'd63) r_io_db[b] <= 1'b0;
                    else                         r_decay_age[b] <= r_decay_age[b] + 6'd1;
                end
            end

            if (i_cpu_rd && (i_cpu_reg_adr == 3'd4)) begin
                o_oam_dat <= r_oam_mem[w_oam_adr_now];
            end

            if (i_cpu_rd && (i_cpu_reg_adr == 3'd7)) begin
                // PPUDATA reads use delayed-buffer semantics for non-palette reads.
                if ((r_ppu_adr >= 14'h3F00) && (r_ppu_adr <= 14'h3FFF)) begin
                    r_ppu_dat_rd_buf <= i_ppu_dat_underlay;
                end else begin
                    r_ppu_dat_rd_buf <= i_ppu_dat_in;
                end

                // PPUDATA reads also advance VRAM address per PPUCTRL increment mode.
                r_ppu_inc_pending <= 1'b1;
            end

        end
    end


endmodule : nes_ppu_regs
`default_nettype wire
