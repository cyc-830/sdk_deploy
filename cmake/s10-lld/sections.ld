OVERWRITE_SECTIONS {
  .text : { *(SORT_BY_NAME(.text.unlikely.*)) *(.text.unlikely) *(.text.startup) *(SORT_BY_NAME(.text.startup.*)) *(.text.hot) *(SORT_BY_NAME(.text.hot.*)) *(.text .stub) *(SORT_BY_NAME(.text.*)) *(.gnu.linkonce.t.*) }
  .rodata : { *(.rodata) *(SORT_BY_NAME(.rodata.*)) *(.gnu.linkonce.r.*) }
  .data.rel.ro : { *(.data.rel.ro) *(SORT_BY_NAME(.data.rel.ro.*)) }
}
SECTIONS {} INSERT AFTER .text;
