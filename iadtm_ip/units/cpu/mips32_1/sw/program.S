# Author: Kyle D. Gilsdorf

.data  
# Data segment for variables and constants  
var1: .word 5  
var2: .word 10  
c: .byte 0x11
s: .half 0x2211
i: .word 0x12345678
ui: .word 0xFFFFFFFF
l: .dword 0x123456789ABCDEF0
.text  
.globl main  
main:  
      # Instructions go here  
      li $v0, 10   
      addu $t1, $t2, $t3 # $t1 = $t2 + $t3
      addiu $t1, $t1, 10 # $t1 = $t1 + 10

Loop: lw $t0, 0($s1)     # t0=array element
      addi $t0, $t0, 1   # increment element
      sw $t0, 0($s1)     # store back
      addi $s1, $s1, 4   # next element
      bne $s1, $s2, Loop # repeat until end
      syscall             # exit program
