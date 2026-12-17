//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Author: Kyle D. Gilsdorf
//  Description: Parameterised CRC generator / checker.
//               Default configuration = CRC-32 (IEEE 802.3 / Ethernet).
//               Known-good test vector: CRC-32("123456789") = 0xCBF43926
//---------------------------------------------------------------------------------------
`default_nettype none
module crc
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int      CW      = 32,            // CRC register width in bits
    parameter int      DW      = 8,             // Input data word width in bits
    parameter [CW-1:0] POLY    = 32'hEDB88320,  // Polynomial (reflected for CRC-32)
    parameter [CW-1:0] INIT    = {CW{1'b1}},    // Initial accumulator value
    parameter bit      REF_IN  = 1,             // 1 = process input bits LSB-first
    parameter bit      REF_OUT = 1,             // 1 = output is already reflected (no flip)
    parameter [CW-1:0] XOROUT  = {CW{1'b1}}    // Final XOR applied to output
)  (//--------------------------------------//-------------------------------------------
    // Signals                              // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          clk,                   // Clock
    input  wire          rst_n,                  // Active-low synchronous reset
    input  wire          init,                  // Pulse: reset accumulator to INIT
    input  wire [DW-1:0] data_in,               // Input data word
    input  wire          data_valid,            // Strobe: data_in is valid this cycle
    input  wire          data_last,             // Marks last word of message
    output logic [CW-1:0] crc_out,              // Computed CRC
    output logic          crc_valid             // Pulses one cycle after data_last
);

    // -------------------------------------------------------------------------
    // Bit-reflect helper — reverses CW bits
    // -------------------------------------------------------------------------
    function automatic [CW-1:0] bit_reflect;
        input [CW-1:0] x;
        integer j;
    begin
        for (j = 0; j < CW; j++)
            bit_reflect[j] = x[CW-1-j];
    end
    endfunction

    // -------------------------------------------------------------------------
    // Single-word CRC update
    //   REF_IN=1 : bit 0 of data processed first, right-shift with reflected POLY
    //   REF_IN=0 : bit DW-1 of data processed first, left-shift with normal POLY
    // -------------------------------------------------------------------------
    function automatic [CW-1:0] crc_next;
        input [CW-1:0] crc;
        input [DW-1:0] data;
        logic [CW-1:0] c;
        logic           bit_in;
        integer         k;
    begin
        c = crc;
        for (k = 0; k < DW; k++) begin
            bit_in = REF_IN ? data[k] : data[DW-1-k];
            if (REF_IN) begin
                // Reflected algorithm: right-shift
                if (bit_in ^ c[0])
                    c = (c >> 1) ^ POLY;
                else
                    c = c >> 1;
            end else begin
                // Normal algorithm: left-shift
                if (bit_in ^ c[CW-1])
                    c = {c[CW-2:0], 1'b0} ^ POLY;
                else
                    c = {c[CW-2:0], 1'b0};
            end
        end
        crc_next = c;
    end
    endfunction

    // -------------------------------------------------------------------------
    // Accumulator
    // -------------------------------------------------------------------------
    logic [CW-1:0] crc_reg;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            crc_reg   <= INIT;
            crc_valid <= 1'b0;
        end else begin
            crc_valid <= 1'b0;
            if (init) begin
                crc_reg <= INIT;
            end else if (data_valid) begin
                crc_reg <= crc_next(crc_reg, data_in);
                if (data_last)
                    crc_valid <= 1'b1;
            end
        end
    end

    // -------------------------------------------------------------------------
    // Output — REF_OUT controls whether the register is reflected before XOR.
    // For CRC-32 (REF_IN=1, REF_OUT=1) the register is already in reflected
    // form, so no additional flip is needed — just XOR with XOROUT.
    // -------------------------------------------------------------------------
    assign crc_out = REF_OUT ? (crc_reg ^ XOROUT)
                             : (bit_reflect(crc_reg) ^ XOROUT);

endmodule : crc
`default_nettype wire
