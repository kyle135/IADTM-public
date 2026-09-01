//---------------------------------------------------------------------------------------
// File Name: ps1_ram.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   PS1 FPGA
// Description: PS1 Main RAM
//      2 MB of main system RAM, addressed as 524,288 x 32-bit words and
//      mapped at KUSEG 0x00000000 (mirrored at KSEG0/KSEG1). Acts as a
//      synchronous bus slave on the CPU system bus (see ps1.sv for the
//      shared bus signal conventions). Byte-enables allow the R3000A's
//      LB/LH/LW and SB/SH/SW instructions to perform sub-word accesses.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_ram
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System bus clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // CPU system bus (slave)           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sel,          // Chip select (address decoded to this device)
    input  wire  [20:0] i_adr,          // Byte address within RAM, word-aligned (2 MB)
    input  wire  [31:0] i_wdat,         // Write data
    input  wire  [ 3:0] i_byte_en,      // Byte-lane enables for sub-word writes
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [31:0] o_rdat,         // Read data (registered, 1-cycle latency)
    output logic        o_ack           // Access-complete strobe
);

    localparam int WORDS = 524288;

    logic [31:0] r_mem [0:WORDS-1];
    wire         w_access = i_sel && (i_we || i_re);
    wire [18:0]  w_word_adr = i_adr[20:2];

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            o_rdat <= 32'd0;
            o_ack  <= 1'b0;
        end else begin
            o_ack <= w_access;

            if (w_access && i_we) begin
                if (i_byte_en[0]) r_mem[w_word_adr][7:0]   <= i_wdat[7:0];
                if (i_byte_en[1]) r_mem[w_word_adr][15:8]  <= i_wdat[15:8];
                if (i_byte_en[2]) r_mem[w_word_adr][23:16] <= i_wdat[23:16];
                if (i_byte_en[3]) r_mem[w_word_adr][31:24] <= i_wdat[31:24];
            end

            if (w_access && i_re) begin
                o_rdat <= r_mem[w_word_adr];
            end
        end
    end

endmodule : ps1_ram
`default_nettype wire
