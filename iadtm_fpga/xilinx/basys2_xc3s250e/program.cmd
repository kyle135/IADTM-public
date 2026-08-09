setMode -bs
setCable -port auto
addDevice -p 1 -file build/basys2.bit
program -p 1
quit