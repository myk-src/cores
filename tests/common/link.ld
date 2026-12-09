ENTRY(_start)

MEMORY {
  IMEM (rx)  : ORIGIN = 0x00000000, LENGTH = 16K
  DMEM (rwx) : ORIGIN = 0x00010000, LENGTH = 16K
}

SECTIONS {
  .text : {
    *(.text.init)
    *(.text .text.*)
  } > IMEM

  .data : {
    *(.rodata .rodata.*)
    *(.srodata .srodata.*)
    *(.data .data.*)
    *(.sdata .sdata.*)
  } > DMEM

  .bss (NOLOAD) : {
    *(.bss .bss.*)
    *(.sbss .sbss.*)
    *(COMMON)
  } > DMEM

  _stack_top = ORIGIN(DMEM) + LENGTH(DMEM);
}
