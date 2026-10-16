`default_nettype none
//---------------------------------------------------------------------------------------
// Module:   simple_dual_port_memory
// Description:
//   Single-clock simple dual-port memory. One write port and one read port sharing
//   a common clock.
//
//   Features:
//     - REGISTERED     : 1 = registered (1-cycle) read; 0 = combinational read.
//     - i_wstrb        : per-byte write strobes ((DW+7)/8 bits wide). Assert all-ones
//                        for a whole-word write; assert a subset to merge a byte-level
//                        update without a read-modify-write at the caller. Requires
//                        DW to be a multiple of 8.
//     - RESET_RDAT     : 1 = i_rst_n synchronously clears o_rdat to 0 (REGISTERED=1 only).
//                        0 = no reset port effect; matches vendor BRAM read-port primitive.
//     - MEM_INIT_FILE  : non-empty string => `$readmemh` loads memory contents at
//                        elaboration. Empty (default) => mem is zero-initialised in
//                        simulation; uninitialised at power-up on real silicon, matching
//                        vendor BRAM behaviour.
//     - DW / DR        : asymmetric port widths. The write port is DW bits wide, the read
//                        port DR bits wide (both default to D). The array is stored in
//                        words of the narrower width; the wider port covers several
//                        consecutive narrow words, the lowest narrow word in the least
//                        significant bits (the Xilinx BRAM layout). DW and DR must be
//                        integer multiples of one another. N counts write words, so the
//                        read side has N*DW/DR words and an AR-bit read address. The
//                        MEM_INIT_FILE words are the narrow storage words.
//     - READ_STRB      : 1 = i_rstrb read byte enables. Bytes of o_rdat whose enable is
//                        low read as zero (registered and combinational read alike).
//     - INJECT_PORT    : 1 = i_einj_mask is XORed into the data read from the array
//                        (before the byte enables and the output register). The stored
//                        data is not changed, so a later read without the mask is clean.
//                        Meant for self-test of ECC and error-handling logic in
//                        production builds.
//     - IMPLEMENTATION : "RTL" = inferred memory.
//                        "ALTERA"  = altsyncram DUAL_PORT; needs DW=DR=D (a multiple of 8).
//                        "XILINX"  = RAMB16_S9_S9 (port A writes, port B reads); needs DW=DR=9,
//                        A<=11 and uses only i_wstrb[0].
//                        Both vendor paths need REGISTERED=1, RESET_RDAT=0, no MEM_INIT_FILE,
//                        READ_STRB=0 and INJECT_PORT=0, and read old data on a same-address
//                        write.
//                        "SKY130_SRAM" = four OpenRAM sky130_sram_1kbyte_1rw1r_32x256_8
//                        macros. The macro path needs DW=DR=32, N=1024, A=10, REGISTERED=1,
//                        RESET_RDAT=0, no MEM_INIT_FILE, READ_STRB=0 and INJECT_PORT=0.
//                        The default is "SKY130_SRAM" when the SKY130_SRAM define is set,
//                        else "RTL".
//---------------------------------------------------------------------------------------
module simple_dual_port_memory
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int       D             = 32,    // Data bus width in bits (multiple of 8 when using i_wstrb < all-ones)
    parameter int       N             = 1024,  // Number of elements in the RAM (write words)
    parameter int       A             = 10,    // Write address width; 10 matches the default N=1024
    parameter bit       REGISTERED    = 1,     // 1: registered (1-cycle) read; 0: combinational read
    parameter bit       RESET_RDAT    = 0,     // 1: i_rst_n synchronously clears o_rdat (REGISTERED=1 only)
    parameter           MEM_INIT_FILE = "",    // non-empty string => $readmemh path; empty (default) => zero-init in sim only (untyped to keep OpenROAD's slang/sv2v frontend happy)
    parameter int       DW            = D,     // Write data width in bits
    parameter int       DR            = D,     // Read data width in bits
    parameter int       AR            = (DW == DR) ? A : $clog2((N * DW) / DR), // Read address width
    parameter bit       READ_STRB     = 0,     // 1: i_rstrb read byte enables
    parameter bit       INJECT_PORT   = 0,     // 1: i_einj_mask XORed into the read data
    // IMPLEMENTATION: "RTL" | "ALTERA" | "XILINX" | "SKY130_SRAM"; untyped to keep OpenROAD's slang/sv2v frontend happy.
`ifdef SKY130_SRAM
    parameter           IMPLEMENTATION = "SKY130_SRAM"
