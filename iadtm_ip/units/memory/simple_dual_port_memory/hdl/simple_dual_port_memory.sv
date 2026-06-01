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
//     - RESET_RDAT     : 1 = i_rstn synchronously clears o_rdat to 0 (SYNC_READ=1 only).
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
    parameter bit       REGISTERED    = 1,     // 1: registered (1-cycle) read; 0: combinational read
    parameter bit       RESET_RDAT    = 0,     // 1: i_rstn synchronously clears o_rdat (REGISTERED=1 only)
    parameter           MEM_INIT_FILE = ""     // non-empty string => $readmemh path; empty (default) => zero-init in sim only (untyped to keep OpenROAD's slang/sv2v frontend happy)
)  (//----------------------------------//--------------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire                     i_clk,      // Clock
    input  wire                     i_rstn,     // Active-low synchronous reset; only effective when RESET_RDAT=1 && REGISTERED=1
    //----------------------------------//--------------------------------------------------
    // Write Interface                  // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire [$clog2(N)-1:0]     i_wadr,     // Write address
    input  wire                     i_wena,     // Write enable
    input  wire [(D+7)/8-1:0]       i_wstrb,    // Per-byte write strobes (assert all-ones for whole-word write)
    input  wire [D-1:0]             i_wdat,     // Write data bus
    //----------------------------------//--------------------------------------------------
    // Read Interface                   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire [$clog2(N)-1:0]     i_radr,     // Read address
    input  wire                     i_rena,     // Read enable (gates output register when SYNC_READ=1)
    output reg  [D-1:0]             o_rdat      // Read data bus
);

    localparam int B = (D + 7) / 8;     // Byte-enable width

    //-------------------------------------------------------------------------------------
    // Memory array
    //-------------------------------------------------------------------------------------
    reg [D-1:0] mem [0:N-1];

    //-------------------------------------------------------------------------------------
    // Memory initialisation
    //   - MEM_INIT_FILE != "" => $readmemh runs at elaboration (synth + sim).
    //   - MEM_INIT_FILE == "" => zero-init only in simulation (synthesis sees nothing).
    //-------------------------------------------------------------------------------------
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

    //-------------------------------------------------------------------------------------
    // Write port (per-byte enabled)
    //-------------------------------------------------------------------------------------
    always @(posedge i_clk) begin
        if (i_wena) begin
            for (int b = 0; b < B; b = b + 1) begin
                if (i_wstrb[b])
                    mem[i_wadr][b*8 +: 8] <= i_wdat[b*8 +: 8];
            end
        end
    end

    //-------------------------------------------------------------------------------------
    // Read port
    //
    // NOTE: REGISTERED and RESET_RDAT are compile-time parameters; synthesis
    // constant-folds the if-branches and eliminates dead paths. Keeping the
    // registered path as a flat always block (no nested generate) allows
    // OpenROAD's synthesis frontend to infer a memory primitive
    // (ORFS_PRESERVE_MEMORIES=1) rather than expanding every bit to a
    // flip-flop.
    //-------------------------------------------------------------------------------------
    generate
        if (REGISTERED) begin : gen_registered_read
            always @(posedge i_clk) begin
                if (RESET_RDAT && !i_rstn)
                    o_rdat <= {D{1'b0}};
                else if (i_rena)
                    o_rdat <= mem[i_radr];
            end
        end else begin : gen_combinational_read
            always_comb begin
                o_rdat = mem[i_radr];
            end
        end
    endgenerate

endmodule : simple_dual_port_memory
`default_nettype wire
