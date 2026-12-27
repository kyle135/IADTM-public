# plants one fault in a copy of the RTL file, builds the bench, runs seeds until one fails
import subprocess, sys, re, os
U='/home/user/iadtm-public/iadtm_ip/units/cpu/mips32_1'
core='hdl/mips32_1.sv'; dm='data_memory/hdl/data_memory.sv'
M={
 'sc_result_early':(core,'(ex_mem_sc && !xl_hold)','ex_mem_sc'),
 'sc_no_extra_wait':(core,'r_xl_v && (r_xl_sc || !ex_mem_sc)','r_xl_v'),
 'link_valid_registered':(dm,'ADDRESS_PIPE && ll_match_c;','ADDRESS_PIPE && ll_match_c && ll_valid_r;'),
 'not_cleared_on_advance':(core,'!APIPE || ex_flush || !ex_hold','!APIPE || ex_flush'),
 'not_cleared_on_flush':(core,'!APIPE || ex_flush || !ex_hold','!APIPE || !ex_hold'),
 'fault_bits_ungated':(core,'r_d_all[2:0] & {3{xl_done}}','r_d_all[2:0]'),
 'valid_ungated':(core,'r_d_all[5] && xl_done','r_d_all[5]'),
 'no_hold':(core,'dm_stall || xl_hold;','dm_stall;'),
}
line=[l for l in open('/tmp/b.sh') if 'verilator' in l][0]
for n in sys.argv[1:]:
    f,a,b=M[n]; s=open(f'{U}/{f}').read(); assert s.count(a)==1,(n,s.count(a))
    if n=='link_valid_registered':
        s=s.replace('~ll_valid_r | ~(ADDRESS_PIPE ? ll_match_r : ll_match_c)','ADDRESS_PIPE ? ~ll_match_r : (~ll_valid_r | ~ll_match_c)')
    d=f'/root/asic/mut/{n}'; os.makedirs(d,exist_ok=True); g=f'{d}/{os.path.basename(f)}'
    open(g,'w').write(s.replace(a,b))
    c=re.sub(r'\S*'+re.escape('/'+f)+r'(?=\s)',g,line); assert g in c
    c=re.sub(r'--Mdir \S+',f'--Mdir {d}/obj',c); c=re.sub(r'-j \d+','-j 1',c)
    r=subprocess.run(c,shell=True,cwd=U,capture_output=True,text=True)
    if r.returncode: print(n,'BUILD',r.stderr[-300:]); continue
    r=subprocess.run([f'{d}/obj/sim','+SEED=1'],capture_output=True,text=True,timeout=300)
    fails=[l for l in r.stdout.splitlines() if 'FAIL' in l]
    print(n,'CAUGHT' if fails else 'MISSED',len(fails),fails[:1],flush=True)
