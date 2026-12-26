// Author: Kyle D. Gilsdorf
`default_nettype none
//---------------------------------------------------------------------------------------
// Module:   true_dual_port_memory
// Description:
//   True dual-port memory. Two independent ports — A and B — each with
//   its own clock, sync reset, address, chip-enable, write-enable, byte-strobes,
//   write-data, and read-data. Either port can read OR write any address on its
//   own clock edge. Maps cleanly onto Xilinx RAMB18E1/RAMB36E1 and Intel M20K/M10K
//   in true-dual-port mode; in the legacy ASIC flow synthesis path
//   the array is preserved as a memory primitive whose two ports attach to i_aclk
//   and i_bclk (ORFS_PRESERVE_MEMORIES=1 prevents flip-flop expansion).
//
//   Read-during-write semantics, per port, with a registered read (REGISTERED=1):
//     READ_MODE_x = 0  READ_FIRST (default): if port x writes address A while port x
//                      reads address A on the same cycle, the read register receives
//                      the PREVIOUS value of mem[A] (the new write is not yet visible).
//     READ_MODE_x = 1  WRITE_FIRST: the read register receives the data being written
//                      (the strobed bytes show the write data, the other bytes the old
//                      contents), i.e. the word as it is stored.
//     READ_MODE_x = 2  NO_CHANGE: a write leaves the read register unchanged.
//   A write means i_xwena with at least one strobe set; with no strobe the cycle is a
//   plain read. For port-A write vs port-B read of the same address on overlapping clock
//   edges, the read port sees old or new data depending on relative edge ordering — the
//   integrator must ensure mutual exclusion or accept the race. With REGISTERED=0 the
//   read is combinational and READ_MODE_x has no effect.
//
//   Concurrent writes to the same address from both ports is a hardware
//   collision and the resulting stored value is undefined. The integrator must
//   prevent this.
//
//   Features:
//     - i_{a,b}wstrb     : per-byte write strobes ((DA+7)/8 / (DB+7)/8 bits wide).
//     - REGISTERED       : 1 = registered (1-cycle) read output (default; maps to vendor BRAM
//                          output register); 0 = combinational read output (behavioural model only).
//     - RESET_RDAT       : 1 = i_{a,b}rst_n synchronously clears o_{a,b}rdat to 0
//                          (only effective when REGISTERED=1);
//                          0 = no reset port effect (BRAM-style read port).
//     - MEM_INIT_FILE    : non-empty string => `$readmemh` loads memory contents
//                          at elaboration. Empty (default) => zero-init in sim only.
//     - DA / DB          : asymmetric port widths (both default to D). The array is stored
//                          in words of the narrower width; the wider port covers several
//                          consecutive narrow words, the lowest narrow word in the least
//                          significant bits (the Xilinx BRAM layout). DA and DB must be
//                          integer multiples of one another. N counts port-A words, so
//                          port B has N*DA/DB words and an AB-bit address. The MEM_INIT_FILE
//                          words are the narrow storage words.
//     - READ_MODE_A/B    : read-during-write mode per port (see above).
//     - IMPLEMENTATION   : "RTL" (default) = inferred memory.
//                          "ALTERA"  = altsyncram BIDIR_DUAL_PORT; "XILINX" = RAMB16_S9_S9.
//                          Both vendor primitives implement symmetric READ_FIRST only (ALTERA
//                          needs DA=DB=D; XILINX needs DA=DB=9, A<=11) and ignore the byte
//                          strobes, MEM_INIT_FILE and (ALTERA) RESET_RDAT.
//                          "SKY130_SRAM" = four OpenRAM sky130_sram_1kbyte_1rw1r_32x256_8
//                          macros. The macros have one RW and one read-only port, so port B
//                          cannot write and port A reads nothing on a write cycle. Requires
//                          DA=DB=32, N=1024, A=10, REGISTERED=1, RESET_RDAT=0, no
//                          MEM_INIT_FILE, READ_MODE_A=2 (NO_CHANGE).
//                          The default becomes "ALTERA" / "XILINX" when the legacy define
//                          ALTERA_DUAL_PORT_RAM / XILINX_DUAL_PORT_RAM is set, and
//                          "SKY130_SRAM" when SKY130_SRAM is set (the LibreLane layout).
//---------------------------------------------------------------------------------------
module true_dual_port_memory
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int       D             = 32,    // Data bus width in bits (multiple of 8 when byte strobes are used)
    parameter int       N             = 1024,  // Number of elements in the RAM (port A words)
    parameter int       A             = 10,    // Port A address width; 10 matches the default N=1024
    parameter bit       REGISTERED    = 1,     // 1: registered (1-cycle) read; 0: combinational read
    parameter bit       RESET_RDAT    = 0,     // 1: i_{a,b}rst_n synchronously clears o_{a,b}rdat (REGISTERED=1 only)
    parameter           MEM_INIT_FILE = "",    // non-empty => $readmemh path; empty => zero-init in sim only
    parameter int       DA            = D,     // Port A data width in bits
    parameter int       DB            = D,     // Port B data width in bits
    parameter int       AB            = (DA == DB) ? A : $clog2((N * DA) / DB), // Port B address width
    parameter int       READ_MODE_A   = 0,     // Port A read-during-write: 0 READ_FIRST, 1 WRITE_FIRST, 2 NO_CHANGE
    parameter int       READ_MODE_B   = 0,     // Port B read-during-write: 0 READ_FIRST, 1 WRITE_FIRST, 2 NO_CHANGE
    // IMPLEMENTATION: "RTL" | "ALTERA" | "XILINX" | "SKY130_SRAM"; untyped to keep OpenROAD's slang/sv2v frontend happy.
    // The ALTERA_DUAL_PORT_RAM / XILINX_DUAL_PORT_RAM / SKY130_SRAM defines select the default.
`ifdef ALTERA_DUAL_PORT_RAM
    parameter           IMPLEMENTATION = "ALTERA"
