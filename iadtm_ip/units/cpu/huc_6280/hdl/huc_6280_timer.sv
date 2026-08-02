//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        huc_6280_timer.sv
//  Module:      huc_6280_timer
//  Description:
//      HuC6280 7-bit interval timer with the documented OSC/3/1024 prescaler.
//---------------------------------------------------------------------------------------
`default_nettype none
module huc_6280_timer #(
    parameter integer PRESCALE_CYCLES = 3072
) (
    input  wire       i_clk,
    input  wire       i_rstn,
    input  wire       i_cs,
    input  wire       i_write,
    input  wire       i_addr,
    input  wire [7:0] i_wdata,
    input  wire       i_irq_ack,
    output logic [7:0] o_rdata,
    output logic      o_tiq_n
);
    localparam integer PRESCALE_WIDTH =
        (PRESCALE_CYCLES <= 1) ? 1 : $clog2(PRESCALE_CYCLES);
    localparam logic [PRESCALE_WIDTH-1:0] PRESCALE_TERMINAL =
        PRESCALE_WIDTH'(PRESCALE_CYCLES - 1);

    logic [6:0] r_reload;
    logic [6:0] r_counter;
    logic       r_start;
    logic       r_tiq;
    logic [PRESCALE_WIDTH-1:0] r_prescaler;
    logic       w_prescale_tick;
    logic       w_borrow;

    assign w_prescale_tick = r_start &&
        (r_prescaler == PRESCALE_TERMINAL);
    assign w_borrow = w_prescale_tick && (r_counter == 7'd0);
    assign o_tiq_n = ~r_tiq;

    always_comb begin
        o_rdata = 8'h00;
        if (i_cs && !i_write && !i_addr)
            o_rdata = {1'b0, r_counter};
    end

    always_ff @(posedge i_clk) begin
        if (!i_rstn) begin
            r_reload <= 7'd0;
            r_counter <= 7'd0;
            r_start <= 1'b0;
            r_prescaler <= '0;
        end
        else begin
            if (i_cs && i_write && !i_addr)
                r_reload <= i_wdata[6:0];

            if (i_cs && i_write && i_addr) begin
                if (!r_start && i_wdata[0])
                    r_counter <= r_reload;
                r_start <= i_wdata[0];
                if (!i_wdata[0] || !r_start)
                    r_prescaler <= '0;
            end
            else if (r_start) begin
                if (w_prescale_tick) begin
                    r_prescaler <= '0;
                    r_counter <= w_borrow ? r_reload : r_counter - 7'd1;
                end
                else begin
                    r_prescaler <= r_prescaler + 1'b1;
                end
            end
        end
    end

    always_ff @(posedge i_clk) begin
        if (!i_rstn)
            r_tiq <= 1'b0;
        else if (w_borrow)
            r_tiq <= 1'b1;
        else if (i_irq_ack)
            r_tiq <= 1'b0;
    end
endmodule : huc_6280_timer
`default_nettype wire
