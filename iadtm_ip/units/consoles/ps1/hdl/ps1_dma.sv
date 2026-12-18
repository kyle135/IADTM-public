//---------------------------------------------------------------------------------------
// File Name: ps1_dma.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 DMA controller (0x1F801080-0x1F8010FF), per psx-spx.
//      Registers: for each channel n (0 MDECin, 1 MDECout, 2 GPU, 3 CD-ROM, 4 SPU, 5 PIO,
//      6 OTC) MADR (1F801080h + 10h*n, bits 0-23), BCR (+4) and CHCR (+8; channels 0-5
//      keep bits 0, 1, 8-10, 16-18, 20-22, 24 and 28-30; channel 6 keeps 24, 28 and 30,
//      reads bit 1 as 1 and the rest as 0); +0Ch reads 0. DPCR (1F8010F0h, reset
//      07654321h), DICR (1F8010F4h: bits 0-6, 15, 16-23 stored; 24-30 flags, a written 1
//      clears; 31 = bit 15 or (bit 23 and any flag)). F8h and FCh read 7FFAC68Bh and
//      00FFFFF7h; writes are ignored. A byte write changes only its lanes.
//
//      A channel runs while CHCR bit 24 and its DPCR enable (bit 3 + 4n) are set. It is
//      ready when it can move data: its DREQ or CHCR bit 28 is set, it continues a chopped
//      transfer whose CPU window is over, or it ends at once (SyncMode 3, or a list whose
//      MADR has bit 23 set). When a channel is ready and the CPU has no access on the bus,
//      the controller takes the bus (o_own) and runs one segment of it: a SyncMode 0
//      transfer (or one chopping window of it), a SyncMode 1 block or a linked-list node.
//      After a block, a node or a window it gives the bus back, so the CPU gets an access
//      in between; while no channel is ready (waiting for DREQ) the CPU runs. Of the ready
//      channels the lowest DPCR priority runs first, the higher channel number among
//      equals.
//      * SyncMode 0: BCR[15:0] words (0 = 10000h) after DREQ or CHCR bit 28. MADR and BCR
//        are not changed, unless chopping (CHCR bit 8) is on: then it moves 1 << CHCR[18:16]
//        words at a time with 1 << CHCR[22:20] cycles for the CPU after each, MADR holds
//        the next word's address and BCR[15:0] the words left, ending at 0.
//      * SyncMode 1: BCR[31:16] blocks (0 = 10000h) of BCR[15:0] words, each block after
//        DREQ (the first also after bit 28). MADR holds the next block's address and
//        BCR[31:16] the blocks left; both end at the end.
//      * SyncMode 2 (the GPU's linked list): while MADR bit 23 is clear, after DREQ, a
//        header word at MADR (bits 31-24 the word count, 23-0 the next node) and that many
//        words after it go to the device; MADR becomes the next node. It ends holding the
//        end marker. Direction is ignored. SyncMode 3 ends at once.
//      Bit 28 is cleared when the transfer begins and bit 24 when it ends. MADR steps by
//      +4 or, with CHCR bit 1, -4 (always +4 in a list); RAM addresses wrap at 2 MB.
//      CHCR bit 0 = 1 is RAM to device. Channel 6 writes, downward from MADR, the address
//      of the word below each word and 00FFFFFFh into the last. At the end of a transfer
//      the channel's DICR flag is set if its enable bit and bit 23 are set, and also after
//      each SyncMode 1 block and list node when its DICR bit 0-6 (the slice interrupt mode)
//      is set; o_irq is DICR bit 31 (IRQ3 latches its rise). The bus error flag is stored
//      only.
//
//      Devices: the MDEC (DMA0 writes its input FIFO while it has room, DMA1 reads its
//      output FIFO while it holds a word; their DREQs are MDEC status bits 28 and 27), the
//      GPU (DREQ = GPUSTAT 25; a word is written when its FIFO has room and
//      read from GPUREAD when no VRAM word is being fetched), the SPU (DREQ by SPUCNT's
//      transfer mode; each word is two halfwords, low first, through the transfer
//      address) and the CD-ROM (its DMA port). Channel 5 has no device: no DREQ, writes
//      dropped, reads 0.
//
//      Bus: each RAM access is a request cycle (an acknowledgement then is ignored: the
//      slave may still be answering the cycle before) and then waits for o_ack, like the
//      CPU's. Within a segment the next word starts as soon as the last is done (the
//      device has taken it, or RAM has acknowledged it), so a word whose RAM access is
//      acknowledged the cycle after its request takes 3 cycles, the bus's own pace
//      (FEAT-087 step 4). DMA3 and DMA6 keep two more cycles a word. The bus is taken and given back only between accesses, with a spare cycle
//      after the last acknowledgement. Once given back, it is taken again only when the
//      CPU has no access on the bus.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_dma
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System bus clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // CPU system bus (slave)           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sel,          // Chip select (0x1F801080-0x1F8010FF)
    input  wire  [ 4:0] i_adr,          // Word offset from 0x1F801080
    input  wire  [31:0] i_wdat,         // Write data
    input  wire  [ 3:0] i_byte_en,      // Byte-lane enables
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [31:0] o_rdat,         // Read data
    output logic        o_ack,          // Access-complete strobe
    //----------------------------------//-----------------------------------------------
    // System bus (master, main RAM)    // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_cpu_active,   // The CPU has an access on the bus this cycle
    output logic        o_own,          // The controller owns the bus (the CPU waits)
    output logic [31:0] o_mst_adr,      // RAM byte address, word-aligned
    output logic [31:0] o_mst_wdat,     // Write data
    output logic        o_mst_we,       // Write enable
    output logic        o_mst_re,       // Read enable
    input  wire  [31:0] i_mst_rdat,     // Read data, with i_mst_ack
    input  wire         i_mst_ack,      // Access complete
    //----------------------------------//-----------------------------------------------
    // DMA0, DMA1: MDEC                 // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_mdec_in_dreq, // MDEC status 28: room for a block
    input  wire         i_mdec_in_wrdy, // The input FIFO has room
    output logic        o_mdec_in_wr,   // Write a word into the input FIFO
    output logic [31:0] o_mdec_in_wdat, // The word
    input  wire         i_mdec_out_dreq,// MDEC status 27: a block is ready
    input  wire         i_mdec_out_rrdy,// The output FIFO holds a word
    output logic        o_mdec_out_rd,  // Take a word
    input  wire  [31:0] i_mdec_out_rdat,// The word
    //----------------------------------//-----------------------------------------------
    // DMA2: GPU                        // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_gpu_dreq,     // GPUSTAT 25
    input  wire         i_gpu_wrdy,     // The GP0 FIFO has room
    input  wire         i_gpu_rrdy,     // GPUREAD holds a word
    output logic        o_gpu_wr,       // Write a word into the GP0 FIFO
    output logic [31:0] o_gpu_wdat,     // The word
    output logic        o_gpu_rd,       // Take GPUREAD
    input  wire  [31:0] i_gpu_rdat,     // GPUREAD
    //----------------------------------//-----------------------------------------------
    // DMA3: CD-ROM                     // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_cd_dreq,      // Sector data ready
    output logic        o_cd_rd,        // Take a word
    input  wire  [31:0] i_cd_rdat,      // The word
    //----------------------------------//-----------------------------------------------
    // DMA4: SPU                        // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_spu_wreq,     // SPUCNT transfer mode: DMA write
    input  wire         i_spu_rreq,     // SPUCNT transfer mode: DMA read
    output logic        o_spu_wr,       // Write a halfword (held until i_spu_ack)
    output logic [15:0] o_spu_wdat,     // The halfword
    output logic        o_spu_rd,       // Read a halfword (held until i_spu_ack)
    input  wire  [15:0] i_spu_rdat,     // The halfword, with i_spu_ack
    input  wire         i_spu_ack,      // The halfword was written or read
    //----------------------------------//-----------------------------------------------
    // Interrupt                        // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire         o_irq,          // DICR bit 31 (IRQ3)
    output wire  [ 2:0] o_ch            // The channel running (with o_own; for counters)
);

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    logic [23:0] r_madr [0:6];
    logic [31:0] r_bcr  [0:6];
    logic [31:0] r_chcr [0:6];
    logic [31:0] r_dpcr;
    logic [ 6:0] r_dicr_mode;           // DICR 0-6
    logic        r_dicr_berr;           // DICR 15
    logic [ 6:0] r_dicr_en;             // DICR 16-22
    logic        r_dicr_master;         // DICR 23
    logic [ 6:0] r_dicr_flag;           // DICR 24-30

    wire         w_dicr31 = r_dicr_berr || (r_dicr_master && |r_dicr_flag);
    assign o_irq = w_dicr31;

    wire         w_access = i_sel && (i_we || i_re);
    wire         w_commit = w_access && !o_ack;
    wire         w_write  = w_commit && i_we;
    wire  [ 2:0] w_rch    = i_adr[4:2];
    wire  [31:0] w_lanes  = {{8{i_byte_en[3]}}, {8{i_byte_en[2]}}, {8{i_byte_en[1]}}, {8{i_byte_en[0]}}};

    function automatic logic [31:0] merge(input logic [31:0] old, input logic [31:0] lanes,
                                          input logic [31:0] value);
        return (old & ~lanes) | (value & lanes);
    endfunction

    // A MADR write, as a wire (Vivado selects no bits of a call)
    wire  [31:0] w_madr_new = merge({8'd0, r_madr[w_rch]}, w_lanes, i_wdat);

    logic [31:0] w_rd;
    always_comb begin
        w_rd = 32'd0;
        if (w_rch != 3'd7) begin
            case (i_adr[1:0])
                2'd0:    w_rd = {8'd0, r_madr[w_rch]};
                2'd1:    w_rd = r_bcr[w_rch];
                2'd2:    w_rd = r_chcr[w_rch];
                default: w_rd = 32'd0;
            endcase
        end else begin
            case (i_adr[1:0])
                2'd0:    w_rd = r_dpcr;
                2'd1:    w_rd = {w_dicr31, r_dicr_flag, r_dicr_master, r_dicr_en, r_dicr_berr,
                                 8'd0, r_dicr_mode};
                2'd2:    w_rd = 32'h7FFA_C68B;
                default: w_rd = 32'h00FF_FFF7;
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // Transfer engine
    //-----------------------------------------------------------------------------------
    typedef enum logic [3:0] {
        S_IDLE, S_PICK, S_REQ, S_WORD, S_HREQ, S_HWAIT, S_RREQ, S_RWAIT, S_DWR, S_DRD,
        S_WREQ, S_WWAIT, S_ADV, S_NODE, S_DONE, S_REL
    } state_t;
    state_t      r_st;
    logic [ 2:0] r_ch;                  // the channel running
    logic [23:0] r_addr;                // its address
    logic [16:0] r_left;                // words left in the block, node or transfer
    logic [16:0] r_blocks;              // blocks left, this one included (SyncMode 1)
    logic [23:0] r_next;                // the next node (SyncMode 2)
    logic [31:0] r_word;                // the word moving
    logic        r_half;                // SPU: the high halfword is next
    logic [ 7:0] r_win;                 // words left in the chopping window
    logic [ 6:0] r_cont;                // a chopped transfer is under way
    logic [ 7:0] r_cwin [0:6];          // cycles left of the CPU's chopping window

    // Each channel's DREQ
    logic [ 6:0] w_dreqs;
    always_comb begin
        w_dreqs    = 7'd0;
        w_dreqs[0] = i_mdec_in_dreq;
        w_dreqs[1] = i_mdec_out_dreq;
        w_dreqs[2] = i_gpu_dreq;
        w_dreqs[3] = i_cd_dreq;
        w_dreqs[4] = r_chcr[4][0] ? i_spu_wreq : i_spu_rreq;
    end

    // Which channels are ready, and the one to run first
    logic [ 6:0] w_run;
    logic [ 2:0] w_pick;
    logic        w_any;
    always_comb begin
        logic [2:0] best;
        w_any  = 1'b0;
        w_pick = 3'd0;
        best   = 3'd7;
        for (int n = 0; n < 7; n++) begin
            w_run[n] = r_chcr[n][24] && r_dpcr[4*n + 3] && (r_cwin[n] == 8'd0)
                    && (w_dreqs[n] || r_chcr[n][28] || r_cont[n] || (r_chcr[n][10:9] == 2'd3)
                        || (r_chcr[n][10:9] == 2'd2 && r_madr[n][23]));
            if (w_run[n] && (!w_any || r_dpcr[4*n +: 3] <= best)) begin
                w_any  = 1'b1;
                w_pick = 3'(n);
                best   = r_dpcr[4*n +: 3];
            end
        end
    end

    wire  [31:0] w_cc     = r_chcr[r_ch];
    wire  [ 1:0] w_mode   = w_cc[10:9];
    wire         w_to_dev = w_cc[0] || (w_mode == 2'd2);
    wire  [23:0] w_step   = (w_cc[1] && w_mode != 2'd2) ? 24'hFF_FFFC : 24'd4;
    wire         w_dreq   = w_dreqs[r_ch];
    wire         w_chop   = w_cc[8] && (w_mode == 2'd0);
    wire  [ 7:0] w_cwin   = 8'd1 << w_cc[22:20];
    wire         w_slice  = r_dicr_mode[r_ch] && r_dicr_en[r_ch] && r_dicr_master;
    // A segment begins (for the trace benches)
    wire         w_seg    = (r_st == S_REQ) && (w_dreq || w_cc[28] || r_cont[r_ch]);
    wire  [31:0] w_otc   = (r_left == 17'd1) ? 32'h00FF_FFFF : {11'd0, 21'(r_addr - 24'd4)};
    // The word ending now is not the segment's last (FEAT-087 step 4): the next one starts
    // at once, without S_ADV and S_WORD
    wire         w_more  = (r_left != 17'd1) && !(w_chop && r_win == 8'd1);
    // In S_DWR: the device takes the word (its last halfword, for the SPU)
    logic        w_dev_taken;
    always_comb begin
        case (r_ch)
            3'd0:    w_dev_taken = i_mdec_in_wrdy;
            3'd2:    w_dev_taken = i_gpu_wrdy;
            3'd4:    w_dev_taken = i_spu_ack && r_half;
            default: w_dev_taken = 1'b1;    // no device: dropped
        endcase
    end

    // The transfer a device takes or gives this cycle (for the trace benches)
    wire         w_ev_gw = (r_st == S_DWR) && (r_ch == 3'd2) && i_gpu_wrdy;
    wire         w_ev_gr = (r_st == S_DRD) && (r_ch == 3'd2) && i_gpu_rrdy;
    wire         w_ev_mw = (r_st == S_DWR) && (r_ch == 3'd0) && i_mdec_in_wrdy;
    wire         w_ev_mr = (r_st == S_DRD) && (r_ch == 3'd1) && i_mdec_out_rrdy;
    wire         w_ev_s  = ((r_st == S_DWR) || (r_st == S_DRD)) && (r_ch == 3'd4) && i_spu_ack;
    wire         w_ev_c  = (r_st == S_DRD) && (r_ch == 3'd3);
    wire         w_ev    = w_ev_gw || w_ev_gr || w_ev_s || w_ev_c || w_ev_mw || w_ev_mr;
    wire  [31:0] w_ev_data = (w_ev_gw || w_ev_mw) ? r_word :
                             w_ev_mr ? i_mdec_out_rdat :
                             w_ev_gr ? i_gpu_rdat :
                             w_ev_c  ? i_cd_rdat :
                             (r_st == S_DRD) ? {16'd0, i_spu_rdat} : {16'd0, o_spu_wdat};
    wire         w_done  = (r_st == S_DONE);
    wire         w_cpu_write_chcr = w_write && (w_rch != 3'd7) && (i_adr[1:0] == 2'd2);

    assign o_ch = r_ch;

    // Bus master
    assign o_mst_adr  = {11'd0, r_addr[20:2], 2'b00};
    assign o_mst_wdat = r_word;
    assign o_mst_re   = (r_st == S_HREQ) || (r_st == S_HWAIT) || (r_st == S_RREQ) || (r_st == S_RWAIT);
    assign o_mst_we   = (r_st == S_WREQ) || (r_st == S_WWAIT);

    // Devices
    assign o_mdec_in_wr   = (r_st == S_DWR) && (r_ch == 3'd0) && i_mdec_in_wrdy;
    assign o_mdec_in_wdat = r_word;
    assign o_mdec_out_rd  = (r_st == S_DRD) && (r_ch == 3'd1) && i_mdec_out_rrdy;
    assign o_gpu_wr   = (r_st == S_DWR) && (r_ch == 3'd2) && i_gpu_wrdy;
    assign o_gpu_wdat = r_word;
    assign o_gpu_rd   = (r_st == S_DRD) && (r_ch == 3'd2) && i_gpu_rrdy;
    assign o_cd_rd    = (r_st == S_DRD) && (r_ch == 3'd3);
    assign o_spu_wr   = (r_st == S_DWR) && (r_ch == 3'd4);
    assign o_spu_wdat = r_half ? r_word[31:16] : r_word[15:0];
    assign o_spu_rd   = (r_st == S_DRD) && (r_ch == 3'd4);

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            for (int n = 0; n < 7; n++) begin
                r_madr[n] <= 24'd0;
                r_bcr[n]  <= 32'd0;
                r_chcr[n] <= (n == 6) ? 32'h0000_0002 : 32'd0;
                r_cwin[n] <= 8'd0;
            end
            r_win         <= 8'd0;
            r_cont        <= 7'd0;
            r_dpcr        <= 32'h0765_4321;
            r_dicr_mode   <= 7'd0;
            r_dicr_berr   <= 1'b0;
            r_dicr_en     <= 7'd0;
            r_dicr_master <= 1'b0;
            r_dicr_flag   <= 7'd0;
            o_ack         <= 1'b0;
            o_rdat        <= 32'd0;
            o_own         <= 1'b0;
            r_st          <= S_IDLE;
            r_ch          <= 3'd0;
            r_addr        <= 24'd0;
            r_left        <= 17'd0;
            r_blocks      <= 17'd0;
            r_next        <= 24'd0;
            r_word        <= 32'd0;
            r_half        <= 1'b0;
        end else begin
            //---------------------------------------------------------------------------
            // CPU accesses (never while the controller owns the bus)
            //---------------------------------------------------------------------------
            o_ack <= w_access;
            if (w_commit && i_re) o_rdat <= w_rd;
            if (w_write) begin
                if (w_rch != 3'd7) begin
                    case (i_adr[1:0])
                        2'd0: r_madr[w_rch] <= w_madr_new[23:0];
                        2'd1: r_bcr[w_rch]  <= merge(r_bcr[w_rch], w_lanes, i_wdat);
                        2'd2: r_chcr[w_rch] <= (w_rch == 3'd6)
                                ? ((merge(r_chcr[6], w_lanes, i_wdat) & 32'h5100_0000) | 32'h2)
                                : (merge(r_chcr[w_rch], w_lanes, i_wdat) & 32'h7177_0703);
                        default: ;
                    endcase
                end else begin
                    case (i_adr[1:0])
                        2'd0: r_dpcr <= merge(r_dpcr, w_lanes, i_wdat);
                        2'd1: begin
                            if (i_byte_en[0]) r_dicr_mode <= i_wdat[6:0];
                            if (i_byte_en[1]) r_dicr_berr <= i_wdat[15];
                            if (i_byte_en[2]) begin
                                r_dicr_en     <= i_wdat[22:16];
                                r_dicr_master <= i_wdat[23];
                            end
                            if (i_byte_en[3]) r_dicr_flag <= r_dicr_flag & ~i_wdat[30:24];
                        end
                        default: ;
                    endcase
                end
            end

            for (int n = 0; n < 7; n++) begin
                if (r_cwin[n] != 8'd0) r_cwin[n] <= r_cwin[n] - 8'd1;
            end
            if (w_cpu_write_chcr) begin         // a new transfer starts from the registers
                r_cont[w_rch] <= 1'b0;
                r_cwin[w_rch] <= 8'd0;
            end

            //---------------------------------------------------------------------------
            // Transfers
            //---------------------------------------------------------------------------
            case (r_st)
                S_IDLE: if (w_any && !i_cpu_active) begin
                    o_own <= 1'b1;
                    r_st  <= S_PICK;
                end
                S_PICK: if (!w_any) begin
                    o_own <= 1'b0;                  // a cycle after any acknowledgement
                    r_st  <= S_IDLE;
                end else begin
                    r_ch     <= w_pick;
                    r_addr   <= {r_madr[w_pick][23:2], 2'b00};
                    r_half   <= 1'b0;
                    r_win    <= 8'd1 << r_chcr[w_pick][18:16];
                    r_left   <= (r_bcr[w_pick][15:0] == 16'd0) ? 17'h10000 : {1'b0, r_bcr[w_pick][15:0]};
                    r_blocks <= (r_bcr[w_pick][31:16] == 16'd0) ? 17'h10000 : {1'b0, r_bcr[w_pick][31:16]};
                    case (r_chcr[w_pick][10:9])
                        2'd2:    r_st <= r_madr[w_pick][23] ? S_DONE : S_REQ;
                        2'd3:    r_st <= S_DONE;
                        default: r_st <= S_REQ;
                    endcase
                end
                S_REQ: if (w_seg) begin                 // DREQ, forced, or chopped
                    r_chcr[r_ch][28] <= 1'b0;
                    r_st <= (w_mode == 2'd2) ? S_HREQ : S_WORD;
                end
                S_WORD: begin
                    r_half <= 1'b0;
                    if (w_to_dev)            r_st <= S_RREQ;
                    else if (r_ch == 3'd6) begin
                        r_word <= w_otc;
                        r_st   <= S_WREQ;
                    end else                 r_st <= S_DRD;
                end
                // Linked-list header
                S_HREQ:  r_st <= S_HWAIT;
                S_HWAIT: if (i_mst_ack) begin
                    r_next <= i_mst_rdat[23:0];
                    r_left <= {9'd0, i_mst_rdat[31:24]};
                    r_addr <= r_addr + 24'd4;
                    r_st   <= (i_mst_rdat[31:24] == 8'd0) ? S_NODE : S_WORD;
                end
                // RAM to device
                S_RREQ:  r_st <= S_RWAIT;
                S_RWAIT: if (i_mst_ack) begin
                    r_word <= i_mst_rdat;
                    r_st   <= S_DWR;
                end
                S_DWR: begin
                    if (r_ch == 3'd4 && i_spu_ack) r_half <= !r_half;
                    if (w_dev_taken) begin
                        if (w_more) begin           // S_ADV and S_WORD in one: the next read
                            r_addr <= r_addr + w_step;
                            r_left <= r_left - 17'd1;
                            r_win  <= r_win - 8'd1;
                            r_half <= 1'b0;
                            r_st   <= S_RREQ;
                        end else begin
                            r_st   <= S_ADV;
                        end
                    end
                end
                // Device to RAM
                S_DRD: case (r_ch)
                    3'd1: if (i_mdec_out_rrdy) begin
                        r_word <= i_mdec_out_rdat;
                        r_st   <= S_WREQ;
                    end
                    3'd2: if (i_gpu_rrdy) begin
                        r_word <= i_gpu_rdat;
                        r_st   <= S_WREQ;
                    end
                    3'd3: begin
                        r_word <= i_cd_rdat;
                        r_st   <= S_WREQ;
                    end
                    3'd4: if (i_spu_ack) begin
                        r_half <= !r_half;
                        if (r_half) begin
                            r_word[31:16] <= i_spu_rdat;
                            r_st          <= S_WREQ;
                        end else begin
                            r_word[15:0]  <= i_spu_rdat;
                        end
                    end
                    default: begin
                        r_word <= 32'd0;
                        r_st   <= S_WREQ;
                    end
                endcase
                S_WREQ:  r_st <= S_WWAIT;
                S_WWAIT: if (i_mst_ack) begin
                    // S_ADV and S_WORD in one; not for DMA3, which takes the CD-ROM's
                    // data word without waiting for it, and needs those cycles for the
                    // drive to ready the next, nor for DMA6, which has no device
                    if (w_more && r_ch != 3'd6 && r_ch != 3'd3) begin
                        r_addr <= r_addr + w_step;
                        r_left <= r_left - 17'd1;
                        r_win  <= r_win - 8'd1;
                        r_half <= 1'b0;
                        r_st   <= S_DRD;
                    end else begin
                        r_st   <= S_ADV;
                    end
                end
                // The word is done
                S_ADV: begin
                    r_addr <= r_addr + w_step;
                    r_left <= r_left - 17'd1;
                    r_win  <= r_win - 8'd1;
                    if (r_left != 17'd1) begin
                        if (w_chop && r_win == 8'd1) begin  // the chopping window is over
                            r_madr[r_ch]       <= r_addr + w_step;
                            r_bcr[r_ch][15:0]  <= 16'(r_left - 17'd1);
                            r_cont[r_ch]       <= 1'b1;
                            r_cwin[r_ch]       <= w_cwin;
                            r_st               <= S_REL;
                        end else begin
                            r_st <= S_WORD;
                        end
                    end else case (w_mode)
                        2'd1: begin                 // the block is done
                            r_madr[r_ch]        <= r_addr + w_step;
                            r_bcr[r_ch][31:16]  <= 16'(r_blocks - 17'd1);
                            r_blocks            <= r_blocks - 17'd1;
                            r_left              <= (r_bcr[r_ch][15:0] == 16'd0) ? 17'h10000
                                                                                : {1'b0, r_bcr[r_ch][15:0]};
                            if (w_slice) r_dicr_flag[r_ch] <= 1'b1;
                            r_st                <= (r_blocks == 17'd1) ? S_DONE : S_REL;
                        end
                        2'd2:    r_st <= S_NODE;
                        default: begin
                            if (w_chop) begin       // chopping counts MADR and BCR on
                                r_madr[r_ch]      <= r_addr + w_step;
                                r_bcr[r_ch][15:0] <= 16'd0;
                            end
                            r_st <= S_DONE;
                        end
                    endcase
                end
                S_NODE: begin                       // on to the next node
                    r_madr[r_ch] <= r_next;
                    r_addr       <= {r_next[23:2], 2'b00};
                    if (w_slice) r_dicr_flag[r_ch] <= 1'b1;
                    r_st         <= r_next[23] ? S_DONE : S_REL;
                end
                S_DONE: begin
                    r_chcr[r_ch][24] <= 1'b0;
                    r_cont[r_ch]     <= 1'b0;
                    if (r_dicr_en[r_ch] && r_dicr_master) r_dicr_flag[r_ch] <= 1'b1;
                    r_st <= S_PICK;
                end
                S_REL: begin                        // the CPU's turn
                    o_own <= 1'b0;
                    r_st  <= S_IDLE;
                end
                default: r_st <= S_IDLE;
            endcase
        end
    end

    wire w_unused = &{1'b0, w_ev, w_ev_data, w_done, w_seg};

endmodule : ps1_dma
`default_nettype wire
