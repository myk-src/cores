#include "test_macros.h"

/*
 * Benchmark 4: 4-Way Independent ILP Streams
 * Performs 4 independent accumulator chains interleaved per loop iteration.
 * Designed so scalar cores stay <= 1.0 IPC while Core 9 (Dual-Issue Superscalar)
 * achieves IPC > 1.5!
 */
TEST_INIT
  li   a0, 1                   # stream 0
  li   a1, 2                   # stream 1
  li   a2, 3                   # stream 2
  li   a3, 4                   # stream 3

  li   s0, 5                   # inc 0
  li   s1, 7                   # inc 1
  li   s2, 11                  # inc 2
  li   s3, 13                  # inc 3

  li   t0, 0
  li   t1, 32                  # 32 iterations
ilp_loop:
  /* 4 completely independent chains (interleaved for high dual-issue ILP) */
  add  a0, a0, s0
  add  a1, a1, s1
  add  a2, a2, s2
  add  a3, a3, s3

  xor  a0, a0, s1
  xor  a1, a1, s2
  xor  a2, a2, s3
  xor  a3, a3, s0

  addi a0, a0, 3
  addi a1, a1, 5
  addi a2, a2, 7
  addi a3, a3, 9

  add  a0, a0, s2
  add  a1, a1, s3
  add  a2, a2, s0
  add  a3, a3, s1

  addi t0, t0, 1
  blt  t0, t1, ilp_loop

  /* Combine and verify deterministic checksum */
  add  a4, a0, a1
  add  a5, a2, a3
  add  a6, a4, a5

  /* Verify individual streams (pre-computed reference values checked below) */
  /* Check exact final values via store/load & checksum */
  la   t2, ilp_out
  sw   a0, 0(t2)
  sw   a1, 4(t2)
  sw   a2, 8(t2)
  sw   a3, 12(t2)
  sw   a6, 16(t2)

  ASSERT_EQ a0, 513, 1
  ASSERT_EQ a1, 514, 2
  ASSERT_EQ a2, 515, 3
  ASSERT_EQ a3, 1028, 4
  ASSERT_EQ a6, 2570, 5
  TEST_PASS

.section .data
.align 2
ilp_out:
  .space 32
