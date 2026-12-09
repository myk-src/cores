#include "test_macros.h"

TEST_INIT
  /* BEQ: taken and not-taken */
  li   a0, 42
  li   a1, 42
  li   a2, 43
  beq  a0, a2, fail_beq1
  beq  a0, a1, ok_beq
fail_beq1:
  TEST_FAIL 1
ok_beq:

  /* BNE: taken and not-taken */
  bne  a0, a1, fail_bne1
  bne  a0, a2, ok_bne
fail_bne1:
  TEST_FAIL 2
ok_bne:

  /* BLT (signed): -1 < 1, 0x80000000 < 0x7FFFFFFF, equal is not-taken */
  li   a0, -1
  li   a1, 1
  blt  a1, a0, fail_blt1
  blt  a0, a0, fail_blt1
  blt  a0, a1, ok_blt1
fail_blt1:
  TEST_FAIL 3
ok_blt1:
  li   a0, 0x80000000
  li   a1, 0x7FFFFFFF
  blt  a1, a0, fail_blt2
  blt  a0, a1, ok_blt2
fail_blt2:
  TEST_FAIL 4
ok_blt2:

  /* BGE (signed): equal taken, 1 >= -1 taken, -1 >= 1 not taken */
  li   a0, -1
  li   a1, 1
  bge  a0, a1, fail_bge1
  bge  a0, a0, ok_bge1
fail_bge1:
  TEST_FAIL 5
ok_bge1:
  bge  a1, a0, ok_bge2
  TEST_FAIL 6
ok_bge2:

  /* BLTU (unsigned): 1 < 0xFFFFFFFF (-1), equal not taken */
  li   a0, -1                  # 0xFFFFFFFF
  li   a1, 1
  bltu a0, a1, fail_bltu1
  bltu a1, a1, fail_bltu1
  bltu a1, a0, ok_bltu
fail_bltu1:
  TEST_FAIL 7
ok_bltu:

  /* BGEU (unsigned): 0xFFFFFFFF >= 1 taken, equal taken, 1 >= 0xFFFFFFFF not taken */
  bgeu a1, a0, fail_bgeu1
  bgeu a0, a0, ok_bgeu1
fail_bgeu1:
  TEST_FAIL 8
ok_bgeu1:
  bgeu a0, a1, ok_bgeu2
  TEST_FAIL 9
ok_bgeu2:

  /* Backward branch loop test (negative B-type immediate) */
  li   s0, 0
  li   s1, 10
loop_back:
  addi s0, s0, 1
  blt  s0, s1, loop_back
  ASSERT_EQ s0, 10, 10

  TEST_PASS
