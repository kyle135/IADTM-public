//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
//
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     instruction_memory
// Description:     AHB-Lite instruction fetch unit for the mips32_1 CPU.
//
//                  Improvements over previous version:
//                  1. AHB-Lite 2-phase protocol (address phase -> data phase FSM)
//                  2. HSEL gated — only asserted during active fetch requests
//                  3. Pipeline hold register — holds fetched instruction during stalls
//                  4. Flush suppression — in-flight fetches discarded on flush
//                  5. HPROT set correctly for instruction fetch (opcode fetch, bit[0]=1)
//                  6. instructionValid properly qualified by stall/flush state
//                  7. Registered outputs for improved timing closure
//                  8. Word-alignment enforcement on program counter
//
// Dependencies:    None
//---------------------------------------------------------------------------------------
`default_nettype wire
module instruction_memory
#(  //--------------------------------------//---------------------------------------
    // Parameters                           // Description(s)
    //--------------------------------------//---------------------------------------
    parameter int       A = 32,             // Address width in bits
    parameter int       D = 32              // Data width in bits
)  (//--------------------------------------//---------------------------------------
    // Global Signals                       // Direction, Size & Description(s)
    //--------------------------------------//---------------------------------------
    input  wire         i_clk,                // Core Clock
    input  wire         i_rstn,               // Asynchronous Reset, Synchronous Set (Active-Low)
    //--------------------------------------//----------------------------------------
    // Pipeline Control                     // Direction, Size & Description(s)
    //--------------------------------------//----------------------------------------
    input  wire         Stall,              // Stall: hold current instruction, suppress new fetch
    input  wire         Flush,              // Flush: discard in-flight fetch, invalidate output
    input  wire [A-1:0] program_counter,     // instruction Address (from Program counter)
    //--------------------------------------//----------------------------------------
    // AHB-Lite instruction Interface       // Direction, Size & Description(s)
    //--------------------------------------//----------------------------------------
    output logic        HSEL,               // Requester Select
    output logic        HWRITE,             // Requester Write Enable (always 0)
    output logic [  1:0] HTRANS,            // Requester Transfer Type
    output logic [  2:0] HSIZE,             // Requester Burst Size
    output logic [  3:0] HPROT,             // Requester Protection
    output logic [A-1:0] HADDR,             // Requester Address
    output logic [D-1:0] HWDATA,            // Requester Write Data (always 0)
    input  wire  [D-1:0] HRDATA,            // Completer Read Data
    input  wire          HREADY,            // Completer Ready
    //--------------------------------------//---------------------------------------
    // Pipeline Outputs                     // Direction, Size & Description(s)
    //--------------------------------------//---------------------------------------
    output logic        instructionValid,   // instruction Valid (qualified)
    output logic [D-1:0] instruction,       // Fetched instruction
    output logic        pc_hold             // Hold PC while fetch in-flight or stalled
);

    //-----------------------------------------------------------------------------------
    // AHB-Lite Transfer Types
    //-----------------------------------------------------------------------------------
    localparam logic [1:0] HTRANS_IDLE   = 2'b00;
    localparam logic [1:0] HTRANS_NONSEQ = 2'b10;

    //-----------------------------------------------------------------------------------
    // FSM States — AHB-Lite 2-phase instruction fetch
    //-----------------------------------------------------------------------------------
    // S_IDLE:     No fetch in progress. Issue address phase if not stalled/flushed.
    // S_ADDR:     Address phase presented on bus. Advance to data phase next cycle.
    // S_DATA:     Data phase — wait for HREADY, then capture HRDATA.
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {
        S_IDLE = 2'b00,
        S_ADDR = 2'b01,
        S_DATA = 2'b10
    } state_t;

    state_t state_r, state_next;

    //-----------------------------------------------------------------------------------
    // Pipeline registers
    //-----------------------------------------------------------------------------------
    logic         flush_pending_r;     // Flush arrived while fetch in-flight
    logic         instr_valid_r;       // Registered instruction-valid
    logic [D-1:0] instr_r;            // Hold register for fetched instruction
    logic [A-1:0] fetch_addr_r;       // Address registered at start of fetch; held through S_ADDR/S_DATA

    //-----------------------------------------------------------------------------------
    // Combinational: should we start a new fetch?
    //-----------------------------------------------------------------------------------
    wire fetch_request_c = ~Stall & ~Flush;

    //-----------------------------------------------------------------------------------
    // FSM — next-state logic
    //-----------------------------------------------------------------------------------
    always_comb begin : p_fsm_next
        state_next = state_r;

        case (state_r)
            S_IDLE: begin
                if (fetch_request_c)
                    state_next = S_ADDR;
            end
            S_ADDR: begin
                // Address phase latched by slave; advance to data phase
                state_next = S_DATA;
            end
            S_DATA: begin
                if (HREADY) begin
                    // Fetch complete; go idle (next fetch starts from idle)
                    state_next = S_IDLE;
                end
                // else: slave inserting wait states, stay in S_DATA
            end
            default:
                state_next = S_IDLE;
        endcase
    end : p_fsm_next

    //-----------------------------------------------------------------------------------
    // FSM — state register
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rstn) begin : p_fsm_state
        if (~i_rstn)
            state_r <= S_IDLE;
        else
            state_r <= state_next;
    end : p_fsm_state

    //-----------------------------------------------------------------------------------
    // Capture fetch address and track flush during in-flight transactions
    //
    // fetch_addr_r is registered the cycle we leave S_IDLE so that HADDR stays
    // stable (= the issued address) through both S_ADDR and S_DATA.  Without this
    // register the AHB bus would drive 0 during the data phase, causing the slave to
    // return the wrong data (address 0x0 / NOP) instead of the real instruction.
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rstn) begin : p_capture
        if (~i_rstn) begin
            flush_pending_r <= 1'b0;
            fetch_addr_r    <= {A{1'b0}};
        end
        else begin
            // Latch the fetch address when the address phase begins
            if (state_r == S_IDLE && fetch_request_c)
                fetch_addr_r <= {program_counter[A-1:2], 2'b00};
            // Track flush arriving during in-flight fetch
            if (Flush && (state_r == S_ADDR || state_r == S_DATA))
                flush_pending_r <= 1'b1;
            else if (state_r == S_IDLE)
                flush_pending_r <= 1'b0;
        end
    end : p_capture

    //-----------------------------------------------------------------------------------
    // AHB-Lite output drivers
    //-----------------------------------------------------------------------------------
    // HWRITE — instruction memory is read-only
    assign HWRITE = 1'b0;
    // HWDATA — no write data
    assign HWDATA = {D{1'b0}};
    // HSIZE — always word (32-bit instruction)
    assign HSIZE  = 3'b010;
    // HPROT — instruction fetch, non-privileged, non-bufferable, non-cacheable
    //         Bit[0]=1 (opcode fetch), Bit[1]=1 (privileged=0, but non-secure)
    assign HPROT  = 4'b0011;

    always_comb begin : p_ahb_outputs
        // Defaults — idle bus
        HSEL   = 1'b0;
        HTRANS = HTRANS_IDLE;
        HADDR  = {A{1'b0}};

        case (state_r)
            S_IDLE: begin
                if (fetch_request_c) begin
                    HSEL   = 1'b1;
                    HTRANS = HTRANS_NONSEQ;
                    HADDR  = {program_counter[A-1:2], 2'b00};  // Word-aligned
                end
            end
            S_ADDR: begin
                // Address phase was latched; hold bus for data phase.
                // Drive HADDR = fetch_addr_r so the AHB slave continues to see
                // the correct fetch address through the data phase.
                HSEL   = 1'b1;
                HTRANS = HTRANS_IDLE;
                HADDR  = fetch_addr_r;
            end
            S_DATA: begin
                // Data phase; slave driving HRDATA.  Keep HADDR stable.
                HSEL   = 1'b1;
                HTRANS = HTRANS_IDLE;
                HADDR  = fetch_addr_r;
            end
            default: ;
        endcase
    end : p_ahb_outputs

    //-----------------------------------------------------------------------------------
    // instruction capture and hold register
    //-----------------------------------------------------------------------------------
    // When a fetch completes (S_DATA + HREADY), latch HRDATA into instr_r.
    // When the pipeline is stalled, hold the previous instruction.
    // When the pipeline is flushed (or flush was pending during fetch), invalidate.
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rstn) begin : p_instr_hold
        if (~i_rstn) begin
            instr_r       <= {D{1'b0}};
            instr_valid_r <= 1'b0;
        end
        else if (Flush) begin
            // Flush pipeline — invalidate held instruction
            instr_valid_r <= 1'b0;
            instr_r       <= {D{1'b0}};
        end
        else if (state_r == S_DATA && HREADY) begin
            // Fetch completes — capture instruction (suppress if flushed mid-flight)
            if (~flush_pending_r) begin
                instr_r       <= HRDATA;
                instr_valid_r <= 1'b1;
            end
            else begin
                instr_r       <= {D{1'b0}};
                instr_valid_r <= 1'b0;
            end
        end
        else if (~Stall) begin
            // Not stalled and no new fetch completing — clear valid
            // (prevents re-executing the same instruction)
            instr_valid_r <= 1'b0;
        end
        // else: Stall is active — hold current instr_r and instr_valid_r
    end : p_instr_hold

    //-----------------------------------------------------------------------------------
    // Pipeline outputs
    //-----------------------------------------------------------------------------------
    assign instruction      = instr_r;
    assign instructionValid = instr_valid_r;

    // pc_hold: asserted whenever the program counter must not advance.
    //   (state_r != S_IDLE)  — a fetch is in-flight; issuing a new address would
    //                           lose the in-progress transaction
    //   Stall                — downstream pipeline stall; consuming the fetched
    //                           instruction is not yet possible, so don't get ahead
    assign pc_hold = (state_r != S_IDLE) || Stall;

endmodule : instruction_memory
`default_nettype wire
