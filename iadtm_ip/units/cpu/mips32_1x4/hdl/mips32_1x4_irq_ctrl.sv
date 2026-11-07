//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mips32_1x4_irq_ctrl.sv
//  Module:      mips32_1x4_irq_ctrl
//  Description:
//      Per-core interrupt control and inter-processor interrupt (IPI) registers. The block
//      taps the data bus between the core arbiter and the external data port: accesses to
//      its 256-byte window complete here with no wait states and never reach the external
//      port; all other accesses pass through. Each core has a 16-byte register bank at
//      BASE_ADR + (core * 0x10), and any core can access any bank:
//
//        +0x0  IRQ_MASK     RW    [5:0] external lines routed to this core (reset 0x3F)
//        +0x4  IRQ_STATUS   RO    [5:0] external lines after IRQ_MASK
//        +0x8  IPI_PENDING  RW1C  [7:0] messages pending for this core
//        +0xC  IPI_SET      W1S   [7:0] sets IPI_PENDING bits; reads as zero
//
//      A nonzero IPI_PENDING drives the core's IPI_LINE, ORed with that external line;
//      software masks it with Status.IM. Only byte lane 0 holds register bits, so a store
//      changes a register only when it covers byte 0 of the word. Reserved addresses read
//      as zero and ignore writes.
//
//  Date:        2026-11-07
//---------------------------------------------------------------------------------------
`default_nettype none

module mips32_1x4_irq_ctrl
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      NUM_CORES = 4,       // Number of cores (1 to 16)
    parameter integer      ADR_BITS  = 32,      // Address bus width in bits
    parameter integer      DATA_BITS = 32,      // Data bus width in bits
    parameter logic [31:0] BASE_ADR  = 32'h1FFE_0000, // Window base; 256-byte aligned
    parameter integer      IPI_LINE  = 4        // hw_irq line the IPI drives (0 to 5)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                  i_clk,         // System clock
    input  wire                  i_rst_n,       // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // AHB from the data arbiter                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                  i_m_HSEL,      // Slave select
    input  wire [ADR_BITS-1:0]   i_m_HADDR,     // Address
    input  wire                  i_m_HWRITE,    // Write enable
    input  wire [1:0]            i_m_HTRANS,    // Transfer type
    input  wire [DATA_BITS-1:0]  i_m_HWDATA,    // Write data (data phase)
    output logic [DATA_BITS-1:0] o_m_HRDATA,    // Read data (data phase)
    output logic                 o_m_HREADY,    // Transfer ready
    //------------------------------------------//---------------------------------------
    // AHB to the external data port            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic                 o_s_HSEL,      // Slave select, low in the window
    output logic [1:0]           o_s_HTRANS,    // Transfer type, IDLE in the window
    input  wire [DATA_BITS-1:0]  i_s_HRDATA,    // Read data (data phase)
    input  wire                  i_s_HREADY,    // Transfer ready
    //------------------------------------------//---------------------------------------
    // Interrupts                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [5:0]            i_irq,         // External interrupt lines
    output logic [NUM_CORES-1:0][5:0] o_core_irq // Interrupt lines for each core
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [1:0] HTRANS_IDLE    = 2'b00;  // AHB IDLE transfer type
    localparam integer     WINDOW_BITS    = 8;      // Window size: 256 bytes
    localparam integer     IRQ_LINES      = 6;      // External interrupt lines
    localparam integer     IPI_BITS       = 8;      // Messages per core
    localparam logic [1:0] REG_IRQ_MASK   = 2'd0;   // Word index of IRQ_MASK
    localparam logic [1:0] REG_IRQ_STATUS = 2'd1;   // Word index of IRQ_STATUS
    localparam logic [1:0] REG_IPI_PEND   = 2'd2;   // Word index of IPI_PENDING
    localparam logic [1:0] REG_IPI_SET    = 2'd3;   // Word index of IPI_SET

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [NUM_CORES-1:0][IRQ_LINES-1:0] r_irq_mask;    // IRQ_MASK of each core
    logic [NUM_CORES-1:0][IPI_BITS-1:0]  r_ipi_pending; // IPI_PENDING of each core
    logic                                r_local_dphase;// Window data phase in progress
    logic                                r_ext_dphase;  // External data phase in progress
    logic                                r_wr;          // Window data phase is a write
    logic [WINDOW_BITS-1:2]              r_adr;         // Window data phase word offset

    // Combinational signals
    logic                 c_active;        // Address phase of a transfer
    logic                 c_window_hit;    // Address phase targets the window
    logic                 c_ext_req;       // Address phase targets the external port
    logic                 c_reg_wr;        // Register write completes this cycle
    logic [NUM_CORES-1:0] c_core_sel;      // Data phase targets this core's bank
    logic [1:0]           c_reg_idx;       // Data phase register word index
    logic [31:0]          c_rd_data;       // Data phase register read value

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_active     = i_m_HSEL & i_m_HTRANS[1];
    assign c_window_hit = c_active &
                          (i_m_HADDR[ADR_BITS-1:WINDOW_BITS] ==
                           BASE_ADR[ADR_BITS-1:WINDOW_BITS]);
    assign c_ext_req    = c_active & ~c_window_hit;

    assign o_s_HSEL     = i_m_HSEL & ~c_window_hit;
    assign o_s_HTRANS   = c_window_hit ? HTRANS_IDLE : i_m_HTRANS;

    // The external port can stall both its data phase and an address phase, so a transfer
    // advances only when that port does if it is involved in either. A window data phase
    // that overlaps an external address phase waits with it; its write commits once.
    assign o_m_HREADY   = (r_ext_dphase | c_ext_req) ? i_s_HREADY : 1'b1;
    assign o_m_HRDATA   = r_local_dphase ? DATA_BITS'(c_rd_data) : i_s_HRDATA;
    assign c_reg_wr     = r_local_dphase & r_wr & o_m_HREADY;
    assign c_reg_idx    = r_adr[3:2];

    always_comb begin : REG_READ
        c_rd_data = '0;
        for (int core = 0; core < NUM_CORES; core++) begin
            c_core_sel[core] = (r_adr[WINDOW_BITS-1:4] == 4'(core));
            if (c_core_sel[core]) begin
                case (c_reg_idx)
                    REG_IRQ_MASK:   c_rd_data = 32'(r_irq_mask[core]);
                    REG_IRQ_STATUS: c_rd_data = 32'(i_irq & r_irq_mask[core]);
                    REG_IPI_PEND:   c_rd_data = 32'(r_ipi_pending[core]);
                    default:        c_rd_data = '0;
                endcase
            end
        end
    end : REG_READ

    always_comb begin : CORE_IRQ
        for (int core = 0; core < NUM_CORES; core++) begin
            o_core_irq[core]           = i_irq & r_irq_mask[core];
            o_core_irq[core][IPI_LINE] = (i_irq[IPI_LINE] & r_irq_mask[core][IPI_LINE])
                                         | (|r_ipi_pending[core]);
        end
    end : CORE_IRQ

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : BUS_PHASE
        if (!i_rst_n) begin
            r_local_dphase <= 1'b0;
            r_ext_dphase   <= 1'b0;
            r_wr           <= 1'b0;
            r_adr          <= '0;
        end
        else if (o_m_HREADY) begin
            r_local_dphase <= c_window_hit;
            r_ext_dphase   <= c_ext_req;
            // A store that misses byte 0 of the word touches no register bits
            r_wr           <= i_m_HWRITE & (i_m_HADDR[1:0] == 2'b00);
            r_adr          <= i_m_HADDR[WINDOW_BITS-1:2];
        end
    end : BUS_PHASE

    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            r_irq_mask    <= {NUM_CORES{{IRQ_LINES{1'b1}}}};
            r_ipi_pending <= '0;
        end
        else if (c_reg_wr) begin
            for (int core = 0; core < NUM_CORES; core++) begin
                if (c_core_sel[core]) begin
                    case (c_reg_idx)
                        REG_IRQ_MASK:
                            r_irq_mask[core] <= i_m_HWDATA[IRQ_LINES-1:0];
                        REG_IPI_PEND:
                            r_ipi_pending[core] <= r_ipi_pending[core]
                                                   & ~i_m_HWDATA[IPI_BITS-1:0];
                        REG_IPI_SET:
                            r_ipi_pending[core] <= r_ipi_pending[core]
                                                   | i_m_HWDATA[IPI_BITS-1:0];
                        default: ;
                    endcase
                end
            end
        end
    end : REGISTERS

endmodule : mips32_1x4_irq_ctrl
`default_nettype wire
