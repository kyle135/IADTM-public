//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
//
// Company:         It's All Digital To Me
// Author:          Kyle D. Gilsdorf
// Module Name:     data_memory
// Description:     AHB-Lite data memory interface for MIPS32 CPU.
//
//                  Features over previous version:
//                  1. Sub-word access: LB/LBU/LH/LHU/SB/SH with proper HSIZE encoding
//                  2. Byte-lane steering for sub-word stores
//                  3. Sign/zero extension for sub-word loads
//                  4. Unaligned access: LWL/LWR/SWL/SWR with register merge
//                  5. Atomic operations: LL/SC with linked-address register
//                  6. Alignment fault detection for LH/LHU/SH (bit 0) and LW/SW (bits [1:0])
//                  7. Proper AHB-Lite 2-phase protocol (address phase -> data phase)
//                  8. HSEL gated — only asserted during active transactions
//                  9. Registered pipeline outputs for improved timing
//                  10. Little-endian byte ordering, or big-endian with BIG_ENDIAN (FEAT-051
//                      step 8): word-invariant (BE-32). A word keeps its bit pattern; the byte
//                      at address A of a word is on lane 3 - A[1:0]. The lane offset is the
//                      address XOR 3 for a byte access and LWL/LWR/SWL/SWR, XOR 2 for a
//                      halfword (a big-endian LWL at offset k is the little-endian LWL at
//                      3 - k), and HADDR[1:0] carries that lane offset, so slaves that take
//                      their lanes from HADDR and HSIZE little-endian work unchanged.
//
// Dependencies:    mips32_1_hdl_pkg
//---------------------------------------------------------------------------------------
import mips32_1_hdl_pkg::*;
`default_nettype wire
module data_memory
#(  //-------------------------------------//--------------------------------------------
    // Parameter(s)                        // Description(s)
    //-------------------------------------//--------------------------------------------
    parameter int       A = 32,            // Bit-Width of Address bus
    parameter int       D = 32,            // Bit-Width of Data busses
    parameter bit       WRITE_STROBES = 1'b0,// 1: SWL/SWR go out as one word beat whose
                                           // lanes HWSTRB names (a bus with byte enables)
    parameter bit       BIG_ENDIAN = 1'b0, // 1: big-endian (BE-32) byte lanes (FEAT-051 step 8)
    parameter int       POSTED_STORES = 0, // 1: a single-beat store leaves EX into a two-entry
                                           // buffer; 2: and an address phase may overlap the
                                           // data phase of the posted store before it (the
                                           // completer must take it). doc/MIPS32_1_LOAD_STORE_PLAN.md
    parameter bit       ADDRESS_PIPE = 1'b0,// 1: memory_address is stable for a clock before
                                           // memory_write asks for an SC, and SC's compare with
                                           // the linked address is a register's
    parameter bit       LOAD_SLOT = 1'b0   // 1: a GPR load (LB/LBU/LH/LHU/LW/LWL/LWR) leaves EX in
                                           // its address phase; its value comes out on
                                           // o_slot_done/o_slot_data and the core writes it later
                                           // (the load slot, doc/MIPS32_1_LOAD_STORE_PLAN.md)
)  (//-------------------------------------//--------------------------------------------
    // Global Signals                      // Description(s)
    //-------------------------------------//--------------------------------------------
    input  wire         i_clk,               // Core Clock
    input  wire         i_rst_n,              // Asynchronous Reset, Synchronous Set (Active-Low)
    input  wire         ll_invalidate,        // External store completed; clear LL reservation
    //-------------------------------------//--------------------------------------------
    // CPU Pipeline Interface              // Description(s)
    //-------------------------------------//--------------------------------------------
    input  wire [  5:0] memory_op_code,      // instruction opcode (LB_OP, SB_OP, LW_OP, etc.)
    input  wire [  2:0] memory_op_class,     // ADDRESS_PIPE: the same decoded, from registers:
                                             // {SC, a word that must be aligned, a halfword}
    input  wire [A-1:0] memory_address,     // Memory Address (base + offset from alu)
    input  wire         memory_cacheable,   // Address is cacheable (from DMMU) → HPROT[3]
    input  wire [D-1:0] memory_write_data,   // Store data from register file (GPR[rt])
    input  wire [D-1:0] memory_reg_data,     // Current register value for LWL/LWR merge
    input  wire         memory_read,        // Memory Read request
    input  wire         memory_write,       // Memory Write request
    output logic [D-1:0] memory_read_data,   // Loaded data (sign/zero-extended, merged)
    output logic        memory_stall,       // Pipeline stall (transaction in progress)
    output logic        o_store_pending,    // A posted store has not finished its data phase
    output logic        o_store_done,       // A posted store's data phase ends this cycle...
    output logic [A-1:0] o_store_addr,      // ...and this is its address
    output logic        memory_align_fault,  // Alignment exception
    output logic        memory_sc_fail,      // Store-Conditional failure indicator
    output logic        memory_bus_error,    // The access EX waited for ended in a bus error: its
                                           // holdoff cycle, the last before it leaves EX (a posted
                                           // store has left already; its error is dropped)
    input  wire         i_slot_ok,           // LOAD_SLOT: the core can take a load in its slot
    output logic        o_slot_launch,       // LOAD_SLOT: EX's load goes out and leaves EX now
    output logic        o_slot_done,         // LOAD_SLOT: the slot's load ends its data phase...
    output logic [D-1:0] o_slot_data,        // ...with this value (extended or merged)
    output logic        memory_load_done,    // The load's read returned: its holdoff cycle (EJTAG)
    output logic [D-1:0] memory_load_bus,    // The bus word that load read (EJTAG data breakpoints)
    //-------------------------------------//--------------------------------------------
    // AHB-Lite Memory Interface           // Description(s)
    //-------------------------------------//--------------------------------------------
    output logic        HSEL,              // Select
    output logic        HWRITE,            // Write Enable
    output logic [  1:0] HTRANS,           // Transfer Type
    output logic [  2:0] HSIZE,            // Burst Size
    output logic [  3:0] HPROT,            // Protection
    output logic [A-1:0] HADDR,            // Address
    output logic [D-1:0] HWDATA,           // Write Data
    output logic [D/8-1:0] HWSTRB,         // Write strobes (AHB5), valid with HWDATA
    input  wire  [D-1:0] HRDATA,           // Read Data
    input  wire          HREADY,           // Ready
    input  wire          HRESP             // Error, sampled with HREADY (tie 0 if unused)
);

    //-----------------------------------------------------------------------------------
    // AHB-Lite Transfer Types
    //-----------------------------------------------------------------------------------
    localparam logic [1:0] HTRANS_IDLE   = 2'b00;
    localparam logic [1:0] HTRANS_NONSEQ = 2'b10;
    localparam logic [1:0] HTRANS_SEQ    = 2'b11;

    //-----------------------------------------------------------------------------------
    // FSM States — AHB-Lite 2-phase protocol
    //-----------------------------------------------------------------------------------
    // S_IDLE:      Present the address phase and wait for HREADY acceptance.
    // S_DATA:      Data phase — drive HWDATA (store) or capture HRDATA (load).
    //              Wait for HREADY before completing.
    // S_ADDR2:     Address phase of a second beat. SWL at offset 2 and SWR at offset 1
    //              store three bytes, which AHB-Lite (no byte strobes) sends as a
    //              halfword and a byte (BUG-038); the data phase is S_DATA again.
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {
        S_IDLE  = 2'b00,
        S_ADDR2 = 2'b01,
        S_DATA  = 2'b10
    } state_t;

    state_t state_r, state_next;

    //-----------------------------------------------------------------------------------
    // Pipeline registers — capture request parameters at IDLE->ADDR transition
    //-----------------------------------------------------------------------------------
    logic [  5:0] op_r;                // Latched opcode for data-phase processing
    logic [  1:0] byte_offset_r;       // Latched memory_address[1:0] for byte-lane select
    logic [A-1:0] addr_r;              // Latched full address (for LL/SC comparison)
    logic [D-1:0] wdata_r;             // Latched & byte-steered write data
    logic [D-1:0] reg_data_r;          // Latched register value for LWL/LWR merge
    logic         is_write_r;          // Latched write indicator
    logic         cacheable_r;         // Latched HPROT[3] for a second beat
    logic         need2_r;             // The access takes a second beat
    logic         beat2_r;             // The data phase in progress is the second beat
    logic [A-1:0] haddr2_r;            // Second beat address
    logic [  2:0] hsize2_r;            // Second beat size
    logic [D/8-1:0] wstrb_r;           // The data phase's write strobes
    logic [D/8-1:0] wstrb1_c;          // The first beat's write strobes

    // Burst-tracking state for contiguous aligned word traffic.
    logic         burst_active_r;
    logic [A-3:0] burst_next_addr_r;
    logic         burst_is_write_r;
    logic         holdoff_accept_r;
    logic [D-1:0] load_data_c;         // Loaded value, extended or merged (data phase)
    logic [D-1:0] load_data_r;         // Loaded value, held through the holdoff cycle

    //-----------------------------------------------------------------------------------
    // LL/SC linked-address register
    //-----------------------------------------------------------------------------------
    logic         ll_valid_r;          // Link is active
    logic [A-3:0] ll_addr_r;           // Linked word address (ignore byte offset bits [1:0])
    logic         ll_inv_seen_r;       // A store was seen while the current access was in flight
    logic         ll_match_r;          // Last clock's address was the linked one (ADDRESS_PIPE)
    wire          ll_match_c = (ll_addr_r == memory_address[A-1:2]);

    //-----------------------------------------------------------------------------------
    // Combinational signals
    //-----------------------------------------------------------------------------------
    logic [  2:0] hsize_c;             // HSIZE for current operation
    logic [D-1:0] wdata_steered_c;     // Byte-steered write data
    logic         align_fault_c;       // Alignment fault for current request
    logic         is_active_c;         // A real load or store is requested
    logic         sc_fail_c;           // SC will fail (no valid link or address mismatch)
    logic         suppress_store_c;    // Suppress AHB store (SC fail or align fault)
    logic         word_burst_candidate_c; // Operation can participate in linear bursts
    logic         seq_transfer_c;      // Current address phase should be SEQ
    logic [A-1:0] haddr1_c;            // First beat address
    logic [  2:0] hsize1_c;            // First beat size
    logic         need2_c;             // A second beat is needed
    logic [A-1:0] haddr2_c;            // Second beat address
    logic [  2:0] hsize2_c;            // Second beat size
    logic         done_c;              // The last data phase of the access completes

    //-----------------------------------------------------------------------------------
    // Posted stores. A store leaves EX when the buffer has room, which a register says, so
    // HREADY never decides whether EX moves. With the buffer empty and the port free its
    // address phase is the same cycle's (from EX); if the bus does not take it, or the port
    // is busy, it waits in the buffer. Everything else waits in EX until the buffer is empty.
    //-----------------------------------------------------------------------------------
    localparam bit POST    = (POSTED_STORES != 0);
    localparam bit OVERLAP = (POSTED_STORES > 1);
    typedef struct packed {
        logic [A-1:0]   addr;
        logic [A-1:0]   haddr;
        logic [2:0]     hsize;
        logic [D/8-1:0] wstrb;
        logic [D-1:0]   wdata;
        logic [5:0]     op;
        logic           cacheable;
    } store_t;
    store_t       sb_r [0:1];          // Entry 0 is the older
    logic [1:0]   sb_cnt_r;            // Stores in the buffer
    logic         cur_post_r;          // The data phase in progress is a posted store's
    store_t       ex_store_c;          // The store in EX
    logic         own_c;               // The transfer in progress belongs to EX's instruction
    logic         post_c;              // EX holds a store that may be posted
    logic         push_c;              // ... and it leaves EX this cycle
    logic         direct_c;            // EX holds an access that goes out itself
    logic         port_c;              // The port can present an address phase
    logic         take_c;              // The bus takes the address phase presented
    logic         from_sb_c;           // It is the buffer's

    //-----------------------------------------------------------------------------------
    // The load slot (LOAD_SLOT). A GPR load leaves EX in the cycle its address phase goes
    // out, which is only from S_IDLE, where HREADY is high (no transfer is in its data
    // phase), so whether EX moves still depends on registers alone. The transfer is then
    // the slot's, not EX's: it holds nothing in EX and sets no holdoff. Its value leaves
    // on o_slot_data in the cycle its data phase ends (o_slot_done), for the core to
    // register. A slot load's bus error is dropped, as a posted store's is.
    //-----------------------------------------------------------------------------------
    logic         cur_slot_r;          // The data phase in progress is the slot's load
    logic         slot_op_c;           // EX's access is a GPR load the slot can take
    logic         launch_c;            // ... and it goes out and leaves EX this cycle

    //-----------------------------------------------------------------------------------
    // Determine HSIZE and check alignment based on opcode
    //-----------------------------------------------------------------------------------
    always_comb begin : p_op_decode
        hsize_c       = 3'b010;    // Default: word (32-bit)
        align_fault_c = 1'b0;
        sc_fail_c     = 1'b0;

        case (memory_op_code)
            // ----- Byte operations (no alignment constraint) -----
            LB_OP, LBU_OP, SB_OP:
                hsize_c = 3'b000;  // 8-bit

            // ----- Halfword operations (addr[0] must be 0) -----
            LH_OP, LHU_OP, SH_OP: begin
                hsize_c       = 3'b001;  // 16-bit
                align_fault_c = memory_address[0];
            end

            // ----- Word operations (addr[1:0] must be 00) -----
            LW_OP, SW_OP, LWC1, SWC1, LWC2, SWC2: begin
                hsize_c       = 3'b010;  // 32-bit
                align_fault_c = |memory_address[1:0];
            end

            // ----- Load Linked (word-aligned, sets link) -----
            LL_OP: begin
                hsize_c       = 3'b010;
                align_fault_c = |memory_address[1:0];
            end

            // ----- Store Conditional (word-aligned, checks link) -----
            SC_OP: begin
                hsize_c       = 3'b010;
                align_fault_c = |memory_address[1:0];
                sc_fail_c     = ~ll_valid_r | ~ll_match_c;
            end

            // ----- Unaligned word access (no alignment fault) -----
            LWL_OP, LWR_OP, SWL_OP, SWR_OP:
                hsize_c = 3'b010;

            default:
                hsize_c = 3'b010;
        endcase
        // The stall and SC's result wait for these two, so the opcode is decoded beforehand
        if (ADDRESS_PIPE) begin
            align_fault_c = (memory_op_class[0] && memory_address[0])
                         || (memory_op_class[1] && (memory_address[1:0] != 2'b00));
            sc_fail_c     = memory_op_class[2] && !(ll_valid_r && ll_match_r);
        end
    end : p_op_decode

    //-----------------------------------------------------------------------------------
    // Beat plan. AHB-Lite has no byte strobes, so the bytes written are the ones HADDR and
    // HSIZE select. SWL/SWR store 1-4 bytes of a word: as a byte, a halfword, a word, or a
    // halfword and a byte (BUG-038: they went out as word writes and zeroed the bytes they
    // should keep). The data lanes are already in place (p_byte_steer), so each beat only
    // needs its address and size. LWL/LWR read the whole aligned word.
    //
    //   SWL offset 0: byte @0          SWR offset 0: word @0
    //          1: half @0                     1: byte @1, half @2
    //          2: half @0, byte @2            2: half @2
    //          3: word @0                     3: byte @3
    //-----------------------------------------------------------------------------------
    // Lane address (FEAT-051 step 8): the address with its low bits swizzled for a
    // big-endian sub-word or unaligned access; the address itself when little-endian.
    logic [1:0]   swz_c;
    logic [A-1:0] maddr_c;
    always_comb begin : p_swizzle
        swz_c = 2'b00;
        if (BIG_ENDIAN)
            case (memory_op_code)
                LB_OP, LBU_OP, SB_OP, LWL_OP, LWR_OP, SWL_OP, SWR_OP: swz_c = 2'b11;
                LH_OP, LHU_OP, SH_OP:                                  swz_c = 2'b10;
                default: ;
            endcase
        maddr_c = {memory_address[A-1:2], memory_address[1:0] ^ swz_c};
    end : p_swizzle

    always_comb begin : p_beat_plan
        logic [A-1:0] base;
        base     = {maddr_c[A-1:2], 2'b00};
        haddr1_c = maddr_c;
        hsize1_c = hsize_c;
        need2_c  = 1'b0;
        haddr2_c = base;
        hsize2_c = 3'b000;
        case (memory_op_code)
            SWL_OP: begin
                haddr1_c = base;
                case (maddr_c[1:0])
                    2'b00: hsize1_c = 3'b000;
                    2'b01: hsize1_c = 3'b001;
                    2'b10: begin
                        hsize1_c = 3'b001;
                        need2_c  = 1'b1;
                        haddr2_c = base | 2;
                        hsize2_c = 3'b000;
                    end
                    2'b11: hsize1_c = 3'b010;
                endcase
            end
            SWR_OP: begin
                case (maddr_c[1:0])
                    2'b00: begin haddr1_c = base;     hsize1_c = 3'b010; end
                    2'b01: begin
                        haddr1_c = base | 1;
                        hsize1_c = 3'b000;
                        need2_c  = 1'b1;
                        haddr2_c = base | 2;
                        hsize2_c = 3'b001;
                    end
                    2'b10: begin haddr1_c = base | 2; hsize1_c = 3'b001; end
                    2'b11: begin haddr1_c = base | 3; hsize1_c = 3'b000; end
                endcase
            end
            LWL_OP, LWR_OP:
                haddr1_c = base;
            default: ;
        endcase
        // With write strobes, an unaligned store is one beat: the aligned word, its
        // bytes named by HWSTRB
        if (WRITE_STROBES && (memory_op_code == SWL_OP || memory_op_code == SWR_OP)) begin
            haddr1_c = base;
            hsize1_c = 3'b010;
            need2_c  = 1'b0;
        end
    end : p_beat_plan

    // The lanes a beat of HSIZE at HADDR covers (little-endian, word bus)
    function automatic logic [3:0] beat_lanes(input logic [1:0] adr, input logic [2:0] size);
        case (size)
            3'b000:  return 4'b0001 << adr;
            3'b001:  return adr[1] ? 4'b1100 : 4'b0011;
            default: return 4'b1111;
        endcase
    endfunction

    always_comb begin : p_strobes
        wstrb1_c = beat_lanes(haddr1_c[1:0], hsize1_c);
        if (WRITE_STROBES && memory_op_code == SWL_OP)
            wstrb1_c = 4'b1111 >> (2'd3 - maddr_c[1:0]);   // bytes 0..offset
        if (WRITE_STROBES && memory_op_code == SWR_OP)
            wstrb1_c = 4'b1111 << maddr_c[1:0];            // bytes offset..3
    end : p_strobes

    assign done_c           = (state_r == S_DATA) && HREADY && (!need2_r || beat2_r);
    assign is_active_c      = memory_read | memory_write;
    assign suppress_store_c = (memory_write & sc_fail_c) | align_fault_c;
    assign word_burst_candidate_c = (memory_op_code == LW_OP) ||
                                    (memory_op_code == SW_OP) ||
                                    (memory_op_code == LWC1)  ||
                                    (memory_op_code == SWC1)  ||
                                    (memory_op_code == LWC2)  ||
                                    (memory_op_code == SWC2);
    assign own_c     = (state_r != S_IDLE) && !cur_post_r && !cur_slot_r;
    assign slot_op_c = LOAD_SLOT && memory_read && !align_fault_c
                       && ((memory_op_code == LB_OP) || (memory_op_code == LBU_OP)
                           || (memory_op_code == LH_OP) || (memory_op_code == LHU_OP)
                           || (memory_op_code == LW_OP) || (memory_op_code == LWL_OP)
                           || (memory_op_code == LWR_OP));
    assign launch_c  = slot_op_c && i_slot_ok && direct_c && (state_r == S_IDLE);
    assign o_slot_launch = launch_c;
    assign o_slot_done   = LOAD_SLOT && cur_slot_r && (state_r == S_DATA) && HREADY;
    assign o_slot_data   = load_data_c;
    assign post_c    = POST && memory_write && !suppress_store_c && !need2_c
                       && (memory_op_code != SC_OP) && !own_c && !holdoff_accept_r;
    assign push_c    = post_c && !sb_cnt_r[1];
    assign from_sb_c = POST && (sb_cnt_r != 2'd0);
    assign direct_c  = is_active_c && !suppress_store_c && !holdoff_accept_r
                       && (!POST || (!post_c && !own_c && !from_sb_c));
    assign port_c    = (state_r == S_IDLE) || (OVERLAP && (state_r == S_DATA) && cur_post_r);
    assign take_c    = port_c && HREADY && (from_sb_c || push_c || direct_c);
    assign ex_store_c.addr      = memory_address;
    assign ex_store_c.haddr     = haddr1_c;
    assign ex_store_c.hsize     = hsize1_c;
    assign ex_store_c.wstrb     = wstrb1_c;
    assign ex_store_c.wdata     = wdata_steered_c;
    assign ex_store_c.op        = memory_op_code;
    assign ex_store_c.cacheable = memory_cacheable;

    always_ff @(posedge i_clk or negedge i_rst_n) begin : p_slot_owner
        if (~i_rst_n)                  cur_slot_r <= 1'b0;
        else if (LOAD_SLOT && take_c)  cur_slot_r <= launch_c && !from_sb_c;
    end : p_slot_owner
`ifndef SYNTHESIS
    // The slot's load leaves EX in its address phase: that phase must be taken at once
    always @(posedge i_clk) if (i_rst_n && launch_c && !(HREADY && take_c && !from_sb_c))
        $error("data_memory: a slot load left EX but its address phase was not taken");
