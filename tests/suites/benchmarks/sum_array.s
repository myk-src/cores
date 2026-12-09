#include "test_macros.h"

/*
 * Benchmark 2: 64-Element Array Initialization & Reduction
 * Stresses loop branches, load-use stalls, and sequential memory accesses.
 * arr[i] = i + 1 for i = 0..63 -> sum = 64 * 65 / 2 = 2080
 * weighted sum: sum(arr[i] * 3) = 6240 (computed via shifts/adds for RV32I)
 */
TEST_INIT
  la   s0, arr_buf
  li   t0, 0                   # i = 0
  li   t1, 64                  # N = 64
  mv   s1, s0
init_loop:
  addi t2, t0, 1               # val = i + 1
  sw   t2, 0(s1)
  addi s1, s1, 4
  addi t0, t0, 1
  blt  t0, t1, init_loop

  /* Sum & weighted sum pass (intentional load-use pressure) */
  li   a0, 0                   # sum
  li   a1, 0                   # weighted sum (3 * val)
  li   t0, 0
  mv   s1, s0
reduce_loop:
  lw   t2, 0(s1)
  add  a0, a0, t2              # immediate load-use
  slli t3, t2, 1               # 2 * val
  add  t3, t3, t2              # 3 * val
  add  a1, a1, t3
  addi s1, s1, 4
  addi t0, t0, 1
  blt  t0, t1, reduce_loop

  ASSERT_EQ a0, 2080, 1
  ASSERT_EQ a1, 6240, 2
  TEST_PASS

.section .data
.align 2
arr_buf:
  .space 256
