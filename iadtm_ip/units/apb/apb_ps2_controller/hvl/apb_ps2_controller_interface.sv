// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  APB PS/2 controller verification interface
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

interface apb_ps2_controller_interface #(
    parameter int D = 32,
    parameter int A = 8,
    parameter int O = 1
) (
    input wire clk
);

    logic              presetn;
    logic [A-1:0]      paddr;
    logic [2:0]        pprot;
    logic [O-1:0]      pselx;
    logic              penable;
    logic              pwrite;
    logic [D-1:0]      pwdata;
    logic [(D/8)-1:0]  pstrb;
    logic              pready;
    logic [D-1:0]      prdata;
    logic              pslverr;
    logic              ps2_clk;
    logic              ps2_data;
    logic              irq;

    task automatic apb_idle();
        begin
            paddr   = '0;
            pprot   = '0;
            pselx   = '0;
            penable = 1'b0;
            pwrite  = 1'b0;
            pwdata  = '0;
            pstrb   = {(D/8){1'b1}};
        end
    endtask

    task automatic apb_write(
        input  logic [A-1:0]     addr,
        input  logic [D-1:0]     data,
        input  logic [(D/8)-1:0] strb,
        output logic             err
    );
        begin
            @(negedge clk);
            paddr   = addr;
            pprot   = '0;
            pselx   = 'b1;
            pwrite  = 1'b1;
            penable = 1'b0;
            pwdata  = data;
            pstrb   = strb;

            @(posedge clk);
            @(negedge clk);
            penable = 1'b1;

            @(posedge clk);
            err = pslverr;
            @(negedge clk);
            apb_idle();
        end
    endtask

    task automatic apb_read(
        input  logic [A-1:0] addr,
        output logic [D-1:0] data,
        output logic         err
    );
        begin
            @(negedge clk);
            paddr   = addr;
            pprot   = '0;
            pselx   = 'b1;
            pwrite  = 1'b0;
            penable = 1'b0;
            pwdata  = '0;
            pstrb   = {(D/8){1'b1}};

            @(posedge clk);
            @(negedge clk);
            penable = 1'b1;

            @(posedge clk);
            data = prdata;
            err  = pslverr;
            @(negedge clk);
            apb_idle();
        end
    endtask

    task automatic ps2_idle();
        begin
            ps2_clk  = 1'b1;
            ps2_data = 1'b1;
        end
    endtask

    task automatic ps2_send_bit(input logic b);
        begin
            ps2_data = b;
            #60ns;
            ps2_clk  = 1'b0;
            #60ns;
            ps2_clk  = 1'b1;
            #60ns;
        end
    endtask

    task automatic ps2_send_byte(
        input logic [7:0] data,
        input logic       force_bad_parity = 1'b0,
        input logic       force_bad_stop = 1'b0
    );
        logic parity;
        int bit_idx;
        begin
            parity = ~(^data);
            if (force_bad_parity)
                parity = ~parity;

            ps2_send_bit(1'b0);

            for (bit_idx = 0; bit_idx < 8; bit_idx++)
                ps2_send_bit(data[bit_idx]);

            ps2_send_bit(parity);
            ps2_send_bit(force_bad_stop ? 1'b0 : 1'b1);

            ps2_idle();
            #100ns;
        end
    endtask

endinterface : apb_ps2_controller_interface
`default_nettype wire