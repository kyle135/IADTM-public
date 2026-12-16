//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        apb_register_bank.sv
//  Module:      apb_register_bank
//  Description:
//      Generic APB4 register bank for peripherals and accelerators: identification,
//      capabilities, an interrupt block, and NREG general 32-bit registers, with byte
//      strobes, zero wait states and an error for an unmapped address.
//
//      Map (byte offsets; PADDR[1:0] is ignored):
//        0x00 ID          RO   ID parameter
//        0x04 CAP         RO   CAP parameter
//        0x08 IRQ_STATUS  W1C  latched events; i_irq_event sets, writing 1 clears
//        0x0C IRQ_ENABLE  RW   events that drive o_irq
//        0x10 IRQ_RAW     RO   i_irq_event as it is now
//        0x14-0x1C       reserved: read 0, writes ignored, no error
//        0x20 + 4*i   REG[i], i < NREG
//      Anything else is unmapped: PSLVERR in the access phase; a read returns 0 and a
//      write changes nothing.
//
//      REG[i] bit b is software-owned when WMASK[i][b] is set: it resets to
//      RESET[i][b], a write with the byte's PSTRB set loads it, and o_reg shows it.
//      Otherwise the bit is hardware-owned: it reads i_hw[i][b] and writes do not
//      touch it. o_wr[i] pulses for one clock after an access phase writes REG[i]
//      (whatever its strobes), so a register can act as a command. IRQ_STATUS bit k
//      is set by i_irq_event[k] (a level: set every clock it is high) and cleared by
//      writing 1; a set in the same clock as a clear wins. o_irq = |(STATUS & ENABLE),
//      registered from the state.
//
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_register_bank
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer           A     = 12,     // PADDR width in bits (>= 8)
    parameter integer           NREG  = 4,      // General registers, 1 or more
    parameter integer           NIRQ  = 1,      // Interrupt events, 1-32
    parameter logic [31:0]      ID    = 32'h0,  // Read at 0x00
    parameter logic [31:0]      CAP   = 32'h0,  // Read at 0x04
    parameter logic [NREG*32-1:0] RESET = '0,   // REG[i] reset value: RESET[i*32 +: 32]
    parameter logic [NREG*32-1:0] WMASK = '1    // REG[i] software-owned bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                 i_clk,          // PCLK
    input  wire                 i_rst_n,        // PRESETn, active-low synchronous
    //------------------------------------------//---------------------------------------
    // APB4 slave                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                 i_psel,         // Select
    input  wire                 i_penable,      // Access phase
    input  wire                 i_pwrite,       // Write
    input  wire  [A-1:0]        i_paddr,        // Byte address
    input  wire  [31:0]         i_pwdata,       // Write data
    input  wire  [3:0]          i_pstrb,        // Write byte strobes
    output logic                o_pready,       // Ready (always: no wait states)
    output logic [31:0]         o_prdata,       // Read data
    output logic                o_pslverr,      // Error: unmapped address
    //------------------------------------------//---------------------------------------
    // Hardware side                            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [NREG*32-1:0]  o_reg,          // REG[i] software-owned bits (0 elsewhere)
    output logic [NREG-1:0]     o_wr,           // REG[i] written (one-clock pulse)
    input  wire  [NREG*32-1:0]  i_hw,           // REG[i] hardware-owned bits
    input  wire  [NIRQ-1:0]     i_irq_event,    // Interrupt events (level)
    output logic                o_irq           // Enabled pending interrupt
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [A-1:0] ADR_ID      = A'('h00);
    localparam logic [A-1:0] ADR_CAP     = A'('h04);
    localparam logic [A-1:0] ADR_STATUS  = A'('h08);
    localparam logic [A-1:0] ADR_ENABLE  = A'('h0C);
    localparam logic [A-1:0] ADR_RAW     = A'('h10);
    localparam logic [A-1:0] ADR_REG     = A'('h20);
    localparam logic [A-1:0] ADR_REG_END = A'('h20 + 4 * NREG);  // first byte past REG

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [NREG*32-1:0] r_reg;                  // Software-owned register bits
    logic [NREG-1:0]    r_wr;                   // Write pulses
    logic [NIRQ-1:0]    r_status;               // IRQ_STATUS
    logic [NIRQ-1:0]    r_enable;               // IRQ_ENABLE
    logic               r_irq;                  // o_irq

    // Combinational signals
    logic [A-1:0]       c_adr;                  // Word-aligned address
    logic               c_access;               // Access phase
    logic               c_wr;                   // Write access
    logic               c_in_reg;               // Address in REG[]
    logic [A-1:0]       c_reg_off;              // Offset into REG[]
    logic               c_mapped;               // Address is in the map
    logic [31:0]        c_bmask;                // PSTRB as a bit mask
    logic [NIRQ-1:0]    c_status_next;          // IRQ_STATUS after this clock

    // Wire / connectivity signals
    wire                w_unused;               // PADDR[1:0]: word registers only

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_unused  = &{1'b0, i_paddr[1:0]};
    assign c_adr     = {i_paddr[A-1:2], 2'b00};
    assign c_access  = i_psel && i_penable;
    assign c_wr      = c_access && i_pwrite;
    assign c_in_reg  = (c_adr >= ADR_REG) && (c_adr < ADR_REG_END);
    assign c_reg_off = c_adr - ADR_REG;
    assign c_mapped  = (c_adr < ADR_REG) || c_in_reg;
    assign c_bmask   = {{8{i_pstrb[3]}}, {8{i_pstrb[2]}}, {8{i_pstrb[1]}}, {8{i_pstrb[0]}}};

    assign o_pready  = 1'b1;
    assign o_pslverr = c_access && !c_mapped;
    assign o_reg     = r_reg;
    assign o_wr      = r_wr;
    assign o_irq     = r_irq;

    always_comb begin : READ_MUX
        o_prdata = '0;
        if (i_psel && !i_pwrite) begin
            unique case (1'b1)
                (c_adr == ADR_ID):     o_prdata = ID;
                (c_adr == ADR_CAP):    o_prdata = CAP;
                (c_adr == ADR_STATUS): o_prdata = 32'(r_status);
                (c_adr == ADR_ENABLE): o_prdata = 32'(r_enable);
                (c_adr == ADR_RAW):    o_prdata = 32'(i_irq_event);
                c_in_reg: begin
                    for (int i = 0; i < NREG; i++)
                        if (c_reg_off == A'(4 * i))
                            o_prdata = (r_reg[i*32 +: 32] &  WMASK[i*32 +: 32])
                                     | (i_hw[i*32 +: 32]  & ~WMASK[i*32 +: 32]);
                end
                default: o_prdata = '0;
            endcase
        end
    end : READ_MUX

    always_comb begin : IRQ_NEXT
        c_status_next = r_status;
        if (c_wr && (c_adr == ADR_STATUS))
            c_status_next = r_status & ~NIRQ'(i_pwdata & c_bmask);
        c_status_next = c_status_next | i_irq_event;
    end : IRQ_NEXT

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            r_reg    <= RESET & WMASK;
            r_wr     <= '0;
            r_status <= '0;
            r_enable <= '0;
            r_irq    <= 1'b0;
        end
        else begin
            r_wr <= '0;
            if (c_wr && c_in_reg) begin
                for (int i = 0; i < NREG; i++) begin
                    if (c_reg_off == A'(4 * i)) begin
                        r_reg[i*32 +: 32] <= ((r_reg[i*32 +: 32] & ~c_bmask)
                                           |  (i_pwdata & c_bmask)) & WMASK[i*32 +: 32];
                        r_wr[i]           <= 1'b1;
                    end
                end
            end
            if (c_wr && (c_adr == ADR_ENABLE))
                r_enable <= (r_enable & ~NIRQ'(c_bmask)) | NIRQ'(i_pwdata & c_bmask);
            r_status <= c_status_next;
            r_irq    <= |(c_status_next & ((c_wr && (c_adr == ADR_ENABLE))
                                ? ((r_enable & ~NIRQ'(c_bmask)) | NIRQ'(i_pwdata & c_bmask))
                                : r_enable));
        end
    end : REGISTERS

endmodule : apb_register_bank
`default_nettype wire
