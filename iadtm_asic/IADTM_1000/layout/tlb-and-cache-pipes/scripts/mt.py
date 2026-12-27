import subprocess,shutil,os,re
S='/home/user/iadtm-public'; W='/root/asic/mut4'
shutil.rmtree(W,ignore_errors=True); subprocess.run(f'mkdir -p {W} && cd {S} && tar --exclude=.git --exclude="obj_dir*" -cf - . | tar -xf - -C {W}',shell=True,check=True)
C=W+'/iadtm_ip/units/cpu/mips32_1/'; X=W+'/iadtm_ip/units/cpu/mips32_1x4/'
m='hdl/mips32_1.sv'; u='memory_management_unit/hdl/memory_management_unit.sv'; d=X+'hdl/dcache_4kb.sv'
T=['make','verilator_tlb_write_check']; D=['make','dcache_check','PIPES=1']
M=[('control',m,'','',T),
('TLB: no hold',m,"assign tw_hold    = TWPIPE &&","assign tw_hold    = 1'b0 &&",T),
('TLB: check not gated',m,"tlb_we && !tw_hold && tlb_wdup","tlb_we && tlb_wdup",T),
('TLB: hold missing from ex_hold',m,"sb_hold | tw_hold;","sb_hold;",T),
('TLB: index of the clock before',u,"r_overlap <= w_overlap;","for (int k = 0; k < N; k++) r_overlap[k] <= w_overlap[k] && !(idx_ok && (k[TLB_IW-1:0] == idx));",T),
('TLB: Machine Check lost',m,"tlb_we && !tw_hold && tlb_wdup","tlb_we && !TWPIPE && tlb_wdup",T),
('cache control',d,'','',D),
('cache: match not registered',d,"HIT_PIPE ? match_r : match_c","match_r | 1'b1",D),
('cache: store data of the wrong clock',d,"HIT_PIPE ? wdata_r : i_HWDATA","i_HWDATA",D),
('cache: resolves at once',d,"(!HIT_PIPE || ck_r)","1'b1",D),
('cache: valid bit ignored',d,"valid_r[r_index] && (HIT_PIPE","(HIT_PIPE",D),
('cache: store check on the first clock',d,"(HIT_PIPE ? ck_r : fwd_first_r)","fwd_first_r",D)]
env=dict(os.environ,PATH='/root/asic/nix-verilator/bin:'+os.environ['PATH'])
for n,f,a,b,t in M:
    p=f if f[0]=='/' else C+f; s=open(p,newline='').read()
    if a: assert s.count(a)==1,(n,s.count(a)); open(p,'w',newline='').write(s.replace(a,b))
    r=subprocess.run(t+['VERILATOR=verilator','VERILATOR_BUILD_JOBS=4'],cwd=C if t is T else X,env=env,capture_output=True,text=True)
    o=(r.stdout+r.stderr).split('\n')
    print(n,'->',r.returncode,' / '.join(l for l in o if re.search(r'FAIL|%Error|alike|^PASS',l))[:330],flush=True)
    open(p,'w',newline='').write(s)
