
`default_nettype none
//---------------------------------------------------------------------------------------
// CP1 current behavior: 32x32 floating-point register file stub.
//
// Completion roadmap:
// 1) Add FCSR register (flags/masks/rounding mode/condition codes).
// 2) Add COP1 unusable trap hooks and cp1_usable privilege gating.
// 3) Add operation pipeline interface (add/sub/mul/div/convert/compare).
// 4) Add exception classification and handoff path toward CP0 Cause/FPE.
// 5) Add 64-bit pair view semantics for double-precision support.
//---------------------------------------------------------------------------------------
module coprocessor_1
#(
    parameter int D = 32,
    parameter int O = 5
) (
    input  wire         clk,
    input  wire         rstn,
    input  wire         cp1_en,
    input  wire         cp1_we,
    input  wire [O-1:0] cp1_addr,
    input  wire [D-1:0] cp1_wdata,
    output logic [D-1:0] cp1_rdata,
    output logic        cp1_ready,
    output logic        cp1_usable
);

    logic [D-1:0] fpr [0:(1<<O)-1];

    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            for (int i = 0; i < (1<<O); i = i + 1)
                fpr[i] <= '0;
            cp1_ready  <= 1'b1;
            cp1_usable <= 1'b1;
        end else begin
            cp1_ready  <= 1'b1;
            cp1_usable <= 1'b1;
            if (cp1_en && cp1_we)
                fpr[cp1_addr] <= cp1_wdata;
        end
    end

    always_comb begin
        cp1_rdata = fpr[cp1_addr];
    end

endmodule : coprocessor_1
`default_nettype wire