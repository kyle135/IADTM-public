//---------------------------------------------------------------------------------------
// File Name: ps1_cpu.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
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
    // aoR3000 is a BSD-licensed, verified, little-endian R3000A implementation. Its
    // options make it the PS1's CPU (LSI CW33300): no TLB, no data cache, the R3000A
    // load delay slot (MFC0 included), HI/LO writes that replace a running multiply or
    // divide, PRId 2, the cache-control register running the instruction cache, and
    // COP2 transfers on the GTE port below (SR.CU2 set).
    // Its combined Avalon-MM master is adapted to the PS1 simple bus below, except for
    // the scratchpad and the cache-control register, which this module serves itself
    // and never puts on the external bus.
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] SCRATCHPAD_BASE = 32'h1F80_0000;   // 1 KB data scratchpad
    localparam logic [31:0] CACHE_CONTROL   = 32'hFFFE_0130;   // kseg2, untranslated

    logic [31:0] w_avm_adr;
    logic [31:0] w_avm_wdat;
    logic [ 3:0] w_avm_byte_en;
    logic [ 2:0] w_avm_burst_count;
    logic        w_avm_we;
    logic        w_avm_re;
    logic [31:0] r_bus_adr;
    logic [31:0] r_bus_wdat;
    logic [ 3:0] r_bus_byte_en;
    logic [ 2:0] r_words_remaining;
    logic        r_bus_we;
    logic        r_bus_re;
    logic        r_internal;
    logic [ 1:0] r_bus_state;
    logic        r_read_response_valid;
    logic [31:0] r_read_response_data;
    logic [31:0] w_cache_control;
    logic [31:0] r_spad_rdat;
    logic [ 7:0] r_spad0 [0:255];
    logic [ 7:0] r_spad1 [0:255];
    logic [ 7:0] r_spad2 [0:255];
    logic [ 7:0] r_spad3 [0:255];

    localparam logic [1:0] S_IDLE     = 2'd0;
    localparam logic [1:0] S_ISSUE    = 2'd1;
    localparam logic [1:0] S_WAIT_ACK = 2'd2;
    localparam logic [1:0] S_RESPONSE = 2'd3;

    // aoR3000 hands over physical addresses: kuseg, kseg0 and kseg1 already masked to
    // 29 bits, kseg2 as is. The PS1 reaches the scratchpad only through kuseg and kseg0;
    // a kseg1 access goes to the bus, but the masked address cannot tell kseg1 apart, so
    // here it reaches the scratchpad too.
    function automatic logic is_scratchpad(input logic [31:0] adr);
        return adr[31:10] == SCRATCHPAD_BASE[31:10];
    endfunction

    function automatic logic is_internal(input logic [31:0] adr);
        return is_scratchpad(adr) || ({adr[31:2], 2'b00} == CACHE_CONTROL);
    endfunction

    wire         w_bus_active  = (r_bus_state == S_ISSUE) || (r_bus_state == S_WAIT_ACK);
    wire         w_spad_write  = (r_bus_state == S_ISSUE) && r_internal && r_bus_we && is_scratchpad(r_bus_adr);
    wire [ 7:0]  w_spad_index  = r_bus_adr[9:2];
    wire [31:0]  w_internal_rdat = is_scratchpad(r_bus_adr) ? r_spad_rdat : w_cache_control;

    assign o_bus_adr     = r_bus_adr;
    assign o_bus_wdat    = r_bus_wdat;
    assign o_bus_byte_en = r_bus_byte_en;
    assign o_bus_we      = r_bus_we && !r_internal && w_bus_active;
    assign o_bus_re      = r_bus_re && !r_internal && w_bus_active;

    // Avalon commands may request up to four words. The PS1 fabric is a one-word,
    // acknowledgement-based bus, so serialize each burst and return each read datum
    // on a separate Avalon response cycle. Internal targets acknowledge themselves.
    always_ff @(posedge i_clk, negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_bus_adr             <= 32'd0;
            r_bus_wdat            <= 32'd0;
            r_bus_byte_en         <= 4'd0;
            r_words_remaining     <= 3'd0;
            r_bus_we              <= 1'b0;
            r_bus_re              <= 1'b0;
            r_internal            <= 1'b0;
            r_bus_state           <= S_IDLE;
            r_read_response_valid <= 1'b0;
            r_read_response_data  <= 32'd0;
        end else begin
            r_read_response_valid <= 1'b0;

            case (r_bus_state)
                S_IDLE: begin
                    if (w_avm_we || w_avm_re) begin
                        r_bus_adr         <= w_avm_adr;
                        r_bus_wdat        <= w_avm_wdat;
                        r_bus_byte_en     <= w_avm_byte_en;
                        r_words_remaining <= w_avm_burst_count;
                        r_bus_we          <= w_avm_we;
                        r_bus_re          <= w_avm_re;
                        r_internal        <= is_internal(w_avm_adr);
                        r_bus_state       <= S_ISSUE;
                    end
                end
                S_ISSUE: r_bus_state <= S_WAIT_ACK;
                S_WAIT_ACK: begin
                    if (i_bus_ack || r_internal) begin
                        if (r_bus_re) begin
                            r_read_response_data  <= r_internal ? w_internal_rdat : i_bus_rdat;
                            r_read_response_valid <= 1'b1;
                        end
                        r_bus_state <= S_RESPONSE;
                    end
                end
                S_RESPONSE: begin
                    if (r_words_remaining == 3'd1) begin
                        r_bus_we        <= 1'b0;
                        r_bus_re        <= 1'b0;
                        r_internal      <= 1'b0;
                        r_bus_state     <= S_IDLE;
                    end else begin
                        r_bus_adr         <= r_bus_adr + 32'd4;
                        r_words_remaining <= r_words_remaining - 3'd1;
                        r_internal        <= is_internal(r_bus_adr + 32'd4);
                        r_bus_state       <= S_ISSUE;
                    end
                end
                default: r_bus_state <= S_IDLE;
            endcase
        end
    end

    // The cache-control register (0xFFFE0130) lives in aoR3000, which takes a store to it
    // as the store executes and acts on bit 11 (instruction cache enable) and bit 2 (tag
    // test: with SR.IsC set, a store invalidates the instruction-cache line it addresses).
    // Its stores still arrive here, and are acknowledged; loads read aoR3000's copy.

    // Scratchpad: one byte-wide memory per lane, unreset, so it maps to block RAM. The
    // read is registered during S_ISSUE and used in S_WAIT_ACK.
    always_ff @(posedge i_clk) begin
        if (w_spad_write && r_bus_byte_en[0]) r_spad0[w_spad_index] <= r_bus_wdat[7:0];
        if (w_spad_write && r_bus_byte_en[1]) r_spad1[w_spad_index] <= r_bus_wdat[15:8];
        if (w_spad_write && r_bus_byte_en[2]) r_spad2[w_spad_index] <= r_bus_wdat[23:16];
        if (w_spad_write && r_bus_byte_en[3]) r_spad3[w_spad_index] <= r_bus_wdat[31:24];
        r_spad_rdat <= {r_spad3[w_spad_index], r_spad2[w_spad_index],
                        r_spad1[w_spad_index], r_spad0[w_spad_index]};
    end

    aoR3000 #(
        .TLB_ENABLE          ( 0                      ),
        .DATA_CACHE_ENABLE   ( 0                      ),
        .LOAD_DELAY_SLOT     ( 1                      ),
        .MULDIV_REPLACE      ( 1                      ),
        .PRID                ( 32'h0000_0002          ),
        .CACHE_CONTROL       ( 1                      ),
        .COP2_ENABLE         ( 1                      )
    ) u_aor3000 (
        .clk                 ( i_clk                  ),
        .rst_n               ( i_rst_n                ),
        .cache_control       ( w_cache_control        ),
        .cop2_reg_adr        ( o_cop2_reg_adr         ),
        .cop2_cn             ( o_cop2_cn              ),
        .cop2_wr             ( o_cop2_wr              ),
        .cop2_rd             ( o_cop2_rd              ),
        .cop2_wdat           ( o_cop2_wdat            ),
        .cop2_rdat           ( i_cop2_rdat            ),
        .cop2_cmd            ( o_cop2_cmd             ),
        .cop2_cmd_valid      ( o_cop2_cmd_valid       ),
        .cop2_busy           ( i_cop2_busy            ),
        .interrupt_vector    ( {5'b00000, i_irq}      ),
        .avm_address         ( w_avm_adr               ),
        .avm_writedata       ( w_avm_wdat              ),
        .avm_byteenable      ( w_avm_byte_en           ),
        .avm_burstcount      ( w_avm_burst_count       ),
        .avm_write           ( w_avm_we                ),
        .avm_read            ( w_avm_re                ),
        .avm_waitrequest     ( r_bus_state != S_IDLE   ),
        .avm_readdatavalid   ( r_read_response_valid   ),
        .avm_readdata        ( r_read_response_data    )
    );

endmodule : ps1_cpu
`default_nettype wire
