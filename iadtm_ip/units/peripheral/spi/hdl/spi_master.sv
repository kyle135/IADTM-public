//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital to Me
// Company:     It's All Digital to Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        spi_master.sv
// Module:      spi_master
// Description: AXI-Lite to SPI master bridge.  Mealy FSM:
//              IDLE -> START -> OUT_COMMAND -> [OUT_ADDRESS] -> [DUMMY] ->
//              [OUT_DATA|IN_DATA] -> STOP -> IDLE (or HOLD).
//
//              The OUT_ADDRESS and OUT_DATA/IN_DATA phases are independently
//              skippable via i_spi_adr_en / i_spi_dat_en, supporting
//              command-only and command+address-only transactions.
//
//              Quad I/O (extended SPI: 1-1-4 and 1-4-4 reads). i_spi_adr_quad sends
//              the address on IO0..IO3, 4 bits per clock (IO3 = most significant), and
//              i_spi_dat_quad receives read data the same way; the command and write
//              data stay on IO0. i_spi_dummy clocks run between the address and the data
//              phase with every driven lane high (mode bits / XIP confirmation = 1).
//              For a quad read all four lanes are released for the last dummy clock, stay
//              released through the data phase, and are driven again one cycle after CS
//              rises. Outside the quad phases IO0 is MOSI, IO1 is an input (MISO) and
//              IO2/IO3 (WP#/HOLD#) are driven high. Quad needs SA and SD to be multiples
//              of 4, and a quad read needs at least one dummy clock for the turnaround.
//
//              i_spi_cs_hold keeps CS asserted after the data phase (HOLD). A start in
//              HOLD clocks one more data word in the same direction and lane mode,
//              without command, address or dummy clocks, so a flash read can stream any
//              number of words. Clearing i_spi_cs_hold in HOLD releases CS.
//
//              SPI clock is derived from i_clk by integer division
//              (AXI_CLK/SPI_CLK). Output shift register transmits MSB first;
//              MISO is captured MSB first. CPOL sets the idle level and CPHA the
//              sample edge: with CPHA=0 MISO is sampled on the leading edge and
//              MOSI changes on the trailing edge; with CPHA=1 MOSI is launched on
//              the leading edge and MISO is sampled on the trailing edge. o_spi_cs
//              is a NUM_CS-wide vector with the bit selected by i_spi_cs_sel
//              asserted (active-low) during a transaction.
//
//              Active-low asynchronous reset.
//
// Date:        2025-07-24 (revised 2026-05-15, 2026-10-27)
//---------------------------------------------------------------------------------------
`default_nettype none
module spi_master
#(  //----------------------------------//---------------------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//---------------------------------------------
    parameter int AXI_CLK_IN_MHZ = 300, // AXI clock frequency in MHz
    parameter int SPI_CLK_IN_MHZ =  10, // Target SPI clock frequency in MHz
    parameter int SC             =   8, // Command field width in bits
    parameter int SA             =   8, // Address field width in bits
    parameter int SD             =  32, // Data    field width in bits
    parameter int CPOL           =   0, // SCLK idle polarity (0 = idle low, 1 = idle high)
    parameter int CPHA           =   0, // Sample edge (0 = leading, 1 = trailing of internal SCLK)
    parameter int NUM_CS         =   1, // Number of chip-select lines
    parameter int CSW            = (NUM_CS > 1) ? $clog2(NUM_CS) : 1 // CS-select width
)  (//----------------------------------//---------------------------------------------
    // SPI Bus                          // Description(s)
    //----------------------------------//---------------------------------------------
    output logic [NUM_CS-1:0] o_spi_cs,   // SPI chip-select vector (active-low; idle-high)
    output wire               o_spi_sclk, // SPI serial clock (CPOL-adjusted)
    output logic              o_spi_mosi, // Master out, slave in
    input  wire               i_spi_miso, // Master in,  slave out
    output logic              o_spi_dir,  // 3-wire direction: 1=output, 0=input
    output logic [3:0]        o_spi_io,   // I/O lanes IO0..IO3 out (IO0 = o_spi_mosi)
    output logic [3:0]        o_spi_io_oe,// Lane output enables (1 = master drives the lane)
    input  wire  [3:0]        i_spi_io,   // I/O lanes IO0..IO3 in (quad read data)
    //----------------------------------//---------------------------------------------
    // Controller Interface             // Description(s)
    //----------------------------------//---------------------------------------------
    input  wire           i_clk,         // System clock
    input  wire           i_rst_n,        // Async reset, active-low
    input  wire           i_spi_start,   // Pulse high 1 cycle to begin transaction
    output logic          o_spi_done,    // High=idle/ready; low=transaction in progress
    input  wire [SD-1:0]  i_spi_dato,    // Write data to SPI slave
    output logic [SD-1:0] o_spi_dati,    // Read  data captured from SPI slave
    input  wire [SC-1:0]  i_spi_cmd,     // Command byte (sent first; direction selector)
    input  wire [SA-1:0]  i_spi_adr,     // Address byte (sent second)
    input  wire [CSW-1:0] i_spi_cs_sel,  // Index of CS line to assert (0..NUM_CS-1)
    input  wire           i_spi_adr_en,  // 1 = include ADR phase, 0 = skip
    input  wire           i_spi_dat_en,  // 1 = include DATA phase, 0 = skip
    input  wire           i_spi_adr_quad,// 1 = address on IO0..IO3, 4 bits per clock
    input  wire           i_spi_dat_quad,// 1 = read data on IO0..IO3, 4 bits per clock
    input  wire [4:0]     i_spi_dummy,   // Dummy clocks between address and data (0..31)
    input  wire           i_spi_cs_hold, // 1 = keep CS asserted after the data phase
    output logic          o_spi_held     // CS held asserted between transactions (HOLD)
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam int CP = AXI_CLK_IN_MHZ / SPI_CLK_IN_MHZ;    // AXI clocks per SPI period
    localparam int CD = CP / 2;                             // AXI clocks per SPI half-period

    localparam logic CPOL_BIT = (CPOL != 0) ? 1'b1 : 1'b0;
    localparam logic CPHA_BIT = (CPHA != 0) ? 1'b1 : 1'b0;

    localparam int SA_Q   = (SA >= 4) ? SA / 4 : 1;         // Address clocks in quad
    localparam int SD_Q   = (SD >= 4) ? SD / 4 : 1;         // Read data clocks in quad
    localparam int SA_NIB = (SA >= 4) ? SA - 4 : 0;         // LSB of the leading address nibble

    localparam logic [SC-1:0] WRITE_CMD = SC'(8'h01);       // Direction selector: write
    localparam logic [SC-1:0] READ_CMD  = SC'(8'h05);       // Direction selector: read

    //-----------------------------------------------------------------------------------
    // Type Definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [3:0] {
        S_IDLE        = 4'd0,
        S_START       = 4'd1,
        S_OUT_COMMAND = 4'd2,
        S_OUT_ADDRESS = 4'd3,
        S_OUT_DATA    = 4'd4,
        S_IN_DATA     = 4'd5,
        S_STOP        = 4'd6,
        S_DUMMY       = 4'd7,
        S_HOLD        = 4'd8
    } spi_state_t;

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    spi_state_t               r_state,   c_state;   // FSM: registered / combinational
    logic [SD-1:0]            r_out_sr;             // Output shift register (MSB sent first)
    logic [$clog2(CD)-1:0]    r_clk_cnt;            // AXI-clock half-period counter
    logic [$clog2(SC)-1:0]    r_cmd_cnt;            // Command bit counter
    logic [$clog2(SA)-1:0]    r_adr_cnt;            // Address bit counter
    logic [$clog2(SD)-1:0]    r_dat_cnt;            // Data bit counter
    logic                     r_sclk_int;           // Internal SCLK (always idle-low)
    logic                     r_mosi_q;             // CPHA=1 MOSI launch register (updates on the leading edge)
    logic [3:1]               r_nib_q;              // CPHA=1 launch register for IO3..IO1 (IO0: r_mosi_q)
    logic [4:0]               r_dum_cnt;            // Dummy clock counter
    logic                     r_rd_quad;            // Quad read: lanes released until CS has risen
    logic                     r_from_hold;          // Previous state was HOLD (data-only continuation)

    // Edge points - the cycle right before an internal-SCLK toggle.
    //   lead_pt  fires the cycle before internal SCLK rises (leading edge)
    //   trail_pt fires the cycle before internal SCLK falls (trailing edge)
    // Bit counters and the shift register always advance on the trailing edge; the
    // MISO sample edge is the leading edge for CPHA=0 and the trailing edge for
    // CPHA=1, so data is never sampled on the edge the slave launches it.
    wire lead_pt   = (!r_sclk_int) && (r_clk_cnt == ($clog2(CD))'(CD - 1));
    wire trail_pt  = ( r_sclk_int) && (r_clk_cnt == ($clog2(CD))'(CD - 1));
    wire shift_pt  = trail_pt;
    wire sample_pt = CPHA_BIT ? trail_pt : lead_pt;

    // CPOL XOR on the output SCLK: with CPOL=0 the line idles low; CPOL=1 idles high.
    assign o_spi_sclk = r_sclk_int ^ CPOL_BIT;

    // Phase sequencing. Write data (command WRITE_CMD) always goes out on IO0; quad data
    // applies to reads only.
    wire        w_write   = (i_spi_cmd == WRITE_CMD);
    wire        w_rd_quad = i_spi_dat_quad && !w_write;
    wire [3:0]  w_adr_nib = 4'(r_out_sr >> SA_NIB);         // leading address nibble
    wire        w_adr_last = i_spi_adr_quad ? (r_adr_cnt == ($clog2(SA))'(SA_Q - 1))
                                            : (r_adr_cnt == ($clog2(SA))'(SA - 1));
    wire        w_in_last  = i_spi_dat_quad ? (r_dat_cnt == ($clog2(SD))'(SD_Q - 1))
                                            : (r_dat_cnt == ($clog2(SD))'(SD - 1));
    wire        w_dum_last = (r_dum_cnt == (i_spi_dummy - 5'd1));
    wire [SD-1:0] w_dati_next = i_spi_dat_quad ? ((o_spi_dati << 4) | SD'(i_spi_io))
                                               : {o_spi_dati[SD-2:0], i_spi_miso};

    spi_state_t w_dat_state;                        // data phase in the command's direction
    spi_state_t w_after_adr;                        // phase after the address (or command)
    assign w_dat_state = w_write ? S_OUT_DATA : S_IN_DATA;
    assign w_after_adr = !i_spi_dat_en             ? S_STOP  :
                         (i_spi_dummy != 5'd0)     ? S_DUMMY : w_dat_state;

    //-----------------------------------------------------------------------------------
    // Next-state and combinational outputs.
    //
    // SPI clock timing with AXI_CLK_IN_MHZ=4, SPI_CLK_IN_MHZ=1 (CD=2):
    //
    //  r_clk_cnt   |< 0 >|< 0 >|< 1 >|< 0 >|< 1 >|< 0 >|< 1 >|
    //  r_sclk_int  |_____|_____|_____|‾‾‾‾‾|_____|‾‾‾‾‾|_____|
    //                                 ^ leading edge       ^ trailing edge
    //-----------------------------------------------------------------------------------
    always_comb begin : NEXT_STATE_AND_OUTPUT
        // Default-deassert all CS lines (active-low → all 1's)
        o_spi_cs   = {NUM_CS{1'b1}};
        o_spi_mosi = 1'b0;
        o_spi_dir  = 1'b0;
        o_spi_done = 1'b0;
        o_spi_held = 1'b0;
        c_state    = r_state;

        unique case (r_state)
            S_IDLE: begin
                o_spi_done = 1'b1;
                if (i_spi_start) c_state = S_START;
            end
            S_START: begin
                o_spi_cs[i_spi_cs_sel] = 1'b0; // Assert selected CS
                o_spi_dir              = 1'b1;
                // From HOLD: one more data word, no command, address or dummy clocks
                c_state                = r_from_hold ? w_dat_state : S_OUT_COMMAND;
            end
            S_OUT_COMMAND: begin
                o_spi_cs[i_spi_cs_sel] = 1'b0;
                o_spi_dir              = 1'b1;
                o_spi_mosi             = CPHA_BIT ? r_mosi_q : r_out_sr[SC-1];
                if ((r_cmd_cnt == ($clog2(SC))'(SC - 1)) && shift_pt) begin
                    if (i_spi_adr_en) c_state = S_OUT_ADDRESS;
                    else              c_state = w_after_adr;
                end
            end
            S_OUT_ADDRESS: begin
                o_spi_cs[i_spi_cs_sel] = 1'b0;
                o_spi_dir              = 1'b1;
                if (CPHA_BIT)            o_spi_mosi = r_mosi_q;
                else if (i_spi_adr_quad) o_spi_mosi = w_adr_nib[0];
                else                     o_spi_mosi = r_out_sr[SA-1];
                if (w_adr_last && shift_pt)
                    c_state = w_after_adr;
            end
            S_DUMMY: begin
                o_spi_cs[i_spi_cs_sel] = 1'b0;
                o_spi_dir              = 1'b1;
                o_spi_mosi             = CPHA_BIT ? r_mosi_q : 1'b1;
                if (w_dum_last && shift_pt)
                    c_state = w_dat_state;
            end
            S_OUT_DATA: begin
                o_spi_cs[i_spi_cs_sel] = 1'b0;
                o_spi_dir              = 1'b1;
                o_spi_mosi             = CPHA_BIT ? r_mosi_q : r_out_sr[SD-1];
                if ((r_dat_cnt == ($clog2(SD))'(SD - 1)) && shift_pt)
                    c_state = S_STOP;
            end
            S_IN_DATA: begin
                o_spi_cs[i_spi_cs_sel] = 1'b0;
                o_spi_dir              = 1'b0;   // Slave drives MISO; master MOSI is idle
                if (CPHA_BIT) o_spi_mosi = r_mosi_q;   // keep the last bit stable through its sample edge
                if (w_in_last && shift_pt)
                    c_state = S_STOP;
            end
            S_STOP: begin
                if (i_spi_cs_hold) o_spi_cs[i_spi_cs_sel] = 1'b0;
                if (CPHA_BIT) begin
                    // The last bit is sampled on the trailing edge, so hold CS and MOSI
                    // for another half period before releasing them.
                    o_spi_cs[i_spi_cs_sel] = 1'b0;
                    o_spi_mosi             = r_mosi_q;
                    if (r_clk_cnt == ($clog2(CD))'(CD - 1))
                        c_state = i_spi_cs_hold ? S_HOLD : S_IDLE;
                end
                else c_state = i_spi_cs_hold ? S_HOLD : S_IDLE;
            end
            S_HOLD: begin
                // CS stays asserted and SCLK idle until the next word or the release
                o_spi_cs[i_spi_cs_sel] = 1'b0;
                o_spi_done             = 1'b1;
                o_spi_held             = 1'b1;
                if (!i_spi_cs_hold)   c_state = S_IDLE;
                else if (i_spi_start) c_state = S_START;
            end
            default: c_state = S_IDLE;
        endcase
    end : NEXT_STATE_AND_OUTPUT

    //-----------------------------------------------------------------------------------
    // I/O lanes. IO0 always carries o_spi_mosi. Single-lane phases leave IO1 (MISO) to
    // the slave and drive IO2/IO3 (WP#/HOLD#) high; the quad address drives all four;
    // the dummy clocks drive 1s on the lanes driven so far, and a quad read releases
    // all four for the last dummy clock (CPHA=1: from its leading edge, the launch
    // edge) until one cycle after CS rises.
    //-----------------------------------------------------------------------------------
    always_comb begin : LANES
        o_spi_io    = {2'b11, 1'b0, o_spi_mosi};
        o_spi_io_oe = 4'b1101;
        if (r_state == S_OUT_ADDRESS && i_spi_adr_quad) begin
            o_spi_io    = {(CPHA_BIT ? r_nib_q : w_adr_nib[3:1]), o_spi_mosi};
            o_spi_io_oe = 4'b1111;
        end
        if (r_state == S_DUMMY) begin
            o_spi_io = {((CPHA_BIT && i_spi_adr_quad) ? r_nib_q : 3'b111), o_spi_mosi};
            if (i_spi_adr_quad) o_spi_io_oe = 4'b1111;
            if (w_rd_quad && w_dum_last && (!CPHA_BIT || r_sclk_int)) o_spi_io_oe = 4'b0000;
        end
        if (r_rd_quad || (r_state == S_IN_DATA && i_spi_dat_quad)) o_spi_io_oe = 4'b0000;
    end : LANES

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : SEQ_LOGIC
        if (!i_rst_n) begin
            r_sclk_int <= 1'b0;
            r_mosi_q   <= 1'b0;
            r_nib_q    <= '0;
            r_dum_cnt  <= '0;
            r_rd_quad  <= 1'b0;
            r_from_hold <= 1'b0;
            o_spi_dati <= '0;
            r_state    <= S_IDLE;
            r_out_sr   <= '0;
            r_clk_cnt  <= '0;
            r_cmd_cnt  <= '0;
            r_adr_cnt  <= '0;
            r_dat_cnt  <= '0;
        end
        else begin
            //---------------------------------------------------------------------------
            // SPI clock divider — free-runs during all bit-shifting states
            //---------------------------------------------------------------------------
            if (r_state == S_START) begin
                r_clk_cnt  <= '0;
                r_sclk_int <= 1'b0;
            end
            else if ((r_state == S_OUT_COMMAND) || (r_state == S_OUT_ADDRESS) ||
                     (r_state == S_DUMMY)       ||
                     (r_state == S_OUT_DATA)    || (r_state == S_IN_DATA)) begin
                if (r_clk_cnt == ($clog2(CD))'(CD - 1)) begin
                    r_clk_cnt  <= '0;
                    r_sclk_int <= ~r_sclk_int;
                end
                else begin
                    r_clk_cnt <= r_clk_cnt + 1'b1;
                end
            end
            else if (r_state == S_STOP) begin
                // CPHA=1 counts a half period here (CS/MOSI hold); SCLK stays idle.
                r_sclk_int <= 1'b0;
                r_clk_cnt  <= (CPHA_BIT && (r_clk_cnt != ($clog2(CD))'(CD - 1))) ? r_clk_cnt + 1'b1 : '0;
            end
            else begin
                r_clk_cnt  <= '0;
                r_sclk_int <= 1'b0;
            end

            // Quad read lanes stay released from the data phase until a cycle after CS
            // rises (the first IDLE cycle), so the slave has stopped driving them.
            if (r_state == S_IN_DATA && i_spi_dat_quad) r_rd_quad <= 1'b1;
            else if (r_state == S_IDLE)                 r_rd_quad <= 1'b0;
            r_from_hold <= (r_state == S_HOLD);

            //---------------------------------------------------------------------------
            // FSM data-path actions indexed on {next_state, current_state}.
            // Extended to cover the ADR-skip and DATA-skip transitions so that the
            // shift register is loaded correctly when a phase is bypassed.
            //---------------------------------------------------------------------------
            unique case ({c_state, r_state})

                // Load command right-justified into SR; [SC-1] = MSB sent first
                {S_OUT_COMMAND, S_START}: begin : SETUP_FOR_COMMAND
                    r_cmd_cnt <= '0;
                    r_out_sr  <= SD'(i_spi_cmd);
                    r_mosi_q  <= 1'b0;
                    r_nib_q   <= 3'b111;
                end : SETUP_FOR_COMMAND

                // Shift command SR left and advance bit counter on every shift edge
                {S_OUT_COMMAND, S_OUT_COMMAND}: begin : TRANSMITTING_COMMAND
                    if (CPHA_BIT && lead_pt) r_mosi_q <= r_out_sr[SC-1];
                    if (shift_pt) begin
                        r_cmd_cnt <= r_cmd_cnt + 1'b1;
                        r_out_sr  <= r_out_sr << 1;
                    end
                end : TRANSMITTING_COMMAND

                // Load address right-justified into SR on the last command shift edge
                {S_OUT_ADDRESS, S_OUT_COMMAND}: begin : SETUP_FOR_ADDRESS
                    if (shift_pt) begin
                        r_adr_cnt <= '0;
                        r_out_sr  <= SD'(i_spi_adr);
                    end
                end : SETUP_FOR_ADDRESS

                // Shift address SR left (4 bits in quad) and advance the clock counter on
                // every shift edge
                {S_OUT_ADDRESS, S_OUT_ADDRESS}: begin : TRANSMITTING_ADDRESS
                    if (CPHA_BIT && lead_pt) begin
                        r_mosi_q <= i_spi_adr_quad ? w_adr_nib[0] : r_out_sr[SA-1];
                        r_nib_q  <= w_adr_nib[3:1];
                    end
                    if (shift_pt) begin
                        r_adr_cnt <= r_adr_cnt + 1'b1;
                        r_out_sr  <= i_spi_adr_quad ? (r_out_sr << 4) : (r_out_sr << 1);
                    end
                end : TRANSMITTING_ADDRESS

                // Dummy clocks start on the last address (or command) shift edge
                {S_DUMMY, S_OUT_COMMAND},
                {S_DUMMY, S_OUT_ADDRESS}: begin : SETUP_FOR_DUMMY
                    if (shift_pt) r_dum_cnt <= '0;
                end : SETUP_FOR_DUMMY

                // Dummy clocks: 1s on the driven lanes
                {S_DUMMY, S_DUMMY}: begin : DUMMY_CLOCKS
                    if (CPHA_BIT && lead_pt) begin
                        r_mosi_q <= 1'b1;
                        r_nib_q  <= 3'b111;
                    end
                    if (shift_pt) r_dum_cnt <= r_dum_cnt + 1'b1;
                end : DUMMY_CLOCKS

                // Load write data into SR (full SD bits) on the last address shift edge
                {S_OUT_DATA, S_OUT_ADDRESS}: begin : SETUP_FOR_WRITE_FROM_ADR
                    if (shift_pt) begin
                        r_dat_cnt <= '0;
                        r_out_sr  <= i_spi_dato;
                    end
                end : SETUP_FOR_WRITE_FROM_ADR

                // Load write data into SR on the last command shift edge (ADR skipped)
                {S_OUT_DATA, S_OUT_COMMAND}: begin : SETUP_FOR_WRITE_FROM_CMD
                    if (shift_pt) begin
                        r_dat_cnt <= '0;
                        r_out_sr  <= i_spi_dato;
                    end
                end : SETUP_FOR_WRITE_FROM_CMD

                // Load write data on the last dummy shift edge
                {S_OUT_DATA, S_DUMMY}: begin : SETUP_FOR_WRITE_FROM_DUMMY
                    if (shift_pt) begin
                        r_dat_cnt <= '0;
                        r_out_sr  <= i_spi_dato;
                    end
                end : SETUP_FOR_WRITE_FROM_DUMMY

                // Load write data for a word continued from HOLD
                {S_OUT_DATA, S_START}: begin : SETUP_FOR_WRITE_FROM_HOLD
                    r_dat_cnt <= '0;
                    r_out_sr  <= i_spi_dato;
                end : SETUP_FOR_WRITE_FROM_HOLD

                // Shift write data SR left and advance bit counter on every shift edge
                {S_OUT_DATA, S_OUT_DATA}: begin : TRANSMITTING_DATA
                    if (CPHA_BIT && lead_pt) r_mosi_q <= r_out_sr[SD-1];
                    if (shift_pt) begin
                        r_dat_cnt <= r_dat_cnt + 1'b1;
                        r_out_sr  <= r_out_sr << 1;
                    end
                end : TRANSMITTING_DATA

                // Prepare read counter and clear capture register on the last
                // address shift edge (normal path through ADR).
                {S_IN_DATA, S_OUT_ADDRESS}: begin : SETUP_FOR_READ_FROM_ADR
                    if (shift_pt) begin
                        r_dat_cnt  <= '0;
                        o_spi_dati <= '0;
                    end
                end : SETUP_FOR_READ_FROM_ADR

                // Same setup but ADR was skipped (entered IN_DATA directly from CMD)
                {S_IN_DATA, S_OUT_COMMAND}: begin : SETUP_FOR_READ_FROM_CMD
                    if (shift_pt) begin
                        r_dat_cnt  <= '0;
                        o_spi_dati <= '0;
                    end
                end : SETUP_FOR_READ_FROM_CMD

                // Same setup after the dummy clocks
                {S_IN_DATA, S_DUMMY}: begin : SETUP_FOR_READ_FROM_DUMMY
                    if (shift_pt) begin
                        r_dat_cnt  <= '0;
                        o_spi_dati <= '0;
                    end
                end : SETUP_FOR_READ_FROM_DUMMY

                // Same setup for a word continued from HOLD
                {S_IN_DATA, S_START}: begin : SETUP_FOR_READ_FROM_HOLD
                    r_dat_cnt  <= '0;
                    o_spi_dati <= '0;
                end : SETUP_FOR_READ_FROM_HOLD

                // Sample MISO (or IO3..IO0 in quad) MSB first on the sample edge (leading
                // for CPHA=0, trailing for CPHA=1); the counter advances on the trailing
                // edge.
                {S_IN_DATA, S_IN_DATA}: begin : RECEIVING_DATA
                    if (sample_pt) o_spi_dati <= w_dati_next;
                    if (shift_pt)  r_dat_cnt  <= r_dat_cnt + 1'b1;
                end : RECEIVING_DATA

                // CPHA=1 samples on the trailing edge, which is also the edge that leaves
                // IN_DATA, so the last bit is captured here. With CPHA=0 the last bit
                // was already sampled on the preceding leading edge.
                {S_STOP, S_IN_DATA}: begin : CAPTURE_LAST_READ_BIT
                    if (CPHA_BIT && shift_pt)
                        o_spi_dati <= w_dati_next;
                end : CAPTURE_LAST_READ_BIT

                // Skipped phases - no data-path action required
                {S_STOP, S_OUT_COMMAND}: ;
                {S_STOP, S_OUT_ADDRESS}: ;

                default: ; // All other transitions: no data-path action required

            endcase

            // Advance state register
            r_state <= c_state;
        end
    end : SEQ_LOGIC

endmodule : spi_master
`default_nettype wire
