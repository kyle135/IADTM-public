module h(input wire clk, rst_n, input wire HSEL, input wire [31:0] HADDR, input wire HWRITE, input wire [2:0] HSIZE, input wire [31:0] HWDATA,
  input wire [31:0] r0,r1,r2,rx, input wire rdy0,rdy1,rdy2,rdyx, output wire bad);
 // arbiter: HSEL = active && request[grant], HTRANS follows that request, so HSEL implies HTRANS[1]
 wire [1:0] HTRANS = HSEL ? 2'b10 : 2'b00;
 wire ext, dps; wire [1:0] st; wire dsel; wire [31:0] drd, drda; wire [31:0] mrd; wire mr; wire d_HREADY;
 mips32_1x4_irq_ctrl #(.IDLE_READY(0)) a(.dbg(ext),.i_clk(clk),.i_rst_n(rst_n),.i_m_HSEL(HSEL),.i_m_HADDR(HADDR),.i_m_HWRITE(HWRITE),.i_m_HSIZE(HSIZE),.i_m_HTRANS(HTRANS),.i_m_HWDATA(HWDATA),
  .o_m_HRDATA(mrd),.o_m_HREADY(mr),.o_s_HSEL(dsel),.o_s_HTRANS(st),.i_s_HRDATA(32'd0),.i_s_HREADY(d_HREADY),.i_irq(6'd0),.o_core_irq(),.o_core_run());
 // glue as in asic_cpu_complex
 reg xdp; wire dec; wire x_HSEL = dsel && d_HREADY && ((HADDR & 32'hFF00_0000)==32'h1100_0000);
 assign d_HREADY = xdp ? rdyx : dec;
 always @(posedge clk or negedge rst_n) if(!rst_n) xdp<=0; else if(d_HREADY) xdp<=x_HSEL;
 ahb_decoder u(.dbg(dps),.clk(clk),.rst_n(rst_n),.m_HSEL(dsel && !(xdp && !rdyx)),.m_HWRITE(HWRITE),.m_HTRANS(st),.m_HSIZE(HSIZE),.m_HPROT(4'd0),.m_HADDR(HADDR),.m_HWDATA(HWDATA),
  .m_HRDATA(drd),.m_HREADY(dec),.s0_HRDATA(r0),.s0_HREADY(rdy0),.s1_HRDATA(r1),.s1_HREADY(rdy1),.s2_HRDATA(r2),.s2_HREADY(rdy2));
 reg init=1; always @(posedge clk) begin init<=0; if(init) assume(!rst_n); if(!init && !ext) begin assert(!xdp); assert(!dps); assert(d_HREADY); end end
endmodule
