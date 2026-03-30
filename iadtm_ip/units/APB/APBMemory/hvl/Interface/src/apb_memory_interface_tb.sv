`timescale 1ns/1ps

import uvm_pkg::*;
`include "uvm_macros.svh"
import apb_hdl_pkg::*;
import apb_memory_interface_hvl_pkg::*;

module apb_memory_interface_tb;

  parameter D = 32;
  parameter N = 1024;
  parameter A = 10;
  parameter B = 4;
  parameter O = 1;

  logic clk;
  logic rst_n;

  apb_memory_interface_interface #(D, A, B, O) apb_if(clk, rst_n);

  apb_memory_interface #(D, N, A, B, O) dut (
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
    uvm_config_db#(virtual apb_memory_interface_interface #(D, A, B, O))::set(null, "*", "vif", apb_if);
    run_test("apb_mem_test");
  end

endmodule