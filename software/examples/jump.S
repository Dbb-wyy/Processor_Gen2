/* M06 ROM shim for an already initialized main RAM image.
 * No MMIO, stack, CSR or C runtime dependencies. */
.section .init,"ax",@progbits
.globl _start
_start:
    lui t0, %hi(app_entry)
    jalr zero, %lo(app_entry)(t0)
