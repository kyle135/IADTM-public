//---------------------------------------------------------------------------------------
// File Name: ps1_spu.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 SPU (Sound Processing Unit)
//      24-voice ADPCM synthesizer with its own 512 KB sound RAM: ps1_spu_ram inside
//      this module, or with EXT_RAM = 1 outside on the o_ram/i_ram port (a board's
//      DDR through ps1_ddr). That port holds each request until i_ram_rdy; the
//      sequencer waits in the state that made it and a 1DA8h write is acknowledged only
//      once taken, so a slow RAM only stretches a frame. A frame still running when the
//      next is due is lost and sets o_late (sticky). Registers live at 0x1F801C00-0x1F801FFF and are 16 bits wide.
//      The CPU bus reaches this block as a word address and byte enables: lanes 0-1 are
//      the halfword at +0, lanes 2-3 the one at +2.
//
//      Behaviour follows DuckStation's SPU (src/core/spu.cpp) except where noted, with
//      the Gaussian table from psx-spx (ps1_spu_gauss.hex). Gate 6 so far:
//        * Frames: one stereo sample every 768 clocks (44.1 kHz at 33.8688 MHz). A
//          frame starts at the edge that ends cycle 767 of each period (the period
//          counter starts at 0 out of reset), after any register access committed at
//          that edge, and is computed by a sequencer in a few hundred clocks. While it
//          runs, register accesses wait (no acknowledgement), so the CPU only ever sees
//          whole frames. o_aud_valid pulses for a cycle with the sample when it is done.
//        * Voices (in order 0-23; an off voice is skipped and gives the next voice's
//          pitch modulation 0): key-on delay of four frames (the first clears ENDX, the
//          first three check the block's loop-start flag), then ADPCM blocks (shift > 12
//          as 9, filters 0-4, loop start/end/repeat, ENDX, an end without repeat turning
//          the voice off unless it is a noise voice), decoded lazily, a sample at a time
//          as the pitch counter needs it; 4-point Gaussian interpolation; noise; ADSR
//          (attack, decay, sustain, release, linear and exponential, DuckStation's rate
//          table); pitch with modulation from the previous voice, at most 3FFFh; left and
//          right volumes, fixed or swept.
//        * Mix: SPUCNT bit 14 (unmute) gates the voices; noise (psx-spx's generator,
//          SPUCNT bits 8-13) steps once a frame after the voices; CD audio (SPUCNT bit 0,
//          1DB0h/1DB2h) is added; the sum is clamped to 16 bits, scaled by the main
//          volume (fixed or swept) and truncated to 16 bits.
//        * Capture: each frame writes the CD inputs and voices 1 and 3 (clamped) to sound
//          RAM 000h/400h/800h/C00h + position; SPUSTAT bit 11 is the second half.
//        * Key on/off (1D88h-1D8Eh) are latched and applied after the capture, on
//          frames where the new capture position has bit 1 clear: key off, then key on,
//          per voice. Key on: address from the start register, pitch counter 3000h,
//          ADSR volume 0, history 0, attack.
//        * Transfers: 1DA6h sets the transfer address (x 8); each write to 1DA8h stores
//          a halfword there and steps it by 2, in any mode, once the transfer FIFO holds
//          no write data (the write waits until then). A CPU read of 1DA8h gives FFFFh
//          and moves nothing: psx-spx knows no way to read sound RAM without DMA, and
//          DuckStation answers FFFFh.
//        * The transfer FIFO (DuckStation's, where psx-spx is silent): 32 halfwords
//          between DMA4 and sound RAM, one moving every 16 clocks (the first 16 clocks
//          after it was idle) while no frame is computed (FEAT-040). DMA writes
//          (ps1_dma, i_dma_wr held until o_dma_ack) go in at once while it has room;
//          its write data goes to the transfer address, stepping it by 2, in any
//          transfer mode, so data left when the mode goes back to 0 still drains. In
//          transfer mode 3 it fills from the transfer address while it holds no write
//          data and has room; DMA reads (i_dma_rd) take its head, the data with
//          o_dma_ack the next cycle, and wait while it is empty; leaving mode 3 empties
//          it of read data. A CPU write of 1DA4h-1DAAh waits while a fill is between
//          reading sound RAM and taking the halfword in. o_dma_req (SPUSTAT bit 8) is mode 2 with the FIFO empty,
//          o_dma_rreq (bit 9) mode 3 with it full; SPUSTAT bit 10 (busy) is set while
//          it has write data, or in mode 3 while it is not full. (DuckStation drops a
//          DMA write that finds it full and pads an empty read; here they wait.)
//        * Read back: the voices' ADSR volume (+0Ch) and repeat address (+0Eh), KON,
//          KOFF, ENDX, SPUSTAT (SPUCNT bits 5-0; 7 SPUCNT bit 5; 8 and 9 the DMA
//          requests and 10 the FIFO busy, above; 11 the capture half), 1DA8h (FFFFh), the current main volumes
//          (1DB8h/1DBAh) and the voices' current volumes (1E00h-1E5Fh); every other
//          halfword reads back what was last written (0 from power-up).
//        * Writes act on the bytes written, the other byte taken as 0, while the stored
//          halfword keeps the unwritten byte: a volume write sets the level (fixed) or
//          starts its envelope (swept); an ADSR write restarts the envelope's counter if
//          the voice is on; +0Ch sets the ADSR volume; +0Eh sets the repeat address and
//          ignores loop-start flags until the next key on; 1DB8h/1DBAh set the current
//          main volume; clearing SPUCNT bit 15 turns every voice off.
//        * Reverb (psx-spx's formula; where psx-spx is silent, this design's choices,
//          which the reference model shares): the input is the sum of the EON voices'
//          left and right contributions (zero while muted) plus CD audio when SPUCNT
//          bits 0 and 2 are set, clamped. Each frame pushes it into a 64-entry history
//          per side; reverb runs one side a frame, left on even frames and right on odd
//          ones (22.05 kHz each), the buffer address stepping after the right side.
//          The side's input comes down through psx-spx's 39-tap filter (>> 15); its
//          formula reads and writes the buffer in psx-spx's order of accesses (m - 2
//          is one halfword back; addresses are the buffer address plus register x 4
//          halfwords, wrapped into ESA x 4 .. 3FFFFh by one subtraction; written values
//          are clamped; every product is >> 15; with SPUCNT bit 7 clear a write is a
//          read and nothing is stored). Its output goes back up through the filter's
//          even taps (>> 14); the other side's output is its sample of nine 22.05 kHz
//          samples ago (the centre tap). Each side times its output volume (1D84h/
//          1D86h) is added to the mix before the clamp and the main volume. Writing ESA
//          sets the buffer address. vIIR = -8000h is not treated specially.
//        * Interrupt (IRQ9): any sound RAM access in the 8-byte unit at 1DA4h while
//          SPUCNT bits 15 and 6 are set: voices' header and data reads, capture writes
//          (only while RAM_CTRL 1DACh bits 3-2 are not both 0), reverb accesses,
//          1DA8h writes and the FIFO's moves to and from sound RAM. A hit in a frame
//          raises the flag at the next frame's start (the reference model computes a
//          frame in one step); a transfer raises it at once (a fill as its halfword
//          enters the FIFO). The flag is
//          SPUSTAT bit 6 and o_irq; clearing SPUCNT bit 6 clears it.
//      Not modelled yet: external audio; an off voice does not run, so it reads nothing
//      and raises no interrupt.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_spu
#(
    parameter int RAM_WORDS = 262144,   // sound RAM halfwords (ps1_spu_ram); 512 KB
    parameter bit EXT_RAM   = 1'b0      // 1: sound RAM outside, on the o_ram/i_ram port
)
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System bus clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // CPU system bus (slave)           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sel,          // Chip select (address decoded to this device)
    input  wire  [ 9:2] i_adr,          // Word offset from 0x1F801C00
    input  wire  [31:0] i_wdat,         // Write data (+2 halfword in lanes 2-3)
    input  wire  [ 3:0] i_byte_en,      // Byte-lane enables
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [31:0] o_rdat,         // Read data
    output logic        o_ack,          // Access-complete strobe
    //----------------------------------//-----------------------------------------------
    // DMA4 (SPU) transfer FIFO         // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_dma_wr,       // Write i_dma_wdat at the transfer address (held)
    input  wire  [15:0] i_dma_wdat,     // The halfword
    input  wire         i_dma_rd,       // Read a halfword at the transfer address (held)
    output logic [15:0] o_dma_rdat,     // The halfword, with o_dma_ack
    output logic        o_dma_ack,      // The write or read is done
    output logic        o_dma_req,      // DMA write request: mode 2, the FIFO empty
    output logic        o_dma_rreq,     // DMA read request: mode 3, the FIFO full
    //----------------------------------//-----------------------------------------------
    // CD digital audio (from ps1_cdrom)// Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire  [15:0] i_cdda_l,       // Left channel CD-DA sample (signed)
    input  wire  [15:0] i_cdda_r,       // Right channel CD-DA sample (signed)
    input  wire         i_cdda_valid,   // CD-DA sample-rate strobe (44.1 kHz)
    //----------------------------------//-----------------------------------------------
    // Audio output                     // Descriptions
    //----------------------------------//-----------------------------------------------
    output logic [15:0] o_aud_l,        // Left channel PCM sample (signed)
    output logic [15:0] o_aud_r,        // Right channel PCM sample (signed)
    output logic        o_aud_valid,    // One cycle per frame, with the sample
    output logic        o_late,         // A frame was still running at its next start
                                        // (sticky; only a slow external RAM does it)
    output wire         o_ff_move,      // The FIFO moves a halfword to or from sound RAM
                                        // (for the trace benches' F records)
    //----------------------------------//-----------------------------------------------
    // External sound RAM (EXT_RAM = 1) // Descriptions
    //----------------------------------//-----------------------------------------------
    output logic        o_ram_we,       // Write request (held until i_ram_rdy)
    output logic        o_ram_re,       // Read request (held until i_ram_rdy)
    output logic [17:0] o_ram_addr,     // Halfword address
    output logic [15:0] o_ram_wdat,     // Write data
    input  wire  [15:0] i_ram_rdat,     // Read data, the cycle after the read is taken,
                                        // held until the next read is taken
    input  wire         i_ram_rdy,      // The request in this cycle is taken
    //----------------------------------//-----------------------------------------------
    // Interrupt                        // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_irq           // SPU interrupt request (IRQ9, active high)
);

    localparam logic [9:0] PERIOD_LAST = 10'd767;
    localparam logic [2:0] PH_OFF = 3'd0, PH_ATTACK = 3'd1, PH_DECAY = 3'd2,
                           PH_SUSTAIN = 3'd3, PH_RELEASE = 3'd4;

    //-----------------------------------------------------------------------------------
    // Arithmetic helpers (each mirrors ps1_mips_ref.py)
    //-----------------------------------------------------------------------------------
    function automatic logic signed [15:0] clamp16(input logic signed [35:0] x);
        if (x < -36'sd32768)     return -16'sd32768;
        else if (x > 36'sd32767) return 16'sd32767;
        else                     return x[15:0];
    endfunction

    // DuckStation's VolumeEnvelope::Reset: the counter increment and the step
    function automatic logic [16:0] env_inc(input logic [6:0] rate, input logic [6:0] mask);
        logic [16:0] inc;
        inc = 17'h08000;
        if (rate >= 7'd48) begin
            inc = 17'h08000 >> (rate[6:2] - 5'd11);
            if ((rate & mask) != mask && inc == 17'd0) inc = 17'd1;
        end
        return inc;
    endfunction

    function automatic logic signed [17:0] env_step(input logic [6:0] rate, input logic dec,
                                                    input logic exp, input logic inv);
        logic signed [17:0] base, step;
        base = 18'sd7 - $signed({16'd0, rate[1:0]});
        step = ((dec ^ inv) | (dec & exp)) ? ~base : base;
        if (rate < 7'd44) step = step <<< (5'd11 - rate[6:2]);
        return step;
    endfunction

    // One envelope tick: {active, counter, level}
    function automatic logic [32:0] env_tick(input logic [16:0] counter,
                                             input logic signed [15:0] level,
                                             input logic [6:0] rate, input logic [6:0] mask,
                                             input logic dec, input logic exp, input logic inv);
        logic [16:0]        inc, cnt;
        logic signed [17:0] st;
        logic signed [35:0] prod;
        logic signed [19:0] nw;
        logic signed [15:0] lv;
        logic               act;
        inc = env_inc(rate, mask);
        st  = env_step(rate, dec, exp, inv);
        if (exp) begin
            if (dec) begin
                prod = st * level;
                st   = 18'(prod >>> 15);
            end else if (level >= 16'sh6000) begin
                if (rate < 7'd40)       st  = st >>> 2;
                else if (rate >= 7'd44) inc = inc >> 2;
                else begin
                    st  = st >>> 1;
                    inc = inc >> 1;
                end
            end
        end
        cnt = counter + inc;
        if (!cnt[15]) return {1'b1, cnt[15:0], level};
        nw = 20'(level) + 20'(st);
        if (!dec) begin
            lv  = clamp16(36'(nw));
            act = (lv != ((st < 0) ? -16'sd32768 : 16'sd32767));
        end else if (inv && (!exp || level < 0)) begin
            lv  = (nw < -20'sd32768) ? -16'sd32768 : (nw > 20'sd0) ? 16'sd0 : nw[15:0];
            act = (lv < 0) && (st != 0);
        end else begin
            lv  = (nw < 20'sd0) ? 16'sd0 : nw[15:0];
            act = (lv > 0);
        end
        return {act, 16'd0, lv};
    endfunction

    //-----------------------------------------------------------------------------------
    // Register file (plain read-back), period counter, sequencer state
    //-----------------------------------------------------------------------------------
    logic [ 7:0] r_mem0 [0:255];
    logic [ 7:0] r_mem1 [0:255];
    logic [ 7:0] r_mem2 [0:255];
    logic [ 7:0] r_mem3 [0:255];
    logic [31:0] r_bdat;                // register-file read data

    initial begin
        for (int i = 0; i < 256; i++) begin
            r_mem0[i] = 8'd0;  r_mem1[i] = 8'd0;  r_mem2[i] = 8'd0;  r_mem3[i] = 8'd0;
        end
    end

    typedef enum logic [4:0] {
        E_IDLE, E_VSTART, E_RA, E_RB, E_RC, E_RD, E_DLY, E_DLY2, E_HDR, E_HDR2, E_DCHK,
        E_DEC, E_SMP, E_VOL, E_ADSR, E_ADV, E_OUT, E_WB, E_NEXT, E_RIN, E_RFD, E_RV,
        E_RFU, E_MIX, E_CAP, E_KON, E_KA, E_KB, E_DONE
    } eng_t;
    eng_t        r_es;
    logic [ 9:0] r_p;                   // clock within the 768-clock period
    logic        r_busy;                // a frame is being computed
    logic [ 4:0] r_v;                   // the voice being worked on
    logic [ 1:0] r_ci;                  // capture write

    //-----------------------------------------------------------------------------------
    // Copies of the registers the sequencer needs every frame (stored as merged)
    //-----------------------------------------------------------------------------------
    logic [15:0] r_spucnt, r_mreg_l, r_mreg_r, r_cdvol_l, r_cdvol_r;
    logic [23:0] r_pmon, r_non;
    logic [23:0] r_eon;                 // 1D98h/1D9Ah: voices into the reverb
    logic [15:0] r_evol_l, r_evol_r;    // 1D84h/1D86h: reverb output volumes
    logic [15:0] r_esa;                 // 1DA2h: the reverb buffer's start (x 8 bytes)
    logic [15:0] r_irqa;                // 1DA4h: the interrupt address (x 8 bytes)
    logic [15:0] r_ramctl;              // 1DACh: sound RAM control
    logic [15:0] r_rv [0:31];           // 1DC0h-1DFEh: the reverb registers

    //-----------------------------------------------------------------------------------
    // Per-voice state
    //-----------------------------------------------------------------------------------
    logic        [15:0] v_addr  [0:23];         // current block, 8-byte units
    logic        [16:0] v_cnt   [0:23];         // pitch counter: 16-12 sample, 11-4 interp
    logic        [ 2:0] v_phase [0:23];
    logic signed [15:0] v_avol  [0:23];         // ADSR volume (+0Ch)
    logic        [16:0] v_acnt  [0:23];         // ADSR envelope counter
    logic               v_ign   [0:23];         // ignore loop-start flags
    logic        [ 2:0] v_dly   [0:23];         // key-on delay
    logic               v_has   [0:23];         // block header read
    logic        [ 3:0] v_shift [0:23];
    logic        [ 3:0] v_filt  [0:23];
    logic        [ 2:0] v_flags [0:23];         // block flags: 2 loop start, 1 repeat, 0 end
    logic        [ 4:0] v_done  [0:23];         // samples of the block decoded
    logic signed [15:0] v_w     [0:23][0:3];    // last four decoded samples, oldest first
    logic        [15:0] v_rep   [0:23];         // repeat address (+0Eh)
    logic signed [15:0] v_lvl   [0:23][0:1];    // current volume, left and right
    logic        [16:0] v_scnt  [0:23][0:1];    // volume envelope counter
    logic               v_sact  [0:23][0:1];    // volume envelope running

    // Global state
    logic [31:0] r_kon, r_koff;
    logic [23:0] r_endx;
    logic [18:0] r_taddr;                       // transfer address, bytes
    logic [ 9:0] r_cap;                         // capture position, bytes
    logic [15:0] r_noise;
    logic signed [19:0] r_ntimer;
    logic signed [15:0] r_mlvl [0:1];           // current main volume
    logic        [16:0] r_mcnt [0:1];
    logic               r_mact [0:1];

    // Working copy of the voice being worked on
    logic        [15:0] x_addr, x_rep;
    logic        [16:0] x_cnt, x_acnt;
    logic        [ 2:0] x_phase, x_dly, x_flags;
    logic signed [15:0] x_avol;
    logic               x_ign, x_has;
    logic        [ 3:0] x_shift, x_filt;
    logic        [ 4:0] x_done;
    logic signed [15:0] x_w [0:3];
    logic signed [15:0] x_lvl [0:1];
    logic        [16:0] x_scnt [0:1];
    logic               x_sact [0:1];
    logic        [31:0] x_adsr, x_volreg;
    logic        [15:0] x_pitch;
    logic signed [17:0] x_smp, x_vol;
    logic        [15:0] x_step;

    // Reverb (see the header): inputs every frame, outputs at 22.05 kHz, both per side
    logic signed [15:0] r_rin [0:1][0:63];
    logic        [ 5:0] r_rpos;
    logic               r_rside;                // the side computed this frame (1 right)
    logic signed [15:0] r_ry  [0:1][0:31];
    logic        [ 4:0] r_rk  [0:1];
    logic        [17:0] r_rba;                  // the buffer address, halfwords
    logic signed [31:0] r_rsum_l, r_rsum_r;     // this frame's reverb voices
    logic signed [15:0] r_rout [0:1];           // this frame's reverb outputs
    logic        [ 4:0] r_rs;                   // reverb step, or filter tap
    logic signed [39:0] r_racc;                 // filter accumulator
    logic signed [15:0] r_rdown, r_rw;
    logic signed [19:0] r_rlin;                 // the input times vLIN or vRIN
    logic signed [15:0] r_q [0:9];              // buffer values read
    logic signed [19:0] r_rt;                   // reverb temporary

    // The sound RAM interrupt
    logic        r_irq_flag;                    // SPUSTAT bit 6, o_irq
    logic        r_irq_pend;                    // a hit in this frame

    // Frame accumulators
    logic signed [31:0] r_sum_l, r_sum_r;
    logic signed [17:0] r_prev, r_cap1, r_cap3;
    logic [31:0] r_kon_go, r_koff_go;

    //-----------------------------------------------------------------------------------
    // Reverb resampling filter (psx-spx), tap i of 39: symmetric about tap 19 (4000h),
    // zero at the other odd taps
    //-----------------------------------------------------------------------------------
    function automatic logic signed [15:0] fir(input logic [5:0] i);
        logic [5:0] k;
        k = (i > 6'd19) ? 6'd38 - i : i;
        case (k)
            6'd0:    return -16'sh0001;
            6'd2:    return  16'sh0002;
            6'd4:    return -16'sh000A;
            6'd6:    return  16'sh0023;
            6'd8:    return -16'sh0067;
            6'd10:   return  16'sh010A;
            6'd12:   return -16'sh0268;
            6'd14:   return  16'sh0534;
            6'd16:   return -16'sh0B90;
            6'd18:   return  16'sh2806;
            6'd19:   return  16'sh4000;
            default: return  16'sh0000;
        endcase
    endfunction

    // (a * b) >> 15
    function automatic logic signed [35:0] mul15(input logic signed [19:0] a,
                                                 input logic signed [15:0] b);
        return (36'(a) * 36'(b)) >>> 15;
    endfunction

    //-----------------------------------------------------------------------------------
    // Gaussian table
    //-----------------------------------------------------------------------------------
    // Gaussian table (psx-spx), generated from ps1_spu_gauss.hex, which the reference
    // model reads
    localparam logic [15:0] GAUSS [0:511] = '{
        16'hFFFF, 16'hFFFF, 16'hFFFF, 16'hFFFF, 16'hFFFF, 16'hFFFF, 16'hFFFF, 16'hFFFF,
        16'hFFFF, 16'hFFFF, 16'hFFFF, 16'hFFFF, 16'hFFFF, 16'hFFFF, 16'hFFFF, 16'hFFFF,
        16'h0000, 16'h0000, 16'h0000, 16'h0000, 16'h0000, 16'h0000, 16'h0000, 16'h0001,
        16'h0001, 16'h0001, 16'h0001, 16'h0002, 16'h0002, 16'h0002, 16'h0003, 16'h0003,
        16'h0003, 16'h0004, 16'h0004, 16'h0005, 16'h0005, 16'h0006, 16'h0007, 16'h0007,
        16'h0008, 16'h0009, 16'h0009, 16'h000A, 16'h000B, 16'h000C, 16'h000D, 16'h000E,
        16'h000F, 16'h0010, 16'h0011, 16'h0012, 16'h0013, 16'h0015, 16'h0016, 16'h0018,
        16'h0019, 16'h001B, 16'h001C, 16'h001E, 16'h0020, 16'h0021, 16'h0023, 16'h0025,
        16'h0027, 16'h0029, 16'h002C, 16'h002E, 16'h0030, 16'h0033, 16'h0035, 16'h0038,
        16'h003A, 16'h003D, 16'h0040, 16'h0043, 16'h0046, 16'h0049, 16'h004D, 16'h0050,
        16'h0054, 16'h0057, 16'h005B, 16'h005F, 16'h0063, 16'h0067, 16'h006B, 16'h006F,
        16'h0074, 16'h0078, 16'h007D, 16'h0082, 16'h0087, 16'h008C, 16'h0091, 16'h0096,
        16'h009C, 16'h00A1, 16'h00A7, 16'h00AD, 16'h00B3, 16'h00BA, 16'h00C0, 16'h00C7,
        16'h00CD, 16'h00D4, 16'h00DB, 16'h00E3, 16'h00EA, 16'h00F2, 16'h00FA, 16'h0101,
        16'h010A, 16'h0112, 16'h011B, 16'h0123, 16'h012C, 16'h0135, 16'h013F, 16'h0148,
        16'h0152, 16'h015C, 16'h0166, 16'h0171, 16'h017B, 16'h0186, 16'h0191, 16'h019C,
        16'h01A8, 16'h01B4, 16'h01C0, 16'h01CC, 16'h01D9, 16'h01E5, 16'h01F2, 16'h0200,
        16'h020D, 16'h021B, 16'h0229, 16'h0237, 16'h0246, 16'h0255, 16'h0264, 16'h0273,
        16'h0283, 16'h0293, 16'h02A3, 16'h02B4, 16'h02C4, 16'h02D6, 16'h02E7, 16'h02F9,
        16'h030B, 16'h031D, 16'h0330, 16'h0343, 16'h0356, 16'h036A, 16'h037E, 16'h0392,
        16'h03A7, 16'h03BC, 16'h03D1, 16'h03E7, 16'h03FC, 16'h0413, 16'h042A, 16'h0441,
        16'h0458, 16'h0470, 16'h0488, 16'h04A0, 16'h04B9, 16'h04D2, 16'h04EC, 16'h0506,
        16'h0520, 16'h053B, 16'h0556, 16'h0572, 16'h058E, 16'h05AA, 16'h05C7, 16'h05E4,
        16'h0601, 16'h061F, 16'h063E, 16'h065C, 16'h067C, 16'h069B, 16'h06BB, 16'h06DC,
        16'h06FD, 16'h071E, 16'h0740, 16'h0762, 16'h0784, 16'h07A7, 16'h07CB, 16'h07EF,
        16'h0813, 16'h0838, 16'h085D, 16'h0883, 16'h08A9, 16'h08D0, 16'h08F7, 16'h091E,
        16'h0946, 16'h096F, 16'h0998, 16'h09C1, 16'h09EB, 16'h0A16, 16'h0A40, 16'h0A6C,
        16'h0A98, 16'h0AC4, 16'h0AF1, 16'h0B1E, 16'h0B4C, 16'h0B7A, 16'h0BA9, 16'h0BD8,
        16'h0C07, 16'h0C38, 16'h0C68, 16'h0C99, 16'h0CCB, 16'h0CFD, 16'h0D30, 16'h0D63,
        16'h0D97, 16'h0DCB, 16'h0E00, 16'h0E35, 16'h0E6B, 16'h0EA1, 16'h0ED7, 16'h0F0F,
        16'h0F46, 16'h0F7F, 16'h0FB7, 16'h0FF1, 16'h102A, 16'h1065, 16'h109F, 16'h10DB,
        16'h1116, 16'h1153, 16'h118F, 16'h11CD, 16'h120B, 16'h1249, 16'h1288, 16'h12C7,
        16'h1307, 16'h1347, 16'h1388, 16'h13C9, 16'h140B, 16'h144D, 16'h1490, 16'h14D4,
        16'h1517, 16'h155C, 16'h15A0, 16'h15E6, 16'h162C, 16'h1672, 16'h16B9, 16'h1700,
        16'h1747, 16'h1790, 16'h17D8, 16'h1821, 16'h186B, 16'h18B5, 16'h1900, 16'h194B,
        16'h1996, 16'h19E2, 16'h1A2E, 16'h1A7B, 16'h1AC8, 16'h1B16, 16'h1B64, 16'h1BB3,
        16'h1C02, 16'h1C51, 16'h1CA1, 16'h1CF1, 16'h1D42, 16'h1D93, 16'h1DE5, 16'h1E37,
        16'h1E89, 16'h1EDC, 16'h1F2F, 16'h1F82, 16'h1FD6, 16'h202A, 16'h207F, 16'h20D4,
        16'h2129, 16'h217F, 16'h21D5, 16'h222C, 16'h2282, 16'h22DA, 16'h2331, 16'h2389,
        16'h23E1, 16'h2439, 16'h2492, 16'h24EB, 16'h2545, 16'h259E, 16'h25F8, 16'h2653,
        16'h26AD, 16'h2708, 16'h2763, 16'h27BE, 16'h281A, 16'h2876, 16'h28D2, 16'h292E,
        16'h298B, 16'h29E7, 16'h2A44, 16'h2AA1, 16'h2AFF, 16'h2B5C, 16'h2BBA, 16'h2C18,
        16'h2C76, 16'h2CD4, 16'h2D33, 16'h2D91, 16'h2DF0, 16'h2E4F, 16'h2EAE, 16'h2F0D,
        16'h2F6C, 16'h2FCC, 16'h302B, 16'h308B, 16'h30EA, 16'h314A, 16'h31AA, 16'h3209,
        16'h3269, 16'h32C9, 16'h3329, 16'h3389, 16'h33E9, 16'h3449, 16'h34A9, 16'h3509,
        16'h3569, 16'h35C9, 16'h3629, 16'h3689, 16'h36E8, 16'h3748, 16'h37A8, 16'h3807,
        16'h3867, 16'h38C6, 16'h3926, 16'h3985, 16'h39E4, 16'h3A43, 16'h3AA2, 16'h3B00,
        16'h3B5F, 16'h3BBD, 16'h3C1B, 16'h3C79, 16'h3CD7, 16'h3D35, 16'h3D92, 16'h3DEF,
        16'h3E4C, 16'h3EA9, 16'h3F05, 16'h3F62, 16'h3FBD, 16'h4019, 16'h4074, 16'h40D0,
        16'h412A, 16'h4185, 16'h41DF, 16'h4239, 16'h4292, 16'h42EB, 16'h4344, 16'h439C,
        16'h43F4, 16'h444C, 16'h44A3, 16'h44FA, 16'h4550, 16'h45A6, 16'h45FC, 16'h4651,
        16'h46A6, 16'h46FA, 16'h474E, 16'h47A1, 16'h47F4, 16'h4846, 16'h4898, 16'h48E9,
        16'h493A, 16'h498A, 16'h49D9, 16'h4A29, 16'h4A77, 16'h4AC5, 16'h4B13, 16'h4B5F,
        16'h4BAC, 16'h4BF7, 16'h4C42, 16'h4C8D, 16'h4CD7, 16'h4D20, 16'h4D68, 16'h4DB0,
        16'h4DF7, 16'h4E3E, 16'h4E84, 16'h4EC9, 16'h4F0E, 16'h4F52, 16'h4F95, 16'h4FD7,
        16'h5019, 16'h505A, 16'h509A, 16'h50DA, 16'h5118, 16'h5156, 16'h5194, 16'h51D0,
        16'h520C, 16'h5247, 16'h5281, 16'h52BA, 16'h52F3, 16'h532A, 16'h5361, 16'h5397,
        16'h53CC, 16'h5401, 16'h5434, 16'h5467, 16'h5499, 16'h54CA, 16'h54FA, 16'h5529,
        16'h5558, 16'h5585, 16'h55B2, 16'h55DE, 16'h5609, 16'h5632, 16'h565B, 16'h5684,
        16'h56AB, 16'h56D1, 16'h56F6, 16'h571B, 16'h573E, 16'h5761, 16'h5782, 16'h57A3,
        16'h57C3, 16'h57E2, 16'h57FF, 16'h581C, 16'h5838, 16'h5853, 16'h586D, 16'h5886,
        16'h589E, 16'h58B5, 16'h58CB, 16'h58E0, 16'h58F4, 16'h5907, 16'h5919, 16'h592A,
        16'h593A, 16'h5949, 16'h5958, 16'h5965, 16'h5971, 16'h597C, 16'h5986, 16'h598F,
        16'h5997, 16'h599E, 16'h59A4, 16'h59A9, 16'h59AD, 16'h59B0, 16'h59B2, 16'h59B3
    };

    //-----------------------------------------------------------------------------------
    // Sound RAM
    //-----------------------------------------------------------------------------------
    // A request is held until it is taken (always at once on chip); the sequencer waits
    // in the state that makes it, and a 1DA8h write is not acknowledged until then.
    logic        w_ram_we, w_ram_re;
    logic [17:0] w_ram_addr;
    logic [15:0] w_ram_wdat, w_ram_rdat;
    logic        w_ram_rdy;

    assign o_ram_we   = w_ram_we;
    assign o_ram_re   = w_ram_re;
    assign o_ram_addr = w_ram_addr;
    assign o_ram_wdat = w_ram_wdat;

    generate
        if (EXT_RAM) begin : g_ext_ram
            assign w_ram_rdat = i_ram_rdat;
            assign w_ram_rdy  = i_ram_rdy;
        end else begin : g_ram
            ps1_spu_ram #(.WORDS(RAM_WORDS)) u_ram (
                .i_clk  ( i_clk      ),
                .i_we   ( w_ram_we   ),
                .i_re   ( w_ram_re   ),
                .i_addr ( w_ram_addr ),
                .i_wdat ( w_ram_wdat ),
                .o_rdat ( w_ram_rdat ));
            assign w_ram_rdy = 1'b1;
            wire w_unused_ext = &{1'b0, i_ram_rdat, i_ram_rdy};
        end
    endgenerate

    //-----------------------------------------------------------------------------------
    // Bus decode
    //-----------------------------------------------------------------------------------
    wire         w_access = i_sel && (i_we || i_re);
    // The transfer FIFO: 32 halfwords, write data (to sound RAM) or read data (from it)
    logic [15:0] r_ff [0:31];
    logic [ 4:0] r_ff_rp, r_ff_wp;
    logic [ 5:0] r_ff_n;
    logic        r_ff_wr;                       // it holds write data
    logic [ 3:0] r_ff_tmr;                      // clocks to the next move
    logic        r_ff_fack;                     // a fill's data arrive this cycle
    logic        r_ff_fhit;                     // ... and its address hit the interrupt
    wire  [ 1:0] w_tmode  = r_spucnt[5:4];
    wire         w_ff_wdata = r_ff_wr && (r_ff_n != 6'd0);
    // SPUSTAT bit 10: write data to drain, or a mode 3 fill not yet full
    wire         w_ff_busy  = w_ff_wdata || ((w_tmode == 2'd3) && (r_ff_n != 6'd32));
    // a move: drain write data, or fill in mode 3 (the fill counted while its data come)
    wire         w_ff_due   = (r_ff_tmr == 4'd0) && !r_busy;
    wire         w_ff_drain = w_ff_due && w_ff_wdata;
    wire         w_ff_fill  = w_ff_due && !w_ff_wdata && (w_tmode == 2'd3) && !r_ff_fack
                           && ((r_ff_n + {5'd0, r_ff_fack}) < 6'd32);
    // 1DA8h: a transfer write, requested before it commits; it waits for the FIFO's
    // write data to drain and for a fill to finish with the RAM
    wire         w_xreq   = w_access && !o_ack && !r_busy && i_we && i_adr == 8'h6A
                         && |i_byte_en[1:0];
    wire         w_xfer   = w_xreq && !w_ff_wdata && !w_ff_fill;
    // a write of the transfer registers (1DA4h-1DAAh) waits while a fill is between its
    // RAM read and its push, so the fill's address and the FIFO stay in step
    wire         w_ff_fbusy = w_ff_fill || r_ff_fack;
    wire         w_xwait  = i_we && (i_adr == 8'h69 || i_adr == 8'h6A) && w_ff_fbusy;
    wire         w_commit = w_access && !o_ack && !r_busy && !w_xwait
                         && (!w_xreq || (w_xfer && w_ram_rdy));
    wire         w_write  = w_commit && i_we;
    // DMA: a halfword into the FIFO (while it has room for write data), or its head
    // out (read data; given the next cycle, r_dma_rack)
    logic        r_dma_rack;
    logic [15:0] r_dma_rdat;
    wire         w_ff_drained = w_ff_drain && w_ram_rdy;     // the head goes to RAM now
    wire         w_dma_wc = i_dma_wr && (r_ff_n != 6'd32 || w_ff_drained)
                         && (r_ff_wr || r_ff_n == 6'd0);
    wire         w_dma_rc = i_dma_rd && !i_dma_wr && !r_dma_rack && !r_ff_wr && (r_ff_n != 6'd0);
    wire  [ 7:0] w_word   = i_adr;                      // word index, 0-255
    wire  [ 4:0] w_cv     = w_word[6:2];                // voice of a voice register
    wire         w_vreg   = (i_adr < 8'h60);
    wire         w_lo     = |i_byte_en[1:0];
    wire         w_hi     = |i_byte_en[3:2];
    // The written halfwords, unwritten byte 0, and merged into a copy
    wire  [15:0] w_val_lo = {i_byte_en[1] ? i_wdat[15: 8] : 8'd0, i_byte_en[0] ? i_wdat[ 7: 0] : 8'd0};
    wire  [15:0] w_val_hi = {i_byte_en[3] ? i_wdat[31:24] : 8'd0, i_byte_en[2] ? i_wdat[23:16] : 8'd0};
    function automatic logic [15:0] merge(input logic [15:0] old, input logic [1:0] be,
                                          input logic [15:0] new_val);
        return {be[1] ? new_val[15:8] : old[15:8], be[0] ? new_val[7:0] : old[7:0]};
    endfunction
    wire  [15:0] w_cnt_new = merge(r_spucnt, i_byte_en[3:2], i_wdat[31:16]);

    // Sweep set-up from a written value: {active, level-valid, level}
    function automatic logic [17:0] sweep_set(input logic [15:0] value);
        if (value[15]) return {(env_inc(value[6:0], 7'h7F) != 17'd0), 1'b0, 16'd0};
        else           return {1'b0, 1'b1, value[14:0], 1'b0};
    endfunction
    // A volume write's sweep settings, as wires (Vivado selects no bits of a call)
    wire  [17:0] w_sweep_lo = sweep_set(w_val_lo);
    wire  [17:0] w_sweep_hi = sweep_set(w_val_hi);

    //-----------------------------------------------------------------------------------
    // CPU read data: the register file, or a value the SPU keeps elsewhere
    //-----------------------------------------------------------------------------------
    logic [15:0] r_ov_lo, r_ov_hi;
    logic        r_ov_lo_en, r_ov_hi_en;
    always_comb begin
        o_rdat = {r_ov_hi_en ? r_ov_hi : r_bdat[31:16], r_ov_lo_en ? r_ov_lo : r_bdat[15:0]};
    end

    //-----------------------------------------------------------------------------------
    // Sequencer: register-file and sound RAM addresses
    //-----------------------------------------------------------------------------------
    logic [ 7:0] w_badr;
    always_comb begin
        case (r_es)
            E_RA:    w_badr = {1'b0, r_v, 2'd2};    // ADSR
            E_RB:    w_badr = {1'b0, r_v, 2'd1};    // pitch
            E_RC:    w_badr = {1'b0, r_v, 2'd0};    // volumes
            E_KA:    w_badr = {1'b0, r_v, 2'd1};    // start address
            default: w_badr = i_adr;
        endcase
    end

    //-----------------------------------------------------------------------------------
    // Reverb buffer accesses: each step's address, wrapped into ESA x 4 .. 3FFFFh
    //-----------------------------------------------------------------------------------
    wire  [17:0] w_rbase = {r_esa, 2'b00};
    function automatic logic [17:0] rwrap(input logic [17:0] ba, input logic [17:0] off,
                                          input logic m1, input logic [17:0] base);
        logic [18:0] t;
        logic [17:0] a;
        t = {1'b0, ba} + {1'b0, off};
        if (t[18]) t = t - 19'h40000 + {1'b0, base};
        a = t[17:0];
        if (m1) a = (a <= base) ? a - 18'd1 - base : a - 18'd1;
        return a;
    endfunction

    logic        w_rv_rd, w_rv_wr, w_rv_m1;
    logic [15:0] w_rv_reg;
    always_comb begin
        logic s;
        s        = r_rside;
        w_rv_rd  = 1'b0;
        w_rv_wr  = 1'b0;
        w_rv_m1  = 1'b0;
        w_rv_reg = 16'd0;
        case (r_rs)
            5'd1:  begin w_rv_rd = 1'b1; w_rv_reg = r_rv[{4'b1000, s}]; end              // dSAME
            5'd2:  begin w_rv_rd = 1'b1; w_rv_reg = r_rv[{4'b0101, s}]; w_rv_m1 = 1'b1; end // mSAME-2
            5'd3:  begin w_rv_rd = 1'b1; w_rv_reg = r_rv[{4'b1100, !s}]; end             // dDIFF (other)
            5'd6:  begin w_rv_wr = 1'b1; w_rv_reg = r_rv[{4'b0101, s}]; end              // mSAME
            5'd7:  begin w_rv_rd = 1'b1; w_rv_reg = r_rv[{4'b1001, s}]; w_rv_m1 = 1'b1; end // mDIFF-2
            5'd8:  begin w_rv_rd = 1'b1; w_rv_reg = r_rv[{4'b0110, s}]; end              // mCOMB1
            5'd11: begin w_rv_wr = 1'b1; w_rv_reg = r_rv[{4'b1001, s}]; end              // mDIFF
            5'd12: begin w_rv_rd = 1'b1; w_rv_reg = r_rv[{4'b0111, s}]; end              // mCOMB2
            5'd13: begin w_rv_rd = 1'b1; w_rv_reg = r_rv[{4'b1010, s}]; end              // mCOMB3
            5'd14: begin w_rv_rd = 1'b1; w_rv_reg = r_rv[{4'b1011, s}]; end              // mCOMB4
            5'd15: begin w_rv_rd = 1'b1; w_rv_reg = r_rv[{4'b1101, s}] - r_rv[0]; end    // mAPF1-dAPF1
            5'd16: begin w_rv_rd = 1'b1; w_rv_reg = r_rv[{4'b1110, s}] - r_rv[1]; end    // mAPF2-dAPF2
            5'd22: begin w_rv_wr = 1'b1; w_rv_reg = r_rv[{4'b1101, s}]; end              // mAPF1
            5'd24: begin w_rv_wr = 1'b1; w_rv_reg = r_rv[{4'b1110, s}]; end              // mAPF2
            default: ;
        endcase
    end
    wire  [17:0] w_rv_adr = rwrap(r_rba, {w_rv_reg, 2'b00}, w_rv_m1, w_rbase);

    wire  [ 4:0] w_si      = x_cnt[16:12];
    wire  [17:0] w_hdr_adr = {x_addr, 2'b00};
    wire  [17:0] w_dat_adr = {x_addr, 2'b00} + 18'd1 + {15'd0, x_done[4:2]};

    always_comb begin
        w_ram_we   = 1'b0;
        w_ram_re   = 1'b0;
        w_ram_addr = 18'd0;
        w_ram_wdat = 16'd0;
        if (r_busy) begin
            case (r_es)
                E_DLY, E_HDR: begin
                    w_ram_re   = 1'b1;
                    w_ram_addr = w_hdr_adr;
                end
                E_DCHK: begin
                    w_ram_re   = (x_done <= w_si);  // only when E_DEC follows
                    w_ram_addr = w_dat_adr;
                end
                // Reverb: with SPUCNT bit 7 clear a write is a read
                E_RV: if (w_rv_rd || w_rv_wr) begin
                    w_ram_we   = w_rv_wr && r_spucnt[7];
                    w_ram_re   = w_rv_rd || (w_rv_wr && !r_spucnt[7]);
                    w_ram_addr = w_rv_adr;
                    w_ram_wdat = r_rw;
                end
                E_CAP: begin
                    w_ram_we   = 1'b1;
                    w_ram_addr = {7'd0, r_ci, r_cap[9:1]};
                    case (r_ci)
                        2'd0:    w_ram_wdat = i_cdda_l;
                        2'd1:    w_ram_wdat = i_cdda_r;
                        2'd2:    w_ram_wdat = clamp16(36'(r_cap1));
                        default: w_ram_wdat = clamp16(36'(r_cap3));
                    endcase
                end
                default: ;
            endcase
        end else if (w_ff_drain) begin
            w_ram_we   = 1'b1;                  // the FIFO's head to sound RAM
            w_ram_addr = r_taddr[18:1];
            w_ram_wdat = r_ff[r_ff_rp];
        end else if (w_ff_fill) begin
            w_ram_re   = 1'b1;                  // sound RAM into the FIFO
            w_ram_addr = r_taddr[18:1];
        end else if (w_xfer) begin
            w_ram_we   = 1'b1;                  // 1DA8h: a transfer write
            w_ram_addr = r_taddr[18:1];
            w_ram_wdat = w_val_lo;
        end
    end

    //-----------------------------------------------------------------------------------
    // The sound RAM interrupt: an access in the 8-byte unit at 1DA4h while SPUCNT bits 15
    // and 6 are set. In a frame (capture writes only with RAM_CTRL bits 3-2 nonzero) it
    // is held until the next frame's edge; a transfer raises the flag at once.
    //-----------------------------------------------------------------------------------
    wire         w_irq_en = r_spucnt[15] && r_spucnt[6];
    wire         w_hit    = r_busy && (w_ram_re || w_ram_we) && w_ram_rdy && w_irq_en
                         && (w_ram_addr[17:2] == r_irqa)
                         && !(r_es == E_CAP && r_ramctl[3:2] == 2'd0);
    wire         w_thit   = w_irq_en && (r_taddr[18:3] == r_irqa);
    wire  [15:0] w_cnt_eff = (w_write && i_adr == 8'h6A && w_hi) ? w_cnt_new : r_spucnt;
    wire         w_taddr_wr = w_write && i_adr == 8'h69 && w_hi;

    //-----------------------------------------------------------------------------------
    // Sequencer arithmetic for the voice being worked on
    //-----------------------------------------------------------------------------------
    // ADPCM decode of sample x_done from the data halfword
    logic signed [15:0] w_dec;
    always_comb begin
        logic [3:0]         nib;
        logic signed [15:0] d;
        logic signed [ 7:0] pos, neg;
        logic signed [35:0] acc;
        nib = w_ram_rdat[{x_done[1:0], 2'b00} +: 4];
        d   = $signed({nib, 12'd0}) >>> ((x_shift > 4'd12) ? 4'd9 : x_shift);
        case (x_filt)
            4'd1:    begin pos = 8'sd60;  neg = 8'sd0;   end
            4'd2:    begin pos = 8'sd115; neg = -8'sd52; end
            4'd3:    begin pos = 8'sd98;  neg = -8'sd55; end
            4'd4:    begin pos = 8'sd122; neg = -8'sd60; end
            default: begin pos = 8'sd0;   neg = 8'sd0;   end
        endcase
        acc   = 36'(d) + ((36'(x_w[3]) * 36'(pos)) >>> 6) + ((36'(x_w[2]) * 36'(neg)) >>> 6);
        w_dec = clamp16(acc);
    end

    // Gaussian interpolation (or the noise level)
    logic signed [17:0] w_interp;
    always_comb begin
        logic [7:0]         i;
        logic signed [35:0] acc;
        i   = x_cnt[11:4];
        acc = ((36'(x_w[0]) * 36'($signed(GAUSS[{1'b0, 8'hFF - i}]))) >>> 14)
            + ((36'(x_w[1]) * 36'($signed(GAUSS[{1'b1, 8'hFF - i}]))) >>> 14)
            + ((36'(x_w[2]) * 36'($signed(GAUSS[{1'b1, i}])))         >>> 14)
            + ((36'(x_w[3]) * 36'($signed(GAUSS[{1'b0, i}])))         >>> 14);
        w_interp = 18'(acc >>> 1);
    end

    // ADSR envelope parameters for the working phase
    logic [ 6:0] w_ar, w_am;
    logic        w_ad, w_ae;
    logic signed [15:0] w_at;
    always_comb begin
        case (x_phase)
            PH_ATTACK: begin
                w_ar = x_adsr[14:8]; w_am = 7'h7F; w_ad = 1'b0; w_ae = x_adsr[15];
                w_at = 16'sh7FFF;
            end
            PH_DECAY: begin
                w_ar = {1'b0, x_adsr[7:4], 2'b00}; w_am = 7'h7C; w_ad = 1'b1; w_ae = 1'b1;
                w_at = (x_adsr[3:0] == 4'hF) ? 16'sh7FFF : $signed({1'b0, x_adsr[3:0] + 4'd1, 11'd0});
            end
            PH_SUSTAIN: begin
                w_ar = x_adsr[28:22]; w_am = 7'h7F; w_ad = x_adsr[30]; w_ae = x_adsr[31];
                w_at = 16'sd0;
            end
            default: begin
                w_ar = {x_adsr[20:16], 2'b00}; w_am = 7'h7C; w_ad = 1'b1; w_ae = x_adsr[21];
                w_at = 16'sd0;
            end
        endcase
    end

    // Pitch step: modulation by the previous voice, at most 3FFFh
    logic [15:0] w_step;
    always_comb begin
        logic signed [35:0] prod;
        logic [15:0]        st;
        st   = x_pitch;
        prod = 36'sd0;
        if (r_v != 5'd0 && r_pmon[r_v]) begin
            prod = 36'($signed(x_pitch)) * (36'(clamp16(36'(r_prev))) + 36'sd32768);
            st   = prod[30:15];
        end
        w_step = (st > 16'h3FFF) ? 16'h3FFF : st;
    end

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        // Register file: the CPU's writes (SPUSTAT's halfword is read only) and a read
        // every cycle, from the CPU's address or the sequencer's
        if (w_write && i_byte_en[0]) r_mem0[i_adr] <= i_wdat[ 7: 0];
        if (w_write && i_byte_en[1]) r_mem1[i_adr] <= i_wdat[15: 8];
        if (w_write && i_byte_en[2] && i_adr != 8'h6B) r_mem2[i_adr] <= i_wdat[23:16];
        if (w_write && i_byte_en[3] && i_adr != 8'h6B) r_mem3[i_adr] <= i_wdat[31:24];
        r_bdat <= {r_mem3[w_badr], r_mem2[w_badr], r_mem1[w_badr], r_mem0[w_badr]};
    end

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            o_ack       <= 1'b0;
            r_dma_rack  <= 1'b0;   r_dma_rdat <= 16'd0;
            r_ff_rp     <= 5'd0;   r_ff_wp    <= 5'd0;   r_ff_n   <= 6'd0;
            r_ff_wr     <= 1'b0;   r_ff_tmr   <= 4'd15;  r_ff_fack <= 1'b0;
            r_ff_fhit   <= 1'b0;
            r_ov_lo     <= 16'd0;  r_ov_hi    <= 16'd0;
            r_ov_lo_en  <= 1'b0;   r_ov_hi_en <= 1'b0;
            r_p         <= 10'd0;
            r_busy      <= 1'b0;
            r_es        <= E_IDLE;
            r_v         <= 5'd0;
            r_ci        <= 2'd0;
            r_spucnt    <= 16'd0;  r_mreg_l   <= 16'd0;  r_mreg_r <= 16'd0;
            r_cdvol_l   <= 16'd0;  r_cdvol_r  <= 16'd0;
            r_pmon      <= 24'd0;  r_non      <= 24'd0;
            r_eon       <= 24'd0;  r_evol_l   <= 16'd0;  r_evol_r <= 16'd0;
            r_esa       <= 16'd0;  r_irqa     <= 16'd0;  r_ramctl <= 16'd0;
            for (int k = 0; k < 32; k++) r_rv[k] <= 16'd0;
            for (int c = 0; c < 2; c++) begin
                for (int k = 0; k < 64; k++) r_rin[c][k] <= 16'sd0;
                for (int k = 0; k < 32; k++) r_ry[c][k]  <= 16'sd0;
                r_rk[c]   <= 5'd0;
                r_rout[c] <= 16'sd0;
            end
            r_rpos      <= 6'd0;   r_rside    <= 1'b0;   r_rba    <= 18'd0;
            r_rsum_l    <= 32'sd0; r_rsum_r   <= 32'sd0;
            r_rs        <= 5'd0;   r_racc     <= 40'sd0;
            r_rdown     <= 16'sd0; r_rlin     <= 20'sd0; r_rw     <= 16'sd0;
            for (int k = 0; k < 10; k++) r_q[k] <= 16'sd0;
            r_rt        <= 20'sd0;
            r_irq_flag  <= 1'b0;   r_irq_pend <= 1'b0;
            r_kon       <= 32'd0;  r_koff     <= 32'd0;  r_endx   <= 24'd0;
            r_taddr     <= 19'd0;  r_cap      <= 10'd0;
            r_noise     <= 16'd1;  r_ntimer   <= 20'sd0;
            for (int c = 0; c < 2; c++) begin
                r_mlvl[c] <= 16'sd0;  r_mcnt[c] <= 17'd0;  r_mact[c] <= 1'b0;
            end
            for (int v = 0; v < 24; v++) begin
                v_addr[v] <= 16'd0;  v_cnt[v] <= 17'd0;  v_phase[v] <= PH_OFF;
                v_avol[v] <= 16'sd0; v_acnt[v] <= 17'd0; v_ign[v] <= 1'b0;
                v_dly[v] <= 3'd0;    v_has[v] <= 1'b0;   v_shift[v] <= 4'd0;
                v_filt[v] <= 4'd0;   v_flags[v] <= 3'd0; v_done[v] <= 5'd0;
                v_rep[v] <= 16'd0;
                for (int k = 0; k < 4; k++) v_w[v][k] <= 16'sd0;
                for (int c = 0; c < 2; c++) begin
                    v_lvl[v][c] <= 16'sd0;  v_scnt[v][c] <= 17'd0;  v_sact[v][c] <= 1'b0;
                end
            end
            r_sum_l <= 32'sd0;  r_sum_r <= 32'sd0;
            r_prev  <= 18'sd0;  r_cap1  <= 18'sd0;  r_cap3 <= 18'sd0;
            r_kon_go <= 32'd0;  r_koff_go <= 32'd0;
            o_aud_l <= 16'd0;   o_aud_r <= 16'd0;   o_aud_valid <= 1'b0;
            o_late  <= 1'b0;
            x_addr <= 16'd0; x_rep <= 16'd0; x_cnt <= 17'd0; x_acnt <= 17'd0;
            x_phase <= 3'd0; x_dly <= 3'd0; x_flags <= 3'd0; x_avol <= 16'sd0;
            x_ign <= 1'b0; x_has <= 1'b0; x_shift <= 4'd0; x_filt <= 4'd0; x_done <= 5'd0;
            for (int k = 0; k < 4; k++) x_w[k] <= 16'sd0;
            for (int c = 0; c < 2; c++) begin
                x_lvl[c] <= 16'sd0; x_scnt[c] <= 17'd0; x_sact[c] <= 1'b0;
            end
            x_adsr <= 32'd0; x_volreg <= 32'd0; x_pitch <= 16'd0;
            x_smp <= 18'sd0; x_vol <= 18'sd0; x_step <= 16'd0;
        end else begin
            o_ack       <= w_commit;
            o_aud_valid <= 1'b0;
            r_dma_rack  <= w_dma_rc;
            r_p         <= (r_p == PERIOD_LAST) ? 10'd0 : r_p + 10'd1;

            //---------------------------------------------------------------------------
            // CPU accesses (never while a frame is computed)
            //---------------------------------------------------------------------------
            if (w_commit && i_re) begin
                r_ov_lo_en <= 1'b0;
                r_ov_hi_en <= 1'b0;
                if (w_vreg && w_word[1:0] == 2'd3) begin
                    r_ov_lo <= v_avol[w_cv];  r_ov_lo_en <= 1'b1;
                    r_ov_hi <= v_rep[w_cv];   r_ov_hi_en <= 1'b1;
                end
                case (i_adr)
                    8'h62: begin r_ov_lo <= r_kon[15:0];  r_ov_hi <= r_kon[31:16];
                                 r_ov_lo_en <= 1'b1; r_ov_hi_en <= 1'b1; end
                    8'h63: begin r_ov_lo <= r_koff[15:0]; r_ov_hi <= r_koff[31:16];
                                 r_ov_lo_en <= 1'b1; r_ov_hi_en <= 1'b1; end
                    8'h67: begin r_ov_lo <= r_endx[15:0]; r_ov_hi <= {8'd0, r_endx[23:16]};
                                 r_ov_lo_en <= 1'b1; r_ov_hi_en <= 1'b1; end
                    8'h6A: begin r_ov_lo <= 16'hFFFF; r_ov_lo_en <= 1'b1; end   // 1DA8h
                    8'h6B: begin r_ov_hi <= {4'd0, r_cap[9], w_ff_busy, o_dma_rreq, o_dma_req,
                                             r_spucnt[5], r_irq_flag, r_spucnt[5:0]};
                                 r_ov_hi_en <= 1'b1; end
                    8'h6E: begin r_ov_lo <= r_mlvl[0]; r_ov_hi <= r_mlvl[1];
                                 r_ov_lo_en <= 1'b1; r_ov_hi_en <= 1'b1; end
                    default: ;
                endcase
                if (i_adr >= 8'h80 && i_adr < 8'h98) begin
                    r_ov_lo <= v_lvl[w_word[4:0]][0];  r_ov_lo_en <= 1'b1;
                    r_ov_hi <= v_lvl[w_word[4:0]][1];  r_ov_hi_en <= 1'b1;
                end
            end

            if (w_write) begin
                if (w_vreg) begin
                    case (w_word[1:0])
                        2'd0: begin                         // volumes
                            if (w_lo) begin
                                v_sact[w_cv][0] <= w_sweep_lo[17];
                                v_scnt[w_cv][0] <= 17'd0;
                                if (w_sweep_lo[16]) v_lvl[w_cv][0] <= w_sweep_lo[15:0];
                            end
                            if (w_hi) begin
                                v_sact[w_cv][1] <= w_sweep_hi[17];
                                v_scnt[w_cv][1] <= 17'd0;
                                if (w_sweep_hi[16]) v_lvl[w_cv][1] <= w_sweep_hi[15:0];
                            end
                        end
                        2'd2: if (v_phase[w_cv] != PH_OFF) v_acnt[w_cv] <= 17'd0;   // ADSR
                        2'd3: begin
                            if (w_lo) v_avol[w_cv] <= w_val_lo;
                            if (w_hi) begin
                                v_rep[w_cv] <= w_val_hi;
                                v_ign[w_cv] <= 1'b1;
                            end
                        end
                        default: ;
                    endcase
                end
                case (i_adr)
                    8'h60: begin                            // main volume
                        if (w_lo) begin
                            r_mreg_l  <= merge(r_mreg_l, i_byte_en[1:0], i_wdat[15:0]);
                            r_mact[0] <= w_sweep_lo[17];
                            r_mcnt[0] <= 17'd0;
                            if (w_sweep_lo[16]) r_mlvl[0] <= w_sweep_lo[15:0];
                        end
                        if (w_hi) begin
                            r_mreg_r  <= merge(r_mreg_r, i_byte_en[3:2], i_wdat[31:16]);
                            r_mact[1] <= w_sweep_hi[17];
                            r_mcnt[1] <= 17'd0;
                            if (w_sweep_hi[16]) r_mlvl[1] <= w_sweep_hi[15:0];
                        end
                    end
                    8'h61: begin
                        if (w_lo) r_evol_l <= merge(r_evol_l, i_byte_en[1:0], i_wdat[15:0]);
                        if (w_hi) r_evol_r <= merge(r_evol_r, i_byte_en[3:2], i_wdat[31:16]);
                    end
                    8'h66: begin
                        r_eon[15:0]  <= merge(r_eon[15:0], i_byte_en[1:0], i_wdat[15:0]);
                        r_eon[23:16] <= i_byte_en[2] ? i_wdat[23:16] : r_eon[23:16];
                    end
                    8'h68: if (w_hi) begin                  // ESA, and the buffer address
                        r_esa <= merge(r_esa, i_byte_en[3:2], i_wdat[31:16]);
                        r_rba <= {w_val_hi, 2'b00};
                    end
                    8'h6B: if (w_lo) r_ramctl <= merge(r_ramctl, i_byte_en[1:0], i_wdat[15:0]);
                    8'h62: begin
                        if (w_lo) r_kon[15:0]  <= w_val_lo;
                        if (w_hi) r_kon[31:16] <= w_val_hi;
                    end
                    8'h63: begin
                        if (w_lo) r_koff[15:0]  <= w_val_lo;
                        if (w_hi) r_koff[31:16] <= w_val_hi;
                    end
                    8'h64: begin
                        r_pmon[15:0]  <= merge(r_pmon[15:0], i_byte_en[1:0], i_wdat[15:0]);
                        r_pmon[23:16] <= i_byte_en[2] ? i_wdat[23:16] : r_pmon[23:16];
                    end
                    8'h65: begin
                        r_non[15:0]  <= merge(r_non[15:0], i_byte_en[1:0], i_wdat[15:0]);
                        r_non[23:16] <= i_byte_en[2] ? i_wdat[23:16] : r_non[23:16];
                    end
                    8'h69: begin
                        if (w_lo) r_irqa  <= merge(r_irqa, i_byte_en[1:0], i_wdat[15:0]);
                        if (w_hi) r_taddr <= {w_val_hi, 3'd0};
                    end
                    8'h6A: begin
                        if (w_lo) r_taddr <= r_taddr + 19'd2;          // 1DA8h written above
                        if (w_hi) begin
                            r_spucnt <= w_cnt_new;
                            if (!w_cnt_new[6]) begin        // acknowledge the interrupt
                                r_irq_flag <= 1'b0;
                                r_irq_pend <= 1'b0;
                            end
                            if (r_spucnt[15] && !w_cnt_new[15]) begin
                                for (int v = 0; v < 24; v++) begin
                                    v_dly[v] <= 3'd0;
                                    if (v_phase[v] != PH_OFF) begin
                                        v_avol[v]  <= 16'sd0;
                                        v_phase[v] <= PH_OFF;
                                    end
                                end
                            end
                        end
                    end
                    8'h6C: begin
                        if (w_lo) r_cdvol_l <= merge(r_cdvol_l, i_byte_en[1:0], i_wdat[15:0]);
                        if (w_hi) r_cdvol_r <= merge(r_cdvol_r, i_byte_en[3:2], i_wdat[31:16]);
                    end
                    8'h6E: begin
                        if (w_lo) r_mlvl[0] <= w_val_lo;
                        if (w_hi) r_mlvl[1] <= w_val_hi;
                    end
                    default: ;
                endcase
                if (i_adr >= 8'h70) begin                   // the reverb registers
                    if (w_lo) r_rv[{w_word[3:0], 1'b0}] <= merge(r_rv[{w_word[3:0], 1'b0}],
                                                                i_byte_en[1:0], i_wdat[15:0]);
                    if (w_hi) r_rv[{w_word[3:0], 1'b1}] <= merge(r_rv[{w_word[3:0], 1'b1}],
                                                                i_byte_en[3:2], i_wdat[31:16]);
                end
            end

            //---------------------------------------------------------------------------
            // The transfer FIFO: a move every 16 clocks; DMA in and out
            //---------------------------------------------------------------------------
            r_ff_fack <= w_ff_fill && w_ram_rdy;
            if (w_ff_fill && w_ram_rdy) r_ff_fhit <= w_thit;
            if (w_ff_drained || (w_ff_fill && w_ram_rdy)) r_ff_tmr <= 4'd15;
            else if (r_ff_tmr != 4'd0) r_ff_tmr <= r_ff_tmr - 4'd1;
            else if (!w_ff_wdata && !(w_tmode == 2'd3 && r_ff_n != 6'd32)) r_ff_tmr <= 4'd15;
            // (a CPU write of the transfer address in the same clock wins)
            if (w_ff_drained) begin                         // the head is in sound RAM
                r_ff_rp <= r_ff_rp + 5'd1;
                if (!w_taddr_wr) r_taddr <= r_taddr + 19'd2;
            end
            if (r_ff_fack) begin                            // a fill's halfword arrives
                r_ff[r_ff_wp] <= w_ram_rdat;
                r_ff_wp <= r_ff_wp + 5'd1;
                if (!w_taddr_wr) r_taddr <= r_taddr + 19'd2;
            end
            if (w_dma_wc) begin
                r_ff[r_ff_wp] <= i_dma_wdat;
                r_ff_wp <= r_ff_wp + 5'd1;
                r_ff_wr <= 1'b1;
            end
            if (w_dma_rc) begin
                r_dma_rdat <= r_ff[r_ff_rp];
                r_ff_rp    <= r_ff_rp + 5'd1;
            end
            r_ff_n <= r_ff_n + 6'(w_dma_wc) + 6'(r_ff_fack) - 6'(w_ff_drained) - 6'(w_dma_rc);
            if (r_ff_fack) r_ff_wr <= 1'b0;
            // leaving transfer mode 3 empties the FIFO of read data
            if (w_write && i_adr == 8'h6A && w_hi && w_cnt_new[5:4] != 2'd3 && !r_ff_wr) begin
                r_ff_n  <= 6'd0;
                r_ff_rp <= 5'd0;
                r_ff_wp <= 5'd0;
            end

            // The interrupt: transfers at once, a frame's accesses at the next frame
            if (((w_commit && w_xfer) || w_ff_drained) && w_thit) r_irq_flag <= 1'b1;
            if (r_ff_fack && r_ff_fhit) r_irq_flag <= 1'b1;
            if (w_hit) r_irq_pend <= 1'b1;

            //---------------------------------------------------------------------------
            // The frame sequencer
            //---------------------------------------------------------------------------
            if (r_p == PERIOD_LAST && r_es != E_IDLE) o_late <= 1'b1;

            if (r_busy && (w_ram_re || w_ram_we) && !w_ram_rdy) begin
                // Waiting for the sound RAM to take this state's request
            end else case (r_es)
                E_IDLE: if (r_p == PERIOD_LAST) begin
                    if (r_irq_pend && w_cnt_eff[6]) r_irq_flag <= 1'b1;
                    r_irq_pend <= 1'b0;
                    r_busy  <= 1'b1;
                    r_v     <= 5'd0;
                    r_sum_l <= 32'sd0;  r_sum_r <= 32'sd0;
                    r_rsum_l <= 32'sd0; r_rsum_r <= 32'sd0;
                    r_prev  <= 18'sd0;  r_cap1  <= 18'sd0;  r_cap3 <= 18'sd0;
                    r_es    <= E_VSTART;
                end

                E_VSTART: begin
                    x_addr  <= v_addr[r_v];   x_rep   <= v_rep[r_v];   x_cnt  <= v_cnt[r_v];
                    x_acnt  <= v_acnt[r_v];   x_phase <= v_phase[r_v]; x_dly  <= v_dly[r_v];
                    x_flags <= v_flags[r_v];  x_avol  <= v_avol[r_v];  x_ign  <= v_ign[r_v];
                    x_has   <= v_has[r_v];    x_shift <= v_shift[r_v]; x_filt <= v_filt[r_v];
                    x_done  <= v_done[r_v];
                    for (int k = 0; k < 4; k++) x_w[k] <= v_w[r_v][k];
                    for (int c = 0; c < 2; c++) begin
                        x_lvl[c] <= v_lvl[r_v][c];  x_scnt[c] <= v_scnt[r_v][c];
                        x_sact[c] <= v_sact[r_v][c];
                    end
                    if (v_phase[r_v] == PH_OFF) begin
                        r_prev <= 18'sd0;
                        r_es   <= E_NEXT;
                    end else begin
                        r_es   <= E_RA;
                    end
                end
                E_RA: r_es <= E_RB;
                E_RB: begin x_adsr  <= r_bdat;        r_es <= E_RC; end
                E_RC: begin x_pitch <= r_bdat[15:0];  r_es <= E_RD; end
                E_RD: begin
                    x_volreg <= r_bdat;
                    if (!x_has && x_dly != 3'd0) r_es <= E_DLY;
                    else if (!x_has)             r_es <= E_HDR;
                    else                         r_es <= E_DCHK;
                end

                // Key-on delay: no sound, nothing advances
                E_DLY: begin
                    if (x_dly == 3'd4) r_endx[r_v] <= 1'b0;
                    r_es <= E_DLY2;
                end
                E_DLY2: begin
                    if (x_dly >= 3'd2) begin
                        x_ign <= 1'b0;
                        if (w_ram_rdat[10]) x_rep <= x_addr;
                    end
                    x_dly  <= x_dly - 3'd1;
                    r_prev <= 18'sd0;
                    r_es   <= E_WB;
                end

                // Block header
                E_HDR: r_es <= E_HDR2;
                E_HDR2: begin
                    x_shift <= w_ram_rdat[3:0];
                    x_filt  <= w_ram_rdat[7:4];
                    x_flags <= w_ram_rdat[10:8];
                    x_has   <= 1'b1;
                    x_done  <= 5'd0;
                    if (w_ram_rdat[10] && !x_ign) x_rep <= x_addr;
                    r_es    <= E_DCHK;
                end

                // Decode up to the sample the counter is on
                E_DCHK: r_es <= (x_done <= w_si) ? E_DEC : E_SMP;
                E_DEC: begin
                    x_w[0] <= x_w[1];  x_w[1] <= x_w[2];  x_w[2] <= x_w[3];  x_w[3] <= w_dec;
                    x_done <= x_done + 5'd1;
                    r_es   <= E_DCHK;
                end

                E_SMP: begin
                    x_smp <= r_non[r_v] ? 18'($signed(r_noise)) : w_interp;
                    r_es  <= E_VOL;
                end
                E_VOL: begin
                    x_vol <= (x_avol != 16'sd0) ? 18'((36'(x_smp) * 36'(x_avol)) >>> 15) : 18'sd0;
                    r_es  <= E_ADSR;
                end

                // ADSR tick and phase change; the pitch step
                E_ADSR: begin
                    logic [32:0]        t;
                    logic signed [15:0] lv;
                    logic               reached;
                    lv = x_avol;
                    if (env_inc(w_ar, w_am) != 17'd0) begin
                        t      = env_tick(x_acnt, x_avol, w_ar, w_am, w_ad, w_ae, 1'b0);
                        x_acnt <= {1'b0, t[31:16]};
                        lv     = t[15:0];
                    end
                    x_avol <= lv;
                    if (x_phase != PH_SUSTAIN) begin
                        if (x_phase == PH_DECAY) reached = (lv < w_at);
                        else                     reached = w_ad ? (lv <= w_at) : (lv >= w_at);
                        if (reached) begin
                            x_acnt  <= 17'd0;
                            x_phase <= (x_phase == PH_ATTACK) ? PH_DECAY
                                     : (x_phase == PH_DECAY)  ? PH_SUSTAIN : PH_OFF;
                        end
                    end
                    x_step <= w_step;
                    r_es   <= E_ADV;
                end

                // Pitch counter and block end
                E_ADV: begin
                    logic [16:0] c;
                    c = x_cnt + {1'b0, x_step};
                    if (c[16:12] >= 5'd28) begin
                        x_cnt <= c - {5'd28, 12'd0};
                        x_has <= 1'b0;
                        if (x_flags[0]) begin
                            r_endx[r_v] <= 1'b1;
                            x_addr <= {x_rep[15:1], 1'b0};
                            if (!x_flags[1] && !r_non[r_v]) begin
                                x_dly <= 3'd0;
                                if (x_phase != PH_OFF) begin
                                    x_avol  <= 16'sd0;
                                    x_phase <= PH_OFF;
                                end
                            end
                        end else begin
                            x_addr <= x_addr + 16'd2;
                        end
                    end else begin
                        x_cnt <= c;
                    end
                    r_es <= E_OUT;
                end

                // Left and right, and their volume envelopes
                E_OUT: begin
                    logic [32:0] t;
                    r_sum_l <= r_sum_l + 32'((36'(x_vol) * 36'(x_lvl[0])) >>> 15);
                    r_sum_r <= r_sum_r + 32'((36'(x_vol) * 36'(x_lvl[1])) >>> 15);
                    if (r_eon[r_v]) begin
                        r_rsum_l <= r_rsum_l + 32'((36'(x_vol) * 36'(x_lvl[0])) >>> 15);
                        r_rsum_r <= r_rsum_r + 32'((36'(x_vol) * 36'(x_lvl[1])) >>> 15);
                    end
                    if (x_sact[0]) begin
                        t = env_tick(x_scnt[0], x_lvl[0], x_volreg[6:0], 7'h7F, x_volreg[13],
                                     x_volreg[14], x_volreg[12]);
                        x_sact[0] <= t[32];  x_scnt[0] <= {1'b0, t[31:16]};  x_lvl[0] <= t[15:0];
                    end
                    if (x_sact[1]) begin
                        t = env_tick(x_scnt[1], x_lvl[1], x_volreg[22:16], 7'h7F, x_volreg[29],
                                     x_volreg[30], x_volreg[28]);
                        x_sact[1] <= t[32];  x_scnt[1] <= {1'b0, t[31:16]};  x_lvl[1] <= t[15:0];
                    end
                    r_prev <= x_vol;
                    if (r_v == 5'd1) r_cap1 <= x_vol;
                    if (r_v == 5'd3) r_cap3 <= x_vol;
                    r_es <= E_WB;
                end

                E_WB: begin
                    v_addr[r_v]  <= x_addr;   v_rep[r_v]   <= x_rep;    v_cnt[r_v]  <= x_cnt;
                    v_acnt[r_v]  <= x_acnt;   v_phase[r_v] <= x_phase;  v_dly[r_v]  <= x_dly;
                    v_flags[r_v] <= x_flags;  v_avol[r_v]  <= x_avol;   v_ign[r_v]  <= x_ign;
                    v_has[r_v]   <= x_has;    v_shift[r_v] <= x_shift;  v_filt[r_v] <= x_filt;
                    v_done[r_v]  <= x_done;
                    for (int k = 0; k < 4; k++) v_w[r_v][k] <= x_w[k];
                    for (int c = 0; c < 2; c++) begin
                        v_lvl[r_v][c] <= x_lvl[c];  v_scnt[r_v][c] <= x_scnt[c];
                        v_sact[r_v][c] <= x_sact[c];
                    end
                    r_es <= E_NEXT;
                end

                E_NEXT: begin
                    if (r_v == 5'd23) r_es <= E_RIN;
                    else begin
                        r_v  <= r_v + 5'd1;
                        r_es <= E_VSTART;
                    end
                end

                // Reverb input: the reverb voices (muted with the others) and CD audio
                E_RIN: begin
                    logic signed [31:0] il, ir;
                    il = r_spucnt[14] ? r_rsum_l : 32'sd0;
                    ir = r_spucnt[14] ? r_rsum_r : 32'sd0;
                    if (r_spucnt[0] && r_spucnt[2]) begin
                        il = il + 32'((36'($signed(i_cdda_l)) * 36'($signed(r_cdvol_l))) >>> 15);
                        ir = ir + 32'((36'($signed(i_cdda_r)) * 36'($signed(r_cdvol_r))) >>> 15);
                    end
                    r_rin[0][r_rpos] <= clamp16(36'(il));
                    r_rin[1][r_rpos] <= clamp16(36'(ir));
                    r_racc <= 40'sd0;
                    r_rs   <= 5'd0;
                    r_es   <= E_RFD;
                end

                // Down to 22.05 kHz: the filter over this side's last 39 inputs (21 taps
                // are not zero)
                E_RFD: if (r_rs <= 5'd20) begin
                    logic [5:0] ti, xi;
                    ti = (r_rs == 5'd20) ? 6'd19 : {r_rs, 1'b0};
                    xi = r_rpos - 6'd38 + ti;
                    r_racc <= r_racc + 40'(32'(fir(ti)) * 32'(r_rin[r_rside][xi]));
                    r_rs   <= r_rs + 5'd1;
                end else begin
                    r_rdown <= clamp16(36'(r_racc >>> 15));
                    r_rs    <= 5'd0;
                    r_es    <= E_RV;
                end

                // One side of psx-spx's reverb formula, in its order of buffer accesses
                E_RV: begin
                    logic s;
                    s = r_rside;
                    r_rs <= r_rs + 5'd1;
                    case (r_rs)
                        5'd0:  r_rlin <= 20'(mul15(20'(r_rdown), $signed(r_rv[{4'b1111, s}])));
                        5'd2:  r_q[0] <= w_ram_rdat;
                        5'd3:  r_q[1] <= w_ram_rdat;
                        5'd4:  begin
                            r_q[2] <= w_ram_rdat;
                            r_rt   <= 20'(36'(r_rlin) + mul15(20'(r_q[0]), $signed(r_rv[7])) - 36'(r_q[1]));
                        end
                        5'd5:  r_rw <= clamp16(mul15(r_rt, $signed(r_rv[2])) + 36'(r_q[1]));
                        5'd8:  r_q[3] <= w_ram_rdat;
                        5'd9:  begin
                            r_q[4] <= w_ram_rdat;
                            r_rt   <= 20'(36'(r_rlin) + mul15(20'(r_q[2]), $signed(r_rv[7])) - 36'(r_q[3]));
                        end
                        5'd10: r_rw <= clamp16(mul15(r_rt, $signed(r_rv[2])) + 36'(r_q[3]));
                        5'd13: r_q[5] <= w_ram_rdat;
                        5'd14: r_q[6] <= w_ram_rdat;
                        5'd15: r_q[7] <= w_ram_rdat;
                        5'd16: r_q[8] <= w_ram_rdat;
                        5'd17: begin
                            r_q[9] <= w_ram_rdat;
                            r_rt   <= 20'(mul15(20'(r_q[4]), $signed(r_rv[3])));
                        end
                        5'd18: r_rt <= 20'(36'(r_rt) + mul15(20'(r_q[5]), $signed(r_rv[4])));
                        5'd19: r_rt <= 20'(36'(r_rt) + mul15(20'(r_q[6]), $signed(r_rv[5])));
                        5'd20: r_rt <= 20'(36'(r_rt) + mul15(20'(r_q[7]), $signed(r_rv[6])));
                        5'd21: r_rw <= clamp16(36'(r_rt) - mul15(20'(r_q[8]), $signed(r_rv[8])));
                        5'd22: r_rt <= 20'(mul15(20'(r_rw), $signed(r_rv[8])) + 36'(r_q[8]));
                        5'd23: r_rw <= clamp16(36'(r_rt) - mul15(20'(r_q[9]), $signed(r_rv[9])));
                        5'd24: r_rt <= 20'(mul15(20'(r_rw), $signed(r_rv[9])) + 36'(r_q[9]));
                        5'd25: begin
                            r_ry[s][r_rk[s] + 5'd1] <= clamp16(36'(r_rt));
                            r_rk[s] <= r_rk[s] + 5'd1;
                            r_racc  <= 40'sd0;
                            r_rs    <= 5'd0;
                            r_es    <= E_RFU;
                        end
                        default: ;
                    endcase
                end

                // Up to 44.1 kHz: this side's new output through the filter's even taps;
                // the other side's output of nine 22.05 kHz samples ago (tap 19)
                E_RFU: if (r_rs <= 5'd19) begin
                    r_racc <= r_racc + 40'(32'(fir({r_rs, 1'b0}))
                                         * 32'(r_ry[r_rside][r_rk[r_rside] - r_rs]));
                    r_rs   <= r_rs + 5'd1;
                end else begin
                    logic [17:0] n;
                    r_rout[r_rside]  <= clamp16(36'(r_racc >>> 14));
                    r_rout[!r_rside] <= r_ry[!r_rside][r_rk[!r_rside] - 5'd9];
                    n = r_rba + 18'd1;
                    if (r_rside) r_rba <= (n < w_rbase) ? w_rbase : n;
                    r_rside <= !r_rside;
                    r_rpos  <= r_rpos + 6'd1;
                    r_es    <= E_MIX;
                end

                // The mix, noise and main volume
                E_MIX: begin
                    logic signed [31:0] l, r;
                    logic               parity;
                    logic signed [19:0] tm, period;
                    logic [32:0]        t;
                    l = r_spucnt[14] ? r_sum_l : 32'sd0;
                    r = r_spucnt[14] ? r_sum_r : 32'sd0;
                    period = 20'sh20000 >>> r_spucnt[13:10];
                    tm     = r_ntimer - 20'($signed({1'b0, r_spucnt[9:8]})) - 20'sd4;
                    parity = r_noise[15] ^ r_noise[12] ^ r_noise[11] ^ r_noise[10] ^ 1'b1;
                    if (tm < 0) begin
                        r_noise <= {r_noise[14:0], parity};
                        tm = tm + period;
                        if (tm < 0) tm = tm + period;
                    end
                    r_ntimer <= tm;
                    if (r_spucnt[0]) begin
                        l = l + 32'((36'($signed(i_cdda_l)) * 36'($signed(r_cdvol_l))) >>> 15);
                        r = r + 32'((36'($signed(i_cdda_r)) * 36'($signed(r_cdvol_r))) >>> 15);
                    end
                    l = l + 32'(mul15(20'(r_rout[0]), $signed(r_evol_l)));
                    r = r + 32'(mul15(20'(r_rout[1]), $signed(r_evol_r)));
                    o_aud_l <= 16'((36'(clamp16(36'(l))) * 36'(r_mlvl[0])) >>> 15);
                    o_aud_r <= 16'((36'(clamp16(36'(r))) * 36'(r_mlvl[1])) >>> 15);
                    if (r_mact[0]) begin
                        t = env_tick(r_mcnt[0], r_mlvl[0], r_mreg_l[6:0], 7'h7F, r_mreg_l[13],
                                     r_mreg_l[14], r_mreg_l[12]);
                        r_mact[0] <= t[32];  r_mcnt[0] <= {1'b0, t[31:16]};  r_mlvl[0] <= t[15:0];
                    end
                    if (r_mact[1]) begin
                        t = env_tick(r_mcnt[1], r_mlvl[1], r_mreg_r[6:0], 7'h7F, r_mreg_r[13],
                                     r_mreg_r[14], r_mreg_r[12]);
                        r_mact[1] <= t[32];  r_mcnt[1] <= {1'b0, t[31:16]};  r_mlvl[1] <= t[15:0];
                    end
                    r_ci <= 2'd0;
                    r_es <= E_CAP;
                end

                // Capture buffers: CD left, CD right, voice 1, voice 3
                E_CAP: begin
                    r_ci <= r_ci + 2'd1;
                    if (r_ci == 2'd3) begin
                        r_cap <= r_cap + 10'd2;
                        r_es  <= E_KON;
                    end
                end

                // Key on and off, on frames where the position's bit 1 is clear
                E_KON: begin
                    if (!r_cap[1] && (r_kon != 32'd0 || r_koff != 32'd0)) begin
                        r_kon_go  <= r_kon;
                        r_koff_go <= r_koff;
                        r_kon     <= 32'd0;
                        r_koff    <= 32'd0;
                        r_v       <= 5'd0;
                        r_es      <= E_KA;
                    end else begin
                        r_es      <= E_DONE;
                    end
                end
                E_KA: r_es <= E_KB;
                E_KB: begin
                    if (r_koff_go[r_v] && v_phase[r_v] != PH_OFF && v_phase[r_v] != PH_RELEASE) begin
                        v_phase[r_v] <= PH_RELEASE;
                        v_acnt[r_v]  <= 17'd0;
                    end
                    if (r_kon_go[r_v]) begin
                        v_addr[r_v]  <= {r_bdat[31:17], 1'b0};
                        v_cnt[r_v]   <= {5'd3, 12'd0};
                        v_avol[r_v]  <= 16'sd0;
                        v_acnt[r_v]  <= 17'd0;
                        for (int k = 0; k < 4; k++) v_w[r_v][k] <= 16'sd0;
                        v_has[r_v]   <= 1'b0;
                        v_ign[r_v]   <= 1'b0;
                        v_dly[r_v]   <= 3'd4;
                        v_phase[r_v] <= PH_ATTACK;
                    end
                    if (r_v == 5'd23) r_es <= E_DONE;
                    else begin
                        r_v  <= r_v + 5'd1;
                        r_es <= E_KA;
                    end
                end

                E_DONE: begin
                    o_aud_valid <= 1'b1;
                    r_busy      <= 1'b0;
                    r_es        <= E_IDLE;
                end
                default: r_es <= E_IDLE;
            endcase
        end
    end

    assign o_dma_req  = (r_spucnt[5:4] == 2'd2) && (r_ff_n == 6'd0);
    assign o_dma_rreq = (r_spucnt[5:4] == 2'd3) && !r_ff_wr && (r_ff_n == 6'd32);
    assign o_dma_ack  = w_dma_wc || r_dma_rack;
    assign o_dma_rdat = r_dma_rdat;
    assign o_ff_move  = w_ff_drained || r_ff_fack;
    assign o_irq      = r_irq_flag;

    wire w_unused = &{1'b0, i_cdda_valid, x_volreg[31], x_volreg[15],
                      x_adsr[29]};

endmodule : ps1_spu
`default_nettype wire
