//------------------------------------------------------------------------------
// Module: mos_6502_interrupt_unit
// Description: IRQ/NMI edge and level detect stub.
//------------------------------------------------------------------------------
`default_nettype wire
module mos_6502_interrupt_unit (
    input  wire i_clk,
    input  wire i_rst_n,
    input  wire i_irq_n,
    input  wire i_nmi_n,
    input  wire i_irq_enable,
    output reg  o_irq_pending,
    output reg  o_nmi_pending
);

    reg nmi_q;

    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            o_irq_pending <= 1'b0;
            o_nmi_pending <= 1'b0;
            nmi_q         <= 1'b1;
        end else begin
            o_irq_pending <= (~i_irq_n) && i_irq_enable;
            o_nmi_pending <= nmi_q && (~i_nmi_n);
            nmi_q         <= i_nmi_n;
        end

endmodule : mos_6502_interrupt_unit
`default_nettype wire
