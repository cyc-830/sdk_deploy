_edata = ADDR(.data) + SIZEOF(.data);
__bss_start = ADDR(.bss);
__bss_start__ = ADDR(.bss);
_end = ADDR(.bss) + SIZEOF(.bss);
_bss_end__ = ADDR(.bss) + SIZEOF(.bss);
__bss_end__ = ADDR(.bss) + SIZEOF(.bss);
__end__ = ADDR(.bss) + SIZEOF(.bss);
OVERWRITE_SECTIONS { .bss : { *(.dynbss) *(.bss .bss.* .gnu.linkonce.b.*) *(COMMON) . = ALIGN(8); } }
SECTIONS {} INSERT AFTER .bss;
