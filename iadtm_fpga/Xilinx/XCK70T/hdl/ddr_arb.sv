`timescale 1ns / 1ps
//============================================================================
// Module: ddr_arb  (Xilinx XCK70T)
// Description: Shared DDR2 Arbiter — CPU AHB + PCIe DMA → MIG 7-Series Native
//
// Provides shared DDR2 access to three requestors:
//   Port 0 — CPU complex, AHB instruction-bus master  (instr_* from mips32_1x4)
//   Port 1 — CPU complex, AHB data-bus master         (cpu_* from mips32_1x4)
//   Port 2 — PCIe DMA engine, 64-bit AXI-Stream TLP interface (stub — idle)
//
// Translates AHB requestors to the MIG 7-series native application interface.
//
// Internal structure:
//   1. Per-port AHB address/data capture (p0 and p1) — single always block
//   2. Round-robin arbiter (1-bit last_grant toggle)
//   3. Central FSM: IDLE → ISSUE → WAIT_RD
//   4. MIG command/data steering
//   5. PCIe port held idle (pcie_rx_tready=1, all TX outputs=0)
//
// Address/Data Mapping:
//   DDR window base : 32'h8000_0000
//   MIG word size   : 256 bits = 32 bytes
//   app_addr[26:0]  = {3'b0, ahb_addr[28:5]}  (byte_addr - base) >> 5
//   word_sel        = ahb_addr[4:2]            (which 32-bit lane in burst)
//   Write data      = {8{HWDATA}}              (replicate to all lanes)
//   Write mask      = 32'hFFFF_FFFF & ~(32'hF << {word_sel, 2'b00})
//   Read extract    = app_rd_data[{word_sel,5'b00000} +: 32]
//============================================================================

module ddr_arb
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         clk,               // MIG UI clock (all internal logic)
    input  wire         rstn,              // Active-low synchronous reset
    //--------------------------------------//-------------------------------------------
    // Port 0 — CPU AHB Instruction-Bus    // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         instr_HSEL,        // Transfer select, active high
    input  wire         instr_HWRITE,      // Write enable (always 0 for I-bus)
    input  wire [  1:0] instr_HTRANS,      // Transfer type (IDLE/BUSY/NONSEQ/SEQ)
    input  wire [  2:0] instr_HSIZE,       // Transfer size (typically 2=32-bit)
    input  wire [  3:0] instr_HPROT,       // Protection control (I-bus only)
    input  wire [ 31:0] instr_HADDR,       // Fetch address
    input  wire [ 31:0] instr_HWDATA,      // Write data (unused for I-bus)
    output wire [ 31:0] instr_HRDATA,      // Instruction word to CPU
    output wire         instr_HREADY,      // Fetch complete, active high
    //--------------------------------------//-------------------------------------------
    // Port 1 — CPU AHB Data-Bus (slave)   // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         cpu_HSEL,          // Transfer select, active high
    input  wire         cpu_HWRITE,        // Write enable, active high
    input  wire [  1:0] cpu_HTRANS,        // Transfer type (IDLE/BUSY/NONSEQ/SEQ)
    input  wire [  2:0] cpu_HSIZE,         // Transfer size (0=8-bit, 1=16-bit, 2=32-bit)
    input  wire [ 31:0] cpu_HADDR,         // Transfer address
    input  wire [ 31:0] cpu_HWDATA,        // Write data from CPU
    output wire [ 31:0] cpu_HRDATA,        // Read data to CPU
    output wire         cpu_HREADY,        // Transfer complete, active high
    //--------------------------------------//-------------------------------------------
    // Port 2 — PCIe AXI-Stream RX (slave) // TLPs arriving from the PCIe core
    //--------------------------------------//-------------------------------------------
    input  wire [ 63:0] pcie_rx_tdata,     // TLP data from PCIe core
    input  wire [  7:0] pcie_rx_tkeep,     // TLP byte enables
    input  wire         pcie_rx_tvalid,    // TLP data valid
    output wire         pcie_rx_tready,    // Ready to accept TLP
    input  wire         pcie_rx_tlast,     // End-of-TLP
    //--------------------------------------//-------------------------------------------
    // Port 2 — PCIe AXI-Stream TX (master)// Completions sent back to the PCIe core
    //--------------------------------------//-------------------------------------------
    output wire [ 63:0] pcie_tx_tdata,     // Completion TLP data
    output wire [  7:0] pcie_tx_tkeep,     // Completion TLP byte enables
    output wire         pcie_tx_tvalid,    // Completion TLP valid
    input  wire         pcie_tx_tready,    // PCIe core ready to accept
    output wire         pcie_tx_tlast,     // End-of-completion TLP
    //--------------------------------------//-------------------------------------------
    // MIG 7-Series Native App (master)    // Descriptions — drives DDR2 MIG controller
    //--------------------------------------//-------------------------------------------
    output wire [  2:0] app_cmd,           // Command: 3'b000=Write, 3'b001=Read
    output wire [ 26:0] app_addr,          // Word address (byte_addr >> 3)
    output wire         app_en,            // Command enable strobe
    input  wire         app_rdy,           // MIG ready to accept command
    output wire [255:0] app_wdf_data,      // Write data (256-bit burst)
    output wire [ 31:0] app_wdf_mask,      // Write byte mask (1 = ignore byte)
    output wire         app_wdf_wren,      // Write data enable
    output wire         app_wdf_end,       // Last beat of write burst
    input  wire         app_wdf_rdy,       // MIG write-data FIFO ready
    input  wire [255:0] app_rd_data,       // Read data from MIG
    input  wire         app_rd_data_valid, // Read data valid
    input  wire         app_rd_data_end    // Last beat of read burst
);

    //==========================================================================
    // Parameters / localparams
    //==========================================================================

    // Central FSM state encoding
    localparam [1:0] ST_IDLE    = 2'd0;
    localparam [1:0] ST_ISSUE   = 2'd1;
    localparam [1:0] ST_WAIT_RD = 2'd2;

    //==========================================================================
    // Port 2 — PCIe stub: accept all RX, drive TX idle
    //==========================================================================

    assign pcie_rx_tready = 1'b1;
    assign pcie_tx_tdata  = 64'd0;
    assign pcie_tx_tkeep  = 8'd0;
    assign pcie_tx_tvalid = 1'b0;
    assign pcie_tx_tlast  = 1'b0;

    //==========================================================================
    // All state registers — single always block to avoid multi-driver conflicts
    //==========================================================================

    // Port 0 registers
    reg        p0_pending;      // AHB transaction waiting for DDR service
    reg        p0_write;        // captured HWRITE
    reg [31:0] p0_addr;         // captured HADDR
    reg [31:0] p0_wdata;        // captured HWDATA
    reg        p0_wdata_rdy;    // HWDATA has been latched (data phase complete)
    reg [31:0] p0_rdata;        // read result returned to AHB master
    reg        p0_hready_r;     // HREADY output register

    // Port 0 internal FSM for AHB data-phase capture
    reg        p0_wait_wdata;   // flag: address latched, waiting for data phase

    // Port 1 registers
    reg        p1_pending;
    reg        p1_write;
    reg [31:0] p1_addr;
    reg [31:0] p1_wdata;
    reg        p1_wdata_rdy;
    reg [31:0] p1_rdata;
    reg        p1_hready_r;

    // Port 1 internal FSM for AHB data-phase capture
    reg        p1_wait_wdata;

    // Central FSM registers
    reg [1:0]  state;
    reg        last_grant;      // 0 = last served p0, 1 = last served p1
    reg        grant;           // port currently being served (0=p0, 1=p1)
    reg        active_write;    // 1=write, 0=read for the active transfer
    reg [31:0] active_addr;     // address of the active MIG transfer
    reg        mig_cmd_issued;  // 1 after app_en first raised in ST_ISSUE

    // MIG output registers
    reg [  2:0] r_app_cmd;
    reg [ 26:0] r_app_addr;
    reg         r_app_en;
    reg [255:0] r_app_wdf_data;
    reg [ 31:0] r_app_wdf_mask;
    reg         r_app_wdf_wren;
    reg         r_app_wdf_end;

    //==========================================================================
    // Combinational convenience wires
    //==========================================================================

    // A port is "ready to service" when it has a pending transaction AND its
    // write-data (or read — no wdata needed) is latched.
    wire p0_req;
    wire p1_req;
    assign p0_req = p0_pending & p0_wdata_rdy;
    assign p1_req = p1_pending & p1_wdata_rdy;

    //==========================================================================
    // Output assignments
    //==========================================================================

    assign instr_HREADY  = p0_hready_r;
    assign instr_HRDATA  = p0_rdata;
    assign cpu_HREADY    = p1_hready_r;
    assign cpu_HRDATA    = p1_rdata;

    assign app_cmd       = r_app_cmd;
    assign app_addr      = r_app_addr;
    assign app_en        = r_app_en;
    assign app_wdf_data  = r_app_wdf_data;
    assign app_wdf_mask  = r_app_wdf_mask;
    assign app_wdf_wren  = r_app_wdf_wren;
    assign app_wdf_end   = r_app_wdf_end;

    //==========================================================================
    // Single always block — AHB capture + central FSM + MIG sequencer
    // All registers written here ONLY to avoid multi-driver synthesis errors.
    //==========================================================================

    always @(posedge clk) begin
        if (!rstn) begin
            //------------------------------------------------------------------
            // Reset all state
            //------------------------------------------------------------------
            p0_pending      <= 1'b0;
            p0_write        <= 1'b0;
            p0_addr         <= 32'd0;
            p0_wdata        <= 32'd0;
            p0_wdata_rdy    <= 1'b0;
            p0_rdata        <= 32'd0;
            p0_hready_r     <= 1'b1;
            p0_wait_wdata   <= 1'b0;

            p1_pending      <= 1'b0;
            p1_write        <= 1'b0;
            p1_addr         <= 32'd0;
            p1_wdata        <= 32'd0;
            p1_wdata_rdy    <= 1'b0;
            p1_rdata        <= 32'd0;
            p1_hready_r     <= 1'b1;
            p1_wait_wdata   <= 1'b0;

            state           <= ST_IDLE;
            last_grant      <= 1'b0;
            grant           <= 1'b0;
            active_write    <= 1'b0;
            active_addr     <= 32'd0;
            mig_cmd_issued  <= 1'b0;

            r_app_cmd       <= 3'b000;
            r_app_addr      <= 27'd0;
            r_app_en        <= 1'b0;
            r_app_wdf_data  <= 256'd0;
            r_app_wdf_mask  <= 32'hFFFF_FFFF;
            r_app_wdf_wren  <= 1'b0;
            r_app_wdf_end   <= 1'b0;
        end else begin

            //==================================================================
            // PORT 0 — AHB address/data capture (instruction bus)
            //
            // AHB two-phase protocol:
            //   Cycle N   (address phase): HSEL & HTRANS[1] & HREADY=1
            //             → latch HADDR, HWRITE; deassert HREADY to stall master
            //   Cycle N+1 (data phase):    HWDATA valid
            //             → latch HWDATA; set wdata_rdy; master stays stalled
            //   Completion (by FSM):        clear pending; reassert HREADY
            //==================================================================

            // Address phase detection: only when HREADY is high (no stall) and
            // not already holding a pending transaction awaiting data latch.
            if (instr_HSEL && instr_HTRANS[1] && p0_hready_r && !p0_wait_wdata) begin
                p0_addr        <= instr_HADDR;
                p0_write       <= instr_HWRITE;
                p0_wdata_rdy   <= 1'b0;
                p0_wait_wdata  <= 1'b1;   // expect HWDATA next cycle
                p0_hready_r    <= 1'b0;   // stall AHB master
                // p0_pending set after wdata captured, below
            end

            // Data phase: HWDATA is valid on the cycle after address phase.
            // p0_wait_wdata=1 means we captured the address last cycle.
            if (p0_wait_wdata) begin
                p0_wdata      <= instr_HWDATA;
                p0_wdata_rdy  <= 1'b1;
                p0_wait_wdata <= 1'b0;
                p0_pending    <= 1'b1;
            end

            //==================================================================
            // PORT 1 — AHB address/data capture (data bus)
            //==================================================================

            if (cpu_HSEL && cpu_HTRANS[1] && p1_hready_r && !p1_wait_wdata) begin
                p1_addr        <= cpu_HADDR;
                p1_write       <= cpu_HWRITE;
                p1_wdata_rdy   <= 1'b0;
                p1_wait_wdata  <= 1'b1;
                p1_hready_r    <= 1'b0;
            end

            if (p1_wait_wdata) begin
                p1_wdata      <= cpu_HWDATA;
                p1_wdata_rdy  <= 1'b1;
                p1_wait_wdata <= 1'b0;
                p1_pending    <= 1'b1;
            end

            //==================================================================
            // CENTRAL FSM — arbiter + MIG sequencer
            //==================================================================

            case (state)

                //--------------------------------------------------------------
                // ST_IDLE: wait for a port request, apply round-robin arbitration
                //--------------------------------------------------------------
                ST_IDLE: begin
                    // Ensure MIG outputs are deasserted when idle
                    r_app_en       <= 1'b0;
                    r_app_wdf_wren <= 1'b0;
                    r_app_wdf_end  <= 1'b0;
                    r_app_wdf_mask <= 32'hFFFF_FFFF;
                    mig_cmd_issued <= 1'b0;

                    if (p0_req || p1_req) begin
                        // Round-robin: if both pending, serve opposite of last_grant;
                        // if only one, serve it.
                        if (p0_req && p1_req) begin
                            grant <= ~last_grant;
                        end else begin
                            grant <= p1_req ? 1'b1 : 1'b0;
                        end
                        state <= ST_ISSUE;
                    end
                end

                //--------------------------------------------------------------
                // ST_ISSUE: issue command (and write data) to MIG, wait for
                //           acceptance handshake.
                //
                // On the first cycle of ISSUE (mig_cmd_issued=0):
                //   - Capture active_addr / active_write from the granted port
                //   - Assert app_en, app_cmd, app_addr
                //   - For writes: assert app_wdf_wren / app_wdf_end / wdf_data
                //   - Set mig_cmd_issued=1
                //
                // On subsequent cycles (mig_cmd_issued=1):
                //   - Write: wait for app_rdy & app_wdf_rdy → complete transaction
                //   - Read : wait for app_rdy            → deassert app_en, go WAIT_RD
                //--------------------------------------------------------------
                ST_ISSUE: begin
                    if (!mig_cmd_issued) begin
                        // Latch the active transaction parameters
                        if (grant == 1'b0) begin
                            active_addr  <= p0_addr;
                            active_write <= p0_write;
                            // MIG command register
                            r_app_cmd    <= p0_write ? 3'b000 : 3'b001;
                            r_app_addr   <= {3'b000, p0_addr[28:5]};
                            // Write data/mask (valid for writes; ignored by MIG on reads)
                            r_app_wdf_data <= {8{p0_wdata}};
                            r_app_wdf_mask <= p0_write
                                ? (32'hFFFF_FFFF & ~(32'hF << {p0_addr[4:2], 2'b00}))
                                : 32'hFFFF_FFFF;
                            r_app_wdf_wren <= p0_write;
                            r_app_wdf_end  <= p0_write;
                        end else begin
                            active_addr  <= p1_addr;
                            active_write <= p1_write;
                            r_app_cmd    <= p1_write ? 3'b000 : 3'b001;
                            r_app_addr   <= {3'b000, p1_addr[28:5]};
                            r_app_wdf_data <= {8{p1_wdata}};
                            r_app_wdf_mask <= p1_write
                                ? (32'hFFFF_FFFF & ~(32'hF << {p1_addr[4:2], 2'b00}))
                                : 32'hFFFF_FFFF;
                            r_app_wdf_wren <= p1_write;
                            r_app_wdf_end  <= p1_write;
                        end
                        r_app_en       <= 1'b1;
                        mig_cmd_issued <= 1'b1;

                    end else begin
                        // Command already presented to MIG — await acceptance
                        if (active_write) begin
                            // Write acceptance: MIG must assert both app_rdy and
                            // app_wdf_rdy in the same cycle.
                            if (app_rdy && app_wdf_rdy) begin
                                // MIG accepted — deassert enables
                                r_app_en       <= 1'b0;
                                r_app_wdf_wren <= 1'b0;
                                r_app_wdf_end  <= 1'b0;
                                r_app_wdf_mask <= 32'hFFFF_FFFF;
                                mig_cmd_issued <= 1'b0;
                                last_grant     <= grant;
                                // Complete the AHB transaction for the granted port
                                if (grant == 1'b0) begin
                                    p0_pending   <= 1'b0;
                                    p0_wdata_rdy <= 1'b0;
                                    p0_hready_r  <= 1'b1;
                                end else begin
                                    p1_pending   <= 1'b0;
                                    p1_wdata_rdy <= 1'b0;
                                    p1_hready_r  <= 1'b1;
                                end
                                state <= ST_IDLE;
                            end
                            // else: hold app_en, wdf_wren, wdf_end until accepted

                        end else begin
                            // Read acceptance: MIG asserts app_rdy
                            if (app_rdy) begin
                                r_app_en       <= 1'b0;
                                mig_cmd_issued <= 1'b0;
                                state          <= ST_WAIT_RD;
                            end
                            // else: hold app_en until accepted
                        end
                    end
                end

                //--------------------------------------------------------------
                // ST_WAIT_RD: read command accepted; wait for read data valid
                //--------------------------------------------------------------
                ST_WAIT_RD: begin
                    if (app_rd_data_valid) begin
                        // Extract the 32-bit word from the 256-bit MIG burst word.
                        // Use the saved addr register for the active port so that
                        // word_sel remains stable even if a new AHB transfer started.
                        if (grant == 1'b0) begin
                            p0_rdata    <= app_rd_data[{p0_addr[4:2], 5'b00000} +: 32];
                            p0_pending  <= 1'b0;
                            p0_wdata_rdy <= 1'b0;
                            p0_hready_r <= 1'b1;
                        end else begin
                            p1_rdata    <= app_rd_data[{p1_addr[4:2], 5'b00000} +: 32];
                            p1_pending  <= 1'b0;
                            p1_wdata_rdy <= 1'b0;
                            p1_hready_r <= 1'b1;
                        end
                        last_grant <= grant;
                        state      <= ST_IDLE;
                    end
                end

                //--------------------------------------------------------------
                default: state <= ST_IDLE;

            endcase
        end
    end

endmodule
