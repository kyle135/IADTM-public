`timescale 1ns / 1ps
//============================================================================
// Module: ddr_arb  (Altera Cyclone IV EP4CGX75)
// Description: Shared DDR2 Arbiter — CPU AHB + PCIe DMA → Avalon-MM
//
// Provides shared DDR2 access to three requestors:
//   Port 0 — CPU complex, AHB instruction-bus master  (instr_* from mips32_1x4)
//   Port 1 — CPU complex, AHB data-bus master         (cpu_* from mips32_1x4)
//   Port 2 — PCIe DMA engine, 64-bit Avalon-ST TLP interface (stub — idle)
//
// Translates AHB requestors to the ALTMEMPHY Avalon-MM controller interface.
//
// Internal structure:
//   1. AHB-to-Avalon-MM bridge (I-bus)  — 32-bit AHB → 64-bit Avalon-MM (instruction fetches)
//   2. AHB-to-Avalon-MM bridge (D-bus)  — 32-bit AHB → 64-bit Avalon-MM (data read/write)
//   3. PCIe TLP decoder                 — stubbed; PCIe outputs held idle
//   4. 2-port Avalon-MM arbiter         — round-robin between Port 0 and Port 1
//
// Address mapping:
//   DDR window base    : 32'h8000_0000
//   Avalon-MM word     : 64 bits (8 bytes)
//   avl_address[23:0]  = (ahb_addr - 32'h8000_0000) >> 3  →  ahb_addr[26:3]
//   half_sel           = ahb_addr[2]
//   Write byte-enables : half_sel=0 → 8'h0F,  half_sel=1 → 8'hF0
//   Read word select   : half_sel=0 → [31:0],  half_sel=1 → [63:32]
//============================================================================

module ddr_arb
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         clk,               // DDR PHY clock (all internal logic)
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
    // Port 2 — PCIe Avalon-ST RX (slave)  // TLPs arriving from PCIe Hard IP
    //--------------------------------------//-------------------------------------------
    input  wire [ 63:0] pcie_rx_data,      // TLP data from PCIe core
    input  wire         pcie_rx_valid,     // TLP data valid
    input  wire         pcie_rx_sop,       // Start of TLP
    input  wire         pcie_rx_eop,       // End of TLP
    input  wire         pcie_rx_err,       // TLP error indicator
    output wire         pcie_rx_ready,     // Ready to accept TLP data
    //--------------------------------------//-------------------------------------------
    // Port 2 — PCIe Avalon-ST TX (master) // Completions sent back to PCIe Hard IP
    //--------------------------------------//-------------------------------------------
    output wire [ 63:0] pcie_tx_data,      // Completion TLP data
    output wire         pcie_tx_valid,     // Completion TLP valid
    output wire         pcie_tx_sop,       // Start of completion TLP
    output wire         pcie_tx_eop,       // End of completion TLP
    output wire         pcie_tx_err,       // Completion TLP error
    input  wire         pcie_tx_ready,     // PCIe core ready to accept
    //--------------------------------------//-------------------------------------------
    // Avalon-MM (master)                  // Descriptions — drives DDR2 ALTMEMPHY
    //--------------------------------------//-------------------------------------------
    output wire [ 23:0] avl_address,       // Byte address
    output wire         avl_read,          // Read request strobe
    output wire         avl_write,         // Write request strobe
    output wire [  7:0] avl_byteenable,    // Byte enables (1 = valid byte)
    output wire         avl_size,          // Burst size (encoded binary)
    output wire         avl_burstbegin,    // Burst-begin strobe
    output wire [ 63:0] avl_writedata,     // Write data
    input  wire         avl_ready,         // Controller ready (inverse of waitrequest)
    input  wire [ 63:0] avl_readdata,      // Read data from controller
    input  wire         avl_readdatavalid  // Read data valid
);

    //=========================================================================
    // State encoding
    //=========================================================================
    localparam ST_IDLE    = 2'd0;
    localparam ST_ISSUE   = 2'd1;
    localparam ST_WAIT_RD = 2'd2;

    //=========================================================================
    // Per-port pending registers
    //=========================================================================

    // ------- Port 0 (instruction bus) ----------------------------------------
    reg         p0_pending;    // transaction is waiting for the arbiter
    reg         p0_write;      // 1 = write, 0 = read
    reg [23:0]  p0_addr;       // captured Avalon-MM word address
    reg         p0_half;       // which 32-bit half of the 64-bit word
    reg [31:0]  p0_wdata;      // captured write data (latched one cycle after addr)
    reg         p0_wdata_rdy;  // write data has been latched
    reg         p0_hready_r;   // registered HREADY output
    reg [31:0]  p0_hrdata_r;   // registered HRDATA output

    // AHB address-phase qualified active signal for port 0
    wire p0_addr_phase = instr_HSEL & instr_HTRANS[1] & p0_hready_r;

    // ------- Port 1 (data bus) ------------------------------------------------
    reg         p1_pending;
    reg         p1_write;
    reg [23:0]  p1_addr;
    reg         p1_half;
    reg [31:0]  p1_wdata;
    reg         p1_wdata_rdy;
    reg         p1_hready_r;
    reg [31:0]  p1_hrdata_r;

    wire p1_addr_phase = cpu_HSEL & cpu_HTRANS[1] & p1_hready_r;

    //=========================================================================
    // Arbiter state
    //=========================================================================
    reg [1:0]   state;
    reg         last_grant;    // 0 = last grant was port 0, 1 = last grant was port 1
    reg         cur_port;      // port currently being served: 0 or 1
    reg         cur_write;     // write flag for current transaction
    reg [23:0]  cur_addr;      // Avalon-MM word address for current transaction
    reg         cur_half;      // half-word selector for current transaction
    reg [63:0]  cur_wdata;     // replicated write data for current transaction
    reg [7:0]   cur_be;        // byte enables for current transaction
    // Completion handshakes from arbiter FSM to per-port state machines.
    reg         p0_complete;            // Transaction on port 0 has completed (read or write)
    reg         p0_complete_is_read;    // 1 if completed transaction on port 0 was a read (data is valid)
    reg [31:0]  p0_complete_rdata;      // Read data for completed transaction on port 0 (valid if p0_complete_is_read is 1)
    reg         p1_complete;            // Transaction on port 1 has completed (read or write)
    reg         p1_complete_is_read;    // 1 if completed transaction on port 1 was a read (data is valid)
    reg [31:0]  p1_complete_rdata;      // Read data for completed transaction on port 1 (valid if p1_complete_is_read is 1)

    //=========================================================================
    // Avalon-MM registered outputs
    //=========================================================================
    reg [23:0]  r_avl_address;
    reg         r_avl_read;
    reg         r_avl_write;
    reg [7:0]   r_avl_byteenable;
    reg         r_avl_size;
    reg         r_avl_burstbegin;
    reg [63:0]  r_avl_writedata;

    //=========================================================================
    // Port 0 address-phase capture & HREADY control
    //=========================================================================
    always @(posedge clk) begin
        if (!rstn) begin
            p0_pending    <= 1'b0;
            p0_write      <= 1'b0;
            p0_addr       <= 24'd0;
            p0_half       <= 1'b0;
            p0_wdata      <= 32'd0;
            p0_wdata_rdy  <= 1'b0;
            p0_hready_r   <= 1'b1;
            p0_hrdata_r   <= 32'd0;
        end else begin
            // Default: wdata_rdy is pulsed for one cycle only
            p0_wdata_rdy <= 1'b0;

            if (p0_addr_phase && !p0_pending) begin
                // Capture address phase — deassert HREADY to stall CPU
                p0_addr     <= instr_HADDR[26:3];
                p0_half     <= instr_HADDR[2];
                p0_write    <= instr_HWRITE;
                p0_pending  <= 1'b1;
                p0_hready_r <= 1'b0;
            end

            // One cycle after address phase: latch write data
            // p0_wdata_rdy gates the FSM from issuing until data is valid
            if (p0_pending && !p0_wdata_rdy && p0_write) begin
                p0_wdata     <= instr_HWDATA;
                p0_wdata_rdy <= 1'b1;
            end else if (p0_pending && !p0_write && !p0_wdata_rdy) begin
                // For reads, data is immediately ready (no HWDATA needed)
                p0_wdata_rdy <= 1'b1;
            end

            if (p0_complete) begin
                p0_pending  <= 1'b0;
                p0_hready_r <= 1'b1;
                if (p0_complete_is_read) begin
                    p0_hrdata_r <= p0_complete_rdata;
                end
            end

            // Completion signalled by FSM (p0_hready_r goes to 1 in FSM block)
        end
    end

    //=========================================================================
    // Port 1 address-phase capture & HREADY control
    //=========================================================================
    always @(posedge clk) begin
        if (!rstn) begin
            p1_pending    <= 1'b0;
            p1_write      <= 1'b0;
            p1_addr       <= 24'd0;
            p1_half       <= 1'b0;
            p1_wdata      <= 32'd0;
            p1_wdata_rdy  <= 1'b0;
            p1_hready_r   <= 1'b1;
            p1_hrdata_r   <= 32'd0;
        end else begin
            p1_wdata_rdy <= 1'b0;

            if (p1_addr_phase && !p1_pending) begin
                p1_addr     <= cpu_HADDR[26:3];
                p1_half     <= cpu_HADDR[2];
                p1_write    <= cpu_HWRITE;
                p1_pending  <= 1'b1;
                p1_hready_r <= 1'b0;
            end

            if (p1_pending && !p1_wdata_rdy && p1_write) begin
                p1_wdata     <= cpu_HWDATA;
                p1_wdata_rdy <= 1'b1;
            end else if (p1_pending && !p1_write && !p1_wdata_rdy) begin
                p1_wdata_rdy <= 1'b1;
            end

            if (p1_complete) begin
                p1_pending  <= 1'b0;
                p1_hready_r <= 1'b1;
                if (p1_complete_is_read) begin
                    p1_hrdata_r <= p1_complete_rdata;
                end
            end
        end
    end

    //=========================================================================
    // Central arbiter FSM
    //=========================================================================
    // Arbitration combinational decision wires (computed from state at top
    // of IDLE processing — declared here so they are visible everywhere).
    wire p0_ready_to_issue = p0_pending && p0_wdata_rdy;
    wire p1_ready_to_issue = p1_pending && p1_wdata_rdy;

    // Grant select: round-robin, prefer port that was NOT served last
    wire grant_p0 = p0_ready_to_issue && (!p1_ready_to_issue || (last_grant == 1'b1));
    wire grant_p1 = p1_ready_to_issue && (!p0_ready_to_issue || (last_grant == 1'b0));

    always @(posedge clk) begin
        if (!rstn) begin
            state           <= ST_IDLE;
            last_grant      <= 1'b0;
            cur_port        <= 1'b0;
            cur_write       <= 1'b0;
            cur_addr        <= 24'd0;
            cur_half        <= 1'b0;
            cur_wdata       <= 64'd0;
            cur_be          <= 8'hFF;
            p0_complete         <= 1'b0;
            p0_complete_is_read <= 1'b0;
            p0_complete_rdata   <= 32'd0;
            p1_complete         <= 1'b0;
            p1_complete_is_read <= 1'b0;
            p1_complete_rdata   <= 32'd0;
            // Avalon-MM idle
            r_avl_address   <= 24'd0;
            r_avl_read      <= 1'b0;
            r_avl_write     <= 1'b0;
            r_avl_byteenable<= 8'hFF;
            r_avl_size      <= 1'b0;
            r_avl_burstbegin<= 1'b0;
            r_avl_writedata <= 64'd0;
        end else begin
            p0_complete         <= 1'b0;
            p0_complete_is_read <= 1'b0;
            p1_complete         <= 1'b0;
            p1_complete_is_read <= 1'b0;

            case (state)

                //--------------------------------------------------------------
                ST_IDLE: begin
                    // Deassert Avalon-MM command signals
                    r_avl_read      <= 1'b0;
                    r_avl_write     <= 1'b0;
                    r_avl_size      <= 1'b0;
                    r_avl_burstbegin<= 1'b0;

                    if (grant_p0) begin
                        // Serve port 0
                        cur_port    <= 1'b0;
                        cur_write   <= p0_write;
                        cur_addr    <= p0_addr;
                        cur_half    <= p0_half;
                        cur_wdata   <= {p0_wdata, p0_wdata};
                        cur_be      <= p0_half ? 8'hF0 : 8'h0F;
                        last_grant  <= 1'b0;
                        state       <= ST_ISSUE;
                    end else if (grant_p1) begin
                        // Serve port 1
                        cur_port    <= 1'b1;
                        cur_write   <= p1_write;
                        cur_addr    <= p1_addr;
                        cur_half    <= p1_half;
                        cur_wdata   <= {p1_wdata, p1_wdata};
                        cur_be      <= p1_half ? 8'hF0 : 8'h0F;
                        last_grant  <= 1'b1;
                        state       <= ST_ISSUE;
                    end
                    // else stay IDLE
                end

                //--------------------------------------------------------------
                ST_ISSUE: begin
                    // Drive Avalon-MM command
                    r_avl_address   <= cur_addr;
                    r_avl_byteenable<= cur_be;
                    r_avl_size      <= 1'b1;
                    r_avl_burstbegin<= 1'b1;
                    r_avl_writedata <= cur_wdata;

                    if (cur_write) begin
                        r_avl_write <= 1'b1;
                        r_avl_read  <= 1'b0;
                    end else begin
                        r_avl_read  <= 1'b1;
                        r_avl_write <= 1'b0;
                    end

                    if (avl_ready) begin
                        // Controller accepted the command
                        r_avl_read      <= 1'b0;
                        r_avl_write     <= 1'b0;
                        r_avl_size      <= 1'b0;
                        r_avl_burstbegin<= 1'b0;

                        if (cur_write) begin
                            // Write complete — release the port
                            if (cur_port == 1'b0) begin
                                p0_complete         <= 1'b1;
                                p0_complete_is_read <= 1'b0;
                            end else begin
                                p1_complete         <= 1'b1;
                                p1_complete_is_read <= 1'b0;
                            end
                            state <= ST_IDLE;
                        end else begin
                            // Read accepted — wait for read data
                            state <= ST_WAIT_RD;
                        end
                    end
                end

                //--------------------------------------------------------------
                ST_WAIT_RD: begin
                    // Avalon-MM command already deasserted when we entered here
                    r_avl_read      <= 1'b0;
                    r_avl_write     <= 1'b0;
                    r_avl_size      <= 1'b0;
                    r_avl_burstbegin<= 1'b0;

                    if (avl_readdatavalid) begin
                        // Latch read data into the correct port
                        if (cur_port == 1'b0) begin
                            p0_complete         <= 1'b1;
                            p0_complete_is_read <= 1'b1;
                            p0_complete_rdata   <= cur_half ? avl_readdata[63:32]
                                                            : avl_readdata[31:0];
                        end else begin
                            p1_complete         <= 1'b1;
                            p1_complete_is_read <= 1'b1;
                            p1_complete_rdata   <= cur_half ? avl_readdata[63:32]
                                                            : avl_readdata[31:0];
                        end
                        state <= ST_IDLE;
                    end
                end

                //--------------------------------------------------------------
                default: state <= ST_IDLE;

            endcase
        end
    end

    //=========================================================================
    // Output assignments — AHB ports
    //=========================================================================
    assign instr_HREADY = p0_hready_r;
    assign instr_HRDATA = p0_hrdata_r;

    assign cpu_HREADY   = p1_hready_r;
    assign cpu_HRDATA   = p1_hrdata_r;

    //=========================================================================
    // Output assignments — Avalon-MM
    //=========================================================================
    assign avl_address    = r_avl_address;
    assign avl_read       = r_avl_read;
    assign avl_write      = r_avl_write;
    assign avl_byteenable = r_avl_byteenable;
    assign avl_size       = r_avl_size;
    assign avl_burstbegin = r_avl_burstbegin;
    assign avl_writedata  = r_avl_writedata;

    //=========================================================================
    // Port 2 — PCIe stub (accept and discard TLPs, send no completions)
    //=========================================================================
    assign pcie_rx_ready = 1'b1;

    assign pcie_tx_data  = 64'd0;
    assign pcie_tx_valid = 1'b0;
    assign pcie_tx_sop   = 1'b0;
    assign pcie_tx_eop   = 1'b0;
    assign pcie_tx_err   = 1'b0;

endmodule
