#include "test_macros.h"

/*
 * Benchmark 3: In-Place Bubble Sort (16 signed integers)
 * Stresses nested loops, data-dependent conditional branches (great for Core 6 BTB/predictor!),
 * and memory swaps.
 */
TEST_INIT
  la   s0, sort_data
  li   s1, 16                  # N = 16

  li   t0, 0                   # outer i = 0
outer_loop:
  sub  t1, s1, t0
  addi t1, t1, -1              # limit = N - 1 - i
  ble  t1, x0, sort_done

  li   t2, 0                   # inner j = 0
  mv   s2, s0                  # ptr = &arr[0]
inner_loop:
  lw   a0, 0(s2)               # arr[j]
  lw   a1, 4(s2)               # arr[j+1]
  ble  a0, a1, no_swap         # signed comparison
  sw   a1, 0(s2)
  sw   a0, 4(s2)
no_swap:
  addi s2, s2, 4
  addi t2, t2, 1
  blt  t2, t1, inner_loop

  addi t0, t0, 1
  blt  t0, s1, outer_loop

sort_done:
  /* Verify array is strictly sorted and check min, max, and sum */
  mv   s2, s0
  lw   a0, 0(s2)               # min should be -42
  ASSERT_EQ a0, -42, 1

  lw   a1, 60(s2)              # max should be 99
  ASSERT_EQ a1, 99, 2

  li   t0, 0
  li   t1, 15
  li   a3, 0                   # sum of first 15 elements
check_loop:
  lw   a0, 0(s2)
  lw   a1, 4(s2)
  add  a3, a3, a0
  bge  a1, a0, order_ok
  TEST_FAIL 3
order_ok:
  addi s2, s2, 4
  addi t0, t0, 1
  blt  t0, t1, check_loop

  lw   a0, 0(s2)               # add last element
  add  a3, a3, a0
  /* Expected sum: -42 + -15 + -3 + 0 + 1 + 4 + 7 + 8 + 12 + 19 + 23 + 31 + 42 + 55 + 77 + 99 = 318 */
  ASSERT_EQ a3, 318, 4
  TEST_PASS

.section .data
.align 2
sort_data:
  .word 42, -15, 7, 99, 0, -42, 23, 8, 55, -3, 19, 1, 77, 12, 31, 4
