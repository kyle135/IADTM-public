//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_vdp.sv
//  Module:      md_vdp
//  Description:
//      Mega Drive VDP (315-5313), Gate 4: the 68000 ports, the 24 registers, the
//      write FIFO and read prefetch, VRAM, CRAM and VSRAM, the raster timing with its
//      access slots, the H-interrupt counter, the V-interrupt (to md_irq and the Z80)
//      and the HV counter. Mode 5 only. Rendering (Gates 5 and 6) and DMA (Gate 7)
//      come later; a command with CD5 set runs as a plain port access.
//
//      Ports (A4-A1 within $C00000-$C0001F):
//        $00-$03  data       word or byte; a byte write is taken on both halves
//        $04-$07  control    write: command words; read: status
//        $08-$0F  HV counter read: {V, H}; writes ignored
//        $10-$17  PSG        a write with /LDS goes to o_psg_wr (the SN76489, Gate 8)
//        $18-$1F  unused     reads $FFFF, writes ignored
//
//      Command protocol (as Genesis Plus GX models it): with no first word pending, a
//      control write loads CD1-CD0 = D15-D14 and A13-A0 = D13-D0; if D15-D14 = 10 it
//      also writes register D12-D8 (0-23) with D7-D0, else it leaves a first word
//      pending. The second word loads A16-A14 = D2-D0 and CD5-CD2 = D7-D4. A data-port
//      access or a status read clears the pending flag. Codes (CD3-CD0): 0001 VRAM
//      write, 0011 CRAM write, 0101 VSRAM write, 0000 VRAM read, 1000 CRAM read, 0100
//      VSRAM read, 1100 VRAM 8-bit read. The address steps by register 15 after each
//      data access.
//
//      Writes go into a 4-entry FIFO with their code and address; the 68000 waits
//      (o_ready low) while the FIFO is full. Entries drain in external access slots:
//      a VRAM word takes two slots (the VRAM port is byte-wide), a CRAM or VSRAM word
//      one. Setting a read address, and every data-port read, schedules a prefetch,
//      done in the first external slot once the FIFO is empty; a data-port read waits
//      for it (and asks for one if none is pending, as out of reset). Memory formats: a VRAM write at an odd address writes the word at the
//      even address with its bytes swapped; a VRAM read ignores A0; CRAM keeps 9 bits
//      a colour (D11-D9, D7-D5, D3-D1) and reads them back in place with the other
//      bits 0; VSRAM keeps 11 bits for each of 40 entries, and a write beyond entry 39
//      is dropped (a read there gives 0); the 8-bit read gives the VRAM byte at A0 ^ 1
//      in D7-D0 with D15-D8 0.
//
//      Status: {001101, FIFO empty, FIFO full, F (V-interrupt pending, from md_irq),
//      sprite overflow, collision, odd frame, V-blank, H-blank, DMA, PAL}. Sprite
//      overflow, collision and DMA read 0 until Gates 6 and 7. V-blank also reads 1
//      while the display is disabled (register 1 bit 6).
//
//      Raster (NTSC, V28): the pixel clock is MCLK/10 in H32 and MCLK/8 in H40, with
//      30 pixels at MCLK/10 during horizontal sync, so every line is 3,420 MCLK. The
//      9-bit H counter runs $000-$127 then $1D2-$1FF (H32, 342 pixels) or $000-$16C
//      then $1C9-$1FF (H40, 420 pixels); the HV counter shows H8-H1. The V counter runs
//      $000-$0EA then $1E5-$1FF (262 lines) and steps when H reaches $10A (H32) or $14A
//      (H40). Active display is lines 0-223, pixels $000-$0FF or $000-$13F. A change of
//      H32/H40 takes effect when H wraps to $000.
//
//        H-blank flag   set at H = $126 (H32) / $166 (H40), cleared at $00A / $00C
//        V-blank flag   set when V steps to $0E0, cleared when it steps to $1FF
//        V-interrupt    at V = $0E0, H = $002: o_vint, and the Z80's /INT for one line
//        H-interrupt    when V steps off a line 0-224, the counter (register 10) is
//                       decremented, or on 0 raises o_hint and reloads; off any other
//                       line it reloads
//        HSYNC          H = $1D9-$1F2 (H32, 26 pixels) / $1CA-$1E9 (H40, 32 pixels)
//        VSYNC          V = $1E5-$1E7
//
//      Interlace (register 12 LSM1-LSM0 = 01 or 11) toggles the odd-frame flag at every
//      frame and changes the V counter's form: mode 1 shows {V7-V1, V8}, mode 2
//      {V6-V0, odd}. Each field stays 262 lines. The HV latch: with register 0 bit 1
//      set, the HV counter port shows the value latched at the last i_hl pulse (the
//      I/O chip's HL, md_io's TH interrupt) or at the write that set the bit.
//
//      Access slots: one every two pixels, at even H (171 a line in H32, 210 in H40).
//      On an active line (display enabled, V < $0E0) a slot is external at H = 16g + 2
//      for each 2-cell group g of the display width with g mod 4 != 3, and at
//      H = $104/$10C/$114/$11C (H32) or $144/$14C/$154 (H40): 16 (H32) or 18 (H40) a
//      line. On other lines every slot is external but the refresh slots at
//      H = 16g + 2 with g mod 4 = 3: 167 (H32) or 205 (H40). The counts match the
//      console's DMA rates; the positions are this model's, to be refined in Gate 7.
//
//      Not yet: Mode 4, PAL and V30, 128 KiB VRAM, the extra line of an interlaced
//      field, the debug register, and the FIFO's bits in reads (they read 0).
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module md_vdp
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // 68000 port (md_cpu_map's device handshake)
    //------------------------------------------//---------------------------------------
    input  wire           i_sel,                // A cycle in the VDP region (level)
    input  wire           i_rd_wr_n,            // R/W of that cycle
    input  wire           i_rd,                 // Read pulse (one MCLK)
    input  wire           i_wr,                 // Write pulse (one MCLK)
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [ 4:1]   i_adr,                // A4-A1 (A1: the word within a port)
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire  [ 1:0]   i_be,                 // Byte enables {even, odd}
    input  wire  [15:0]   i_dat,                // Write data
    output logic [15:0]   o_dat,                // Read data
    output logic          o_ready,              // The cycle can finish
    //------------------------------------------//---------------------------------------
    // Interrupts                               // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_vint,               // V-interrupt request (pulse)
    output logic          o_hint,               // H-interrupt request (pulse)
    output logic [ 2:0]   o_ie,                 // Enables {IE2 ext, IE1 H, IE0 V}
    input  wire           i_vint_pend,          // md_irq's V flag (status F)
    input  wire           i_hl,                 // HV latch strobe (TH interrupt)
    output logic          o_z80_int_n,          // Z80 /INT
    //------------------------------------------//---------------------------------------
    // PSG                                      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_psg_wr,             // Write pulse
    output logic [ 7:0]   o_psg_dat,            // Write data
    //------------------------------------------//---------------------------------------
    // Video timing                             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_pix_ce,             // Pixel clock enable
    output logic          o_hsync_n,            // Horizontal sync
    output logic          o_vsync_n,            // Vertical sync
    output logic          o_de,                 // Active display (display enabled)
    output logic          o_h40,                // Line mode: 1 H40, 0 H32
    //------------------------------------------//---------------------------------------
    // Bench visibility                         // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ 8:0]   o_hcnt,               // H counter
    output logic [ 8:0]   o_vcnt,               // V counter
    output logic          o_slot,               // An access slot (one MCLK)
    output logic          o_slot_ext            // An external access slot (one MCLK)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [8:0] H32_LAST  = 9'h127;  // H32 jumps from here...
    localparam logic [8:0] H32_JUMP  = 9'h1D2;  // ...to here
    localparam logic [8:0] H40_LAST  = 9'h16C;
    localparam logic [8:0] H40_JUMP  = 9'h1C9;
    localparam logic [8:0] V_LAST    = 9'h0EA;  // NTSC V28 jumps from here...
    localparam logic [8:0] V_JUMP    = 9'h1E5;  // ...to here
    localparam logic [8:0] V_VBLANK  = 9'h0E0;  // First blanked line
    localparam logic [8:0] V_VB_END  = 9'h1FF;  // V-blank ends when V reaches it
    localparam logic [8:0] H_VINT    = 9'h002;  // V-interrupt point
    localparam logic [3:0] FIFO_N    = 4'd4;
    localparam logic [3:0] C_VRAM_W  = 4'b0001;
    localparam logic [3:0] C_CRAM_W  = 4'b0011;
    localparam logic [3:0] C_VSRAM_W = 4'b0101;
    localparam logic [3:0] C_VRAM_R  = 4'b0000;
    localparam logic [3:0] C_CRAM_R  = 4'b1000;
    localparam logic [3:0] C_VSRAM_R = 4'b0100;
    localparam logic [3:0] C_VRAM_R8 = 4'b1100;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registers
    logic [7:0]   r_reg [0:23];                 // VDP registers 0-23
    /* verilator lint_off UNUSEDSIGNAL */
    logic [5:0]   r_code;                       // CD5-CD0 (CD5-CD4, DMA: Gate 7)
    /* verilator lint_on UNUSEDSIGNAL */
    logic [16:0]  r_addr;                       // A16-A0
    logic         r_pend;                       // First command word pending
    // Raster
    logic [3:0]   r_pdiv;                       // MCLK within the pixel
    logic [8:0]   r_h, r_v;                     // H and V counters
    logic         r_h40;                        // Line mode in effect
    logic         r_hb, r_vb, r_odd;            // Status flags
    logic         r_zint;                       // Z80 /INT asserted
    logic [7:0]   r_hcnt;                       // H-interrupt counter
    logic [15:0]  r_hv_latch;                   // Latched HV counter
    logic         c_pdiv10;                     // This pixel takes 10 MCLK
    logic         c_pix;                        // Pixel clock enable
    logic [8:0]   c_h_next, c_v_next;           // Counters after this pixel
    logic         c_vstep;                      // V steps at this pixel
    logic         c_active;                     // An active line (for slots)
    logic         c_slot, c_ext;                // Slot strobe, external
    logic [7:0]   c_vrep;                       // V counter as the HV port shows it
    logic [15:0]  c_hv;                         // Live HV counter
    logic         c_interlace, c_im2;           // Interlace modes
    // FIFO
    logic [3:0]   f_code [0:3];
    logic [16:0]  f_adr  [0:3];
    logic [15:0]  f_dat  [0:3];
    logic [1:0]   r_fwp, r_frp;                 // Write and read pointers
    logic [3:0]   r_fcnt;                       // Entries
    logic         r_fhalf;                      // First slot of a VRAM word done
    logic         c_full, c_empty;
    logic         c_push, c_pop;                // FIFO push and pop this MCLK
    logic [15:0]  c_push_dat;
    // Read prefetch
    logic         r_rd_req;                     // A prefetch is wanted
    logic [15:0]  r_rbuf;                       // Prefetched word
    logic         r_rbuf_ok;                    // r_rbuf holds the next read
    logic         r_fetch_q;                    // VRAM read data arrives next MCLK
    logic [3:0]   r_fetch_code;                 // Code of that read
    logic         r_fetch_a0;                   // A0 of that read
    logic         c_fetch;                      // Prefetch in this slot
    // 68000 cycle
    logic         r_done;                       // The current cycle has been served
    logic         r_wr_pend;                    // A data write waits for FIFO room
    logic [15:0]  r_wp_dat;                     // Its data
    logic         r_rd_pend;                    // A data read waits for the prefetch
    logic [15:0]  r_rdat;                       // Data-port read result
    logic [15:0]  c_wd;                         // Write data, a byte on both halves
    logic         c_p_data, c_p_ctrl, c_p_hv, c_p_psg;
    logic         c_rd_code;                    // r_code is a read code
    logic [15:0]  c_status;
    // Memories
    logic [15:1]  c_vram_adr;
    logic         c_vram_we;
    logic [15:0]  c_vram_wdat, w_vram_rdat;
    logic [8:0]   r_cram  [0:63];
    logic [10:0]  r_vsram [0:39];
    logic [3:0]   c_pop_code;
    /* verilator lint_off UNUSEDSIGNAL */
    logic [16:0]  c_pop_adr;                    // A16: 128 KiB VRAM, not modelled
    /* verilator lint_on UNUSEDSIGNAL */
    logic [15:0]  c_pop_dat;

    //-----------------------------------------------------------------------------------
    // Raster
    //-----------------------------------------------------------------------------------
    assign c_pdiv10  = !r_h40 || ((r_h >= 9'h1CA) && (r_h <= 9'h1E7));
    assign c_pix     = (r_pdiv == (c_pdiv10 ? 4'd9 : 4'd7));

    always_comb begin : H_NEXT
        if (!r_h40 && (r_h == H32_LAST))     c_h_next = H32_JUMP;
        else if (r_h40 && (r_h == H40_LAST)) c_h_next = H40_JUMP;
        else                                 c_h_next = r_h + 9'd1;
    end : H_NEXT

    assign c_vstep  = c_pix && (c_h_next == (r_h40 ? 9'h14A : 9'h10A));
    assign c_v_next = (r_v == V_LAST) ? V_JUMP : r_v + 9'd1;

    // Slots: at a pixel that lands on an even H.
    assign c_active = r_reg[1][6] && (r_v < V_VBLANK);
    assign c_slot   = c_pix && !c_h_next[0];

    always_comb begin : SLOT_TYPE
        logic       in_cells;               // Within the display width
        logic       free;                   // The free slot of a 2-cell group
        in_cells = c_h_next < (r_h40 ? 9'h140 : 9'h100);
        free     = in_cells && (c_h_next[3:0] == 4'h2);
        if (!c_active)
            c_ext = !(free && (c_h_next[5:4] == 2'b11));
        else if (free)
            c_ext = (c_h_next[5:4] != 2'b11);
        else if (r_h40)
            c_ext = (c_h_next == 9'h144) || (c_h_next == 9'h14C) || (c_h_next == 9'h154);
        else
            c_ext = (c_h_next == 9'h104) || (c_h_next == 9'h10C) || (c_h_next == 9'h114) ||
                    (c_h_next == 9'h11C);
    end : SLOT_TYPE

    assign c_interlace = r_reg[12][1];
    assign c_im2       = r_reg[12][2] && r_reg[12][1];
    always_comb begin : V_REPORT
        if (c_im2)            c_vrep = {r_v[6:0], r_odd};
        else if (c_interlace) c_vrep = {r_v[7:1], r_v[8]};
        else                  c_vrep = r_v[7:0];
    end : V_REPORT
    assign c_hv = {c_vrep, r_h[8:1]};

    always_ff @(posedge i_clk) begin : RASTER
        if (!i_rst_n) begin
            r_pdiv <= 4'd0;
            r_h    <= 9'd0;
            r_v    <= 9'd0;
            r_h40  <= 1'b0;
            r_hb   <= 1'b0;
            r_vb   <= 1'b0;
            r_odd  <= 1'b0;
            r_zint <= 1'b0;
            r_hcnt <= 8'd0;
        end
        else begin
            r_pdiv <= c_pix ? 4'd0 : r_pdiv + 4'd1;
            if (c_pix) begin
                r_h <= c_h_next;
                if (c_h_next == 9'h000) r_h40 <= r_reg[12][0];
                if (c_h_next == (r_h40 ? 9'h166 : 9'h126)) r_hb <= 1'b1;
                if (c_h_next == (r_h40 ? 9'h00C : 9'h00A)) r_hb <= 1'b0;
                if (c_h_next == H_VINT) begin
                    if (r_v == V_VBLANK)        r_zint <= 1'b1;
                    if (r_v == V_VBLANK + 9'd1) r_zint <= 1'b0;
                end
            end
            if (c_vstep) begin
                r_v <= c_v_next;
                if (c_v_next == V_VBLANK) r_vb <= 1'b1;
                if (c_v_next == V_VB_END) r_vb <= 1'b0;
                if (c_v_next == 9'h000)   r_odd <= c_interlace && !r_odd;
                if (r_v <= V_VBLANK)
                    r_hcnt <= (r_hcnt == 8'd0) ? r_reg[10] : r_hcnt - 8'd1;
                else
                    r_hcnt <= r_reg[10];
            end
        end
    end : RASTER

    assign o_vint      = c_pix && (c_h_next == H_VINT) && (r_v == V_VBLANK);
    assign o_hint      = c_vstep && (r_v <= V_VBLANK) && (r_hcnt == 8'd0);
    assign o_ie        = {r_reg[11][3], r_reg[0][4], r_reg[1][5]};
    assign o_z80_int_n = !r_zint;
    assign o_pix_ce    = c_pix;
    assign o_hsync_n   = r_h40 ? !((r_h >= 9'h1CA) && (r_h <= 9'h1E9))
                               : !((r_h >= 9'h1D9) && (r_h <= 9'h1F2));
    assign o_vsync_n   = !((r_v >= 9'h1E5) && (r_v <= 9'h1E7));
    assign o_de        = r_reg[1][6] && (r_v < V_VBLANK) && (r_h < (r_h40 ? 9'h140 : 9'h100));
    assign o_h40       = r_h40;
    assign o_hcnt      = r_h;
    assign o_vcnt      = r_v;
    assign o_slot      = c_slot;
    assign o_slot_ext  = c_slot && c_ext;

    //-----------------------------------------------------------------------------------
    // 68000 port decode
    //-----------------------------------------------------------------------------------
    assign c_p_data  = (i_adr[4:2] == 3'b000);
    assign c_p_ctrl  = (i_adr[4:2] == 3'b001);
    assign c_p_hv    = (i_adr[4:3] == 2'b01);
    assign c_p_psg   = (i_adr[4:3] == 2'b10);
    assign c_wd      = (i_be == 2'b10) ? {i_dat[15:8], i_dat[15:8]} :
                       (i_be == 2'b01) ? {i_dat[7:0],  i_dat[7:0] } : i_dat;
    function automatic logic is_read(input logic [3:0] code);
        return (code == C_VRAM_R) || (code == C_CRAM_R) || (code == C_VSRAM_R) ||
               (code == C_VRAM_R8);
    endfunction
    assign c_rd_code = is_read(r_code[3:0]);
    assign c_full    = (r_fcnt == FIFO_N);
    assign c_empty   = (r_fcnt == 4'd0);
    assign c_status  = {6'b001101, c_empty, c_full, i_vint_pend, 1'b0, 1'b0, r_odd,
                        r_vb || !r_reg[1][6], r_hb, 1'b0, 1'b0};

    always_comb begin : READY
        if (!i_sel || !c_p_data)
            o_ready = 1'b1;
        else if (!i_rd_wr_n)
            o_ready = r_done || (!r_wr_pend && !c_full);
        else
            o_ready = r_done;
    end : READY

    always_comb begin : READ_MUX
        if (c_p_data)      o_dat = r_rdat;
        else if (c_p_ctrl) o_dat = c_status;
        else if (c_p_hv)   o_dat = r_reg[0][1] ? r_hv_latch : c_hv;
        else               o_dat = 16'hFFFF;
    end : READ_MUX

    assign o_psg_wr  = i_wr && i_sel && c_p_psg && i_be[0];
    assign o_psg_dat = i_dat[7:0];

    //-----------------------------------------------------------------------------------
    // FIFO and memories
    //-----------------------------------------------------------------------------------
    // A data write pushes at its strobe when there is room, or later from r_wr_pend.
    assign c_push     = (i_wr && i_sel && c_p_data && !c_full && !r_wr_pend) ||
                        (r_wr_pend && !c_full);
    assign c_push_dat = r_wr_pend ? r_wp_dat : c_wd;
    assign c_pop_code = f_code[r_frp];
    assign c_pop_adr  = f_adr[r_frp];
    assign c_pop_dat  = f_dat[r_frp];
    // A FIFO entry is served first; a VRAM word pops at its second slot.
    assign c_pop      = c_slot && c_ext && !c_empty && ((c_pop_code != C_VRAM_W) || r_fhalf);
    assign c_fetch    = c_slot && c_ext && c_empty && r_rd_req;

    always_comb begin : VRAM_PORT
        c_vram_we   = c_pop && (c_pop_code == C_VRAM_W);
        c_vram_adr  = c_vram_we ? c_pop_adr[15:1] : r_addr[15:1];
        c_vram_wdat = c_pop_adr[0] ? {c_pop_dat[7:0], c_pop_dat[15:8]} : c_pop_dat;
    end : VRAM_PORT

    // VRAM: 32K words. Port A the ports; port B is the renderer's (Gate 5).
    /* verilator lint_off PINCONNECTEMPTY */
    true_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 16                ), // Words
        .N                  ( 32768             ), // 64 KiB
        .A                  ( 15                ), // A15-A1
        .REGISTERED         ( 1'b1              ), // Block-RAM read
        .IMPLEMENTATION     ( "RTL"             )) // Inferred
    u_vram                                         //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Port A: ports                           // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_aclk             ( i_clk             ), // [I][1]  Master clock
        .i_arst_n           ( 1'b1              ), // [I][1]  Unused (RESET_RDAT = 0)
        .i_aadr             ( c_vram_adr        ), // [I][15] Word address
        .i_aena             ( 1'b1              ), // [I][1]  Always enabled
        .i_awena            ( c_vram_we         ), // [I][1]  Write
        .i_awstrb           ( 2'b11             ), // [I][2]  Whole words
        .i_awdat            ( c_vram_wdat       ), // [I][16] Write data
        .o_ardat            ( w_vram_rdat       ), // [O][16] Read data
        //-----------------------------------------//------------------------------------
        // Port B: renderer (Gate 5)               //
        //-----------------------------------------//------------------------------------
        .i_bclk             ( i_clk             ), // [I][1]  Master clock
        .i_brst_n           ( 1'b1              ), // [I][1]  Unused
        .i_badr             ( 15'd0             ), // [I][15] Idle
        .i_bena             ( 1'b0              ), // [I][1]  Idle
        .i_bwena            ( 1'b0              ), // [I][1]  Read only
        .i_bwstrb           ( 2'b00             ), // [I][2]  Unused
        .i_bwdat            ( 16'h0000          ), // [I][16] Unused
        .o_brdat            (                   )); // [O][16] Gate 5
    /* verilator lint_on PINCONNECTEMPTY */

    always_ff @(posedge i_clk) begin : FIFO
        if (!i_rst_n) begin
            r_fwp   <= 2'd0;
            r_frp   <= 2'd0;
            r_fcnt  <= 4'd0;
            r_fhalf <= 1'b0;
        end
        else begin
            if (c_push) begin
                f_code[r_fwp] <= r_code[3:0];
                f_adr[r_fwp]  <= r_addr;
                f_dat[r_fwp]  <= c_push_dat;
                r_fwp         <= r_fwp + 2'd1;
            end
            if (c_slot && c_ext && !c_empty && (c_pop_code == C_VRAM_W) && !r_fhalf)
                r_fhalf <= 1'b1;
            if (c_pop) begin
                r_frp   <= r_frp + 2'd1;
                r_fhalf <= 1'b0;
                if (c_pop_code == C_CRAM_W)
                    r_cram[c_pop_adr[6:1]] <= {c_pop_dat[11:9], c_pop_dat[7:5], c_pop_dat[3:1]};
                if ((c_pop_code == C_VSRAM_W) && (c_pop_adr[6:1] < 6'd40))
                    r_vsram[c_pop_adr[6:1]] <= c_pop_dat[10:0];
            end
            r_fcnt <= r_fcnt + {3'd0, c_push} - {3'd0, c_pop};
        end
    end : FIFO

    //-----------------------------------------------------------------------------------
    // Registers, command words, prefetch and the 68000 cycle
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : PORTS
        logic [15:0] fetched;
        if (!i_rst_n) begin
            for (int i = 0; i < 24; i++) r_reg[i] <= 8'h00;
            r_code       <= 6'd0;
            r_addr       <= 17'd0;
            r_pend       <= 1'b0;
            r_rd_req     <= 1'b0;
            r_rbuf       <= 16'h0000;
            r_rbuf_ok    <= 1'b0;
            r_fetch_q    <= 1'b0;
            r_fetch_code <= 4'd0;
            r_fetch_a0   <= 1'b0;
            r_done       <= 1'b0;
            r_wr_pend    <= 1'b0;
            r_wp_dat     <= 16'h0000;
            r_rd_pend    <= 1'b0;
            r_rdat       <= 16'h0000;
            r_hv_latch   <= 16'h0000;
        end
        else begin
            // The cycle's flags last until the 68000 releases the region.
            if (!i_sel) r_done <= 1'b0;

            // The address steps once for each push and each prefetch (both can come
            // in one MCLK); a command word below overrides it.
            case ({c_push, c_fetch})
                2'b11:        r_addr <= r_addr + {8'd0, r_reg[15], 1'b0};
                2'b10, 2'b01: r_addr <= r_addr + {9'd0, r_reg[15]};
                default:      ;
            endcase

            // HV latch.
            if (i_hl && r_reg[0][1]) r_hv_latch <= c_hv;

            // Prefetch: CRAM and VSRAM answer at once; VRAM one MCLK later.
            r_fetch_q <= 1'b0;
            if (c_fetch) begin
                r_rd_req     <= 1'b0;
                r_fetch_code <= r_code[3:0];
                r_fetch_a0   <= r_addr[0];
                case (r_code[3:0])
                    C_CRAM_R: begin
                        r_rbuf    <= {4'd0, r_cram[r_addr[6:1]][8:6], 1'b0,
                                      r_cram[r_addr[6:1]][5:3], 1'b0,
                                      r_cram[r_addr[6:1]][2:0], 1'b0};
                        r_rbuf_ok <= 1'b1;
                    end
                    C_VSRAM_R: begin
                        r_rbuf    <= (r_addr[6:1] < 6'd40) ? {5'd0, r_vsram[r_addr[6:1]]} : 16'h0000;
                        r_rbuf_ok <= 1'b1;
                    end
                    default:   r_fetch_q <= 1'b1;
                endcase
            end
            if (r_fetch_q) begin
                fetched = w_vram_rdat;
                if (r_fetch_code == C_VRAM_R8)
                    fetched = {8'h00, r_fetch_a0 ? w_vram_rdat[15:8] : w_vram_rdat[7:0]};
                r_rbuf    <= fetched;
                r_rbuf_ok <= 1'b1;
            end

            // A data read waiting for the prefetch takes it as it lands.
            if (r_rd_pend && r_rbuf_ok) begin
                r_rdat    <= r_rbuf;
                r_rbuf_ok <= 1'b0;
                r_rd_req  <= 1'b1;
                r_rd_pend <= 1'b0;
                r_done    <= 1'b1;
            end

            // A data write waiting for room.
            if (r_wr_pend && !c_full) begin
                r_wr_pend <= 1'b0;
                r_done    <= 1'b1;
            end

            if (i_sel && i_wr) begin
                if (c_p_data) begin
                    r_pend <= 1'b0;
                    if (!c_full)
                        r_done <= 1'b1;
                    else begin
                        r_wr_pend <= 1'b1;
                        r_wp_dat  <= c_wd;
                    end
                end
                else if (c_p_ctrl) begin
                    if (!r_pend) begin
                        r_addr[13:0] <= c_wd[13:0];
                        r_code[1:0]  <= c_wd[15:14];
                        if (c_wd[15:14] == 2'b10) begin
                            if (c_wd[12:8] < 5'd24) r_reg[c_wd[12:8]] <= c_wd[7:0];
                            if ((c_wd[12:8] == 5'd0) && c_wd[1] && !r_reg[0][1])
                                r_hv_latch <= c_hv;
                        end
                        else
                            r_pend <= 1'b1;
                    end
                    else begin
                        r_pend        <= 1'b0;
                        r_addr[16:14] <= c_wd[2:0];
                        r_code[5:2]   <= c_wd[7:4];
                        r_rbuf_ok     <= 1'b0;
                        r_fetch_q     <= 1'b0;       // Drop a prefetch in flight
                        r_rd_req      <= is_read({c_wd[5:4], r_code[1:0]});
                    end
                end
            end

            if (i_sel && i_rd) begin
                if (c_p_data) begin
                    r_pend <= 1'b0;
                    if (!c_rd_code) begin
                        r_rdat <= r_rbuf;           // Undefined on the console
                        r_done <= 1'b1;
                    end
                    else if (r_rbuf_ok) begin
                        r_rdat    <= r_rbuf;
                        r_rbuf_ok <= 1'b0;
                        r_rd_req  <= 1'b1;
                        r_done    <= 1'b1;
                    end
                    else begin
                        r_rd_pend <= 1'b1;
                        r_rd_req  <= 1'b1;      // None pending (out of reset): fetch now
                    end
                end
                else if (c_p_ctrl)
                    r_pend <= 1'b0;
            end
        end
    end : PORTS

endmodule : md_vdp
`default_nettype wire
