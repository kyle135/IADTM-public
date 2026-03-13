`timescale 1ns/1ps

import uvm_pkg::*;
`include "uvm_macros.svh"
import APB_hdl_pkg::*;
import APBMemoryInterface_hvl_pkg::*;

module APBMemoryInterface_tb;

  parameter D = 32;
  parameter N = 1024;
  parameter A = 10;
  parameter B = 4;
  parameter O = 1;

  logic clk;
  logic rst_n;

  APBMemoryInterface_Interface #(D, A, B, O) apb_if(clk, rst_n);

  APBMemoryInterface #(D, N, A, B, O) dut (
    .clk    (clk),
    .rst_n  (rst_n),
    .apb    (apb_if)
    // ... other ports ...
  );

  initial clk = 0;
  always #5 clk = ~clk;

  initial begin
    rst_n = 0;
    #20;
    rst_n = 1;
  end

  initial begin
    uvm_config_db#(virtual APBMemoryInterface_Interface #(D, A, B, O))::set(null, "*", "vif", apb_if);
    run_test("apb_mem_test");
  end

endmodule