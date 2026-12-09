#include "test_macros.h"

/*
 * Benchmark 1: Iterative Fibonacci(25)
 * Computes F(0)..F(25), stores all 26 entries to DMEM, then checks F(25) = 75025
 * and verifies sum(F(0)..F(25)) = F(27) - 1 = 196417.
 */
TEST_INIT
  la   s0, fib_out
  li   a0, 0                   # F(0)
  li   a1, 1                   # F(1)
  sw   a0, 0(s0)
  sw   a1, 4(s0)

  li   t0, 2                   # i = 2
  li   t1, 26                  # limit = 26
  addi s1, s0, 8               # &fib_out[2]
fib_loop:
  add  a2, a0, a1              # F(i) = F(i-2) + F(i-1)
  sw   a2, 0(s1)
  mv   a0, a1
  mv   a1, a2
  addi s1, s1, 4
  addi t0, t0, 1
  blt  t0, t1, fib_loop

  /* Check F(25) == 75025 */
  lw   a3, 100(s0)
  ASSERT_EQ a3, 75025, 1

  /* Sum all 26 entries from memory and verify == 196417 */
  li   s2, 0                   # sum = 0
  li   t0, 0
  mv   s1, s0
sum_loop:
  lw   t2, 0(s1)
  add  s2, s2, t2
  addi s1, s1, 4
  addi t0, t0, 1
  blt  t0, t1, sum_loop

  ASSERT_EQ s2, 196417, 2
  TEST_PASS

.section .data
.align 2
fib_out:
  .space 128
