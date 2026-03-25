`default_nettype none
module SimpleDualPortMemory
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int       D = 32,         // Data bus width in bits
    parameter int       N = 1024,       // Number of elements in the RAM
    parameter bit       SYNC_READ = 1   // 1: synchronous read (registered output), 0: asynchronous read
)  (//----------------------------------//--------------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire                     i_clk,  // Clock
    //----------------------------------//--------------------------------------------------
    // Write Interface                  // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire [$clog2(N)-1:0]     i_wadr, // Write address
    input  wire                     i_wena, // Write enable
    input  wire [D-1:0]             i_wdat, // Write data bus
    //----------------------------------//--------------------------------------------------
    // Read Interface                   // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire [$clog2(N)-1:0]     i_radr, // Read address
    input  wire                     i_rena, // Read enable
    output reg  [D-1:0]             o_rdat  // Read data bus
);

    //-------------------------------------------------------------------------------------
    // Derived parameters
    //-------------------------------------------------------------------------------------
    localparam int A = $clog2(N);

    //-------------------------------------------------------------------------------------
    // Memory array
    //-------------------------------------------------------------------------------------
    reg [D-1:0] mem [0:N-1];

    //-------------------------------------------------------------------------------------
    // Simulation-only initialization
    //-------------------------------------------------------------------------------------
    // synthesis translate_off
    initial begin
        for (int i = 0; i < N; i++) begin
            mem[i] = {D{1'b0}};
        end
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
            //-----------------------------------------------------------------------------
            // Synchronous read — registered output for BRAM inference
            //-----------------------------------------------------------------------------
            always @(posedge i_clk) begin
                if (i_rena)
                    o_rdat <= mem[i_radr];
            end
        end else begin : gen_async_read
            //-----------------------------------------------------------------------------
            // Asynchronous read — combinational output (distributed RAM)
            //-----------------------------------------------------------------------------
            always_comb begin
                o_rdat = mem[i_radr];
            end
        end
    endgenerate

endmodule : SimpleDualPortMemory
`default_nettype wire