// Author: Kyle D. Gilsdorf
// AHB-Lite wrapper for direct_mapped_cache_controller.
//
// Bridges the AHB-Lite protocol (pipelined address/data phases) to the
// cache controller's simple cpu_req/cpu_ack handshake, and the cache's
// mem_req/mem_ack handshake back to AHB-Lite toward downstream memory.
//
// Slave side (s_*): receives AHB transactions from an upstream master.
// Master side (m_*): issues word-at-a-time AHB NONSEQ transfers to memory.
//
// AHB slave bridge states:
//   SB_IDLE       — HREADY=1; waiting for an active AHB transfer.
//   SB_DATA_PHASE — address latched; one-cycle hold for HWDATA to settle.
//   SB_WAIT_ACK   — cpu_req asserted; HREADY=0 until the cache responds.
//
// AHB master bridge states:
//   MB_IDLE   — idle; waiting for mem_req.
//   MB_ADDR   — driving AHB address phase (HTRANS=NONSEQ).
//   MB_DATA   — waiting for data phase to complete (HREADY=1 from slave).
//   MB_BUBBLE — one-cycle gap after each word so the cache increments
//               word_cnt and presents the updated mem_addr/mem_wdata
//               before we latch them for the next NONSEQ transfer.
`default_nettype none
module ahb_direct_mapped_cache
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int        A = 32,            // Address width (bits)
    parameter int        D = 32,            // Data width (bits)
    parameter int        NUM_LINES = 4,     // Lines of four words, a power of two
    parameter bit        WRITE_THROUGH = 1'b0 // 1: every write also goes to memory
)  (//--------------------------------------//-------------------------------------------
    // Globals Signals                      // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          i_clk,
    input  wire          i_rst_n,
    input  wire          i_invalidate,      // One-clock pulse: every line invalid
    //----------------------------------------------------------------------
    // AHB-Lite slave port  (upstream master → cache)
    //----------------------------------------------------------------------
    input  wire          i_s_HSEL,
    input  wire  [  1:0] i_s_HTRANS,
    input  wire          s_HWRITE,
    input  wire  [  2:0] s_HSIZE,
    input  wire  [A-1:0] s_HADDR,
    input  wire  [D-1:0] s_HWDATA,
    output logic [D-1:0] s_HRDATA,
    output logic         s_HREADY,

    //----------------------------------------------------------------------
    // AHB-Lite master port  (cache → downstream memory)
    //----------------------------------------------------------------------
    output logic         m_HSEL,
    output logic [  1:0] m_HTRANS,
    output logic         m_HWRITE,
    output logic [  2:0] m_HSIZE,
    output logic [A-1:0] m_HADDR,
    output logic [D-1:0] m_HWDATA,
    input  wire  [D-1:0] m_HRDATA,
    input  wire          m_HREADY
);
    //-----------------------------------------------------------------------------------
    // Type Definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {SB_IDLE, SB_DATA_PHASE, SB_WAIT_ACK} sb_state_t;
    

    //----------------------------------------------------------------------
    // Internal Signals
    //----------------------------------------------------------------------
    sb_state_t    sb_state;     
    
    logic         cpu_req;
    logic         cpu_we;
    logic         cpu_ack;
    logic [A-1:0] cpu_addr;
    logic [D-1:0] cpu_wdata, cpu_rdata;

    logic         mem_req, mem_we, mem_ack;
    logic [A-1:0] mem_addr;
    logic [D-1:0] mem_wdata, mem_rdata;

    logic [A-1:0] sb_addr_r;
    logic         sb_we_r;
    logic [D-1:0] sb_wdata_r;
    logic [  3:0] sb_be_r;                  // Bytes the transfer covers (HSIZE, HADDR[1:0])
    logic         sb_accept;                // An address phase ends this cycle

    //======================================================================
    // AHB slave bridge  (s_* → cpu_req/ack)
    //======================================================================




    // HREADY is high in SB_IDLE and in the cycle of cpu_ack; a transfer presented in either is
    // accepted. In the second, it is the next master's behind ahb_arbiter.
    assign sb_accept = i_s_HSEL && i_s_HTRANS[1] && s_HREADY;

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            sb_addr_r <= '0;
            sb_we_r   <= 1'b0;
            sb_be_r   <= '0;
        end else if (sb_accept) begin
            sb_addr_r <= s_HADDR;
            sb_we_r   <= s_HWRITE;
            sb_be_r   <= (s_HSIZE == 3'd0) ? 4'b0001 << s_HADDR[1:0]
                       : (s_HSIZE == 3'd1) ? 4'b0011 << {s_HADDR[1], 1'b0}
                       :                     4'b1111;
        end
    end

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) sb_state <= SB_IDLE;
        else unique case (sb_state)
            SB_IDLE:
                if (sb_accept) sb_state <= SB_DATA_PHASE;
            SB_DATA_PHASE: begin
                sb_wdata_r <= s_HWDATA;   // HWDATA valid now (data phase)
                sb_state   <= SB_WAIT_ACK;
            end
            SB_WAIT_ACK:
                if (cpu_ack) sb_state <= sb_accept ? SB_DATA_PHASE : SB_IDLE;
        endcase
    end

    // HREADY goes high the same cycle cpu_ack fires so the master can
    // sample HRDATA (= cpu_rdata) before the next address phase.
    assign s_HREADY = (sb_state == SB_IDLE) ||
                      (sb_state == SB_WAIT_ACK && cpu_ack);
    assign s_HRDATA = cpu_rdata;

    assign cpu_req   = (sb_state == SB_WAIT_ACK);
    assign cpu_addr  = sb_addr_r;
    assign cpu_we    = sb_we_r;
    assign cpu_wdata = sb_wdata_r;

    //======================================================================
    // Cache controller
    //======================================================================
    direct_mapped_cache_controller #(
        .NUM_LINES     ( NUM_LINES     ),
        .WRITE_THROUGH ( WRITE_THROUGH )
    ) u_cache (
        .clk       ( i_clk       ),
        .rst_n      ( i_rst_n      ),
        .invalidate( i_invalidate ),
        .cpu_req   ( cpu_req     ),
        .cpu_addr  ( cpu_addr    ),
        .cpu_we    ( cpu_we      ),
        .cpu_wdata ( cpu_wdata   ),
        .cpu_be    ( sb_be_r     ),
        .cpu_ack   ( cpu_ack     ),
        .cpu_rdata ( cpu_rdata   ),
        .mem_req   ( mem_req     ),
        .mem_addr  ( mem_addr    ),
        .mem_we    ( mem_we      ),
        .mem_wdata ( mem_wdata   ),
        .mem_ack   ( mem_ack     ),
        .mem_rdata ( mem_rdata   )
    );

    //======================================================================
    // AHB master bridge  (mem_req/ack → m_*)
    //
    // Each cache-line word is issued as a separate NONSEQ transfer.
    // MB_BUBBLE gives the cache one clock to increment word_cnt and update
    // mem_addr/mem_wdata (both combinational from word_cnt) before we
    // latch them for the next address phase.
    //======================================================================
    typedef enum logic [1:0] {MB_IDLE, MB_ADDR, MB_DATA, MB_BUBBLE} mb_state_t;
    mb_state_t mb_state;

    logic [A-1:0] mb_addr_r;
    logic         mb_we_r;
    logic [D-1:0] mb_wdata_r;

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            // The request registers drive m_HADDR/m_HWRITE/m_HWDATA, so reset them too:
            // otherwise those outputs are X until the first fill (VER-025, mips32_1x2 T1).
            mb_state   <= MB_IDLE;
            mb_addr_r  <= '0;
            mb_we_r    <= 1'b0;
            mb_wdata_r <= '0;
        end
        else unique case (mb_state)
            MB_IDLE:
                if (mem_req) begin
                    mb_addr_r  <= mem_addr;
                    mb_we_r    <= mem_we;
                    mb_wdata_r <= mem_wdata;
                    mb_state   <= MB_ADDR;
                end
            MB_ADDR:
                if (m_HREADY) mb_state <= MB_DATA;
            MB_DATA:
                if (m_HREADY)
                    // mem_ack fires combinationally this cycle;
                    // cache increments word_cnt at next posedge.
                    mb_state <= mem_req ? MB_BUBBLE : MB_IDLE;
            MB_BUBBLE: begin
                // word_cnt has now incremented; latch updated address/data. After the last word
                // of a fill mem_req is low by now: stop here, or an extra read would go out and
                // its mem_ack be taken for word 0 of the next miss.
                mb_addr_r  <= mem_addr;
                mb_we_r    <= mem_we;
                mb_wdata_r <= mem_wdata;
                mb_state   <= mem_req ? MB_ADDR : MB_IDLE;
            end
        endcase
    end

    assign mem_ack   = (mb_state == MB_DATA) && m_HREADY;
    assign mem_rdata = m_HRDATA;

    assign m_HSEL   = (mb_state == MB_ADDR) || (mb_state == MB_DATA);
    assign m_HTRANS = (mb_state == MB_ADDR) ? 2'b10 : 2'b00;  // NONSEQ / IDLE
    assign m_HWRITE = mb_we_r;
    assign m_HSIZE  = 3'b010;   // 32-bit word
    assign m_HADDR  = mb_addr_r;
    assign m_HWDATA = mb_wdata_r;

endmodule : ahb_direct_mapped_cache

`default_nettype wire
