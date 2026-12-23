.section .text,"ax"
.global _start
.global marker
.option norvc
_start:
    addi a0,zero,17
    addi a0,a0,5
marker:
    addi a0,a0,1
    j marker
