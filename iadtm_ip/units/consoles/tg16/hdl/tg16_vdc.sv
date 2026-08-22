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
    input  wire        i_clk,               // Clock 
    input  wire        i_rst_n,              // Asynchronous Reset (Active Low)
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
    output logic       o_irq1_n             // Interrupt Request 1 (Active Low)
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
    // DMA Control Register Bits             //------------------------------------------
    localparam [7:0] DCR_SATB_START = 8'h01; // DMA Control Register: SATB DMA Start Bit
    localparam [7:0] DCR_VRAM_START = 8'h02; // DMA Control Register: VRAM DMA Start Bit
    localparam [5:0] SATB_DMA_CYCLES = 6'd32;// Number of Cycles for SATB DMA Transfer

    localparam integer VRAM_WORDS = 1 << VRAM_ADR_W;

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    logic [15:0] vram [0:VRAM_WORDS-1];     // Video RAM (VRAM)
    logic [4:0]  r_reg_sel;                 // Selected Register Address
    logic [15:0] r_mawr;                    // Memory Address Write Register
    logic [15:0] r_marr;                    // Memory Address Read Register
    logic [15:0] r_vrr_prefetch;            // Prefetched Data for VRR Register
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

    //-----------------------------------------------------------------------------------
    // Functions and Tasks
    //-----------------------------------------------------------------------------------
    function automatic [VRAM_ADR_W-1:0] vram_index(
        input logic [VRAM_ADR_W-1:0] address
    );
        vram_index = address[VRAM_ADR_W-1:0];
    endfunction

    integer index;
`ifdef VERILATOR
    initial begin
        for (index = 0; index < VRAM_WORDS; index = index + 1)
            vram[index] = 16'h0000;
    end
`endif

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

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_reg_sel <= 5'd0;
            r_mawr <= 16'h0000;
            r_marr <= 16'h0000;
            r_vrr_prefetch <= 16'h0000;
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

            if (r_vram_dma_busy) begin
                if (r_dma_len != 16'd0) begin
                    vram[r_dma_dst[VRAM_ADR_W-1:0]] <=
                        vram[r_dma_src[VRAM_ADR_W-1:0]];
                    r_dma_src <= r_dma_src + 16'd1;
                    r_dma_dst <= r_dma_dst + 16'd1;
                    r_dma_len <= r_dma_len - 16'd1;
                end

                if (r_dma_len == 16'd1)
                    r_vram_dma_busy <= 1'b0;
            end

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
                                r_vrr_prefetch <=
                                    vram[vram_index({i_wdata[6:0], r_marr[7:0]})];
                                r_vrr_first_read <= 1'b1;
                                r_vrr_phase <= 1'b0;
                            end
                            r_byte_phase <= ~r_byte_phase;
                        end

                        REG_VWR: begin
                            if (!r_byte_phase)
                                r_vwr_low_latch <= i_wdata;
                            else begin
                                vram[r_mawr[VRAM_ADR_W-1:0]] <=
                                    {i_wdata, r_vwr_low_latch};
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
                    r_vrr_prefetch <=
                        vram[r_marr[VRAM_ADR_W-1:0] + 1'b1];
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

endmodule : tg16_vdc
`default_nettype wire
