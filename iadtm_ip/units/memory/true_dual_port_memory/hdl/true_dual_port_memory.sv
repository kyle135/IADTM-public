`default_nettype none
//---------------------------------------------------------------------------------------
// Module:   true_dual_port_memory
// Description:
//   Symmetric true dual-port memory. Two independent ports — A and B — each with
//   its own clock, sync reset, address, chip-enable, write-enable, byte-strobes,
//   write-data, and read-data. Either port can read OR write any address on its
//   own clock edge. Maps cleanly onto Xilinx RAMB18E1/RAMB36E1 and Intel M20K/M10K
//   in true-dual-port mode; in the legacy ASIC flow synthesis path
//   the array is preserved as a memory primitive whose two ports attach to i_aclk
//   and i_bclk (ORFS_PRESERVE_MEMORIES=1 prevents flip-flop expansion).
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
//     - REGISTERED       : 1 = registered (1-cycle) read output (default; maps to vendor BRAM
//                          output register); 0 = combinational read output (behavioural model only).
//     - RESET_RDAT       : 1 = i_{a,b}rst_n synchronously clears o_{a,b}rdat to 0
//                          (only effective when REGISTERED=1);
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
    parameter int       A             = 10,    // Address width; 10 matches the default N=1024
    parameter bit       REGISTERED    = 1,     // 1: registered (1-cycle) read; 0: combinational read
    parameter bit       RESET_RDAT    = 0,     // 1: i_{a,b}rst_n synchronously clears o_{a,b}rdat (REGISTERED=1 only)
    parameter           MEM_INIT_FILE = ""     // non-empty => $readmemh path; empty => zero-init in sim only
)  (//----------------------------------//--------------------------------------------------
    // Port A                           // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire                     i_aclk,     // Port A clock
    input  wire                     i_arst_n,    // Port A active-low synchronous reset (read register; only effective when REGISTERED=1 && RESET_RDAT=1)
    input  wire [A-1:0]             i_aadr,     // Port A address
    input  wire                     i_aena,     // Port A clock enable (gates both read and write)
    input  wire                     i_awena,    // Port A write enable (when i_aena=1)
    input  wire [(D+7)/8-1:0]       i_awstrb,   // Port A per-byte write strobes
    input  wire [D-1:0]             i_awdat,    // Port A write data bus
    output reg  [D-1:0]             o_ardat,    // Port A read data bus (READ_FIRST)
    //----------------------------------//--------------------------------------------------
    // Port B                           // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire                     i_bclk,     // Port B clock
    input  wire                     i_brst_n,    // Port B active-low synchronous reset (read register; only effective when REGISTERED=1 && RESET_RDAT=1)
    input  wire [A-1:0]             i_badr,     // Port B address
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


`ifdef ALTERA_DUAL_PORT_RAM
    altsyncram
    #(  //-------------------------------------//----------------------------------------
        // Parameters                          // Descriptions
        //-------------------------------------//----------------------------------------
        .operation_mode ( "BIDIR_DUAL_PORT" ), // True dual-port RAM with independent read/write on each port
        .width_a        ( D                 ), // Port A data width in bits
        .widthad_a      ( A                 ), // Port A address width in bits
        .numwords_a     ( N                 ), // Number of words in Port A
        .width_b        ( D                 ), // Port B data width in bits
        .widthad_b      ( A                 ), // Port B address width in bits
        .numwords_b     ( N                 ), // Number of words in Port B
        .read_during_write_mode_port_a ( "OLD_DATA" ), // READ_FIRST on port A
        .read_during_write_mode_port_b ( "OLD_DATA" ), // READ_FIRST on port B
        .outdata_aclr_a ( "NONE"           ), // Keep output reset in HDL, not via primitive async clear
        .outdata_aclr_b ( "NONE"           ), // Keep output reset in HDL, not via primitive async clear
        .outdata_reg_a  ( REGISTERED ? "CLOCK0" : "UNREGISTERED" ), // Port A registered output uses CLOCK0 in Quartus
        .outdata_reg_b  ( REGISTERED ? "CLOCK1" : "UNREGISTERED" )) // Port B registered output uses CLOCK1 in Quartus
    ram_inst                                   //----------------------------------------
    (   //-------------------------------------//----------------------------------------
        // Port A                              // Direction, Size & Descriptions
        //-------------------------------------//----------------------------------------
        .clock0         ( i_aclk            ), // [I][1] Port A clock
        .address_a      ( i_aadr            ), // [I][A] Port A address
        .wren_a         ( i_aena & i_awena  ), // [I][1] Port A write enable (qualified by port enable)
        .data_a         ( i_awdat           ), // [I][D] Port A write data
        .q_a            ( o_ardat           ), // [O][D] Port A read data
        .aclr0          ( 1'b0              ), // [I][1] Port A asynchronous clear (not used; read data reset is handled in HDL)
        .byteena_a      ( 1'b1              ), // [I][1] Port A byte enable (always enabled)
        .rden_a         ( i_aena            ), // [I][1] Port A read enable
        //-------------------------------------//----------------------------------------
        // Port B                              // Direction, Size & Descriptions
        //-------------------------------------//----------------------------------------
        .clock1         ( i_bclk            ), // [I][1] Port B clock
        .address_b      ( i_badr            ), // [I][A] Port B address
        .wren_b         ( i_bena & i_bwena  ), // [I][1] Port B write enable (qualified by port enable)
        .data_b         ( i_bwdat           ), // [I][D] Port B write data
        .q_b            ( o_brdat           ), // [O][D] Port B read data
        .aclr1          ( 1'b0              ), // [I][1] Port B asynchronous clear (not used; read data reset is handled in HDL)
        .byteena_b      ( 1'b1              ), // [I][1] Port B byte enable (always enabled)
        .rden_b         ( i_bena            ));// [I][1] Port B read enable

`elsif XILINX_DUAL_PORT_RAM
    wire [7:0] w_xilinx_ardat;
    wire [7:0] w_xilinx_brdat;
    wire       w_xilinx_aparity;
    wire       w_xilinx_bparity;

    assign o_ardat = {w_xilinx_aparity, w_xilinx_ardat};
    assign o_brdat = {w_xilinx_bparity, w_xilinx_brdat};

    RAMB16_S9_S9
    #(  .WRITE_MODE_A ( "READ_FIRST" ),
        .WRITE_MODE_B ( "READ_FIRST" ))
    ram_inst
    (   .CLKA         ( i_aclk                    ),
        .ENA          ( i_aena                    ),
        .SSRA         ( RESET_RDAT && !i_arst_n    ),
        .WEA          ( i_awena && i_awstrb[0]    ),
        .ADDRA        ( {{(11-A){1'b0}}, i_aadr}  ),
        .DIA          ( i_awdat[7:0]              ),
        .DIPA         ( i_awdat[8]                ),
        .DOA          ( w_xilinx_ardat            ),
        .DOPA         ( w_xilinx_aparity          ),
        .CLKB         ( i_bclk                    ),
        .ENB          ( i_bena                    ),
        .SSRB         ( RESET_RDAT && !i_brst_n    ),
        .WEB          ( i_bwena && i_bwstrb[0]    ),
        .ADDRB        ( {{(11-A){1'b0}}, i_badr}  ),
        .DIB          ( i_bwdat[7:0]              ),
        .DIPB         ( i_bwdat[8]                ),
        .DOB          ( w_xilinx_brdat            ),
        .DOPB         ( w_xilinx_bparity          ));
`else
    // Default behavioral model (for simulation)

    // Memory initialization removed for synthesis compatibility.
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
    // Read/Write ports
    //
    // REGISTERED=1 (default): read output is captured into a register on the rising
    // clock edge (READ_FIRST). Both the read capture and per-byte write are combined
    // in a single flat always block per port — required for OpenROAD's synthesis
    // frontend to recognise the TDP pattern and infer a memory primitive
    // (ORFS_PRESERVE_MEMORIES=1) rather than expanding every bit to a flip-flop.
    //
    // REGISTERED=0: read output is combinational (asynchronous). The write path moves
    // to a separate clocked always block; reads are driven by always_comb. Vendor BRAM
    // primitives do not generally support unregistered TDP outputs, so this mode is
    // intended for behavioural simulation or LUT-RAM inference only.
    //
    // RESET_RDAT and REGISTERED are compile-time parameters; synthesis constant-folds
    // both branches and eliminates dead logic.
    //-------------------------------------------------------------------------------------
    generate
        if (REGISTERED) begin : gen_registered_read
            // Port A — registered READ_FIRST
            always @(posedge i_aclk) begin
                if (RESET_RDAT && !i_arst_n)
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
            // Port B — registered READ_FIRST
            always @(posedge i_bclk) begin
                if (RESET_RDAT && !i_brst_n)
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
        end else begin : gen_combinational_read
            // Port A — combinational read; write-only clocked process
            always @(posedge i_aclk) begin
                if (i_aena && i_awena) begin
                    for (int b = 0; b < B; b = b + 1) begin
                        if (i_awstrb[b])
                            mem[i_aadr][b*BW +: BW] <= i_awdat[b*BW +: BW];
                    end
                end
            end
            always_comb o_ardat = mem[i_aadr];
            // Port B — combinational read; write-only clocked process
            always @(posedge i_bclk) begin
                if (i_bena && i_bwena) begin
                    for (int b = 0; b < B; b = b + 1) begin
                        if (i_bwstrb[b])
                            mem[i_badr][b*BW +: BW] <= i_bwdat[b*BW +: BW];
                    end
                end
            end
            always_comb o_brdat = mem[i_badr];
        end
    endgenerate

`endif

endmodule : true_dual_port_memory
`default_nettype wire
