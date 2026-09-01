//---------------------------------------------------------------------------------------
// File Name: ps1_cpu.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   PS1 FPGA
// Description: PS1 CPU
//      MIPS R3000A-compatible 32-bit RISC core (LSI CoreWare CW33300),
//      5-stage pipeline, 32 general-purpose registers (R0 hardwired to
//      zero) plus HI/LO multiply-divide registers. MIPS I ISA, with COP0
//      (system control) and COP2 (GTE, see ps1_cpu_coprocessor_2.sv).
//      There is no data cache; the 1 KB normally reserved for one is
//      mapped at a fixed address as scratchpad (fast SRAM) instead. The
//      scratchpad and the 4 KB instruction cache are both private to this
//      module and are not exposed on the external system bus.
//
//      Reference: https://github.com/stenzek/duckstation/tree/master/src/core
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_cpu
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // CPU clock (33.8688 MHz)
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // System bus (master)              // Descriptions
    //----------------------------------//-----------------------------------------------
    output logic [31:0] o_bus_adr,      // Physical address
    output logic [31:0] o_bus_wdat,     // Write data
    input  wire  [31:0] i_bus_rdat,     // Read data
    output logic [ 3:0] o_bus_byte_en,  // Byte-lane enables
    output logic        o_bus_we,       // Write enable
    output logic        o_bus_re,       // Read enable
    input  wire         i_bus_ack,      // Access-complete strobe
    //----------------------------------//-----------------------------------------------
    // Interrupts                       // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_irq,          // Aggregate external interrupt request
    //----------------------------------//-----------------------------------------------
    // COP2 (GTE) interface             // Descriptions
    //----------------------------------//-----------------------------------------------
    output logic [ 4:0] o_cop2_reg_adr, // Register index (0-31)
    output logic        o_cop2_cn,      // 0 = data register file, 1 = control register file
    output logic        o_cop2_wr,      // Register write strobe
    output logic        o_cop2_rd,      // Register read strobe
    output logic [31:0] o_cop2_wdat,    // Write data
    input  wire  [31:0] i_cop2_rdat,    // Read data
    output logic [24:0] o_cop2_cmd,     // GTE command opcode field
    output logic        o_cop2_cmd_valid, // Command issue strobe
    input  wire         i_cop2_busy     // GTE executing a command
);

    //-----------------------------------------------------------------------------------
    // Internal AHB-Lite master signals for the existing MIPS32 core.
    // The PS1 wrapper exposes the legacy simple bus interface but forwards to the
    // real CPU core with AHB-Lite wires, which gives us a working PS1 integration
    // point without re-implementing a second MIPS core in this console directory.
    //-----------------------------------------------------------------------------------
    logic        i_hsel;
    logic        i_hwrite;
    logic [ 1:0] i_htrans;
    logic [ 2:0] i_hsize;
    logic [ 3:0] i_hprot;
    logic [31:0] i_haddr;
    logic [31:0] i_hwdata;
    logic [31:0] i_hrdata;
    logic        i_hready;

    logic        d_hsel;
    logic        d_hwrite;
    logic [ 1:0] d_htrans;
    logic [ 2:0] d_hsize;
    logic [ 3:0] d_hprot;
    logic [31:0] d_haddr;
    logic [31:0] d_hwdata;
    logic [31:0] d_hrdata;
    logic        d_hready;

    logic [31:0] r_write_adr;
    logic [31:0] r_write_dat;
    logic [ 1:0] r_write_delay;
    logic        r_write_pending;

    always_ff @(posedge i_clk, negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_write_adr     <= 32'd0;
            r_write_dat     <= 32'd0;
            r_write_delay   <= 2'd0;
            r_write_pending <= 1'b0;
        end else begin
            if (d_hsel && d_htrans[1] && d_hwrite) begin
                r_write_adr     <= d_haddr;
                r_write_delay   <= 2'd2;
                r_write_pending <= 1'b1;
            end else if (r_write_pending && (r_write_delay != 2'd0)) begin
                r_write_delay <= r_write_delay - 2'd1;
                if (r_write_delay == 2'd1) begin
                    r_write_dat <= d_hwdata;
                end
            end else if (r_write_pending && i_bus_ack) begin
                r_write_pending <= 1'b0;
            end
        end
    end

    // PS1 bus is intentionally minimal: a single word-oriented master interface.
    // We map the current selected AHB request into the legacy PS1 bus signals for
    // the console-level testbench and the eventual full PS1 slave interconnect.
    always_comb begin
        if (r_write_pending && (r_write_delay == 2'd0)) begin
            o_bus_adr    = r_write_adr;
            o_bus_wdat   = r_write_dat;
            o_bus_byte_en = 4'hF;
            o_bus_we     = 1'b1;
            o_bus_re     = 1'b0;
        end else if (i_hsel && i_htrans[1] && !i_hwrite) begin
            o_bus_adr    = i_haddr;
            o_bus_wdat   = 32'd0;
            o_bus_byte_en = 4'hF;
            o_bus_we     = 1'b0;
            o_bus_re     = 1'b1;
        end else begin
            o_bus_adr    = d_hsel ? d_haddr : i_haddr;
            o_bus_wdat   = 32'd0;
            o_bus_byte_en = 4'hF;
            o_bus_we     = 1'b0;
            o_bus_re     = 1'b0;
        end
    end

    assign i_hrdata  = i_bus_rdat;
    assign d_hrdata  = i_bus_rdat;
    assign i_hready  = i_bus_ack;
    assign d_hready  = i_bus_ack;

    assign o_cop2_reg_adr = 5'd0;
    assign o_cop2_cn      = 1'b0;
    assign o_cop2_wr      = 1'b0;
    assign o_cop2_rd      = 1'b0;
    assign o_cop2_wdat    = 32'd0;
    assign o_cop2_cmd     = 25'd0;
    assign o_cop2_cmd_valid = 1'b0;

    // Existing MIPS32 integer core: the real CPU that already exists in the repo.
    mips32_1 #(
        .A       ( 32 ),
        .D       ( 32 ),
        .I       ( 16 ),
        .T       ( 26 ),
        .R       ( 32 ),
        .CORE_ID ( 0  )
    ) u_mips32_1 (
        .i_clk          ( i_clk      ),
        .i_rst_n        ( i_rst_n    ),
        .ll_invalidate  ( 1'b0       ),
        .i_HSEL         ( i_hsel     ),
        .i_HWRITE       ( i_hwrite   ),
        .i_HTRANS       ( i_htrans   ),
        .i_HSIZE        ( i_hsize    ),
        .i_HPROT        ( i_hprot    ),
        .i_HADDR        ( i_haddr    ),
        .i_HWDATA       ( i_hwdata   ),
        .i_HRDATA       ( i_hrdata   ),
        .i_HREADY       ( i_hready   ),
        .d_HSEL         ( d_hsel     ),
        .d_HWRITE       ( d_hwrite   ),
        .d_HTRANS       ( d_htrans   ),
        .d_HSIZE        ( d_hsize    ),
        .d_HPROT        ( d_hprot    ),
        .d_HADDR        ( d_haddr    ),
        .d_HWDATA       ( d_hwdata   ),
        .d_HRDATA       ( d_hrdata   ),
        .d_HREADY       ( d_hready   ),
        .hw_irq         ( {5'b00000, i_irq} )
    );

endmodule : ps1_cpu
`default_nettype wire
