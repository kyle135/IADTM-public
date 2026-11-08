//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  axim_axis_dma_tb
// Description:  UVM Testbench Top for axim_axis_dma.
//               Instantiates:
//               - Dual clocks (AXI-MM 250 MHz, AXI-Stream 100 MHz)
//               - Behavioral AXI Read Slave Memory (responds to DUT's read requests)
//               - DUT (axim_axis_dma)
//               - UVM Interface
//               - uvm_config_db setup and run_test
//-----------------------------------------------------------------------------
import uvm_pkg::*;
`include "uvm_macros.svh"
import axim_axis_dma_hvl_pkg::*;

`timescale 1ns/1ns   // as its interface: Questa rejects a top with none (vsim-3009)
module axim_axis_dma_tb();

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    localparam integer AXI       =  1;
    localparam integer AXA       = 32;
    localparam integer AXL       =  8;
    localparam integer AXS       =  3;
    localparam integer AXT       =  2;
    localparam integer AXP       =  3;
    localparam integer AXC       =  3;
    localparam integer AXD       = 64;
    localparam integer AXB       = AXD / 8;
    localparam integer AXR       =  2;
    localparam integer AXSAMPLE  = 8192;
    localparam integer MEM_DEPTH = 8192;
    localparam integer ADDR_LSB  = $clog2(AXD / 8);  // 3 for 64-bit

    //-----------------------------------------------------------------------------------
    // Clock Generation
    //-----------------------------------------------------------------------------------
    bit axim_clk = 1'b0;
    bit axis_clk = 1'b0;
    initial forever axim_clk = #2.000ns ~axim_clk;   // 250 MHz AXI-MM clock
    initial forever axis_clk = #5.000ns ~axis_clk;   // 100 MHz AXI-Stream clock

    //-----------------------------------------------------------------------------------
    // Interface
    //-----------------------------------------------------------------------------------
    axim_axis_dma_interface
    #(  .AXA        ( AXA       ),
        .AXD        ( AXD       ),
        .AXL        ( AXL       ),
        .AXS        ( AXS       ),
        .AXT        ( AXT       ),
        .AXR        ( AXR       ),
        .MEM_DEPTH  ( MEM_DEPTH ))
    intf
    (   .axim_clk   ( axim_clk  ),
        .axis_clk   ( axis_clk  ));

    //-----------------------------------------------------------------------------------
    // Behavioral AXI Read Slave Memory
    //
    // Responds to AXI4 read burst requests from the DUT. Reads data from the
    // interface's backdoor_mem[] array. Implements a simple 2-state FSM:
    //   S_IDLE:  arready=1, waiting for arvalid
    //   S_BURST: Streaming rdata beats back, advancing address per beat
    //-----------------------------------------------------------------------------------
    typedef enum int { S_IDLE, S_BURST } slave_state_t;
    slave_state_t          slave_state;
    reg [AXA-1:0]          slave_addr;
    reg [AXL-1:0]          slave_beats_remaining;

    always @(posedge axim_clk or negedge intf.axim_rst_n) begin
        if (!intf.axim_rst_n) begin
            intf.arready          <= 1'b1;
            intf.rvalid           <= 1'b0;
            intf.rdata            <= {AXD{1'b0}};
            intf.rlast            <= 1'b0;
            intf.rresp            <= 2'b00;
            slave_addr            <= {AXA{1'b0}};
            slave_beats_remaining <= {AXL{1'b0}};
            slave_state           <= S_IDLE;
        end else begin
            case (slave_state)
                S_IDLE: begin
                    // Wait for valid read address from DUT
                    if (intf.arvalid && intf.arready) begin
                        slave_addr            <= intf.araddr;
                        slave_beats_remaining <= intf.arlen;
                        intf.arready          <= 1'b0;
                        // Drive first data beat
                        intf.rdata            <= intf.backdoor_mem[intf.araddr >> ADDR_LSB];
                        intf.rvalid           <= 1'b1;
                        intf.rlast            <= (intf.arlen == 0);
                        intf.rresp            <= 2'b00;  // OKAY
                        slave_state           <= S_BURST;
                    end
                end
                S_BURST: begin
                    // Handshake: advance on rvalid && rready
                    if (intf.rvalid && intf.rready) begin
                        if (intf.rlast) begin
                            // Last beat accepted — return to idle
                            intf.rvalid           <= 1'b0;
                            intf.rlast            <= 1'b0;
                            intf.arready          <= 1'b1;
                            slave_state           <= S_IDLE;
                        end else begin
                            // Advance to next beat
                            slave_addr            <= slave_addr + (AXD / 8);
                            slave_beats_remaining <= slave_beats_remaining - 1;
                            intf.rdata            <= intf.backdoor_mem[(slave_addr + (AXD / 8)) >> ADDR_LSB];
                            intf.rlast            <= (slave_beats_remaining == 1);
                        end
                    end
                    // If rvalid && !rready, hold current data (slave waits)
                end
                default: begin
                    slave_state <= S_IDLE;
                end
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // DUT Instance
    //-----------------------------------------------------------------------------------
    axim_axis_dma
    #(  //-----------------------------------------//-----------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//-----------------------------------
        .AXI                ( AXI               ),
        .AXA                ( AXA               ),
        .AXL                ( AXL               ),
        .AXS                ( AXS               ),
        .AXT                ( AXT               ),
        .AXP                ( AXP               ),
        .AXC                ( AXC               ),
        .AXD                ( AXD               ),
        .AXB                ( AXB               ),
        .AXR                ( AXR               ),
        .AXSAMPLE           ( AXSAMPLE          ))
    u_dut
    (   //-----------------------------------------//-----------------------------------
        // AXI Memory Mapped Interface             // Direction, size and descriptions
        //-----------------------------------------//-----------------------------------
        .m_axim_clk         ( axim_clk          ),
        .m_axim_rst_n        ( intf.axim_rst_n    ),
        // DMA Control                             //-----------------------------------
        .m_axim_read_addr   ( intf.read_addr    ),
        .m_axim_read_length ( intf.read_length  ),
        .m_axim_read_start  ( intf.read_start   ),
        .m_axim_read_busy   ( intf.read_busy    ),
        .m_axim_read_done   ( intf.read_done    ),
        // AXI Read Address Channel                //-----------------------------------
        .m_axim_araddr      ( intf.araddr       ),
        .m_axim_arlen       ( intf.arlen        ),
        .m_axim_arsize      ( intf.arsize       ),
        .m_axim_arburst     ( intf.arburst      ),
        .m_axim_arvalid     ( intf.arvalid      ),
        .m_axim_arready     ( intf.arready      ),
        // AXI Read Data Channel                   //-----------------------------------
        .m_axim_rdata       ( intf.rdata        ),
        .m_axim_rresp       ( intf.rresp        ),
        .m_axim_rlast       ( intf.rlast        ),
        .m_axim_rvalid      ( intf.rvalid       ),
        .m_axim_rready      ( intf.rready       ),
        // AXI-Stream Output                       //-----------------------------------
        .m_axis_clk         ( axis_clk          ),
        .m_axis_rst_n        ( intf.axis_rst_n    ),
        .m_axis_tdata       ( intf.tdata        ),
        .m_axis_tvalid      ( intf.tvalid       ),
        .m_axis_tready      ( intf.tready       ));

    //-----------------------------------------------------------------------------------
    // Reset Generation
    //-----------------------------------------------------------------------------------
    initial begin
        intf.axim_rst_n = 1'b0;
        #50ns;
        intf.axim_rst_n = 1'b1;
    end

    initial begin
        intf.axis_rst_n = 1'b0;
        #50ns;
        intf.axis_rst_n = 1'b1;
    end

    //-----------------------------------------------------------------------------------
    // UVM Configuration and Test Launch
    //-----------------------------------------------------------------------------------
    initial begin
        axim_axis_dma_config dma_cfg;

        $dumpfile("axim_axis_dma.vcd");
        $dumpvars(0, axim_axis_dma_tb);
        $dumpon;

        // Create configuration object
        dma_cfg = axim_axis_dma_config::type_id::create("dma_cfg");
        dma_cfg.is_active = UVM_ACTIVE;

        // Set virtual interface for all UVM components
        uvm_config_db#(virtual axim_axis_dma_interface)::set(null, "*", "dma_intf", intf);

        // Set configuration object for all UVM components
        uvm_config_db#(axim_axis_dma_config)::set(null, "*", "dma_cfg", dma_cfg);

        // Initialize backdoor memory to zero
        for (int i = 0; i < MEM_DEPTH; i++) begin
            intf.backdoor_mem[i] = {AXD{1'b0}};
        end

        // Launch UVM test
        run_test("axim_axis_dma_test");
    end

    // UVM pass/fail summary
    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[axim_axis_dma_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[axim_axis_dma_tb] SIMULATION PASS");
        else
            $display("[axim_axis_dma_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : axim_axis_dma_tb
