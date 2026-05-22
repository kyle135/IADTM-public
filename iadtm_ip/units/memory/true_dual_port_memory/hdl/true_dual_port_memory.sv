`default_nettype none
//---------------------------------------------------------------------------------------
// Module:   true_dual_port_memory
// Description:
//   Symmetric true dual-port memory. Two independent ports — A and B — each with
//   its own clock, sync reset, address, chip-enable, write-enable, byte-strobes,
//   write-data, and read-data. Either port can read OR write any address on its
//   own clock edge. Maps cleanly onto Xilinx RAMB18E1/RAMB36E1 and Intel M20K/M10K
//   in true-dual-port mode; in the open-source flows (§9) the array is preserved
//   as a single $mem_v2 cell whose two ports attach to i_aclk and i_bclk.
//
//   Read-during-write semantics: READ_FIRST. If port X writes address A while
//   port X reads address A on the same cycle, the read register receives the
//   PREVIOUS value of mem[A] (the new write is not yet visible). For port-A
//   write vs port-B read of the same address on overlapping clock edges, the
//   read port sees old or new data depending on relative edge ordering — the
//   integrator must ensure mutual exclusion or accept the race.
//
//   Concurrent writes to the same address from both ports is a hardware
//   collision and the resulting stored value is undefined. The integrator must
//   prevent this.
//
//   Features:
//     - i_{a,b}wstrb     : per-byte write strobes ((D+7)/8 bits wide).
//     - RESET_RDAT       : 1 = i_{a,b}rstn synchronously clears o_{a,b}rdat to 0;
//                          0 = no reset port effect (BRAM-style read port).
//     - MEM_INIT_FILE    : non-empty string => `$readmemh` loads memory contents
//                          at elaboration. Empty (default) => zero-init in sim only.
//---------------------------------------------------------------------------------------
module true_dual_port_memory
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int       D             = 32,    // Data bus width in bits (multiple of 8 when byte strobes are used)
    parameter int       N             = 1024,  // Number of elements in the RAM
    parameter bit       RESET_RDAT    = 0,     // 1: i_{a,b}rstn synchronously clears o_{a,b}rdat
    parameter           MEM_INIT_FILE = ""     // non-empty => $readmemh path; empty => zero-init in sim only
)  (//----------------------------------//--------------------------------------------------
    // Port A                           // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire                     i_aclk,     // Port A clock
    input  wire                     i_arstn,    // Port A active-low synchronous reset (read register; only effective when RESET_RDAT=1)
    input  wire [$clog2(N)-1:0]     i_aadr,     // Port A address
    input  wire                     i_aena,     // Port A clock enable (gates both read and write)
    input  wire                     i_awena,    // Port A write enable (when i_aena=1)
    input  wire [(D+7)/8-1:0]       i_awstrb,   // Port A per-byte write strobes
    input  wire [D-1:0]             i_awdat,    // Port A write data bus
    output reg  [D-1:0]             o_ardat,    // Port A read data bus (READ_FIRST)
    //----------------------------------//--------------------------------------------------
    // Port B                           // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire                     i_bclk,     // Port B clock
    input  wire                     i_brstn,    // Port B active-low synchronous reset (read register; only effective when RESET_RDAT=1)
    input  wire [$clog2(N)-1:0]     i_badr,     // Port B address
    input  wire                     i_bena,     // Port B clock enable (gates both read and write)
    input  wire                     i_bwena,    // Port B write enable (when i_bena=1)
    input  wire [(D+7)/8-1:0]       i_bwstrb,   // Port B per-byte write strobes
    input  wire [D-1:0]             i_bwdat,    // Port B write data bus
    output reg  [D-1:0]             o_brdat     // Port B read data bus (READ_FIRST)
);

    // Internal write-strobe geometry. For byte-aligned widths (D a multiple
    // of 8 and >= 8) keep the historical per-byte slicing; for narrower or
    // non-aligned widths fall back to a single whole-word strobe so the
    // mem[..][b*BW +: BW] selects stay in range. The port-level strobe is
    // still (D+7)/8 wide, but only i_awstrb[0] is consulted when B == 1.
    localparam int BW = (D >= 8 && (D % 8) == 0) ? 8 : D;
    localparam int B  = D / BW;

    //-------------------------------------------------------------------------------------
    // Memory array
    //-------------------------------------------------------------------------------------
    reg [D-1:0] mem [0:N-1];

    //-------------------------------------------------------------------------------------
    // Memory initialisation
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
    // Port A (i_aclk domain) — READ_FIRST: read register captures mem[i_aadr] BEFORE the
    // write commits, then the per-byte write updates mem[i_aadr]. NBA semantics handle
    // the ordering: both updates fire at the end of the time slot, but the read pulls
    // from the OLD mem[] contents.
    //-------------------------------------------------------------------------------------
    generate
        if (RESET_RDAT) begin : gen_a_with_reset
            always @(posedge i_aclk) begin
                if (!i_arstn)
                    o_ardat <= {D{1'b0}};
                else if (i_aena) begin
                    o_ardat <= mem[i_aadr];
                    if (i_awena) begin
                        for (int b = 0; b < B; b = b + 1) begin
                            if (i_awstrb[b])
                                mem[i_aadr][b*BW +: BW] <= i_awdat[b*BW +: BW];
                        end
                    end
                end
            end
        end else begin : gen_a_no_reset
            always @(posedge i_aclk) begin
                if (i_aena) begin
                    o_ardat <= mem[i_aadr];
                    if (i_awena) begin
                        for (int b = 0; b < B; b = b + 1) begin
                            if (i_awstrb[b])
                                mem[i_aadr][b*BW +: BW] <= i_awdat[b*BW +: BW];
                        end
                    end
                end
            end
        end
    endgenerate

    //-------------------------------------------------------------------------------------
    // Port B (i_bclk domain) — same READ_FIRST pattern.
    //-------------------------------------------------------------------------------------
    generate
        if (RESET_RDAT) begin : gen_b_with_reset
            always @(posedge i_bclk) begin
                if (!i_brstn)
                    o_brdat <= {D{1'b0}};
                else if (i_bena) begin
                    o_brdat <= mem[i_badr];
                    if (i_bwena) begin
                        for (int b = 0; b < B; b = b + 1) begin
                            if (i_bwstrb[b])
                                mem[i_badr][b*BW +: BW] <= i_bwdat[b*BW +: BW];
                        end
                    end
                end
            end
        end else begin : gen_b_no_reset
            always @(posedge i_bclk) begin
                if (i_bena) begin
                    o_brdat <= mem[i_badr];
                    if (i_bwena) begin
                        for (int b = 0; b < B; b = b + 1) begin
                            if (i_bwstrb[b])
                                mem[i_badr][b*BW +: BW] <= i_bwdat[b*BW +: BW];
                        end
                    end
                end
            end
        end
    endgenerate

endmodule : true_dual_port_memory
`default_nettype wire
