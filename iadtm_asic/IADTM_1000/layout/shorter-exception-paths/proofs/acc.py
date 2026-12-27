import re
s=open('/home/user/iadtm-public/iadtm_ip/units/cpu/mips32_1/hdl/mips32_1.sv').read()
def stmt(n,k):
    m=re.search(r'^    (wire|assign) +'+n+r' *= (.*?);(?=\s*(//|\n))',s,re.M|re.S); 
    b=re.sub(r'//.*','',m.group(2)); return f"  wire {n} = {b};\n"
names=['ex_async_ok','exc_srst','exc_dss','exc_dint','dbg_pre','exc_nmi','exc_int','ex_watch_i_m','ex_watch_d_m','exc_async','exc_wdef','exc_dib','ex_watch_i','exc_ddb','ex_watch_d','exc_watch','ex_access_stop']
order=['ex_async_ok','exc_srst','exc_dss','exc_dint','dbg_pre','exc_int','exc_nmi','ex_watch_i_m','ex_watch_d_m','exc_async','exc_wdef','exc_dib','ex_watch_i','exc_ddb','ex_watch_d','exc_watch','ex_access_stop']
b=''.join(stmt(n,0) for n in order)
b=re.sub(r'watch_addr_hit\([^)]*ex_pc\)','hit_pc',b); b=re.sub(r'watch_addr_hit\([^)]*memory_address\)','hit_d',b)
b=b.replace('cp0_watchlo[','wl[')
free=sorted(set(re.findall(r'\b[A-Za-z_]\w*',re.sub(r"\d'\w+",'',b)))-set(order)-{'wire','wl'}|{'ex_dbg_trap'})
open('acc.sv','w').write("module acc(input wire "+", ".join(free)+", input wire [2:0] wl, output wire bad);\n"+b+
"  assign bad = (ex_mem_read || ex_mem_write) && !exc_mcheck && (exc_async || exc_wdef || (ex_access_stop != (ex_dbg_trap || exc_watch || dbg_pre || exc_dib || exc_ddb)));\nendmodule\n")
