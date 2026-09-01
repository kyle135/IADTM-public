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
    // aoR3000 is a BSD-licensed, verified, little-endian R3000A implementation.
    // Its combined Avalon-MM master is adapted to the PS1 simple bus below.
    //-----------------------------------------------------------------------------------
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
    logic [ 1:0] r_bus_state;
    logic        r_read_response_valid;
    logic [31:0] r_read_response_data;

    localparam logic [1:0] S_IDLE     = 2'd0;
    localparam logic [1:0] S_ISSUE    = 2'd1;
    localparam logic [1:0] S_WAIT_ACK = 2'd2;
    localparam logic [1:0] S_RESPONSE = 2'd3;

    assign o_bus_adr     = r_bus_adr;
    assign o_bus_wdat    = r_bus_wdat;
    assign o_bus_byte_en = r_bus_byte_en;
    assign o_bus_we      = r_bus_we && ((r_bus_state == S_ISSUE) || (r_bus_state == S_WAIT_ACK));
    assign o_bus_re      = r_bus_re && ((r_bus_state == S_ISSUE) || (r_bus_state == S_WAIT_ACK));

    // Avalon commands may request up to four words. The PS1 fabric is a one-word,
    // acknowledgement-based bus, so serialize each burst and return each read datum
    // on a separate Avalon response cycle.
    always_ff @(posedge i_clk, negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_bus_adr             <= 32'd0;
            r_bus_wdat            <= 32'd0;
            r_bus_byte_en         <= 4'd0;
            r_words_remaining     <= 3'd0;
            r_bus_we              <= 1'b0;
            r_bus_re              <= 1'b0;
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
                        r_bus_state       <= S_ISSUE;
                    end
                end
                S_ISSUE: r_bus_state <= S_WAIT_ACK;
                S_WAIT_ACK: begin
                    if (i_bus_ack) begin
                        if (r_bus_re) begin
                            r_read_response_data  <= i_bus_rdat;
                            r_read_response_valid <= 1'b1;
                        end
                        r_bus_state <= S_RESPONSE;
                    end
                end
                S_RESPONSE: begin
                    if (r_words_remaining == 3'd1) begin
                        r_bus_we        <= 1'b0;
                        r_bus_re        <= 1'b0;
                        r_bus_state     <= S_IDLE;
                    end else begin
                        r_bus_adr         <= r_bus_adr + 32'd4;
                        r_words_remaining <= r_words_remaining - 3'd1;
                        r_bus_state       <= S_ISSUE;
                    end
                end
                default: r_bus_state <= S_IDLE;
            endcase
        end
    end

    assign o_cop2_reg_adr = 5'd0;
    assign o_cop2_cn      = 1'b0;
    assign o_cop2_wr      = 1'b0;
    assign o_cop2_rd      = 1'b0;
    assign o_cop2_wdat    = 32'd0;
    assign o_cop2_cmd     = 25'd0;
    assign o_cop2_cmd_valid = 1'b0;

    aoR3000 u_aor3000 (
        .clk                 ( i_clk                  ),
        .rst_n               ( i_rst_n                ),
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