`else
    parameter           IMPLEMENTATION = "RTL"
`endif
)  (//----------------------------------//--------------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire                     i_clk,      // Clock
    input  wire                     i_rst_n,     // Active-low synchronous reset; only effective when RESET_RDAT=1 && REGISTERED=1
    //----------------------------------//--------------------------------------------------
    // Write Interface                  // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire [A-1:0]             i_wadr,     // Write address
    input  wire                     i_wena,     // Write enable
    input  wire [(DW+7)/8-1:0]      i_wstrb,    // Per-byte write strobes (assert all-ones for whole-word write)
    input  wire [DW-1:0]            i_wdat,     // Write data bus
    //----------------------------------//--------------------------------------------------
    // Read Interface                   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire [AR-1:0]            i_radr,     // Read address
    input  wire                     i_rena,     // Read enable (gates output register when REGISTERED=1)
    input  wire [(DR+7)/8-1:0]      i_rstrb,    // Per-byte read enables (READ_STRB=1; ignored otherwise)
    input  wire [DR-1:0]            i_einj_mask,// Error-injection mask XORed into the read data (INJECT_PORT=1; ignored otherwise)
    output reg  [DR-1:0]            o_rdat      // Read data bus
);

    localparam int B  = (DW + 7) / 8;                 // Write byte-enable width
    localparam int RB = (DR + 7) / 8;                 // Read byte-enable width
    localparam int DM = (DW < DR) ? DW : DR;          // Storage word width (the narrower port)
    localparam int RW = DW / DM;                      // Storage words per write word
    localparam int RR = DR / DM;                      // Storage words per read word
    localparam int NM = N * RW;                       // Storage words

    //-------------------------------------------------------------------------------------
    // Memory array
    //-------------------------------------------------------------------------------------
    (* ram_style = "block" *) reg [DM-1:0] mem [0:NM-1];

    // Read-data shaping: error injection first, then the byte enables, so a disabled byte
    // always reads zero.
    function automatic [DR-1:0] shape(input [DR-1:0] d, input [RB-1:0] st, input [DR-1:0] inj);
        reg [DR-1:0] x;
        integer      i;
        begin
            x = d;
            if (INJECT_PORT) x = x ^ inj;
            if (READ_STRB) begin
                for (i = 0; i < DR; i = i + 1)
                    if (!st[i / 8]) x[i] = 1'b0;
            end
            shape = x;
        end
    endfunction

    generate
        if (IMPLEMENTATION == "SKY130_SRAM" && DW == 32 && DR == 32 && N == 1024 && A == 10 && REGISTERED &&
            !RESET_RDAT && MEM_INIT_FILE == "" && !READ_STRB && !INJECT_PORT) begin : gen_sky130_sram
            wire [31:0] bank_rdat [0:3];
            wire [3:0]  read_bank_select  = 4'b0001 << i_radr[9:8];
            wire [3:0]  write_bank_select = 4'b0001 << i_wadr[9:8];
            reg  [1:0]  read_bank;
            reg  [7:0]  read_addr;

            always @(posedge i_clk) begin
                if (i_rena) begin
                    read_bank <= i_radr[9:8];
                    read_addr <= i_radr[7:0];
                end
            end

            always @* begin
                o_rdat = bank_rdat[read_bank];
            end

            for (genvar bank = 0; bank < 4; bank = bank + 1) begin : gen_bank
                sky130_sram_1kbyte_1rw1r_32x256_8 ram (
                    .clk0   (i_clk),
                    .csb0   (!(i_wena && write_bank_select[bank])),
                    .web0   (1'b0),
                    .wmask0 (i_wstrb),
                    .addr0  (i_wadr[7:0]),
                    .din0   (i_wdat),
                    .dout0  (),
                    .clk1   (i_clk),
                    .csb1   (i_rena ? !read_bank_select[bank] : read_bank != bank),
                    .addr1  (i_rena ? i_radr[7:0] : read_addr),
                    .dout1  (bank_rdat[bank])
                );
            end
        end else if (IMPLEMENTATION == "RTL") begin : gen_inferred_memory
            // MEM_INIT_FILE == "" initializes only simulation, not synthesized storage.
            initial begin
                if (MEM_INIT_FILE != "") begin
                    $readmemh(MEM_INIT_FILE, mem);
                end
                // synthesis translate_off
                else begin
                    for (int i = 0; i < NM; i++)
                        mem[i] = {DM{1'b0}};
                end
                // synthesis translate_on
            end

            // Write port
            if (DW == DR) begin : gen_symmetric_write
                if (B == 1) begin : gen_whole_word_write
                    always @(posedge i_clk) begin
                        if (i_wena && i_wstrb[0])
                            mem[i_wadr] <= i_wdat;
                    end
                end else begin : gen_byte_write
                    always @(posedge i_clk) begin
                        if (i_wena) begin
                        for (int b = 0; b < B; b = b + 1) begin
                            if (i_wstrb[b])
                                mem[i_wadr][b*8 +: 8] <= i_wdat[b*8 +: 8];
                        end
                        end
                    end
                end
            end else begin : gen_asymmetric_write
                // The write word covers RW storage words, lowest address in the LSBs.
                always @(posedge i_clk) begin
                    if (i_wena) begin
                        for (int k = 0; k < RW; k = k + 1) begin
                            if (DM % 8 == 0) begin
                                for (int jj = 0; jj < DM / 8; jj = jj + 1)
                                    if (i_wstrb[k * (DM / 8) + jj])
                                        mem[i_wadr * RW + k][jj*8 +: 8] <= i_wdat[k*DM + jj*8 +: 8];
                            end else begin
                                if (i_wstrb[0])
                                    mem[i_wadr * RW + k] <= i_wdat[k*DM +: DM];
                            end
                        end
                    end
                end
            end

            // Read port: the read word covers RR storage words, lowest address in the LSBs.
            reg [DR-1:0] w_rd_raw;
            always_comb begin
                for (int k = 0; k < RR; k = k + 1)
                    w_rd_raw[k*DM +: DM] = mem[i_radr * RR + k];
            end

            if (REGISTERED) begin : gen_registered_read
                always @(posedge i_clk) begin
                    if (RESET_RDAT && !i_rst_n)
                        o_rdat <= {DR{1'b0}};
                    else if (i_rena)
                        o_rdat <= shape(w_rd_raw, i_rstrb, i_einj_mask);
                end
            end else begin : gen_combinational_read
                always_comb begin
                    o_rdat = shape(w_rd_raw, i_rstrb, i_einj_mask);
                end
            end
        end else if (IMPLEMENTATION == "ALTERA") begin : gen_altera
            if (DW == D && DR == D && D % 8 == 0 && REGISTERED && !RESET_RDAT &&
                MEM_INIT_FILE == "" && !READ_STRB && !INJECT_PORT) begin : gen_primitive
                altsyncram
                #(  .operation_mode                      ( "DUAL_PORT"    ), // Simple dual port: port A writes, port B reads
                    .width_a                             ( D              ), // Write data width in bits
                    .widthad_a                           ( A              ), // Write address width in bits
                    .numwords_a                          ( N              ), // Number of write words
                    .width_byteena_a                     ( D / 8          ), // One write strobe per byte
                    .width_b                             ( D              ), // Read data width in bits
                    .widthad_b                           ( A              ), // Read address width in bits
                    .numwords_b                          ( N              ), // Number of read words
                    .address_reg_b                       ( "CLOCK0"       ), // Read address registered on the single clock
                    .outdata_reg_b                       ( "UNREGISTERED" ), // Address register gives the 1-cycle read latency
                    .read_during_write_mode_mixed_ports  ( "OLD_DATA"     )) // Same-address read returns the old data
                ram_inst
                (   .clock0         ( i_clk   ),
                    .address_a      ( i_wadr  ),
                    .wren_a         ( i_wena  ),
                    .byteena_a      ( i_wstrb ),
                    .data_a         ( i_wdat  ),
                    .address_b      ( i_radr  ),
                    .rden_b         ( i_rena  ),
                    .q_b            ( o_rdat  ));
            end else begin : gen_bad_cfg
                initial $error("simple_dual_port_memory: ALTERA needs DW=DR=D (multiple of 8), REGISTERED=1, RESET_RDAT=0, empty MEM_INIT_FILE, READ_STRB=0, INJECT_PORT=0");
            end
        end else if (IMPLEMENTATION == "XILINX") begin : gen_xilinx
            if (DW == 9 && DR == 9 && A <= 11 && REGISTERED && !RESET_RDAT &&
                MEM_INIT_FILE == "" && !READ_STRB && !INJECT_PORT) begin : gen_primitive
                wire [7:0] w_xilinx_rdat;
                wire       w_xilinx_parity;

                assign o_rdat = {w_xilinx_parity, w_xilinx_rdat};

                RAMB16_S9_S9
                #(  .WRITE_MODE_A ( "READ_FIRST" ),
                    .WRITE_MODE_B ( "READ_FIRST" ))
                ram_inst
                (   .CLKA         ( i_clk                      ),
                    .ENA          ( i_wena                     ),
                    .SSRA         ( 1'b0                       ),
                    .WEA          ( i_wena && i_wstrb[0]       ),
                    .ADDRA        ( {{(11-A){1'b0}}, i_wadr}   ),
                    .DIA          ( i_wdat[7:0]                ),
                    .DIPA         ( i_wdat[8]                  ),
                    .DOA          (                            ),
                    .DOPA         (                            ),
                    .CLKB         ( i_clk                      ),
                    .ENB          ( i_rena                     ),
                    .SSRB         ( 1'b0                       ),
                    .WEB          ( 1'b0                       ),
                    .ADDRB        ( {{(11-A){1'b0}}, i_radr}   ),
                    .DIB          ( 8'h00                      ),
                    .DIPB         ( 1'b0                       ),
                    .DOB          ( w_xilinx_rdat              ),
                    .DOPB         ( w_xilinx_parity            ));
            end else begin : gen_bad_cfg
                initial $error("simple_dual_port_memory: XILINX needs DW=DR=9, A<=11, REGISTERED=1, RESET_RDAT=0, empty MEM_INIT_FILE, READ_STRB=0, INJECT_PORT=0");
            end
        end else if (IMPLEMENTATION == "SKY130_SRAM") begin : gen_bad_cfg
            initial $error("simple_dual_port_memory: SKY130_SRAM needs DW=DR=32, N=1024, A=10, REGISTERED=1, RESET_RDAT=0, empty MEM_INIT_FILE, READ_STRB=0, INJECT_PORT=0");
        end else begin : gen_bad_implementation
            initial $error("simple_dual_port_memory: unknown IMPLEMENTATION \"%s\" (RTL, ALTERA, XILINX or SKY130_SRAM)", IMPLEMENTATION);
        end
    endgenerate

endmodule : simple_dual_port_memory
`default_nettype wire
