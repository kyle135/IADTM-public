// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// AHB-Lite instruction/data port arbiter driving one zbt_sram_controller command
// port (i_req/i_wr_en/i_addr/i_byte_en/i_wdata + o_rdata/o_rdata_valid - the
// generic memory-controller interface documented in zbt_sram_controller's README,
// which sram_walking_bist also drives). Instruction port has fixed priority.
//
// AHB-Lite pipeline timing assumed here (matches ahb_to_apb_bridge/boot_rom_ahb
// in this repo): a master holds HADDR/HWRITE/HTRANS stable while its own HREADY
// is low, so address-phase signals can be read live rather than latched
// immediately. HWDATA for a given transfer is valid one cycle after that
// transfer's address phase (the AHB-lite data-phase rule).
//
// HREADY is combinational, not registered: AHB-lite defines address-phase
// acceptance as "HSEL & HTRANS[1] & HREADY, sampled the same cycle", so the
// losing port of a same-cycle arbitration tie must see HREADY=0 in that exact
// cycle, not one cycle later - a registered HREADY would falsely accept the
// losing port's transfer.
//
// Per-port latency once granted (counting from the grant/address-phase cycle):
//   write: 1 wait state  - address phase (grant cycle, HREADY=1 that cycle
//          since the transfer IS accepted then) -> data phase (HWDATA valid,
//          zbt_sram_controller commits same cycle - zero-latency write,
//          HREADY=1 that cycle too) -> done.
//   read:  2 wait states - address phase (grant cycle) -> issue i_req to the
//          controller on the following cycle -> controller returns
//          o_rdata_valid one cycle after that, HREADY=1 that cycle -> done.
//
// A port that loses arbitration, or that is not the current owner while the
// other port's transfer is in flight, sees HREADY=0 until the resource frees
// up. Only NONSEQ (HTRANS[1]) transfers are supported; SEQ/BUSY are treated
// as ordinary NONSEQ/IDLE respectively (no burst support - matches this
// board's other AHB slaves).
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_ahb_sram_arb
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer AW = 24,                  // SRAM word-address width (bits)
    parameter integer DW = 32                   // AHB/SRAM data width (bits)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,              // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Instruction AHB-Lite slave port           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_i_HSEL,             // Instruction port select
    input  wire            i_i_HWRITE,           // Instruction port write (always 0 in practice)
    input  wire [1:0]      i_i_HTRANS,           // Instruction port transfer type
    input  wire [2:0]      i_i_HSIZE,            // Instruction port transfer size
    input  wire [31:0]     i_i_HADDR,            // Instruction port byte address
    input  wire [DW-1:0]   i_i_HWDATA,           // Instruction port write data (unused)
    output wire [DW-1:0]   o_i_HRDATA,           // Instruction port read data
    output wire            o_i_HREADY,           // Instruction port ready
    //------------------------------------------//---------------------------------------
    // Data AHB-Lite slave port                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_d_HSEL,             // Data port select
    input  wire            i_d_HWRITE,           // Data port write
    input  wire [1:0]      i_d_HTRANS,           // Data port transfer type
    input  wire [2:0]      i_d_HSIZE,            // Data port transfer size
    input  wire [31:0]     i_d_HADDR,            // Data port byte address
    input  wire [DW-1:0]   i_d_HWDATA,           // Data port write data
    output wire [DW-1:0]   o_d_HRDATA,           // Data port read data
    output wire            o_d_HREADY,           // Data port ready
    //------------------------------------------//---------------------------------------
    // Generic memory-controller command port    // Descriptions
    //------------------------------------------//---------------------------------------
    output reg              o_req,               // 1 = issue an access this cycle
    output reg              o_wr_en,             // 1 = write, 0 = read
    output reg  [AW-1:0]    o_addr,              // Word address
    output reg  [(DW/8)-1:0] o_byte_en,          // Per-byte write enable (active-high)
    output reg  [DW-1:0]    o_wdata,             // Write data
    input  wire [DW-1:0]    i_rdata,             // Read data (valid when i_rdata_valid)
    input  wire             i_rdata_valid        // 1-cycle pulse: i_rdata is valid this cycle
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam [1:0] S_IDLE      = 2'd0;         // No transfer in flight; arbitrate here
    localparam [1:0] S_DPHASE    = 2'd1;         // Data-phase cycle: issue to controller
    localparam [1:0] S_READ_WAIT = 2'd2;         // Waiting for controller's read data

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    wire        w_i_want;                        // Instruction port has a pending NONSEQ transfer
    wire        w_d_want;                         // Data port has a pending NONSEQ transfer
    wire        w_grant_i;                        // Instruction port wins arbitration this cycle
    wire        w_grant_d;                        // Data port wins arbitration this cycle
    wire        w_i_owner_done;                   // Instruction-owned in-flight transfer completes this cycle
    wire        w_d_owner_done;                   // Data-owned in-flight transfer completes this cycle
    reg  [1:0]  r_state;                          // Arbiter state
    reg         r_owner_is_i;                     // 1 = instruction port owns the in-flight transfer
    reg  [31:0] r_addr;                           // Latched byte address of the in-flight transfer
    reg         r_write;                          // Latched write/read of the in-flight transfer
    reg  [(DW/8)-1:0] r_byte_en;                  // Latched byte enables of the in-flight transfer
    reg  [DW-1:0] r_i_hrdata;                     // Instruction port HRDATA (held until next read)
    reg  [DW-1:0] r_d_hrdata;                     // Data port HRDATA (held until next read)

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_i_want = i_i_HSEL & i_i_HTRANS[1];
    assign w_d_want = i_d_HSEL & i_d_HTRANS[1];

    // Arbitration: only meaningful in S_IDLE (nothing in flight); instruction has
    // fixed priority on a same-cycle tie.
    assign w_grant_i = (r_state == S_IDLE) &  w_i_want;
    assign w_grant_d = (r_state == S_IDLE) & ~w_i_want & w_d_want;

    // An in-flight owner's transfer completes this cycle when: it's a write in
    // S_DPHASE (zero-latency SRAM commit), or a read in S_READ_WAIT with the
    // controller's read-data-valid pulse asserted.
    assign w_i_owner_done = r_owner_is_i & (((r_state == S_DPHASE) & r_write) |
                                             ((r_state == S_READ_WAIT) & i_rdata_valid));
    assign w_d_owner_done = ~r_owner_is_i & (((r_state == S_DPHASE) & r_write) |
                                              ((r_state == S_READ_WAIT) & i_rdata_valid));

    // HREADY: combinational, per AHB-lite's same-cycle acceptance rule.
    //   S_IDLE                    : ready unless this port loses arbitration this cycle.
    //   mid-transfer, this port's own transfer : ready only on its completing cycle.
    //   mid-transfer, other port's transfer    : never ready (deferred until free).
    // Instruction port always wins ties, so it is always ready to be accepted
    // (or simply idle) while S_IDLE; it only ever stalls mid-transfer.
    assign o_i_HREADY = (r_state == S_IDLE) ? 1'b1
                                             : w_i_owner_done;
    assign o_d_HREADY = (r_state == S_IDLE) ? ~(w_i_want & w_d_want)
                                             : w_d_owner_done;

    // HREADY rises in the cycle the controller's read data arrives
    // (w_*_owner_done), so HRDATA must carry that data in the same cycle; the
    // registered copy only holds it afterwards. Returning only the register made
    // every SRAM read return the previous read's data.
    assign o_i_HRDATA = (w_i_owner_done & ~r_write) ? i_rdata : r_i_hrdata;
    assign o_d_HRDATA = (w_d_owner_done & ~r_write) ? i_rdata : r_d_hrdata;

    // Byte-enable decode from HSIZE/HADDR (0=byte,1=halfword,2=word); reads always
    // request all four lanes so the CPU sees the full aligned word regardless of size.
    function automatic [3:0] byte_en_for;
        input [2:0] hsize;
        input [1:0] addr_lsbs;
        input       is_write;
        begin
            if (!is_write)
                byte_en_for = 4'b1111;
            else if (hsize == 3'd0)
                byte_en_for = 4'b0001 << addr_lsbs;
            else if (hsize == 3'd1)
                byte_en_for = addr_lsbs[1] ? 4'b1100 : 4'b0011;
            else
                byte_en_for = 4'b1111;
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_state      <= S_IDLE;
            r_owner_is_i <= 1'b0;
            r_addr       <= 32'd0;
            r_write      <= 1'b0;
            r_byte_en    <= {(DW/8){1'b0}};
            r_i_hrdata   <= {DW{1'b0}};
            r_d_hrdata   <= {DW{1'b0}};
            o_req        <= 1'b0;
            o_wr_en      <= 1'b0;
            o_addr       <= {AW{1'b0}};
            o_byte_en    <= {(DW/8){1'b0}};
            o_wdata      <= {DW{1'b0}};
        end
        else begin
            // Default: no controller access issued unless overridden below.
            o_req <= 1'b0;

            case (r_state)

                //-----------------------------------------------------------------------
                // S_IDLE - arbitrate and latch the winner's address phase.
                //-----------------------------------------------------------------------
                S_IDLE: begin
                    if (w_grant_i) begin
                        r_owner_is_i <= 1'b1;
                        r_addr       <= i_i_HADDR;
                        r_write      <= i_i_HWRITE;
                        r_byte_en    <= byte_en_for(i_i_HSIZE, i_i_HADDR[1:0], i_i_HWRITE);
                        r_state      <= S_DPHASE;
                    end
                    else if (w_grant_d) begin
                        r_owner_is_i <= 1'b0;
                        r_addr       <= i_d_HADDR;
                        r_write      <= i_d_HWRITE;
                        r_byte_en    <= byte_en_for(i_d_HSIZE, i_d_HADDR[1:0], i_d_HWRITE);
                        r_state      <= S_DPHASE;
                    end
                end

                //-----------------------------------------------------------------------
                // S_DPHASE - one cycle after the granted address phase: HWDATA (if a
                // write) is now valid on the owning port's bus. Issue to the controller.
                //-----------------------------------------------------------------------
                S_DPHASE: begin
                    o_req     <= 1'b1;
                    o_wr_en   <= r_write;
                    o_addr    <= r_addr[AW+1:2];
                    o_byte_en <= r_byte_en;
                    o_wdata   <= r_owner_is_i ? i_i_HWDATA : i_d_HWDATA;

                    r_state <= r_write ? S_IDLE : S_READ_WAIT;
                end

                //-----------------------------------------------------------------------
                // S_READ_WAIT - wait for the controller's o_rdata_valid pulse
                // (zbt_sram_controller: READ_LATENCY + 1 cycles after the read).
                //-----------------------------------------------------------------------
                S_READ_WAIT: begin
                    if (i_rdata_valid) begin
                        if (r_owner_is_i) r_i_hrdata <= i_rdata;
                        else              r_d_hrdata <= i_rdata;
                        r_state <= S_IDLE;
                    end
                end

                default: r_state <= S_IDLE;

            endcase
        end
    end

endmodule : ml505_ahb_sram_arb
`default_nettype wire