`endif

    always_ff @(posedge i_clk or negedge i_rst_n) begin : p_store_buffer
        if (~i_rst_n) begin
            sb_r[0]    <= '0;
            sb_r[1]    <= '0;
            sb_cnt_r   <= 2'd0;
            cur_post_r <= 1'b0;
        end
        else if (POST) begin
            if (take_c) cur_post_r <= from_sb_c || push_c;
            if (take_c && from_sb_c) begin
                sb_r[0]  <= sb_r[1];
                if (push_c) sb_r[0] <= ex_store_c;      // (it held one: two would be full)
                else        sb_cnt_r <= sb_cnt_r - 2'd1;
            end
            else if (push_c && !take_c) begin
                sb_r[sb_cnt_r[0]] <= ex_store_c;
                sb_cnt_r          <= sb_cnt_r + 2'd1;
            end
        end
    end : p_store_buffer

    assign o_store_pending = POST && ((sb_cnt_r != 2'd0) || ((state_r != S_IDLE) && cur_post_r));
    assign o_store_done    = POST && done_c && cur_post_r;
    assign o_store_addr    = addr_r;

    assign seq_transfer_c = !POST && burst_active_r && word_burst_candidate_c &&
                            (memory_address[1:0] == 2'b00) &&
                            (memory_write == burst_is_write_r) &&
                            (memory_address[A-1:2] == burst_next_addr_r);

    //-----------------------------------------------------------------------------------
    // Byte-lane steering for store operations (little-endian)
    //
    // For sub-word stores, replicate/position data on the correct byte lanes.
    // The AHB slave uses HADDR[1:0] and HSIZE to select which lanes to write.
    //-----------------------------------------------------------------------------------
    always_comb begin : p_byte_steer
        wdata_steered_c = memory_write_data;

        case (memory_op_code)
            SB_OP: begin
                case (maddr_c[1:0])
                    2'b00: wdata_steered_c = {24'b0, memory_write_data[7:0]};
                    2'b01: wdata_steered_c = {16'b0, memory_write_data[7:0], 8'b0};
                    2'b10: wdata_steered_c = { 8'b0, memory_write_data[7:0], 16'b0};
                    2'b11: wdata_steered_c = {       memory_write_data[7:0], 24'b0};
                endcase
            end
            SH_OP: begin
                case (maddr_c[1])
                    1'b0: wdata_steered_c = {16'b0, memory_write_data[15:0]};
                    1'b1: wdata_steered_c = {       memory_write_data[15:0], 16'b0};
                endcase
            end
            SWL_OP: begin
                // Store upper register bytes to addressed byte and below
                case (maddr_c[1:0])
                    2'b00: wdata_steered_c = {24'b0, memory_write_data[31:24]};
                    2'b01: wdata_steered_c = {16'b0, memory_write_data[31:16]};
                    2'b10: wdata_steered_c = { 8'b0, memory_write_data[31: 8]};
                    2'b11: wdata_steered_c =         memory_write_data[31: 0];
                endcase
            end
            SWR_OP: begin
                // Store lower register bytes from addressed byte and above
                case (maddr_c[1:0])
                    2'b00: wdata_steered_c =         memory_write_data[31: 0];
                    2'b01: wdata_steered_c = {       memory_write_data[23:0],  8'b0};
                    2'b10: wdata_steered_c = {       memory_write_data[15:0], 16'b0};
                    2'b11: wdata_steered_c = {       memory_write_data[ 7:0], 24'b0};
                endcase
            end
            default:
                wdata_steered_c = memory_write_data;
        endcase
    end : p_byte_steer

    //-----------------------------------------------------------------------------------
    // FSM — AHB-Lite 2-phase transaction controller
    //-----------------------------------------------------------------------------------
    always_comb begin : p_fsm_next
        state_next = state_r;

        case (state_r)
            S_IDLE: begin
                if (HREADY && (from_sb_c || push_c || direct_c))      // take_c
                    state_next = S_DATA;
            end
            S_DATA: begin
                if (HREADY)
                    state_next = (need2_r && !beat2_r) ? S_ADDR2 : (OVERLAP && take_c) ? S_DATA : S_IDLE;
                // Otherwise remain in S_DATA (slave inserting wait states)
            end
            S_ADDR2: begin
                if (HREADY)
                    state_next = S_DATA;
            end
            default:
                state_next = S_IDLE;
        endcase
    end : p_fsm_next

    always_ff @(posedge i_clk or negedge i_rst_n) begin : p_fsm_state
        if (~i_rst_n)
            state_r <= S_IDLE;
        else
            state_r <= state_next;
    end : p_fsm_state

    // After a completed beat, ignore one IDLE-cycle request sample so EX can advance
    // off the held memory op while stall is dropped.
    always_ff @(posedge i_clk or negedge i_rst_n) begin : p_accept_holdoff
        if (~i_rst_n) begin
            holdoff_accept_r <= 1'b0;
        end
        else if (done_c && !cur_post_r && !cur_slot_r) begin   // a posted store or a slot load left EX long ago
            holdoff_accept_r <= 1'b1;
        end
        else begin
            holdoff_accept_r <= 1'b0;
        end
    end : p_accept_holdoff

    //-----------------------------------------------------------------------------------
    // Capture request parameters when the IDLE address phase is accepted.
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin : p_capture
        if (~i_rst_n) begin
            op_r          <= 6'b0;
            byte_offset_r <= 2'b0;
            addr_r        <= {A{1'b0}};
            wdata_r       <= {D{1'b0}};
            reg_data_r    <= {D{1'b0}};
            is_write_r    <= 1'b0;
            cacheable_r   <= 1'b0;
            need2_r       <= 1'b0;
            beat2_r       <= 1'b0;
            haddr2_r      <= {A{1'b0}};
            hsize2_r      <= 3'b000;
            wstrb_r       <= '0;
        end
        else if (take_c && from_sb_c) begin
            wstrb_r       <= sb_r[0].wstrb;
            op_r          <= sb_r[0].op;
            byte_offset_r <= sb_r[0].addr[1:0];
            addr_r        <= sb_r[0].addr;
            wdata_r       <= sb_r[0].wdata;
            is_write_r    <= 1'b1;
            cacheable_r   <= sb_r[0].cacheable;
            need2_r       <= 1'b0;
            beat2_r       <= 1'b0;
        end
        else if (POST ? take_c : (state_r == S_IDLE && state_next == S_DATA)) begin
            wstrb_r       <= wstrb1_c;
            op_r          <= memory_op_code;
            byte_offset_r <= maddr_c[1:0];
            addr_r        <= memory_address;
            wdata_r       <= wdata_steered_c;
            reg_data_r    <= memory_reg_data;
            is_write_r    <= memory_write;
            cacheable_r   <= memory_cacheable;
            need2_r       <= need2_c;
            beat2_r       <= 1'b0;
            haddr2_r      <= haddr2_c;
            hsize2_r      <= hsize2_c;
        end
        else if (state_r == S_ADDR2 && state_next == S_DATA) begin
            beat2_r       <= 1'b1;
            wstrb_r       <= beat_lanes(haddr2_r[1:0], hsize2_r);
        end
    end : p_capture

    //-----------------------------------------------------------------------------------
    // AHB-Lite output drivers
    //-----------------------------------------------------------------------------------
    always_comb begin : p_ahb_outputs
        // Defaults — idle bus
        HSEL   = 1'b0;
        HWRITE = 1'b0;
        HTRANS = HTRANS_IDLE;
        HSIZE  = 3'b010;
        HPROT  = 4'b0011;     // Idle default: non-cacheable
        HADDR  = {A{1'b0}};
        HWDATA = {D{1'b0}};
        HWSTRB = '0;

        case (state_r)
            // Present address phase when starting a new transaction
            S_IDLE: begin
                if (from_sb_c) begin
                    HSEL   = 1'b1;
                    HTRANS = HTRANS_NONSEQ;
                    HWRITE = 1'b1;
                    HSIZE  = sb_r[0].hsize;
                    HADDR  = sb_r[0].haddr;
                    HPROT  = {sb_r[0].cacheable, 3'b011};
                end
                else if (push_c || direct_c) begin
                    HSEL   = 1'b1;
                    HTRANS = seq_transfer_c ? HTRANS_SEQ : HTRANS_NONSEQ;
                    HWRITE = memory_write;
                    HSIZE  = hsize1_c;
                    HADDR  = haddr1_c;
                    HPROT  = {memory_cacheable, 3'b011};  // HPROT[3]: cacheable
                end
            end
            // Address phase of the second beat (the first beat's data phase is done)
            S_ADDR2: begin
                HSEL   = 1'b1;
                HTRANS = HTRANS_NONSEQ;
                HWRITE = is_write_r;
                HSIZE  = hsize2_r;
                HADDR  = haddr2_r;
                HPROT  = {cacheable_r, 3'b011};
            end
            // Data phase — present write data; slave drives read data.
            S_DATA: begin
                HSEL   = 1'b1;
                HTRANS = HTRANS_IDLE;
                HWDATA = wdata_r;
                HWSTRB = is_write_r ? wstrb_r : '0;
                // ... and the next address phase, which the bus takes with HREADY
                if (OVERLAP && port_c && from_sb_c) begin
                    HTRANS = HTRANS_NONSEQ;
                    HWRITE = 1'b1;
                    HSIZE  = sb_r[0].hsize;
                    HADDR  = sb_r[0].haddr;
                    HPROT  = {sb_r[0].cacheable, 3'b011};
                end
                else if (OVERLAP && port_c && (push_c || direct_c)) begin
                    HTRANS = HTRANS_NONSEQ;
                    HWRITE = memory_write;
                    HSIZE  = hsize1_c;
                    HADDR  = haddr1_c;
                    HPROT  = {memory_cacheable, 3'b011};
                end
            end
            default: ;
        endcase
    end : p_ahb_outputs

    //-----------------------------------------------------------------------------------
    // Load data extraction — sign/zero extension and LWL/LWR merge (little-endian)
    //-----------------------------------------------------------------------------------
    always_comb begin : p_load_extract
        load_data_c = {D{1'b0}};

        if (state_r == S_DATA && HREADY && ~is_write_r) begin
            case (op_r)
                // ---- Load Byte (sign-extend) ----
                LB_OP: begin
                    case (byte_offset_r)
                        2'b00: load_data_c = {{24{HRDATA[ 7]}}, HRDATA[ 7: 0]};
                        2'b01: load_data_c = {{24{HRDATA[15]}}, HRDATA[15: 8]};
                        2'b10: load_data_c = {{24{HRDATA[23]}}, HRDATA[23:16]};
                        2'b11: load_data_c = {{24{HRDATA[31]}}, HRDATA[31:24]};
                    endcase
                end
                // ---- Load Byte Unsigned (zero-extend) ----
                LBU_OP: begin
                    case (byte_offset_r)
                        2'b00: load_data_c = {24'b0, HRDATA[ 7: 0]};
                        2'b01: load_data_c = {24'b0, HRDATA[15: 8]};
                        2'b10: load_data_c = {24'b0, HRDATA[23:16]};
                        2'b11: load_data_c = {24'b0, HRDATA[31:24]};
                    endcase
                end
                // ---- Load Halfword (sign-extend) ----
                LH_OP: begin
                    case (byte_offset_r[1])
                        1'b0: load_data_c = {{16{HRDATA[15]}}, HRDATA[15: 0]};
                        1'b1: load_data_c = {{16{HRDATA[31]}}, HRDATA[31:16]};
                    endcase
                end
                // ---- Load Halfword Unsigned (zero-extend) ----
                LHU_OP: begin
                    case (byte_offset_r[1])
                        1'b0: load_data_c = {16'b0, HRDATA[15: 0]};
                        1'b1: load_data_c = {16'b0, HRDATA[31:16]};
                    endcase
                end
                // ---- Load Word / Load Linked ----
                LW_OP, LL_OP:
                    load_data_c = HRDATA;

                // ---- Load Word Left (merge upper bytes into register) ----
                LWL_OP: begin
                    case (byte_offset_r)
                        2'b00: load_data_c = {HRDATA[ 7: 0], reg_data_r[23:0]};
                        2'b01: load_data_c = {HRDATA[15: 0], reg_data_r[15:0]};
                        2'b10: load_data_c = {HRDATA[23: 0], reg_data_r[ 7:0]};
                        2'b11: load_data_c =  HRDATA[31: 0];
                    endcase
                end
                // ---- Load Word Right (merge lower bytes into register) ----
                LWR_OP: begin
                    case (byte_offset_r)
                        2'b00: load_data_c =  HRDATA[31: 0];
                        2'b01: load_data_c = {reg_data_r[31:24], HRDATA[31: 8]};
                        2'b10: load_data_c = {reg_data_r[31:16], HRDATA[31:16]};
                        2'b11: load_data_c = {reg_data_r[31: 8], HRDATA[31:24]};
                    endcase
                end
                default:
                    load_data_c = HRDATA;
            endcase
        end
    end : p_load_extract

    // The loaded value leaves through a register, in the holdoff cycle: the load is still in
    // EX then, and that is when the pipeline advances and the register file takes its last
    // write. Forwarding from the bus in the data phase would gain nothing, because the
    // pipeline is stalled, and would put HRDATA in series with the ALU.
    always_ff @(posedge i_clk) begin : p_load_hold
        if (!i_rst_n) begin
            load_data_r     <= {D{1'b0}};
            memory_load_bus <= {D{1'b0}};
        end else if (state_r == S_DATA && HREADY && ~is_write_r) begin
            load_data_r     <= load_data_c;
            memory_load_bus <= HRDATA;
        end
    end : p_load_hold
    // The holdoff cycle of a read: the cycle the load leaves EX, with memory_load_bus valid
    assign memory_load_done = holdoff_accept_r && ~is_write_r;

    // A bus error on either beat
    logic bus_err_r;
    always_ff @(posedge i_clk or negedge i_rst_n) begin : p_bus_error
        if (~i_rst_n)                         bus_err_r <= 1'b0;
        else if (state_r == S_DATA && HREADY) bus_err_r <= HRESP || (beat2_r && bus_err_r);
    end : p_bus_error
    assign memory_bus_error = holdoff_accept_r && bus_err_r;

    assign memory_read_data = holdoff_accept_r ? load_data_r : {D{1'b0}};

    //-----------------------------------------------------------------------------------
    // Simple sequential burst tracking
    //-----------------------------------------------------------------------------------
    // A completed aligned full-word LW/SW/LWC1/SWC1 advertises the next address as
    // a potential continuation beat. The subsequent matching transfer is emitted as SEQ.
    // Any non-participating access, suppressed request, or idle cycle terminates the burst.
    always_ff @(posedge i_clk or negedge i_rst_n) begin : p_burst_track
        if (~i_rst_n) begin
            burst_active_r    <= 1'b0;
            burst_next_addr_r <= {(A-2){1'b0}};
            burst_is_write_r  <= 1'b0;
        end
        else if (done_c) begin
            if (((op_r == LW_OP) || (op_r == SW_OP) || (op_r == LWC1) || (op_r == SWC1) ||
                (op_r == LWC2) || (op_r == SWC2)) &&
                (addr_r[1:0] == 2'b00)) begin
                burst_active_r    <= 1'b1;
                burst_next_addr_r <= addr_r[A-1:2] + 1'b1;
                burst_is_write_r  <= is_write_r;
            end
            else begin
                burst_active_r <= 1'b0;
            end
        end
        else if (state_r == S_IDLE && (!is_active_c || suppress_store_c)) begin
            burst_active_r <= 1'b0;
        end
    end : p_burst_track

    //-----------------------------------------------------------------------------------
    // LL/SC linked-address tracking
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin : p_ll_sc
        if (~i_rst_n) begin
            ll_valid_r    <= 1'b0;
            ll_addr_r     <= {(A-2){1'b0}};
            ll_inv_seen_r <= 1'b0;
        end
        else begin
            // A store accepted on the shared bus while this access is in flight (from its
            // address phase to its last data cycle) may land after the LL read its word,
            // so that LL must not take the link: otherwise the link is set after the
            // invalidate and a later SC succeeds on a stale value. A D-cache line fill
            // makes this window several beats long.
            if (state_r == S_IDLE && state_next == S_DATA) ll_inv_seen_r <= ll_invalidate;
            else if (state_r == S_DATA && ll_invalidate)   ll_inv_seen_r <= 1'b1;

            if (ll_invalidate) begin
                ll_valid_r <= 1'b0;
            end
            // LL completes with no store seen since its address phase — set the link
            else if (state_r == S_DATA && HREADY && ~is_write_r && op_r == LL_OP && !ll_inv_seen_r) begin
                ll_valid_r <= 1'b1;
                ll_addr_r  <= addr_r[A-1:2];
            end
            // Any store completing invalidates the link
            else if (state_r == S_DATA && HREADY && is_write_r) begin
                ll_valid_r <= 1'b0;
            end
            // External snoop invalidation or ERET can be connected here
        end
    end : p_ll_sc
    // ll_addr_r changes only as an LL completes, before the SC behind it reaches EX
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (~i_rst_n) ll_match_r <= 1'b0;
        else          ll_match_r <= ADDRESS_PIPE && ll_match_c;

    //-----------------------------------------------------------------------------------
    // Pipeline stall and status outputs
    //-----------------------------------------------------------------------------------
    // Stall while a transaction is in progress or being initiated
    // (EX's own: a posted store's transaction holds nothing)
    assign memory_stall     = own_c |
                             (is_active_c & ~suppress_store_c & ~holdoff_accept_r & ~push_c & ~launch_c);

    // Alignment fault — asserted combinationally for one cycle on request
    assign memory_align_fault = is_active_c & align_fault_c;

    // SC failure. A failing SC is suppressed (no bus access, no stall) and reports here in
    // its request cycle. An SC that reached the bus succeeded: in its holdoff cycle, when
    // the pipeline takes the result, the link has already been cleared by that same store,
    // so the live sc_fail_c must not be used there (it made every successful SC read as
    // failed, and LL/SC retry loops spun forever while their stores landed).
    // With ADDRESS_PIPE it does not wait for memory_write, which the core knows late; the core
    // looks at it only for an SC, and does not write the result of one that asks for nothing.
    assign memory_sc_fail     = (memory_write | ADDRESS_PIPE) & sc_fail_c & ~holdoff_accept_r;   // (0 but for an SC)

endmodule : data_memory
`default_nettype wire
