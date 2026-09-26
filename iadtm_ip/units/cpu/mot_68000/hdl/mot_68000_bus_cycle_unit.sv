//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_bus_cycle_unit.sv
//  Module:      mot_68000_bus_cycle_unit
//  Description:
//      Single-word asynchronous 68000 bus-cycle controller. A request is accepted while
//      idle, the address, write data, and function code are held until /DTACK or /BERR
//      terminates the cycle (or, for an interrupt-acknowledge cycle -- FC=111 -- /VPA,
//      which requests an autovector), and the read data is captured on /DTACK. Stack
//      and fetch sequencers can reuse this primitive without duplicating bus handshake
//      logic.
//
//  Date:        2026-09-03
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_bus_cycle_unit
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 24,                   // Address space width in bits
    parameter integer D = 16                    // External data bus width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and reset                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock
    input  wire          i_rst_n,               // Active-low reset
    //------------------------------------------//---------------------------------------
    // Request                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_req,                 // One-cycle request pulse
    input  wire          i_wr,                  // 1=write, 0=read
    input  wire [A-1:0]  i_adr,                 // Byte address
    input  wire [D-1:0]  i_wdat,                // Word write data
    input  wire [  2:0]  i_fc,                  // Function code qualifying this cycle
    //------------------------------------------//---------------------------------------
    // Bus response                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_dtack_n,             // Active-low data transfer acknowledge
    input  wire          i_berr_n,              // Active-low bus error
    input  wire          i_vpa_n,               // Active-low valid peripheral address
    input  wire [D-1:0]  t_dat,                 // Read data bus
    //------------------------------------------//---------------------------------------
    // Result                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_busy,               // Cycle is active
    output logic         o_done,               // One-cycle completion pulse
    output logic         o_err,                // Completion was caused by /BERR
    output logic         o_vpa,                // IACK completion was caused by /VPA (autovector)
    output logic [D-1:0] o_rdat,               // Captured read data
    //------------------------------------------//---------------------------------------
    // Bus drive                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_as_n,               // Address strobe
    output logic         o_rd_wr_n,            // 1=read, 0=write
    output logic         o_uds_n,              // Upper data strobe
    output logic         o_lds_n,              // Lower data strobe
    output logic [A-1:1] o_adr,                // Word address
    output logic [  2:0] o_fc,                 // Function code (held after the cycle ends)
    output logic [D-1:0] o_wdat                // Write data driven during a write
);

    localparam logic [2:0] FC_CPU_SPACE = 3'b111; // Interrupt acknowledge

    logic        r_active;
    logic        r_done;
    logic        r_err;
    logic        r_vpa;
    logic        r_wr;
    logic [A-1:0] r_adr;
    logic [D-1:0] r_wdat;
    logic [  2:0] r_fc;
    logic        w_iack_vpa;

    assign o_busy = r_active;
    assign o_done = r_done;
    assign o_err  = r_err;
    assign o_vpa  = r_vpa;
    assign o_fc   = r_fc;
    // /VPA only terminates interrupt-acknowledge cycles here (autovector request).
    // On an ordinary cycle it requests an M6800 E/VMA-synchronised transfer, which
    // is Gate 9 work -- such a cycle still waits for /DTACK or /BERR as before.
    assign w_iack_vpa = (r_fc == FC_CPU_SPACE) && !i_vpa_n;

    assign o_as_n    = !r_active;
    assign o_rd_wr_n = !r_wr;
    assign o_uds_n   = !r_active;
    assign o_lds_n   = !r_active;
    assign o_adr     = r_adr[A-1:1];
    assign o_wdat    = r_wdat;

    always_ff @(posedge i_clk or negedge i_rst_n) begin : BUS_CYCLE
        if (!i_rst_n) begin
            r_active <= 1'b0;
            r_done   <= 1'b0;
            r_err    <= 1'b0;
            r_vpa    <= 1'b0;
            r_wr     <= 1'b0;
            r_adr    <= '0;
            r_wdat   <= '0;
            r_fc     <= 3'b000;
            o_rdat   <= '0;
        end else begin
            r_done <= 1'b0;
            r_err  <= 1'b0;
            r_vpa  <= 1'b0;
            if (!r_active) begin
                if (i_req) begin
                    r_active <= 1'b1;
                    r_wr     <= i_wr;
                    r_adr    <= i_adr;
                    r_wdat   <= i_wdat;
                    r_fc     <= i_fc;
                end
            end else if (!i_dtack_n || !i_berr_n || w_iack_vpa) begin
                if (!r_wr && !i_dtack_n)
                    o_rdat <= t_dat;
                r_active <= 1'b0;
                r_done   <= 1'b1;
                r_err    <= !i_berr_n;                 // /BERR wins over /VPA and /DTACK
                r_vpa    <= w_iack_vpa && i_berr_n;
            end
        end
    end : BUS_CYCLE

endmodule : mot_68000_bus_cycle_unit
`default_nettype wire
