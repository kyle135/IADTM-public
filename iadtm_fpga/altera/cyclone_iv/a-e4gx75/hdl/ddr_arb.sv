`timescale 1ns / 1ps
//============================================================================
// Module: ddr_arb  (Altera Cyclone IV EP4CGX75)
// Description: Shared DDR2 Arbiter — CPU AHB + PCIe DMA → Avalon-MM
//
// Provides shared DDR2 access to three requestors:
//   Port 0 — CPU complex, AHB instruction-bus master  (instr_* from mips32_1x2)
//   Port 1 — CPU complex, AHB data-bus master         (cpu_* from mips32_1x2)
//   Port 2 — PCIe DMA engine, 64-bit Avalon-ST TLP interface (MRd32/MWr32 decoder)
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
    input  wire         rst_n,              // Active-low synchronous reset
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

    // Port 2 — PCIe RX decoder state encoding
    localparam [1:0] P2RX_IDLE    = 2'd0;
    localparam [1:0] P2RX_BEAT1   = 2'd1;
    localparam [1:0] P2RX_WAIT    = 2'd2;
    localparam [1:0] P2RX_DISCARD = 2'd3;
    // Port 2 — PCIe TX (CplD) state encoding
    localparam [1:0] P2TX_IDLE    = 2'd0;
    localparam [1:0] P2TX_B0      = 2'd1;
    localparam [1:0] P2TX_B1      = 2'd2;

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

    // Port 2 — PCIe RX decoder registers (owned by P2 RX always block)
    reg  [1:0]  p2_rx_state;
    reg         p2_pending;
    reg         p2_write;       // 1=MWr32, 0=MRd32
    reg  [31:0] p2_addr;        // full 32-bit TLP byte address (for CplD lower_addr)
    reg  [23:0] p2_avl_addr;    // Avalon-MM word address (DW2[26:3])
    reg         p2_half;        // half-word selector (DW2[2])
    reg  [31:0] p2_wdata;       // write data from DW3 (MWr32 only)
    reg         p2_wdata_rdy;
    reg  [15:0] p2_req_id;      // Requester ID from DW1 (for CplD)
    reg  [ 9:0] p2_tag;         // Tag from DW1 (for CplD)
    // Port 2 — central-FSM-owned registers
    reg         p2_granted;     // 1 = port 2 holds current DDR grant
    reg         p2_complete;    // 1-cycle pulse from FSM to signal transaction done
    reg         p2_cpld_valid;  // 1-cycle pulse: MRd read data ready for CplD TX
    reg  [31:0] p2_rdata;       // read result (latched from avl_readdata by FSM)
    // Port 2 — PCIe TX (CplD) registers (owned by P2 TX always block)
    reg  [1:0]  p2_tx_state;
    reg  [63:0] r_pcie_tx_data;
    reg         r_pcie_tx_valid;
    reg         r_pcie_tx_sop;
    reg         r_pcie_tx_eop;
    reg  [15:0] p2_cpld_req_id;
    reg  [ 9:0] p2_cpld_tag;
    reg  [31:0] p2_cpld_data;
    reg  [ 6:0] p2_cpld_lower_addr;

    //=========================================================================
    // Port 0 address-phase capture & HREADY control
    //=========================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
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
        if (!rst_n) begin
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
    wire p2_ready_to_issue = p2_pending && p2_wdata_rdy;

    // Grant select: round-robin for p0/p1; p2 only when both CPU ports idle
    wire grant_p0 = p0_ready_to_issue && (!p1_ready_to_issue || (last_grant == 1'b1));
    wire grant_p1 = p1_ready_to_issue && (!p0_ready_to_issue || (last_grant == 1'b0));
    wire grant_p2 = p2_ready_to_issue && !p0_ready_to_issue && !p1_ready_to_issue;

    // pcie_rx_ready: accept TLP beats except in WAIT state
    wire p2_rx_accept = (p2_rx_state == P2RX_IDLE    & !p2_pending)
                      | (p2_rx_state == P2RX_BEAT1)
                      | (p2_rx_state == P2RX_DISCARD);

    always @(posedge clk) begin
        if (!rst_n) begin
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
            // Port 2 FSM-owned
            p2_granted      <= 1'b0;
            p2_complete     <= 1'b0;
            p2_cpld_valid   <= 1'b0;
            p2_rdata        <= 32'd0;
        end else begin
            p0_complete         <= 1'b0;
            p0_complete_is_read <= 1'b0;
            p1_complete         <= 1'b0;
            p1_complete_is_read <= 1'b0;
            p2_complete         <= 1'b0;
            p2_cpld_valid       <= 1'b0;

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
                    end else if (grant_p2) begin
                        // PCIe DMA — lowest priority
                        cur_port    <= 1'b0;  // unused when p2_granted
                        cur_write   <= p2_write;
                        cur_addr    <= p2_avl_addr;
                        cur_half    <= p2_half;
                        cur_wdata   <= {p2_wdata, p2_wdata};
                        cur_be      <= p2_half ? 8'hF0 : 8'h0F;
                        p2_granted  <= 1'b1;
                        // last_grant unchanged (p0/p1 round-robin unaffected)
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
                            if (p2_granted) begin
                                p2_complete <= 1'b1;
                                p2_granted  <= 1'b0;
                            end else if (cur_port == 1'b0) begin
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
                        if (p2_granted) begin
                            p2_rdata      <= cur_half ? avl_readdata[63:32]
                                                      : avl_readdata[31:0];
                            p2_complete   <= 1'b1;
                            p2_cpld_valid <= 1'b1;
                            p2_granted    <= 1'b0;
                        end else if (cur_port == 1'b0) begin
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

    assign pcie_rx_ready  = p2_rx_accept;
    assign pcie_tx_data   = r_pcie_tx_data;
    assign pcie_tx_valid  = r_pcie_tx_valid;
    assign pcie_tx_sop    = r_pcie_tx_sop;
    assign pcie_tx_eop    = r_pcie_tx_eop;
    assign pcie_tx_err    = 1'b0;

    //=========================================================================
    // Port 2 — PCIe TLP inbound decoder (RX always block)
    //
    // Decodes 3DW TLPs on a 64-bit Avalon-ST bus (2 beats per TLP):
    //   MRd32 (DW0[31:24]=8'h00): 2 beats, no write data
    //   MWr32 (DW0[31:24]=8'h40): 2 beats, write data in beat-1 [31:0]
    // Beat 0 (sop=1): data[63:32]=DW0, data[31:0]=DW1
    //   DW0[31:24]={fmt,type}  DW1[31:16]=req_id  DW1[15:8]=tag
    // Beat 1 (eop=1): data[63:32]=DW2(addr), data[31:0]=DW3(wdata or DC)
    //   DW2[26:3] → p2_avl_addr (Avalon-MM word address)
    //   DW2[2]    → p2_half (half-word selector)
    //=========================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            p2_rx_state  <= P2RX_IDLE;
            p2_pending   <= 1'b0;
            p2_write     <= 1'b0;
            p2_addr      <= 32'd0;
            p2_avl_addr  <= 24'd0;
            p2_half      <= 1'b0;
            p2_wdata     <= 32'd0;
            p2_wdata_rdy <= 1'b0;
            p2_req_id    <= 16'd0;
            p2_tag       <= 10'd0;
        end else begin
            p2_wdata_rdy <= 1'b0;  // default; held high only until FSM acks via p2_complete

            if (p2_rx_state == P2RX_IDLE) begin
                if (pcie_rx_valid && !p2_pending) begin
                    p2_req_id <= pcie_rx_data[31:16];
                    p2_tag    <= {2'b00, pcie_rx_data[15:8]};
                    case (pcie_rx_data[63:56])
                        8'h00: begin p2_write <= 1'b0; p2_rx_state <= P2RX_BEAT1;   end
                        8'h40: begin p2_write <= 1'b1; p2_rx_state <= P2RX_BEAT1;   end
                        default:                        p2_rx_state <= P2RX_DISCARD;
                    endcase
                end
            end else if (p2_rx_state == P2RX_BEAT1) begin
                if (pcie_rx_valid) begin
                    // DW2 in data[63:32]: byte address
                    p2_addr     <= pcie_rx_data[63:32];    // full addr for CplD
                    p2_avl_addr <= pcie_rx_data[58:35];    // DW2[26:3] = Avalon word addr
                    p2_half     <= pcie_rx_data[34];        // DW2[2] = half-word selector
                    p2_wdata    <= pcie_rx_data[31:0];      // DW3 = write data (MWr32)
                    p2_wdata_rdy <= 1'b1;
                    p2_pending   <= 1'b1;
                    p2_rx_state  <= P2RX_WAIT;
                end
            end else if (p2_rx_state == P2RX_WAIT) begin
                p2_wdata_rdy <= p2_pending;  // keep asserted until FSM acks
                if (p2_complete) begin
                    p2_pending   <= 1'b0;
                    p2_wdata_rdy <= 1'b0;
                    p2_rx_state  <= P2RX_IDLE;
                end
            end else begin  // P2RX_DISCARD
                if (pcie_rx_valid)
                    p2_rx_state <= P2RX_IDLE;
            end
        end
    end

    //=========================================================================
    // Port 2 — PCIe CplD transmit state machine
    //
    // Sends a 3DW CplD TLP in 2 beats on the 64-bit Avalon-ST TX interface.
    // Triggered by the 1-cycle p2_cpld_valid pulse from the central FSM.
    //   Beat 0 (sop=1): data[63:32]=DW0=32'h4A00_0001, data[31:0]=DW1=32'h0000_0004
    //   Beat 1 (eop=1): data[63:32]=DW2={req_id,tag,0,lower_addr}
    //                   data[31:0] =DW3=read data
    //=========================================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            p2_tx_state        <= P2TX_IDLE;
            r_pcie_tx_data     <= 64'd0;
            r_pcie_tx_valid    <= 1'b0;
            r_pcie_tx_sop      <= 1'b0;
            r_pcie_tx_eop      <= 1'b0;
            p2_cpld_req_id     <= 16'd0;
            p2_cpld_tag        <= 10'd0;
            p2_cpld_data       <= 32'd0;
            p2_cpld_lower_addr <= 7'd0;
        end else begin
            case (p2_tx_state)
                //--------------------------------------------------------------
                P2TX_IDLE: begin
                    r_pcie_tx_valid <= 1'b0;
                    r_pcie_tx_sop   <= 1'b0;
                    r_pcie_tx_eop   <= 1'b0;
                    if (p2_cpld_valid) begin
                        p2_cpld_req_id     <= p2_req_id;
                        p2_cpld_tag        <= p2_tag;
                        p2_cpld_lower_addr <= p2_addr[6:0];
                        p2_cpld_data       <= p2_rdata;
                        r_pcie_tx_data  <= {32'h4A00_0001, 32'h0000_0004};
                        r_pcie_tx_sop   <= 1'b1;
                        r_pcie_tx_eop   <= 1'b0;
                        p2_tx_state     <= P2TX_B0;
                    end
                end
                //--------------------------------------------------------------
                P2TX_B0: begin
                    r_pcie_tx_valid <= 1'b1;
                    if (pcie_tx_ready) begin
                        r_pcie_tx_data <= {
                            p2_cpld_req_id,
                            p2_cpld_tag[7:0],
                            1'b0,
                            p2_cpld_lower_addr,
                            p2_cpld_data
                        };
                        r_pcie_tx_sop <= 1'b0;
                        r_pcie_tx_eop <= 1'b1;
                        p2_tx_state   <= P2TX_B1;
                    end
                end
                //--------------------------------------------------------------
                P2TX_B1: begin
                    r_pcie_tx_valid <= 1'b1;
                    if (pcie_tx_ready) begin
                        r_pcie_tx_valid <= 1'b0;
                        r_pcie_tx_eop   <= 1'b0;
                        p2_tx_state     <= P2TX_IDLE;
                    end
                end
                //--------------------------------------------------------------
                default: p2_tx_state <= P2TX_IDLE;
            endcase
        end
    end

endmodule
