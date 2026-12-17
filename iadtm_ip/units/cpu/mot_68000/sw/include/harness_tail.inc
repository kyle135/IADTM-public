; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; mot_68000 test harness, part 2 of 2: every test body fell through without failing.
;---------------------------------------------------------------------------------------
harness_pass:
        trap    #0
.hang:  bra.s   .hang
