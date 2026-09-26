`timescale 1ns/1ps
`default_nettype none
module mot_68000_bus_cycle_tb;
    logic        clk;
    logic        rst_n;
    logic        req;
    logic        write;
    logic [23:0] adr_in;
    logic [15:0] wdat_in;
    logic        dtack_n;
    logic        berr_n;
    logic [15:0] dat_in;
    logic        busy;
    logic        done;
    logic        error;
    logic [15:0] rdat;
    logic        as_n;
    logic        rd_wr_n;
    logic        uds_n;
    logic        lds_n;
    logic [23:1] adr;
    logic [15:0] wdat;

    mot_68000_bus_cycle_unit dut (
        .i_clk      ( clk      ),
        .i_rst_n    ( rst_n    ),
        .i_req      ( req      ),
        .i_wr       ( write    ),
        .i_adr      ( adr_in  ),
        .i_wdat     ( wdat_in ),
        .i_dtack_n  ( dtack_n  ),
        .i_berr_n   ( berr_n   ),
        .i_vpa_n    ( 1'b1 ),
        .i_fc       ( 3'b101 ),
        .t_dat      ( dat_in   ),
        .o_busy     ( busy     ),
        .o_done     ( done     ),
        .o_err      ( error    ),
        .o_rdat     ( rdat    ),
        .o_as_n     ( as_n     ),
        .o_rd_wr_n  ( rd_wr_n  ),
        .o_uds_n    ( uds_n    ),
        .o_lds_n    ( lds_n    ),
        .o_adr      ( adr      ),
        .o_wdat     ( wdat    )
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic tick;
        @(posedge clk);
        #1;
    endtask

    initial begin
        rst_n    = 1'b0;
        req      = 1'b0;
        write    = 1'b0;
        adr_in  = '0;
        wdat_in = '0;
        dtack_n  = 1'b1;
        berr_n   = 1'b1;
        dat_in   = '0;
        tick;
        rst_n = 1'b1;

        adr_in = 24'h001234;
        req = 1'b1;
        tick;
        req = 1'b0;
        if (!busy || as_n !== 1'b0 || rd_wr_n !== 1'b1 || uds_n !== 1'b0 ||
            lds_n !== 1'b0 || adr !== 23'h00091A)
            $fatal(1, "read cycle was not presented with latched bus values");

        dat_in = 16'hCAFE;
        dtack_n = 1'b0;
        tick;
        dtack_n = 1'b1;
        if (busy || !done || error || rdat !== 16'hCAFE)
            $fatal(1, "read completion mismatch: busy=%b done=%b error=%b data=%h", busy, done, error, rdat);
        tick;
        if (done) $fatal(1, "done was not a one-cycle pulse");

        adr_in  = 24'h00ABCE;
        wdat_in = 16'h55AA;
        write    = 1'b1;
        req      = 1'b1;
        tick;
        req = 1'b0;
        if (!busy || rd_wr_n !== 1'b0 || wdat !== 16'h55AA)
            $fatal(1, "write cycle was not presented correctly");

        berr_n = 1'b0;
        tick;
        berr_n = 1'b1;
        if (busy || !done || !error)
            $fatal(1, "bus-error completion mismatch: busy=%b done=%b error=%b", busy, done, error);

        $display("[mot_68000_bus_cycle_tb] PASS: request latch, read/write handshake, and bus-error termination");
        $finish;
    end
endmodule : mot_68000_bus_cycle_tb
`default_nettype wire
