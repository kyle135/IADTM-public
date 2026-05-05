
`default_nettype none
import coprocessor_1_hdl_pkg::*;
//---------------------------------------------------------------------------------------
// CP1 behavior: 32x32 floating-point register file with FCSR and FIR control registers.
//
// Completion roadmap:
// 1) Add COP1 unusable trap hooks and cp1_usable privilege gating.
// 2) Add operation pipeline interface (add/sub/mul/div/convert/compare).
// 3) Add exception classification and handoff path toward CP0 Cause/FPE.
// 4) Add 64-bit pair view semantics for double-precision support.
//---------------------------------------------------------------------------------------
module coprocessor_1
#(
    parameter int D = 32,
    parameter int O = 5
) (
    input  wire          clk,
    input  wire          rstn,
    //-- FPR interface (MFC1 / MTC1) -----------------------------------------------
    input  wire          cp1_en,
    input  wire          cp1_we,
    input  wire [O-1:0]  cp1_addr,
    input  wire [D-1:0]  cp1_wdata,
    output logic [D-1:0] cp1_rdata,
    output logic         cp1_ready,
    output logic         cp1_usable,
    //-- Control-register interface (CFC1 / CTC1) ----------------------------------
    input  wire          cp1_ctrl_we,
    input  wire [O-1:0]  cp1_ctrl_addr,
    input  wire [D-1:0]  cp1_ctrl_wdata,
    output logic [D-1:0] cp1_ctrl_rdata
);

    logic [D-1:0] fpr  [0:FPR_COUNT-1];
    logic [D-1:0] fcsr;

    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            for (int i = 0; i < FPR_COUNT; i = i + 1)
                fpr[i] <= '0;
            fcsr       <= '0;
            cp1_ready  <= 1'b1;
            cp1_usable <= 1'b1;
        end else begin
            cp1_ready  <= 1'b1;
            cp1_usable <= 1'b1;
            if (cp1_en && cp1_we)
                fpr[cp1_addr] <= cp1_wdata;
            if (cp1_ctrl_we && (cp1_ctrl_addr == CP1_CTRL_FCSR))
                fcsr <= cp1_ctrl_wdata;
        end
    end

    always_comb
        cp1_rdata = fpr[cp1_addr];

    always_comb begin
        case (cp1_ctrl_addr)
            CP1_CTRL_FIR:  cp1_ctrl_rdata = CP1_FIR_VALUE;
            CP1_CTRL_FCSR: cp1_ctrl_rdata = fcsr;
            default:       cp1_ctrl_rdata = '0;
        endcase
    end

endmodule : coprocessor_1
`default_nettype wire
