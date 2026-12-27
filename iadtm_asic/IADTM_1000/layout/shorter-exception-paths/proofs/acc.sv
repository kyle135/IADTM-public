module acc(input wire EJ, R3000A, cp0_debug_dm, cp0_debug_sst, cp0_exl_or_erl, cp0_interrupt_pending, cp0_watch_deferred, cp1_ready, ej_brk, ej_db_brk, ej_dcr_inte, ej_dcr_nmie, ej_ib_brk, ex_dbg_trap, ex_div, ex_fp_en, ex_ifault, ex_in_delay_slot, ex_m16_cont, ex_mem_read, ex_mem_write, ex_valid, ex_wait, exc_cpu, exc_mcheck, hit_d, hit_pc, r3k_cop2_wait, r_dint_pend, r_dss_pend, r_nmi_pend, r_srst_pend, input wire [2:0] wl, output wire bad);
  wire ex_async_ok = ex_valid && !ex_mem_read && !ex_mem_write
                         && !ex_div && !ex_fp_en && cp1_ready && !ex_wait;
  wire exc_srst = !R3000A && r_srst_pend && ex_async_ok;
  wire exc_dss = EJ && cp0_debug_sst && !cp0_debug_dm && r_dss_pend && ex_valid
                       && !ex_in_delay_slot && !ex_m16_cont && !exc_srst;
  wire exc_dint = EJ && (r_dint_pend || ej_brk) && !cp0_debug_dm && ex_async_ok && !exc_srst && !exc_dss;
  wire dbg_pre = exc_dss || exc_dint;
  wire exc_int = cp0_interrupt_pending && ex_async_ok && !r3k_cop2_wait && !dbg_pre && ej_dcr_inte;
  wire exc_nmi = !R3000A && r_nmi_pend && !r_srst_pend && ex_async_ok && !dbg_pre && !cp0_debug_dm
                      && ej_dcr_nmie;
  wire ex_watch_i_m = !R3000A && ex_valid && !cp0_debug_dm && !dbg_pre && wl[2]
                       && hit_pc;
  wire ex_watch_d_m = !R3000A && ex_valid && !cp0_debug_dm && !dbg_pre
                       && ((ex_mem_read && wl[1]) || (ex_mem_write && wl[0]))
                       && hit_d;
  wire exc_async = exc_int || exc_nmi || exc_srst;
  wire exc_wdef = !R3000A && cp0_watch_deferred && ex_async_ok && !exc_async && !dbg_pre;
  wire exc_dib = EJ && ej_ib_brk && !exc_async && !exc_wdef && !dbg_pre;
  wire ex_watch_i = ex_watch_i_m && !exc_async && !exc_wdef && !exc_dib;
  wire exc_ddb = EJ && ej_db_brk && !exc_async && !exc_wdef && !dbg_pre && !exc_dib
                         && !(ex_watch_i && !cp0_exl_or_erl) && !ex_ifault && !exc_cpu;
  wire ex_watch_d = ex_watch_d_m && !ex_watch_i && !exc_async && !exc_wdef && !exc_dib && !exc_ddb
                       && !exc_cpu && !exc_mcheck;
  wire exc_watch = ((ex_watch_i || ex_watch_d) && !cp0_exl_or_erl) || exc_wdef;
  wire ex_access_stop = ex_dbg_trap || dbg_pre || (EJ && ej_ib_brk)
                            || (EJ && ej_db_brk && !ex_ifault && !exc_cpu)
                            || ((ex_watch_i_m || (ex_watch_d_m && !exc_cpu)) && !cp0_exl_or_erl);
  assign bad = (ex_mem_read || ex_mem_write) && !exc_mcheck && (exc_async || exc_wdef || (ex_access_stop != (ex_dbg_trap || exc_watch || dbg_pre || exc_dib || exc_ddb)));
endmodule
