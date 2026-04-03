`default_nettype none
//---------------------------------------------------------------------------------------
// Module:   simple_dual_port_memory
// Description:
//   Single-clock simple dual-port memory. One write port and one read port sharing
//   a common clock. Supports synchronous or asynchronous read via SYNC_READ parameter.
//---------------------------------------------------------------------------------------
module simple_dual_port_memory
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int       D = 32,         // Data bus width in bits
    parameter int       N = 1024,       // Number of elements in the RAM
    parameter bit       SYNC_READ = 1   // 1: synchronous read, 0: asynchronous read
)  (//----------------------------------//--------------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire                     i_clk,      // Clock
    //----------------------------------//--------------------------------------------------
    // Write Interface                  // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire [$clog2(N)-1:0]     i_wadr,     // Write address
    input  wire                     i_wena,     // Write enable
    input  wire [D-1:0]             i_wdat,     // Write data bus
    //----------------------------------//--------------------------------------------------
    // Read Interface                   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire [$clog2(N)-1:0]     i_radr,     // Read address
    input  wire                     i_rena,     // Read enable
    output reg  [D-1:0]             o_rdat      // Read data bus
);

    //-------------------------------------------------------------------------------------
    // Memory array
    //-------------------------------------------------------------------------------------
    reg [D-1:0] mem [0:N-1];

    // synthesis translate_off
    initial begin
        for (int i = 0; i < N; i++)
            mem[i] = {D{1'b0}};
    end
    // synthesis translate_on

    //-------------------------------------------------------------------------------------
    // Write port
    //-------------------------------------------------------------------------------------
    always @(posedge i_clk) begin
        if (i_wena)
            mem[i_wadr] <= i_wdat;
    end

    //-------------------------------------------------------------------------------------
    // Read port
    //-------------------------------------------------------------------------------------
    generate
        if (SYNC_READ) begin : gen_sync_read
            always @(posedge i_clk) begin
                if (i_rena)
                    o_rdat <= mem[i_radr];
            end
        end else begin : gen_async_read
            always_comb begin
                o_rdat = mem[i_radr];
            end
        end
    endgenerate

endmodule : simple_dual_port_memory
`default_nettype wire
