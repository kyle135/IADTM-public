//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_bus_arbiter.sv
//  Module:      mot_68000_bus_arbiter
//  Description:
//      Shares the asynchronous bus-cycle engine between the instruction fetch client and
//      the stack sequencer. Stack requests have priority so a return or call cannot be
//      interrupted by a fetch. The selected owner is latched until the bus cycle ends;
//      completion, error, and read data are routed only to that owner.
//
//  Date:        2026-09-03
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_bus_arbiter
#(  parameter integer A = 24,
    parameter integer D = 16
)  (
    input  wire          i_clk,
    input  wire          i_rst_n,
    input  wire          i_fetch_req,
    input  wire          i_fetch_write,
    input  wire [A-1:0]  i_fetch_addr,
    input  wire [D-1:0]  i_fetch_wdata,
    output logic         o_fetch_busy,
    output logic         o_fetch_done,
    output logic         o_fetch_error,
    output logic [D-1:0] o_fetch_rdata,
    input  wire          i_stack_req,
    input  wire          i_stack_write,
    input  wire [A-1:0]  i_stack_addr,
    input  wire [D-1:0]  i_stack_wdata,
    output logic         o_stack_busy,
    output logic         o_stack_done,
    output logic         o_stack_error,
    output logic [D-1:0] o_stack_rdata,
    input  wire          i_dtack_n,
    input  wire          i_berr_n,
    input  wire [D-1:0]  t_dat,
    output logic         o_as_n,
    output logic         o_rd_wr_n,
    output logic         o_uds_n,
    output logic         o_lds_n,
    output logic [A-1:1] o_adr,
    output logic [D-1:0] o_wdata
);

    logic        r_owner_valid;
    logic        r_owner_stack;
    logic        r_done_valid;
    logic        r_done_stack;
    logic        r_done_error;
    logic        w_bus_req;
    logic        w_bus_write;
    logic [A-1:0] w_bus_addr;
    logic [D-1:0] w_bus_wdata;
    logic        w_bus_busy;
    logic        w_bus_done;
    logic        w_bus_error;
    logic [D-1:0] w_bus_rdata;

    assign w_bus_req   = !r_owner_valid && !w_bus_busy && (i_stack_req || i_fetch_req);
    assign w_bus_write = i_stack_req ? i_stack_write : i_fetch_write;
    assign w_bus_addr  = i_stack_req ? i_stack_addr  : i_fetch_addr;
    assign w_bus_wdata = i_stack_req ? i_stack_wdata : i_fetch_wdata;

    assign o_fetch_busy = r_owner_valid && !r_owner_stack;
    assign o_stack_busy = r_owner_valid && r_owner_stack;
    assign o_fetch_done = r_done_valid && !r_done_stack;
    assign o_stack_done = r_done_valid && r_done_stack;
    assign o_fetch_error = r_done_valid && r_done_error && !r_done_stack;
    assign o_stack_error = r_done_valid && r_done_error && r_done_stack;
    assign o_fetch_rdata = w_bus_rdata;
    assign o_stack_rdata = w_bus_rdata;

    always_ff @(posedge i_clk or negedge i_rst_n) begin : OWNER
        if (!i_rst_n) begin
            r_owner_valid <= 1'b0;
            r_owner_stack <= 1'b0;
            r_done_valid  <= 1'b0;
            r_done_stack  <= 1'b0;
            r_done_error  <= 1'b0;
        end else begin
            r_done_valid <= w_bus_done;
            if (w_bus_done) begin
                r_done_stack <= r_owner_stack;
                r_done_error <= w_bus_error;
            end
            if (!r_owner_valid && w_bus_req) begin
                r_owner_valid <= 1'b1;
                r_owner_stack <= i_stack_req;
            end else if (r_owner_valid && w_bus_done) begin
                r_owner_valid <= 1'b0;
            end
        end
    end : OWNER

    mot_68000_bus_cycle_unit
    #(  .A ( A ), .D ( D ))
    u_bus_cycle
    (   .i_clk     ( i_clk       ),
        .i_rst_n   ( i_rst_n     ),
        .i_req     ( w_bus_req   ),
        .i_write   ( w_bus_write ),
        .i_addr    ( w_bus_addr  ),
        .i_wdata   ( w_bus_wdata ),
        .i_dtack_n ( i_dtack_n   ),
        .i_berr_n  ( i_berr_n    ),
        .t_dat     ( t_dat       ),
        .o_busy    ( w_bus_busy  ),
        .o_done    ( w_bus_done  ),
        .o_error   ( w_bus_error ),
        .o_rdata   ( w_bus_rdata ),
        .o_as_n    ( o_as_n      ),
        .o_rd_wr_n ( o_rd_wr_n   ),
        .o_uds_n   ( o_uds_n     ),
        .o_lds_n   ( o_lds_n     ),
        .o_adr     ( o_adr       ),
        .o_wdata   ( o_wdata     ));

endmodule : mot_68000_bus_arbiter
`default_nettype wire
