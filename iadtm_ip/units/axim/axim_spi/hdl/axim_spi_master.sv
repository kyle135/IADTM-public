//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital to Me
// Company:     It's All Digital to Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        axim_spi_master.sv
// Module:      axim_spi_master
// Description: AXI-Lite to SPI master bridge.  7-state Mealy FSM:
//              IDLE → START → OUT_COMMAND → OUT_ADDRESS → OUT_DATA|IN_DATA → STOP → IDLE.
//              SPI clock is derived from i_clk by integer division (AXI_CLK/SPI_CLK).
//              Output shift register transmits MSB first; MISO is captured MSB first.
//              Active-low asynchronous reset.
// Date:        2025-07-24 (revised 2026-05-01)
//---------------------------------------------------------------------------------------
`default_nettype none
module axim_spi_master
#(  //----------------------------------//---------------------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//---------------------------------------------
    parameter int AXI_CLK_IN_MHZ = 300, // AXI clock frequency in MHz
    parameter int SPI_CLK_IN_MHZ =  10, // Target SPI clock frequency in MHz
    parameter int SC             =   8, // Command field width in bits
    parameter int SA             =   8, // Address field width in bits
    parameter int SD             =  32  // Data    field width in bits
)  (//----------------------------------//---------------------------------------------
    // SPI Bus                          // Description(s)
    //----------------------------------//---------------------------------------------
    output logic          o_spi_cs,    // SPI chip-select (active-low)
    output logic          o_spi_sclk,  // SPI serial clock
    output logic          o_spi_mosi,  // Master out, slave in
    input  wire           i_spi_miso,  // Master in,  slave out
    output logic          o_spi_dir,   // 3-wire direction: 1=output, 0=input
    //----------------------------------//---------------------------------------------
    // Controller Interface             // Description(s)
    //----------------------------------//---------------------------------------------
    input  wire           i_clk,       // System clock
    input  wire           i_rstn,      // Async reset, active-low
    input  wire           i_spi_start, // Pulse high 1 cycle to begin transaction
    output logic          o_spi_done,  // High=idle/ready; low=transaction in progress
    input  wire [SD-1:0]  i_spi_dato,  // Write data to SPI slave
    output logic [SD-1:0] o_spi_dati,  // Read  data captured from SPI slave
    input  wire [SC-1:0]  i_spi_cmd,   // Command byte (sent first)
    input  wire [SA-1:0]  i_spi_adr    // Address byte (sent second)
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam int CP = AXI_CLK_IN_MHZ / SPI_CLK_IN_MHZ; // AXI clocks per SPI period
    localparam int CD = CP / 2;                            // AXI clocks per SPI half-period
    localparam int T  = SC + SA + SD;                      // Total transaction bit-count

    localparam logic [SC-1:0] WRITE_CMD = SC'(8'h01);
    localparam logic [SC-1:0] READ_CMD  = SC'(8'h05);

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
    logic [SD-1:0]            r_out_sr;              // Output shift register (MSB sent first)
    logic [$clog2(CD)-1:0]    r_clk_cnt;             // AXI-clock half-period counter
    logic [$clog2(SC)-1:0]    r_cmd_cnt;             // Command bit counter
    logic [$clog2(SA)-1:0]    r_adr_cnt;             // Address bit counter
    logic [$clog2(SD)-1:0]    r_dat_cnt;             // Data bit counter

    //-----------------------------------------------------------------------------------
    // Combinational — next-state and registered-output logic
    //
    // SPI clock timing with AXI_CLK_IN_MHZ=4, SPI_CLK_IN_MHZ=1 (CD=2):
    //
    //  r_clk_cnt  |< 0 >|< 0 >|< 1 >|< 0 >|< 1 >|< 0 >|< 1 >|
    //  o_spi_sclk |_____|_____|_____|‾‾‾‾‾|_____|‾‾‾‾‾|_____|
    //                                 ^ rising edge = sample/shift point
    //-----------------------------------------------------------------------------------
    always_comb begin : NEXT_STATE_AND_OUTPUT
        o_spi_cs   = 1'b1;   // CS deasserted (idle-high) by default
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
                o_spi_cs  = 1'b0;
                o_spi_dir = 1'b1;
                c_state   = S_OUT_COMMAND;
            end
            S_OUT_COMMAND: begin
                o_spi_cs   = 1'b0;
                o_spi_dir  = 1'b1;
                o_spi_mosi = r_out_sr[SC-1];
                if ((r_cmd_cnt == ($clog2(SC))'(SC - 1)) &&
                     o_spi_sclk && (r_clk_cnt == ($clog2(CD))'(CD - 1)))
                    c_state = S_OUT_ADDRESS;
            end
            S_OUT_ADDRESS: begin
                o_spi_cs   = 1'b0;
                o_spi_dir  = 1'b1;
                o_spi_mosi = r_out_sr[SA-1];
                if ((r_adr_cnt == ($clog2(SA))'(SA - 1)) &&  // FIX: was (SC-1)
                     o_spi_sclk && (r_clk_cnt == ($clog2(CD))'(CD - 1)))
                    c_state = (i_spi_cmd == WRITE_CMD) ? S_OUT_DATA : S_IN_DATA;
            end
            S_OUT_DATA: begin
                o_spi_cs   = 1'b0;
                o_spi_dir  = 1'b1;
                o_spi_mosi = r_out_sr[SD-1];
                if ((r_dat_cnt == ($clog2(SD))'(SD - 1)) &&
                     o_spi_sclk && (r_clk_cnt == ($clog2(CD))'(CD - 1)))
                    c_state = S_STOP;
            end
            S_IN_DATA: begin
                o_spi_cs  = 1'b0;
                o_spi_dir = 1'b0;   // Slave drives MISO; master MOSI is idle
                if ((r_dat_cnt == ($clog2(SD))'(SD - 1)) &&
                     o_spi_sclk && (r_clk_cnt == ($clog2(CD))'(CD - 1)))
                    c_state = S_STOP;
            end
            S_STOP: begin
                // CS deasserts (default o_spi_cs=1); return to IDLE next cycle
                c_state = S_IDLE;
            end
            default: c_state = S_IDLE;
        endcase
    end : NEXT_STATE_AND_OUTPUT

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rstn) begin : SEQ_LOGIC
        if (!i_rstn) begin
            o_spi_sclk <= 1'b0;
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
                o_spi_sclk <= 1'b0;
            end
            else if (r_state inside {S_OUT_COMMAND, S_OUT_ADDRESS, S_OUT_DATA, S_IN_DATA}) begin
                if (r_clk_cnt == ($clog2(CD))'(CD - 1)) begin
                    r_clk_cnt  <= '0;
                    o_spi_sclk <= ~o_spi_sclk;
                end
                else begin
                    r_clk_cnt <= r_clk_cnt + 1'b1;
                end
            end
            else begin
                r_clk_cnt  <= '0;
                o_spi_sclk <= 1'b0;
            end

            //---------------------------------------------------------------------------
            // FSM data-path actions indexed on {next_state, current_state}
            //---------------------------------------------------------------------------
            unique case ({c_state, r_state})

                // Load command right-justified into SR; [SC-1] = MSB sent first
                {S_OUT_COMMAND, S_START}: begin : SETUP_FOR_COMMAND
                    r_cmd_cnt <= '0;
                    r_out_sr  <= SD'(i_spi_cmd);
                end : SETUP_FOR_COMMAND

                // Shift command SR left and advance bit counter on every rising SCLK edge
                {S_OUT_COMMAND, S_OUT_COMMAND}: begin : TRANSMITTING_COMMAND
                    if (o_spi_sclk && (r_clk_cnt == ($clog2(CD))'(CD - 1))) begin
                        r_cmd_cnt <= r_cmd_cnt + 1'b1;
                        r_out_sr  <= r_out_sr << 1;
                    end
                end : TRANSMITTING_COMMAND

                // Load address right-justified into SR on last command rising edge
                {S_OUT_ADDRESS, S_OUT_COMMAND}: begin : SETUP_FOR_ADDRESS
                    if (o_spi_sclk && (r_clk_cnt == ($clog2(CD))'(CD - 1))) begin
                        r_adr_cnt <= '0;
                        r_out_sr  <= SD'(i_spi_adr);
                    end
                end : SETUP_FOR_ADDRESS

                // Shift address SR left and advance bit counter on every rising SCLK edge
                {S_OUT_ADDRESS, S_OUT_ADDRESS}: begin : TRANSMITTING_ADDRESS
                    if (o_spi_sclk && (r_clk_cnt == ($clog2(CD))'(CD - 1))) begin
                        r_adr_cnt <= r_adr_cnt + 1'b1;
                        r_out_sr  <= r_out_sr << 1;
                    end
                end : TRANSMITTING_ADDRESS

                // Load write data into SR (full SD bits) on last address rising edge
                {S_OUT_DATA, S_OUT_ADDRESS}: begin : SETUP_FOR_WRITE
                    if (o_spi_sclk && (r_clk_cnt == ($clog2(CD))'(CD - 1))) begin
                        r_dat_cnt <= '0;
                        r_out_sr  <= i_spi_dato;
                    end
                end : SETUP_FOR_WRITE

                // Shift write data SR left and advance bit counter on every rising SCLK edge
                {S_OUT_DATA, S_OUT_DATA}: begin : TRANSMITTING_DATA
                    if (o_spi_sclk && (r_clk_cnt == ($clog2(CD))'(CD - 1))) begin
                        r_dat_cnt <= r_dat_cnt + 1'b1;
                        r_out_sr  <= r_out_sr << 1;
                    end
                end : TRANSMITTING_DATA

                // Prepare read counter and clear capture register on last address rising edge
                // FIX: was incorrectly loading i_spi_dato (write data) into the SR here
                {S_IN_DATA, S_OUT_ADDRESS}: begin : SETUP_FOR_READ
                    if (o_spi_sclk && (r_clk_cnt == ($clog2(CD))'(CD - 1))) begin
                        r_dat_cnt  <= '0;
                        o_spi_dati <= '0;
                    end
                end : SETUP_FOR_READ

                // Capture MISO on each rising SCLK edge, MSB first (bits 0..SD-2)
                {S_IN_DATA, S_IN_DATA}: begin : RECEIVING_DATA
                    if (o_spi_sclk && (r_clk_cnt == ($clog2(CD))'(CD - 1))) begin
                        r_dat_cnt  <= r_dat_cnt + 1'b1;
                        o_spi_dati <= (o_spi_dati << 1) | i_spi_miso;
                    end
                end : RECEIVING_DATA

                // FIX: capture the final MISO bit (bit SD-1) on the IN_DATA→STOP edge.
                // The {S_IN_DATA, S_IN_DATA} case does not fire on this cycle because
                // c_state == S_STOP, so this case is required to avoid losing the last bit.
                {S_STOP, S_IN_DATA}: begin : CAPTURE_LAST_READ_BIT
                    if (o_spi_sclk && (r_clk_cnt == ($clog2(CD))'(CD - 1)))
                        o_spi_dati <= (o_spi_dati << 1) | i_spi_miso;
                end : CAPTURE_LAST_READ_BIT

                default: ; // All other transitions: no data-path action required

            endcase

            // Advance state register
            r_state <= c_state;
        end
    end : SEQ_LOGIC

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------

endmodule : axim_spi_master
`default_nettype wire