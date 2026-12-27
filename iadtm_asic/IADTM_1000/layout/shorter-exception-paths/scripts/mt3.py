import subprocess,shutil,os,re,sys
S='/home/user/iadtm-public'; W='/root/asic/mut6'+sys.argv[1]
shutil.rmtree(W,ignore_errors=True); subprocess.run(f'mkdir -p {W} && cd {S} && tar --exclude=.git --exclude="obj_dir*" -cf - iadtm_ip iadtm_vip 2>/dev/null | tar -xf - -C {W}',shell=True)
C=W+'/iadtm_ip/units/cpu/mips32_1/'
m='hdl/mips32_1.sv'; c='coprocessor_1/hdl/coprocessor_1.sv'; v='alu/hdl/alu_divide.sv'; i='instruction_memory/hdl/instruction_memory.sv'
F='verilator_fp_compare_check'; A='verilator_fast_add_check'; J='asic_core_check_ejtag'; O='asic_core_check_options'; X='asic_core_check_exception'
G={'a':[('control FP',m,'','',F),
('C.cond not held',c,"(cp1_fp_op == FP_CMP) && !fp_cls_wait;","(cp1_fp_op == FP_CMP);",F),
('ABS, NEG: Invalid in the first clock',c,"wire m32_sign_op   = !R3000A && cp1_fp_en && !fp_cls_wait","wire m32_sign_op   = !R3000A && cp1_fp_en",F),
('ABS, NEG write in the first clock',c,"wire fp_is_unary = cp1_fp_en && !fp_cls_wait && (","wire fp_is_unary = cp1_fp_en && (",F),
('no hold',c,"(fp_is_arith && !fp_done) || fp_cls_wait;","(fp_is_arith && !fp_done);",F),
('ABS, NEG: NaN class of ft',c,"wire m32_sign_v    = m32_sign_op && fp_snan_a_x;","wire m32_sign_v    = m32_sign_op && fp_snan_b_x;",F)],
'b':[('control add',m,'','',A),
('divide: trial without its carry',v,".i_b(~{1'b0, r_divisor}), .i_carry(1'b1)",".i_b(~{1'b0, r_divisor}), .i_carry(1'b0)",A),
('divide: remainder negated without its carry',v,".i_a(~r_remainder), .i_b({D{1'b0}}), .i_carry(1'b1)",".i_a(~r_remainder), .i_b({D{1'b0}}), .i_carry(1'b0)",A),
('fetch: next line of the other buffer',i,"assign nl_addr_c = w_next[pb_c];","assign nl_addr_c = w_next[!pb_c];",A),
('fetch: buffer from the wrong bit',m,"FAST_ADD ? if_program_counter[4]","FAST_ADD ? if_program_counter[5]",A)],
'c':[('control ejtag',m,'','',J),
('instruction breakpoint missing',m,"dbg_pre || (EJ && ej_ib_brk)\n","dbg_pre\n",J),
('data breakpoint missing',m,"|| (EJ && ej_db_brk && !ex_ifault && !exc_cpu)\n","\n",J),
('debug exception missing',m,"ex_access_stop = ex_dbg_trap || dbg_pre ||","ex_access_stop = ex_dbg_trap ||",J)],
'd':[('control exception',m,'','',X),
('data Watch missing',m,"((ex_watch_i_m || (ex_watch_d_m && !exc_cpu)) && !cp0_exl_or_erl);","(ex_watch_i_m && !cp0_exl_or_erl);",X),
('instruction Watch missing',m,"((ex_watch_i_m || (ex_watch_d_m && !exc_cpu)) && !cp0_exl_or_erl);","(ex_watch_d_m && !exc_cpu && !cp0_exl_or_erl);",X)]}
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
