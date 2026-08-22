`default_nettype none
//---------------------------------------------------------------------------------------
// Module:   simple_dual_port_memory
// Description:
//   Single-clock simple dual-port memory. One write port and one read port sharing
//   a common clock.
//
//   Features:
//     - SYNC_READ      : 1 = registered (1-cycle) read; 0 = combinational read.
//     - i_wstrb        : per-byte write strobes ((D+7)/8 bits wide). Assert all-ones
//                        for a whole-word write; assert a subset to merge a byte-level
//                        update without a read-modify-write at the caller. Requires
//                        D to be a multiple of 8.
//     - RESET_RDAT     : 1 = i_rst_n synchronously clears o_rdat to 0 (SYNC_READ=1 only).
//                        0 = no reset port effect; matches vendor BRAM read-port primitive.
//     - MEM_INIT_FILE  : non-empty string => `$readmemh` loads memory contents at
//                        elaboration. Empty (default) => mem is zero-initialised in
//                        simulation; uninitialised at power-up on real silicon, matching
//                        vendor BRAM behaviour.
//---------------------------------------------------------------------------------------
module simple_dual_port_memory
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int       D             = 32,    // Data bus width in bits (multiple of 8 when using i_wstrb < all-ones)
    parameter int       N             = 1024,  // Number of elements in the RAM
    parameter int       A             = 10,    // Address width; 10 matches the default N=1024
    parameter bit       REGISTERED    = 1,     // 1: registered (1-cycle) read; 0: combinational read
    parameter bit       RESET_RDAT    = 0,     // 1: i_rst_n synchronously clears o_rdat (REGISTERED=1 only)
    parameter           MEM_INIT_FILE = ""     // non-empty string => $readmemh path; empty (default) => zero-init in sim only (untyped to keep OpenROAD's slang/sv2v frontend happy)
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
    input  wire [(D+7)/8-1:0]       i_wstrb,    // Per-byte write strobes (assert all-ones for whole-word write)
    input  wire [D-1:0]             i_wdat,     // Write data bus
    //----------------------------------//--------------------------------------------------
    // Read Interface                   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire [A-1:0]             i_radr,     // Read address
    input  wire                     i_rena,     // Read enable (gates output register when SYNC_READ=1)
    output reg  [D-1:0]             o_rdat      // Read data bus
);

    localparam int B = (D + 7) / 8;     // Byte-enable width

    //-------------------------------------------------------------------------------------
    // Memory array
    //-------------------------------------------------------------------------------------
    (* ram_style = "block" *) reg [D-1:0] mem [0:N-1];

    generate
`ifdef SKY130_SRAM
        if (D == 32 && N == 1024 && REGISTERED && !RESET_RDAT && MEM_INIT_FILE == "") begin : gen_sky130_sram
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
        end else begin : gen_inferred_memory
`else
        if (1) begin : gen_inferred_memory
`endif
            // MEM_INIT_FILE == "" initializes only simulation, not synthesized storage.
            initial begin
                if (MEM_INIT_FILE != "") begin
                    $readmemh(MEM_INIT_FILE, mem);
                end
                // synthesis translate_off
                else begin
                    for (int i = 0; i < N; i++)
                        mem[i] = {D{1'b0}};
                end
                // synthesis translate_on
            end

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

            if (REGISTERED) begin : gen_registered_read
                always @(posedge i_clk) begin
                    if (RESET_RDAT && !i_rst_n)
                        o_rdat <= {D{1'b0}};
                    else if (i_rena)
                        o_rdat <= mem[i_radr];
                end
            end else begin : gen_combinational_read
                always_comb begin
                    o_rdat = mem[i_radr];
                end
            end
        end
    endgenerate

endmodule : simple_dual_port_memory
`default_nettype wire
