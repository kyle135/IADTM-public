//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital to Me
// Company:     It's All Digital to Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        spi_master.sv
// Module:      spi_master
// Description: AXI-Lite to SPI master bridge.  7-state Mealy FSM:
//              IDLE -> START -> OUT_COMMAND -> [OUT_ADDRESS] ->
//              [OUT_DATA|IN_DATA] -> STOP -> IDLE.
//
//              The OUT_ADDRESS and OUT_DATA/IN_DATA phases are independently
//              skippable via i_spi_adr_en / i_spi_dat_en, supporting
//              command-only and command+address-only transactions.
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
// Date:        2025-07-24 (revised 2026-05-15)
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
    input  wire           i_spi_dat_en   // 1 = include DATA phase, 0 = skip
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam int CP = AXI_CLK_IN_MHZ / SPI_CLK_IN_MHZ;    // AXI clocks per SPI period
    localparam int CD = CP / 2;                             // AXI clocks per SPI half-period

    localparam logic CPOL_BIT = (CPOL != 0) ? 1'b1 : 1'b0;
    localparam logic CPHA_BIT = (CPHA != 0) ? 1'b1 : 1'b0;

    localparam logic [SC-1:0] WRITE_CMD = SC'(8'h01);       // Direction selector: write
    localparam logic [SC-1:0] READ_CMD  = SC'(8'h05);       // Direction selector: read

    //-----------------------------------------------------------------------------------
    // Type Definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {
        S_IDLE        = 3'd0,
        S_START       = 3'd1,
        S_OUT_COMMAND = 3'd2,
        S_OUT_ADDRESS = 3'd3,
        S_OUT_DATA    = 3'd4,
        S_IN_DATA     = 3'd5,
        S_STOP        = 3'd6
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
        c_state    = r_state;

        unique case (r_state)
            S_IDLE: begin
                o_spi_done = 1'b1;
                if (i_spi_start) c_state = S_START;
            end
            S_START: begin
                o_spi_cs[i_spi_cs_sel] = 1'b0; // Assert selected CS
                o_spi_dir              = 1'b1;
                c_state                = S_OUT_COMMAND;
            end
            S_OUT_COMMAND: begin
                o_spi_cs[i_spi_cs_sel] = 1'b0;
                o_spi_dir              = 1'b1;
                o_spi_mosi             = CPHA_BIT ? r_mosi_q : r_out_sr[SC-1];
                if ((r_cmd_cnt == ($clog2(SC))'(SC - 1)) && shift_pt) begin
                    if (i_spi_adr_en) begin
                        c_state = S_OUT_ADDRESS;
                    end
                    else if (i_spi_dat_en) begin
                        if (i_spi_cmd == WRITE_CMD) c_state = S_OUT_DATA;
                        else                        c_state = S_IN_DATA;
                    end
                    else begin
                        c_state = S_STOP;
                    end
                end
            end
            S_OUT_ADDRESS: begin
                o_spi_cs[i_spi_cs_sel] = 1'b0;
                o_spi_dir              = 1'b1;
                o_spi_mosi             = CPHA_BIT ? r_mosi_q : r_out_sr[SA-1];
                if ((r_adr_cnt == ($clog2(SA))'(SA - 1)) && shift_pt) begin
                    if (i_spi_dat_en) begin
                        if (i_spi_cmd == WRITE_CMD) c_state = S_OUT_DATA;
                        else                        c_state = S_IN_DATA;
                    end
                    else begin
                        c_state = S_STOP;
                    end
                end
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
                if ((r_dat_cnt == ($clog2(SD))'(SD - 1)) && shift_pt)
                    c_state = S_STOP;
            end
            S_STOP: begin
                if (CPHA_BIT) begin
                    // The last bit is sampled on the trailing edge, so hold CS and MOSI
                    // for another half period before releasing them.
                    o_spi_cs[i_spi_cs_sel] = 1'b0;
                    o_spi_mosi             = r_mosi_q;
                    if (r_clk_cnt == ($clog2(CD))'(CD - 1)) c_state = S_IDLE;
                end
                else c_state = S_IDLE;
            end
            default: c_state = S_IDLE;
        endcase
    end : NEXT_STATE_AND_OUTPUT

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : SEQ_LOGIC
        if (!i_rst_n) begin
            r_sclk_int <= 1'b0;
            r_mosi_q   <= 1'b0;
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

                // Shift address SR left and advance bit counter on every shift edge
                {S_OUT_ADDRESS, S_OUT_ADDRESS}: begin : TRANSMITTING_ADDRESS
                    if (CPHA_BIT && lead_pt) r_mosi_q <= r_out_sr[SA-1];
                    if (shift_pt) begin
                        r_adr_cnt <= r_adr_cnt + 1'b1;
                        r_out_sr  <= r_out_sr << 1;
                    end
                end : TRANSMITTING_ADDRESS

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

                // Sample MISO MSB first on the sample edge (leading for CPHA=0, trailing
                // for CPHA=1); the bit counter advances on the trailing edge.
                {S_IN_DATA, S_IN_DATA}: begin : RECEIVING_DATA
                    if (sample_pt) o_spi_dati <= {o_spi_dati[SD-2:0], i_spi_miso};
                    if (shift_pt)  r_dat_cnt  <= r_dat_cnt + 1'b1;
                end : RECEIVING_DATA

                // CPHA=1 samples on the trailing edge, which is also the edge that leaves
                // IN_DATA, so the last bit is captured here. With CPHA=0 the last bit
                // was already sampled on the preceding leading edge.
                {S_STOP, S_IN_DATA}: begin : CAPTURE_LAST_READ_BIT
                    if (CPHA_BIT && shift_pt)
                        o_spi_dati <= {o_spi_dati[SD-2:0], i_spi_miso};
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
