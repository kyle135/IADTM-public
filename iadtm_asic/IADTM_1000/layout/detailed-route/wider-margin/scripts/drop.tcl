read_db e3/eco.odb; set b [ord::get_db_block]; set n [$b findNet net105967]; [[$b findInst place105967] findITerm X] disconnect; odb::dbNet_destroy $n; write_db e3/eco1.odb; puts DROPOK
