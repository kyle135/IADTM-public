module w_mmu(input clk, rst_n, input [31:0] va, ehi_d, lo0, lo1, pm, input st, erl, k0, user, esp, awe, ewe, twe, re, pr, input [4:0] idx, output ok);
  reg [31:0] ehi; always @(posedge clk or negedge rst_n) if(!rst_n) ehi<=0; else if (ewe||awe) ehi <= {ehi_d[31:8], awe ? ehi_d[7:0] : ehi[7:0]};
  memory_management_unit #(.N(16),.SMALL_PAGES(0),.WRITE_PIPE(1),.ASID_PIPE(1)) u(.i_clk(clk),.i_rst_n(rst_n),.vaddr(va),.vaddr_valid(1'b1),.is_store(st),.i_erl(erl),.i_kseg0_cacheable(k0),.i_user(user),.asid(ehi[7:0]),.i_asid_we(awe),.i_asid_d(ehi_d[7:0]),.i_esp(1'b0),.tlb_re(re),.tlb_probe(pr),.tlb_we(twe),.tlb_index(idx),.tlb_entry_hi(ehi),.tlb_entry_lo0(lo0),.tlb_entry_lo1(lo1),.tlb_page_mask(pm),.f_ok(ok));
endmodule
