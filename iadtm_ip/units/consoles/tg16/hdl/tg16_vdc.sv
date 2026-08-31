//---------------------------------------------------------------------------------------
// File Name: tg16_vdc.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Video Display Controller (VDC) Module
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_vdc
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter integer VRAM_ADR_W = 15       // VRAM Address Width (Number of Address Bits)
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        i_clk,               // Clock (CPU/Master Domain)
    input  wire        i_rst_n,              // Asynchronous Reset (Active Low, Master Domain)
    input  wire        i_pixel_clk,         // Pixel Clock (Raster Engine Domain)
    input  wire        i_pixel_rst_n,        // Asynchronous Reset (Active Low, Pixel Domain)
    //--------------------------------------//-------------------------------------------
    // VDC Signals                          // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        i_cs,                // Chip Select (Active High)
    input  wire        i_write,             //  Write Enable (Active High)
    input  wire [VRAM_ADR_W-1:0] i_adr,     // Address Bus
    input  wire [7:0]  i_wdata,             // Write Data Bus
    input  wire        i_hsync_stb,         // HSync Strobe (Active High)
    input  wire        i_vblank_stb,        // VBlank Strobe (Active High)
    output logic [7:0] o_rdat,              // Read Data Bus
    output logic       o_irq1_n,            // Interrupt Request 1 (Active Low)
    //--------------------------------------//-------------------------------------------
    // Raster Read Port (Pixel Clock Domain) // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [VRAM_ADR_W-1:0] i_raster_adr, // Raster-Side VRAM Read Address
    input  wire        i_raster_ena,        // Raster-Side VRAM Read Enable
    output wire [15:0] o_raster_rdat,       // Raster-Side VRAM Read Data (1-Cycle Latency)
    //--------------------------------------//-------------------------------------------
    // Background Scroll/Map Signals        // Descriptions
    //--------------------------------------//-------------------------------------------
    output logic [9:0] o_scroll_x,          // Background Scroll X (BXR), Master Domain
    output logic [9:0] o_scroll_y,          // Background Scroll Y (BYR), Master Domain
    output logic [1:0] o_bat_size,          // Background Tilemap Size (MWR), Master Domain
    output logic [15:0] o_sat_base          // SAT Base Address (DVSSR), Master Domain
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    // Register Addresses                    //------------------------------------------
    localparam [4:0] REG_MAWR = 5'd0;        // Memory Address Write Register
    localparam [4:0] REG_MARR = 5'd1;        // Memory Address Read Register
    localparam [4:0] REG_VWR  = 5'd2;        // Memory Data Write Register
    localparam [4:0] REG_VRR  = 5'd3;        // Memory Data Read Register
    localparam [4:0] REG_RR   = 5'd4;        // Raster Register
    localparam [4:0] REG_CR   = 5'd5;        // Control Register
    localparam [4:0] REG_RCR  = 5'd6;        // Raster Compare Register
    localparam [4:0] REG_DVSSR = 5'd7;       // Display Vertical Sync Start Register
    localparam [4:0] REG_DCR  = 5'd8;        // DMA Control Register
    localparam [4:0] REG_SOUR = 5'd9;        // DMA Source Address Register
    localparam [4:0] REG_DESR = 5'd10;       // DMA Destination Address Register
    localparam [4:0] REG_LENR = 5'd11;       // DMA Length Register
    localparam [4:0] REG_BXR  = 5'd12;       // Background Scroll X Register
    localparam [4:0] REG_BYR  = 5'd13;       // Background Scroll Y Register
    localparam [4:0] REG_MWR  = 5'd14;       // Background Map Width Register
    // DMA Control Register Bits             //------------------------------------------
    localparam [7:0] DCR_SATB_START = 8'h01; // DMA Control Register: SATB DMA Start Bit
    localparam [7:0] DCR_VRAM_START = 8'h02; // DMA Control Register: VRAM DMA Start Bit
    localparam [5:0] SATB_DMA_CYCLES = 6'd32;// Number of Cycles for SATB DMA Transfer

    localparam integer VRAM_WORDS = 1 << VRAM_ADR_W;

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    logic [4:0]  r_reg_sel;                 // Selected Register Address
    logic [15:0] r_mawr;                    // Memory Address Write Register
    logic [15:0] r_marr;                    // Memory Address Read Register
    logic [15:0] r_vrr_prefetch;            // Prefetched Data for VRR Register
    logic        r_vrr_prefetch_pending;    // A Port-A Prefetch Read is Outstanding
    logic [7:0]  r_vwr_low_latch;           // Low Byte Latch for VWR Register
    logic [7:0]  r_vrr_rdat;                // Read Data for VRR Register
    logic        r_byte_phase;              // Byte Phase for Register Access (0=Low Byte, 1=High Byte)
    logic        r_rd_phase;                // Read Phase for VRR Register (0=First Read, 1=Second Read)
    logic        r_vrr_phase;               // VRR Register Phase (0=First Read, 1=Second Read)
    logic        r_vrr_first_read;          // Flag to Indicate First Read of VRR Register
    logic        r_irq_pending;             // Flag to Indicate Pending Interrupt Request
    logic [7:0]  r_status;                  // Status Register
    logic [7:0]  r_cr;                      // Control Register
    logic [8:0]  r_raster;                  // Raster Register
    logic [8:0]  r_rcr;                     // Raster Compare Register
    logic [15:0] r_dvssr;                   // Display Vertical Sync Start Register
    logic [7:0]  r_dcr;                     // DMA Control Register
    logic [15:0] r_dma_src;                 // DMA Source Address Register
    logic [15:0] r_dma_dst;                 // DMA Destination Address Register
    logic [15:0] r_dma_len;                 // DMA Length Register
    logic        r_satb_dma_busy;           // Flag to Indicate SATB DMA Transfer in Progress
    logic [5:0]  r_satb_dma_count;          // Counter for SATB DMA Transfer Cycles
    logic        r_vram_dma_busy;           // Flag to Indicate VRAM DMA Transfer in Progress
    logic        r_dma_phase;               // VRAM DMA Micro-Phase (0=Read Source, 1=Write Destination)
    logic [9:0]  r_bxr;                     // Background Scroll X Register
    logic [9:0]  r_byr;                     // Background Scroll Y Register
    logic [1:0]  r_mwr;                     // Background Map Width Register

    // Port A (CPU-Side) Drive Signals       //------------------------------------------
    logic [VRAM_ADR_W-1:0] w_a_adr;         // Port A Address
    logic        w_a_wena;                  // Port A Write Enable
    logic [15:0] w_a_wdat;                  // Port A Write Data
    wire  [15:0] w_a_rdat;                  // Port A Read Data (1-Cycle Latency, READ_FIRST)
    wire         w_vwr_complete_trig;       // VWR High-Byte Write Completes This Cycle
    wire         w_marr_prefetch_trig;      // MARR High-Byte Write Triggers a Prefetch Read
    wire         w_vrr_readahead_trig;      // VRR Continuing Read Triggers a Read-Ahead
    wire         w_prefetch_trig;           // Either Prefetch Trigger is Active
    logic [VRAM_ADR_W-1:0] w_prefetch_adr;  // Address for the Prefetch/Read-Ahead Trigger

    //-----------------------------------------------------------------------------------
    // Functions and Tasks
    //-----------------------------------------------------------------------------------
    function automatic [VRAM_ADR_W-1:0] vram_index(
        input logic [VRAM_ADR_W-1:0] address
    );
        vram_index = address[VRAM_ADR_W-1:0];
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_rdat = 8'h00;
        if (i_cs && !i_write) begin
            if (!i_adr)
                o_rdat = r_status;
            else begin
                case (r_reg_sel)
                    REG_RR: begin
                        if (!r_rd_phase)
                            o_rdat = r_raster[7:0];
                        else
                            o_rdat = {7'd0, r_raster[8]};
                    end
                    REG_VRR: o_rdat = r_vrr_rdat;
                    default: o_rdat = 8'h00;
                endcase
            end
        end
    end

    assign o_irq1_n = ~r_irq_pending;
    assign o_scroll_x = r_bxr;
    assign o_scroll_y = r_byr;
    assign o_bat_size = r_mwr;
    assign o_sat_base = r_dvssr;

    // Port A request classification. Priority: an in-flight VRAM DMA owns the
    // port exclusively (matches real hardware stalling CPU-side VRAM access
    // while a DMA is active); otherwise a completing VWR write; otherwise a
    // MARR/VRR prefetch read. The memory primitive is a registered (1-cycle,
    // READ_FIRST) port, so a read issued this cycle is only valid on o_ardat
    // the *next* cycle -- r_vrr_prefetch_pending tracks that latency.
    assign w_vwr_complete_trig  = i_cs && i_write && i_adr && (r_reg_sel == REG_VWR) && r_byte_phase;
    assign w_marr_prefetch_trig = i_cs && i_write && i_adr && (r_reg_sel == REG_MARR) && r_byte_phase;
    assign w_vrr_readahead_trig = i_cs && !i_write && i_adr && (r_reg_sel == REG_VRR) &&
                                   !r_vrr_first_read && r_vrr_phase;
    assign w_prefetch_trig = w_marr_prefetch_trig || w_vrr_readahead_trig;

    always_comb begin
        w_prefetch_adr = {VRAM_ADR_W{1'b0}};
        if (w_marr_prefetch_trig)
            w_prefetch_adr = vram_index({i_wdata[6:0], r_marr[7:0]});
        else if (w_vrr_readahead_trig)
            w_prefetch_adr = vram_index(r_marr[VRAM_ADR_W-1:0] + 1'b1);
    end

    always_comb begin
        w_a_adr  = {VRAM_ADR_W{1'b0}};
        w_a_wena = 1'b0;
        w_a_wdat = 16'h0000;

        if (r_vram_dma_busy) begin
            if (!r_dma_phase) begin
                w_a_adr = vram_index(r_dma_src[VRAM_ADR_W-1:0]);
            end
            else begin
                w_a_adr  = vram_index(r_dma_dst[VRAM_ADR_W-1:0]);
                w_a_wena = 1'b1;
                w_a_wdat = w_a_rdat;
            end
        end
        else if (w_vwr_complete_trig) begin
            w_a_adr  = vram_index(r_mawr[VRAM_ADR_W-1:0]);
            w_a_wena = 1'b1;
            w_a_wdat = {i_wdata, r_vwr_low_latch};
        end
        else if (w_prefetch_trig) begin
            w_a_adr = w_prefetch_adr;
        end
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_reg_sel <= 5'd0;
            r_mawr <= 16'h0000;
            r_marr <= 16'h0000;
            r_vrr_prefetch <= 16'h0000;
            r_vrr_prefetch_pending <= 1'b0;
            r_vwr_low_latch <= 8'h00;
            r_vrr_rdat <= 8'h00;
            r_byte_phase <= 1'b0;
            r_rd_phase <= 1'b0;
            r_vrr_phase <= 1'b0;
            r_vrr_first_read <= 1'b1;
            r_irq_pending <= 1'b0;
            r_status <= 8'h00;
            r_cr <= 8'h01;
            r_raster <= 9'd0;
            r_rcr <= 9'd0;
            r_dvssr <= 16'h0000;
            r_dcr <= 8'h00;
            r_dma_src <= 16'h0000;
            r_dma_dst <= 16'h0000;
            r_dma_len <= 16'h0000;
            r_satb_dma_busy <= 1'b0;
            r_satb_dma_count <= 6'd0;
            r_vram_dma_busy <= 1'b0;
            r_dma_phase <= 1'b0;
            r_bxr <= 10'd0;
            r_byr <= 10'd0;
            r_mwr <= 2'd0;
        end
        else begin
            if (i_hsync_stb)
                r_raster <= r_raster + 9'd1;

            if (i_vblank_stb)
                r_raster <= 9'd0;

            if (r_satb_dma_busy) begin
                if (r_satb_dma_count == 6'd0)
                    r_satb_dma_busy <= 1'b0;
                else
                    r_satb_dma_count <= r_satb_dma_count - 6'd1;
            end

            // VRAM DMA: 2 cycles per word (Phase 0 issues the source read on
            // Port A; Phase 1 writes the just-registered read data to the
            // destination). A single physical port can't present two
            // different addresses in one cycle, so the old single-cycle
            // behavioral "vram[dst] <= vram[src]" becomes this micro-sequence.
            if (r_vram_dma_busy) begin
                if (!r_dma_phase) begin
                    r_dma_phase <= 1'b1;
                end
                else begin
                    r_dma_phase <= 1'b0;
                    if (r_dma_len != 16'd0) begin
                        r_dma_src <= r_dma_src + 16'd1;
                        r_dma_dst <= r_dma_dst + 16'd1;
                        r_dma_len <= r_dma_len - 16'd1;
                        if (r_dma_len == 16'd1)
                            r_vram_dma_busy <= 1'b0;
                    end
                    else begin
                        r_vram_dma_busy <= 1'b0;
                    end
                end
            end

            // Port-A prefetch capture: the read issued last cycle (tagged by
            // r_vrr_prefetch_pending) is valid on w_a_rdat this cycle.
            r_vrr_prefetch_pending <= w_prefetch_trig;
            if (r_vrr_prefetch_pending)
                r_vrr_prefetch <= w_a_rdat;

            r_status[0] <= 1'b0;
            r_status[1] <= ~(r_satb_dma_busy | r_vram_dma_busy);
            r_status[2] <= r_irq_pending;
            r_status[3] <= r_satb_dma_busy;
            r_status[4] <= r_vram_dma_busy;
            r_status[7:5] <= 3'b000;

            if (i_vblank_stb && r_cr[0])
                r_irq_pending <= 1'b1;

            if (i_hsync_stb && (r_raster == r_rcr) && r_cr[1])
                r_irq_pending <= 1'b1;

            if (i_cs && !i_write && !i_adr) begin
                r_status[0] <= 1'b1;
                r_irq_pending <= 1'b0;
            end

            if (i_cs && i_write) begin
                if (!i_adr) begin
                    r_reg_sel <= i_wdata[4:0];
                    r_byte_phase <= 1'b0;
                    r_rd_phase <= 1'b0;
                    r_vrr_phase <= 1'b0;
                    r_vrr_first_read <= 1'b1;
                end
                else begin
                    case (r_reg_sel)
                        REG_MAWR: begin
                            if (!r_byte_phase)
                                r_mawr[7:0] <= i_wdata;
                            else
                                r_mawr[15:8] <= i_wdata;
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_MARR: begin
                            if (!r_byte_phase)
                                r_marr[7:0] <= i_wdata;
                            else begin
                                r_marr[15:8] <= i_wdata;
                                r_vrr_first_read <= 1'b1;
                                r_vrr_phase <= 1'b0;
                            end
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_VWR: begin
                            if (!r_byte_phase)
                                r_vwr_low_latch <= i_wdata;
                            else begin
                                r_mawr <= r_mawr + 16'd1;
                            end
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_CR: begin
                            r_cr <= i_wdata;
                            r_byte_phase <= 1'b0;
                        end

                        REG_RCR: begin
                            if (!r_byte_phase)
                                r_rcr[7:0] <= i_wdata;
                            else
                                r_rcr[8] <= i_wdata[0];
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_DVSSR: begin
                            if (!r_byte_phase)
                                r_dvssr[7:0] <= i_wdata;
                            else
                                r_dvssr[15:8] <= i_wdata;
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_DCR: begin
                            r_dcr <= i_wdata;
                            if ((i_wdata & DCR_SATB_START) != 8'h00 && !r_satb_dma_busy) begin
                                r_satb_dma_busy <= 1'b1;
                                r_satb_dma_count <= SATB_DMA_CYCLES;
                            end

                            if ((i_wdata & DCR_VRAM_START) != 8'h00 && !r_vram_dma_busy && (r_dma_len != 16'd0)) begin
                                r_vram_dma_busy <= 1'b1;
                                r_dma_phase <= 1'b0;
                            end
                            r_byte_phase <= 1'b0;
                        end

                        REG_SOUR: begin
                            if (!r_byte_phase)
                                r_dma_src[7:0] <= i_wdata;
                            else
                                r_dma_src[15:8] <= i_wdata;
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_DESR: begin
                            if (!r_byte_phase)
                                r_dma_dst[7:0] <= i_wdata;
                            else
                                r_dma_dst[15:8] <= i_wdata;
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_LENR: begin
                            if (!r_byte_phase)
                                r_dma_len[7:0] <= i_wdata;
                            else
                                r_dma_len[15:8] <= i_wdata;
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_BXR: begin
                            if (!r_byte_phase)
                                r_bxr[7:0] <= i_wdata;
                            else
                                r_bxr[9:8] <= i_wdata[1:0];
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_BYR: begin
                            if (!r_byte_phase)
                                r_byr[7:0] <= i_wdata;
                            else
                                r_byr[9:8] <= i_wdata[1:0];
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_MWR: begin
                            r_mwr <= i_wdata[1:0];
                            r_byte_phase <= 1'b0;
                        end

                        default: begin
                            r_byte_phase <= 1'b0;
                        end
                    endcase
                end
            end

            if (i_cs && !i_write && i_adr && r_reg_sel == REG_VRR) begin
                if (r_vrr_first_read) begin
                    r_vrr_rdat <= r_vrr_prefetch[7:0];
                    r_vrr_first_read <= 1'b0;
                    r_vrr_phase <= 1'b1;
                end
                else if (r_vrr_phase) begin
                    r_vrr_rdat <= r_vrr_prefetch[15:8];
                    r_marr <= r_marr + 16'd1;
                    r_vrr_phase <= 1'b0;
                end
                else begin
                    r_vrr_rdat <= r_vrr_prefetch[7:0];
                    r_vrr_phase <= 1'b1;
                end
            end

            if (i_cs && !i_write && i_adr && r_reg_sel == REG_RR)
                r_rd_phase <= ~r_rd_phase;
        end
    end

    //-----------------------------------------------------------------------------------
    // Module Instantiations
    //-----------------------------------------------------------------------------------
    true_dual_port_memory
    #(  //---------------------------------//--------------------------------------------
        // Parameters                      // Descriptions
        //---------------------------------//--------------------------------------------
        .D          ( 16                ), // Data Width
        .N          ( VRAM_WORDS        ), // Number of Entries
        .A          ( VRAM_ADR_W        ), // Address Width
        .REGISTERED ( 1'b1              )) // Registered Output
    u_vram                                 //-------------------------------------------
    (   //---------------------------------//-------------------------------------------
        // Port A: CPU/DMA Access          // Size & Descriptions
        //---------------------------------//-------------------------------------------
        .i_aclk     ( i_clk             ), // [ 1] Clock
        .i_arst_n    ( i_rst_n            ), // [ 1] Asynchronous Reset (Active Low)
        .i_aadr     ( w_a_adr           ), // [A] Address
        .i_aena     ( 1'b1              ), // [ 1] Enable
        .i_awena    ( w_a_wena          ), // [ 1] Write Enable
        .i_awstrb   ( 2'b11             ), // [ 2] Write Strobe
        .i_awdat    ( w_a_wdat          ), // [16] Write Data
        .o_ardat    ( w_a_rdat          ), // [16] Read Data
        //---------------------------------//--------------------------------------------
        // Port B: Raster-Side Read        // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .i_bclk     ( i_pixel_clk       ), // [ 1] Clock (Pixel/Raster Engine Domain)
        .i_brst_n    ( i_pixel_rst_n      ), // [ 1] Asynchronous Reset (Active Low)
        .i_badr     ( i_raster_adr      ), // [A] Address
        .i_bena     ( i_raster_ena      ), // [ 1] Enable
        .i_bwena    ( 1'b0              ), // [ 1] Write Enable (Read-Only Port)
        .i_bwstrb   ( 2'b00             ), // [ 2] Write Strobe
        .i_bwdat    ( 16'h0000          ), // [16] Write Data (Unused)
        .o_brdat    ( o_raster_rdat     ));// [16] Read Data

endmodule : tg16_vdc
`default_nettype wire
