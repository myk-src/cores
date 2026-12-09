#include "test_macros.h"

TEST_INIT
  la   s0, scratch_buf

  /* SW / LW basic word round-trip */
  li   a0, 0x89ABCDEF
  sw   a0, 0(s0)
  lw   a1, 0(s0)
  ASSERT_EQ a1, 0x89ABCDEF, 1

  /* LB / LBU across all 4 byte lanes (little-endian: 0xEF, 0xCD, 0xAB, 0x89) */
  lb   a2, 0(s0)
  ASSERT_EQ a2, 0xFFFFFFEF, 2
  lbu  a2, 0(s0)
  ASSERT_EQ a2, 0x000000EF, 3

  lb   a2, 1(s0)
  ASSERT_EQ a2, 0xFFFFFFCD, 4
  lbu  a2, 1(s0)
  ASSERT_EQ a2, 0x000000CD, 5

  lb   a2, 2(s0)
  ASSERT_EQ a2, 0xFFFFFFAB, 6
  lbu  a2, 2(s0)
  ASSERT_EQ a2, 0x000000AB, 7

  lb   a2, 3(s0)
  ASSERT_EQ a2, 0xFFFFFF89, 8
  lbu  a2, 3(s0)
  ASSERT_EQ a2, 0x00000089, 9

  /* Positive bytes (MSB=0) sign-extension check */
  li   a0, 0x7F6E5D4C
  sw   a0, 4(s0)
  lb   a2, 4(s0)
  ASSERT_EQ a2, 0x0000004C, 10
  lb   a2, 7(s0)
  ASSERT_EQ a2, 0x0000007F, 11

  /* LH / LHU across lower and upper halfwords */
  lh   a2, 0(s0)               # 0xCDEF -> sign-extended
  ASSERT_EQ a2, 0xFFFFCDEF, 12
  lhu  a2, 0(s0)
  ASSERT_EQ a2, 0x0000CDEF, 13

  lh   a2, 2(s0)               # 0x89AB -> sign-extended
  ASSERT_EQ a2, 0xFFFF89AB, 14
  lhu  a2, 2(s0)
  ASSERT_EQ a2, 0x000089AB, 15

  lh   a2, 4(s0)               # 0x5D4C -> positive
  ASSERT_EQ a2, 0x00005D4C, 16
  lh   a2, 6(s0)               # 0x7F6E -> positive
  ASSERT_EQ a2, 0x00007F6E, 17

  /* SB modifies only the targeted byte lane without clobbering neighbors */
  li   a0, 0x11223344
  sw   a0, 8(s0)
  li   a1, 0xAA
  sb   a1, 8(s0)               # byte 0 -> 0x112233AA
  lw   a2, 8(s0)
  ASSERT_EQ a2, 0x112233AA, 18

  li   a1, 0xBB
  sb   a1, 9(s0)               # byte 1 -> 0x1122BBAA
  lw   a2, 8(s0)
  ASSERT_EQ a2, 0x1122BBAA, 19

  li   a1, 0xCC
  sb   a1, 10(s0)              # byte 2 -> 0x11CCBBAA
  lw   a2, 8(s0)
  ASSERT_EQ a2, 0x11CCBBAA, 20

  li   a1, 0xDD
  sb   a1, 11(s0)              # byte 3 -> 0xDDCCBBAA
  lw   a2, 8(s0)
  ASSERT_EQ a2, 0xDDCCBBAA, 21

  /* SH modifies only the targeted halfword */
  li   a0, 0x01020304
  sw   a0, 12(s0)
  li   a1, 0xCAFE
  sh   a1, 12(s0)              # lower half -> 0x0102CAFE
  lw   a2, 12(s0)
  ASSERT_EQ a2, 0x0102CAFE, 22

  li   a1, 0xBEEF
  sh   a1, 14(s0)              # upper half -> 0xBEEFCAFE
  lw   a2, 12(s0)
  ASSERT_EQ a2, 0xBEEFCAFE, 23

  /* Negative offset load/store */
  addi s1, s0, 16
  li   a0, 0x55AA55AA
  sw   a0, -4(s1)              # writes to offset 12(s0)
  lw   a2, 12(s0)
  ASSERT_EQ a2, 0x55AA55AA, 24

  /* Initialized .data section verification */
  la   s2, init_table
  lw   a2, 0(s2)
  ASSERT_EQ a2, 0x11111111, 25
  lw   a2, 4(s2)
  ASSERT_EQ a2, 0x22222222, 26

  TEST_PASS

.section .data
.align 2
init_table:
  .word 0x11111111
  .word 0x22222222
scratch_buf:
  .word 0, 0, 0, 0, 0, 0
