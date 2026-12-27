import subprocess,shutil,os,re,sys
S='/root/asic/new8'; W='/root/asic/mut6'+sys.argv[1]
shutil.rmtree(W,ignore_errors=True); subprocess.run(f'mkdir -p {W} && cd {S} && tar --exclude=.git --exclude="obj_dir*" -cf - iadtm_ip iadtm_vip 2>/dev/null | tar -xf - -C {W}',shell=True)
C=W+'/iadtm_ip/units/cpu/mips32_1/'
m='hdl/mips32_1.sv'; c='coprocessor_1/hdl/coprocessor_1.sv'; v='alu/hdl/alu_divide.sv'; i='instruction_memory/hdl/instruction_memory.sv'
F='verilator_fp_compare_check'; A='verilator_fast_add_check'; J='asic_core_check_ejtag'; O='asic_core_check_options'; X='asic_core_check_exception'

M='memory_management_unit/hdl/memory_management_unit.sv'; z='coprocessor_0/hdl/coprocessor_0.sv'
D='verilator_address_check'; J='asic_core_check_ejtag'
G={'a':[('control',m,'','',D),
('ASID write does not renew the match',M,"                        else if (i_asid_we)\n","                        else if (1'b0)\n",D),
('entry write does not renew the match',M,"if (tlb_we && idx_ok && (i[TLB_IW-1:0] == idx))\n                            r_","if (1'b0)\n                            r_",D),
('G bit left out on an ASID write',M,"r_asid_ok[i] <= tlb_g[i] || (","r_asid_ok[i] <= (",D),
('match against the old ASID',M,"(tlb_asid[i] == i_asid_d);","(tlb_asid[i] == asid);",D),
('one ASID bit not compared',M,"(tlb_asid[i] == i_asid_d);","(tlb_asid[i][6:0] == i_asid_d[6:0]);",D)],
'b':[('TLBR does not count as an ASID write',z,": (cp0_tlbop == TLBOP_R));",": 1'b0);",D),
('TLBR gives the MTC0 data',z,"o_asid_d      = cp0_we ? cp0_wdata[7:0] : tlb_read_entry_hi[7:0];","o_asid_d      = cp0_wdata[7:0];",D),
('every MTC0 writes the ASID',z,"(cp0_we ? (cp0_addr == `CP0(10, 0)) :","(cp0_we ? 1'b1 :",D),
('data Watch missing before the bus',m,"r_stop <= ex_stop_i || (ex_stop_d && !w_swc2);","r_stop <= ex_stop_i || (EJ && ej_db_brk);",D),
('stop one clock late',m,"assign ex_access_stop = dbg_pre || r_stop ||","reg r2; always @(posedge i_clk) r2 <= r_stop; assign ex_access_stop = dbg_pre || r2 ||",D)],
'c':[('control ejtag',m,'','',J),
('instruction breakpoint missing',m,"r_stop <= ex_stop_i || (","r_stop <= (",J),
('data breakpoint missing',m,"r_stop <= ex_stop_i || (ex_stop_d && !w_swc2);","r_stop <= ex_stop_i || ex_watch_d_m;",J)]}
import atexit
# assertions out, so that only what a bench sees counts
for f,a in ((M,"$error(\"memory_management_unit: the registered ASID"),(m,"else $error(\"mips32_1: a load or store meets")):
    p=C+f; s=open(p,newline='').read(); assert s.count(a)==1; open(p,'w',newline='').write(s.replace(a,a.replace('$error("','if (0) $display("')))
DONE=sys.argv[2].split(',') if len(sys.argv)>2 else []
G={k:[x for x in v if x[0] not in DONE] for k,v in G.items()}
env=dict(os.environ,PATH='/root/asic/nix-verilator/bin:'+os.environ['PATH'])
for n,f,a,b,t in G[sys.argv[1]]:
    p=C+f; s=open(p,newline='').read(); a=a.replace('\n','\r\n') if '\r\n' in s else a
    if a: assert s.count(a)==1,(n,s.count(a)); open(p,'w',newline='').write(s.replace(a,b))
    try:
        r=subprocess.run(['make',t,'VERILATOR=verilator','VERILATOR_BUILD_JOBS=2'],cwd=C,env=env,capture_output=True,text=True,timeout=900); rc=r.returncode; o=(r.stdout+r.stderr).split('\n')
    except subprocess.TimeoutExpired: rc='hang'; o=[]
    print(n,'->',rc,' / '.join(l for l in o if re.search(r'FAIL|%Error|rror:|alike|checks pass',l))[:260],flush=True)
    open(p,'w',newline='').write(s)
print('MTDONE')
