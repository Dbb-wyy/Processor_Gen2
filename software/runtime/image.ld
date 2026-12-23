ENTRY(_start)
INCLUDE regions.ld
PHDRS { code PT_LOAD FLAGS(5); data PT_LOAD FLAGS(6); }
SECTIONS {
 .text : {
   KEEP(*(.init)) *(.text*) *(.rodata*) *(.srodata*)
   . = ALIGN(4);
 } > CODE :code
 .data : {
   _data_start = .;
   __global_pointer$ = . + 0x800;
   *(.data*) *(.sdata*)
   _data_end = .;
 } > DATA AT> CODE :data
 _data_load = LOADADDR(.data);
 .bss (NOLOAD) : AT(LOADADDR(.data) + (ADDR(.bss) - ADDR(.data))) {
   _bss_start = .;
   *(.bss*) *(.sbss*) *(COMMON)
   _bss_end = .;
 } > DATA :data
 _stack_top = ORIGIN(DATA) + LENGTH(DATA);
 ASSERT(ALIGN(_bss_end,16) + stack_bytes <= _stack_top, "stack collision")
 ASSERT(_start == ORIGIN(CODE), "wrong entry")
 ASSERT((_stack_top & 15) == 0, "bad stack alignment")
}