`elsif XILINX_DUAL_PORT_RAM
    parameter           IMPLEMENTATION = "XILINX"
`elsif SKY130_SRAM
    parameter           IMPLEMENTATION = "SKY130_SRAM"
`else
    parameter           IMPLEMENTATION = "RTL"
`endif
)  (//----------------------------------//--------------------------------------------------
    // Port A                           // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire                     i_aclk,     // Port A clock
    input  wire                     i_arst_n,    // Port A active-low synchronous reset (read register; only effective when REGISTERED=1 && RESET_RDAT=1)
    input  wire [A-1:0]             i_aadr,     // Port A address
    input  wire                     i_aena,     // Port A clock enable (gates both read and write)
    input  wire                     i_awena,    // Port A write enable (when i_aena=1)
    input  wire [(DA+7)/8-1:0]      i_awstrb,   // Port A per-byte write strobes
    input  wire [DA-1:0]            i_awdat,    // Port A write data bus
    output reg  [DA-1:0]            o_ardat,    // Port A read data bus (READ_MODE_A)
    //----------------------------------//--------------------------------------------------
    // Port B                           // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire                     i_bclk,     // Port B clock
    input  wire                     i_brst_n,    // Port B active-low synchronous reset (read register; only effective when REGISTERED=1 && RESET_RDAT=1)
    input  wire [AB-1:0]            i_badr,     // Port B address
    input  wire                     i_bena,     // Port B clock enable (gates both read and write)
    input  wire                     i_bwena,    // Port B write enable (when i_bena=1)
    input  wire [(DB+7)/8-1:0]      i_bwstrb,   // Port B per-byte write strobes
    input  wire [DB-1:0]            i_bwdat,    // Port B write data bus
    output reg  [DB-1:0]            o_brdat     // Port B read data bus (READ_MODE_B)
);

    // Storage geometry. The array holds words of the narrower port width DM; a wider port
    // covers RA (port A) or RB (port B) consecutive storage words.
    localparam int DM = (DA < DB) ? DA : DB;
    localparam int RA = DA / DM;
    localparam int RB = DB / DM;
    localparam int NM = N * RA;

    // Internal write-strobe geometry. For byte-aligned widths (the storage word a multiple
    // of 8 and >= 8) keep the historical per-byte slicing; for narrower or non-aligned
    // widths fall back to a single whole-word strobe so the mem[..][b*BW +: BW] selects stay
    // in range. The port-level strobe is still (D+7)/8 wide, but only i_awstrb[0] is
    // consulted when there is a single lane.
    localparam bit BYTEWISE = (DM >= 8 && (DM % 8) == 0);
    localparam int BW = (BYTEWISE != 0) ? 8 : DM;
    localparam int B  = DA / BW;                  // Lanes per word (symmetric case)
    localparam int LA = (BYTEWISE != 0) ? DA / 8 : 1;    // Strobe lanes of port A
    localparam int LB = (BYTEWISE != 0) ? DB / 8 : 1;    // Strobe lanes of port B

    //-------------------------------------------------------------------------------------
    // Memory array
    //-------------------------------------------------------------------------------------
    reg [DM-1:0] mem [0:NM-1];

    //-------------------------------------------------------------------------------------
    // Memory initialisation
    //-------------------------------------------------------------------------------------

    // Memory initialization removed for synthesis compatibility.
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

    //-------------------------------------------------------------------------------------
    // Read/Write ports
    //
    // REGISTERED=1 (default): read output is captured into a register on the rising
    // clock edge, with the READ_MODE_x read-during-write behaviour (READ_FIRST by default).
    // Both the read capture and per-byte write are combined in a single flat always block
    // per port — required for OpenROAD's synthesis frontend to recognise the TDP pattern
    // and infer a memory primitive (ORFS_PRESERVE_MEMORIES=1) rather than expanding every
    // bit to a flip-flop.
    //
    // REGISTERED=0: read output is combinational (asynchronous). The write path moves
    // to a separate clocked always block; reads are driven by always_comb. Vendor BRAM
    // primitives do not generally support unregistered TDP outputs, so this mode is
    // intended for behavioural simulation or LUT-RAM inference only.
    //
    // RESET_RDAT, REGISTERED, READ_MODE_x, DA and DB are compile-time parameters;
    // synthesis constant-folds both branches and eliminates dead logic.
    //-------------------------------------------------------------------------------------
    genvar gi;
    generate
        if (IMPLEMENTATION == "RTL" && DA == DB) begin : gen_symmetric
            //-- Both ports are DA = DB wide: one array word per port word -----------------
            if (REGISTERED) begin : gen_registered_read
                reg [DA-1:0] w_ta;      // port A WRITE_FIRST scratch
                reg [DB-1:0] w_tb;      // port B WRITE_FIRST scratch
                // Port A — registered
                always @(posedge i_aclk) begin
                    if (RESET_RDAT && !i_arst_n)
                        o_ardat <= {DA{1'b0}};
                    else if (i_aena) begin
                        if (READ_MODE_A == 0) begin
                            o_ardat <= mem[i_aadr];
                        end else if (READ_MODE_A == 1) begin
                            w_ta = mem[i_aadr];
                            if (i_awena) begin
                                for (int b = 0; b < B; b = b + 1) begin
                                    if (i_awstrb[b])
                                        w_ta[b*BW +: BW] = i_awdat[b*BW +: BW];
                                end
                            end
                            o_ardat <= w_ta;
                        end else begin
                            if (!(i_awena && (|i_awstrb[B-1:0])))
                                o_ardat <= mem[i_aadr];
                        end
                        if (i_awena) begin
                            for (int b = 0; b < B; b = b + 1) begin
                                if (i_awstrb[b])
                                    mem[i_aadr][b*BW +: BW] <= i_awdat[b*BW +: BW];
                            end
                        end
                    end
                end
                // Port B — registered
                always @(posedge i_bclk) begin
                    if (RESET_RDAT && !i_brst_n)
                        o_brdat <= {DB{1'b0}};
                    else if (i_bena) begin
                        if (READ_MODE_B == 0) begin
                            o_brdat <= mem[i_badr];
                        end else if (READ_MODE_B == 1) begin
                            w_tb = mem[i_badr];
                            if (i_bwena) begin
                                for (int b = 0; b < B; b = b + 1) begin
                                    if (i_bwstrb[b])
                                        w_tb[b*BW +: BW] = i_bwdat[b*BW +: BW];
                                end
                            end
                            o_brdat <= w_tb;
                        end else begin
                            if (!(i_bwena && (|i_bwstrb[B-1:0])))
                                o_brdat <= mem[i_badr];
                        end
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
        end else if (IMPLEMENTATION == "RTL") begin : gen_asymmetric
            //-- Different port widths: a port word covers RA / RB storage words, lowest ----
            //-- storage word in the least significant bits ----------------------------------
            reg [DA-1:0] w_ra;          // port A read word (assembled)
            reg [DB-1:0] w_rb;          // port B read word (assembled)
            always_comb begin
                for (int k = 0; k < RA; k = k + 1) w_ra[k*DM +: DM] = mem[i_aadr * RA + k];
            end
            always_comb begin
                for (int k = 0; k < RB; k = k + 1) w_rb[k*DM +: DM] = mem[i_badr * RB + k];
            end
            wire w_wra = i_awena && (BYTEWISE ? (|i_awstrb[LA-1:0]) : i_awstrb[0]);   // port A write with a strobe
            wire w_wrb = i_bwena && (BYTEWISE ? (|i_bwstrb[LB-1:0]) : i_bwstrb[0]);   // port B write with a strobe

            // Port A write (like the symmetric path, nothing is written in a reset cycle)
            always @(posedge i_aclk) begin
                if (i_aena && i_awena && !(REGISTERED && RESET_RDAT && !i_arst_n)) begin
                    for (int k = 0; k < RA; k = k + 1) begin
                        if (BYTEWISE) begin
                            for (int jj = 0; jj < DM / 8; jj = jj + 1)
                                if (i_awstrb[k * (DM / 8) + jj])
                                    mem[i_aadr * RA + k][jj*8 +: 8] <= i_awdat[k*DM + jj*8 +: 8];
                        end else begin
                            if (i_awstrb[0])
                                mem[i_aadr * RA + k] <= i_awdat[k*DM +: DM];
                        end
                    end
                end
            end
            // Port B write
            always @(posedge i_bclk) begin
                if (i_bena && i_bwena && !(REGISTERED && RESET_RDAT && !i_brst_n)) begin
                    for (int k = 0; k < RB; k = k + 1) begin
                        if (BYTEWISE) begin
                            for (int jj = 0; jj < DM / 8; jj = jj + 1)
                                if (i_bwstrb[k * (DM / 8) + jj])
                                    mem[i_badr * RB + k][jj*8 +: 8] <= i_bwdat[k*DM + jj*8 +: 8];
                        end else begin
                            if (i_bwstrb[0])
                                mem[i_badr * RB + k] <= i_bwdat[k*DM +: DM];
                        end
                    end
                end
            end

            if (REGISTERED) begin : gen_registered_read
                reg [DA-1:0] w_ta;      // port A word captured by the read register
                reg [DB-1:0] w_tb;      // port B word captured by the read register
                // WRITE_FIRST: strobed bytes of this port's own write replace the old word
                always_comb begin
                    w_ta = w_ra;
                    if (READ_MODE_A == 1 && w_wra) begin
                        if (BYTEWISE) begin
                            for (int b = 0; b < LA; b = b + 1)
                                if (i_awstrb[b]) w_ta[b*8 +: 8] = i_awdat[b*8 +: 8];
                        end else begin
                            w_ta = i_awdat;
                        end
                    end
                end
                always_comb begin
                    w_tb = w_rb;
                    if (READ_MODE_B == 1 && w_wrb) begin
                        if (BYTEWISE) begin
                            for (int b = 0; b < LB; b = b + 1)
                                if (i_bwstrb[b]) w_tb[b*8 +: 8] = i_bwdat[b*8 +: 8];
                        end else begin
                            w_tb = i_bwdat;
                        end
                    end
                end
                // Port A read register (NO_CHANGE holds the register on a write)
                always @(posedge i_aclk) begin
                    if (RESET_RDAT && !i_arst_n)
                        o_ardat <= {DA{1'b0}};
                    else if (i_aena && !(READ_MODE_A == 2 && w_wra))
                        o_ardat <= w_ta;
                end
                // Port B read register
                always @(posedge i_bclk) begin
                    if (RESET_RDAT && !i_brst_n)
                        o_brdat <= {DB{1'b0}};
                    else if (i_bena && !(READ_MODE_B == 2 && w_wrb))
                        o_brdat <= w_tb;
                end
            end else begin : gen_combinational_read
                always_comb o_ardat = w_ra;
                always_comb o_brdat = w_rb;
            end
        end else if (IMPLEMENTATION == "ALTERA") begin : gen_altera
            if (DA == D && DB == D && READ_MODE_A == 0 && READ_MODE_B == 0) begin : gen_primitive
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
            end else begin : gen_bad_cfg
                initial $error("true_dual_port_memory: ALTERA needs DA=DB=D and READ_MODE_A=READ_MODE_B=0");
            end
        end else if (IMPLEMENTATION == "XILINX") begin : gen_xilinx
            if (DA == 9 && DB == 9 && A <= 11 && READ_MODE_A == 0 && READ_MODE_B == 0) begin : gen_primitive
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
            end else begin : gen_bad_cfg
                initial $error("true_dual_port_memory: XILINX needs DA=DB=9, A<=11 and READ_MODE_A=READ_MODE_B=0");
            end
        end else if (IMPLEMENTATION == "SKY130_SRAM") begin : gen_sky130_sram
            //-- Four 256-word banks: port A -> macro RW port, port B -> macro read-only port --
            if (DA == 32 && DB == 32 && N == 1024 && A == 10 && REGISTERED && !RESET_RDAT &&
                MEM_INIT_FILE == "" && READ_MODE_A == 2) begin : gen_macro
                wire [3:0]  w_abank_sel = 4'b0001 << i_aadr[9:8];
                wire [3:0]  w_bbank_sel = 4'b0001 << i_badr[9:8];
                wire        w_awr       = i_awena && (|i_awstrb);   // port A write with a strobe
                wire        w_ard       = i_aena && !w_awr;         // port A read cycle
                wire [31:0] w_adat [0:3];                           // macro port-0 read data per bank
                wire [31:0] w_bdat [0:3];                           // macro port-1 read data per bank
                reg  [1:0]  r_abank;                                // bank of the last port A read
                reg  [1:0]  r_bbank;                                // bank of the last port B read
                reg         r_ahold;                                // 1: o_ardat shows r_adat, not the macro
                reg         r_bhold;                                // 1: o_brdat shows r_bdat, not the macro
                reg  [31:0] r_adat;
                reg  [31:0] r_bdat;

                always_comb o_ardat = r_ahold ? r_adat : w_adat[r_abank];
                always_comb o_brdat = r_bhold ? r_bdat : w_bdat[r_bbank];

                // The macro output is only valid the cycle after a read, so hold the word otherwise.
                always @(posedge i_aclk) begin
                    r_adat  <= o_ardat;
                    r_ahold <= !w_ard;
                    if (w_ard)
                        r_abank <= i_aadr[9:8];
                end
                always @(posedge i_bclk) begin
                    r_bdat  <= o_brdat;
                    r_bhold <= !i_bena;
                    if (i_bena)
                        r_bbank <= i_badr[9:8];
                end

                // synthesis translate_off
                always @(posedge i_bclk) begin
                    if (i_bena && i_bwena && (|i_bwstrb))
                        $error("true_dual_port_memory: SKY130_SRAM port B is read-only, write dropped");
                end
                // synthesis translate_on

                for (gi = 0; gi < 4; gi = gi + 1) begin : gen_bank
                    sky130_sram_1kbyte_1rw1r_32x256_8 u_ram (
                        .clk0   ( i_aclk                        ),
                        .csb0   ( !(i_aena && w_abank_sel[gi])  ),
                        .web0   ( !w_awr                        ),
                        .wmask0 ( i_awstrb                      ),
                        .addr0  ( i_aadr[7:0]                   ),
                        .din0   ( i_awdat                       ),
                        .dout0  ( w_adat[gi]                    ),
                        .clk1   ( i_bclk                        ),
                        .csb1   ( !(i_bena && w_bbank_sel[gi])  ),
                        .addr1  ( i_badr[7:0]                   ),
                        .dout1  ( w_bdat[gi]                    ));
                end
            end else begin : gen_bad_cfg
                initial $error("true_dual_port_memory: SKY130_SRAM needs DA=DB=32, N=1024, A=10, REGISTERED=1, RESET_RDAT=0, empty MEM_INIT_FILE, READ_MODE_A=2");
            end
        end else begin : gen_bad_implementation
            initial $error("true_dual_port_memory: unknown IMPLEMENTATION \"%s\" (RTL, ALTERA, XILINX or SKY130_SRAM)", IMPLEMENTATION);
        end
    endgenerate

endmodule : true_dual_port_memory
`default_nettype wire
