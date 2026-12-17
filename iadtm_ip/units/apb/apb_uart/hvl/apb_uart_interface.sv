// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  APB UART verification interface
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

interface apb_uart_interface #(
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
    logic              txd;
    logic              rxd;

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

    task automatic uart_drive_byte(
        input byte unsigned data,
        input int bit_cycles = 104
    );
        begin
            rxd = 1'b1;
            repeat (bit_cycles) @(posedge clk);
            rxd = 1'b0;
            repeat (bit_cycles) @(posedge clk);

            for (int bit_idx = 0; bit_idx < 8; bit_idx++) begin
                rxd = data[bit_idx];
                repeat (bit_cycles) @(posedge clk);
            end

            rxd = 1'b1;
            repeat (bit_cycles) @(posedge clk);
        end
    endtask

endinterface : apb_uart_interface
`default_nettype wire
