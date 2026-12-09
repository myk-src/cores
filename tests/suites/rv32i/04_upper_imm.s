#include "test_macros.h"

TEST_INIT
  /* LUI */
  lui  a0, 0x12345
  ASSERT_EQ a0, 0x12345000, 1

  lui  a1, 0xFFFFF
  ASSERT_EQ a1, 0xFFFFF000, 2

  lui  a2, 0x00000
  ASSERT_EQ a2, 0x00000000, 3

  /* LUI + ADDI full 32-bit synthesis */
  lui  a3, 0xABCDE
  addi a3, a3, 0x123
  ASSERT_EQ a3, 0xABCDE123, 4

  /* AUIPC: three consecutive AUIPC instructions separated by 4 bytes each */
auipc_p1:
  auipc s0, 0
auipc_p2:
  auipc s1, 0
auipc_p3:
  auipc s3, 0x00005

  sub  s2, s1, s0
  ASSERT_EQ s2, 4, 5

  sub  s4, s3, s1
  ASSERT_EQ s4, 0x00005004, 6

  /* Verify AUIPC-based symbol address load from .data */
  la   a4, magic_word
  lw   a5, 0(a4)
  ASSERT_EQ a5, 0xCAFEBABE, 7

  TEST_PASS

.section .data
.align 2
magic_word:
  .word 0xCAFEBABE
