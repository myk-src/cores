#include "test_macros.h"

/*
 * Pipeline & Superscalar Hazard Torture Test
 * Exercises:
 *   - EX->EX (1-away), MEM->EX (2-away), WB->ID (3-away) RAW dependencies
 *   - Load-use hazards into ALU, Store data, Store address, and Branch
 *   - WAW / WAR chains
 *   - x0 false-forwarding trap (writing x0 then immediately reading x0)
 *   - Control hazard squash check (instructions after taken branch/jump must NOT execute)
 */
TEST_INIT
  la   s0, haz_mem

  /* 1. Back-to-back EX->EX RAW chain */
  addi a0, x0, 1
  add  a0, a0, a0              # 2
  add  a0, a0, a0              # 4
  add  a0, a0, a0              # 8
  addi a0, a0, 7               # 15
  ASSERT_EQ a0, 15, 1

  /* 2. Distance-1, Distance-2, Distance-3 RAW mix */
  li   a1, 10
  li   a2, 20
  add  a3, a1, a2              # a3 = 30 (uses dist-1 a2, dist-2 a1)
  addi a4, a1, 5               # a4 = 15 (uses dist-3 a1)
  add  a5, a3, a4              # a5 = 45 (uses dist-1 a4, dist-2 a3)
  ASSERT_EQ a5, 45, 2

  /* 3. Load-use -> ALU */
  li   t0, 0x12340000
  sw   t0, 0(s0)
  lw   t1, 0(s0)
  addi t2, t1, 0x567           # immediate load-use dependency!
  ASSERT_EQ t2, 0x12340567, 3

  /* 4. Load-use -> Store data & Store address */
  li   t0, 77
  sw   t0, 4(s0)
  lw   t1, 4(s0)
  sw   t1, 8(s0)               # store immediately uses loaded value
  lw   t2, 8(s0)
  ASSERT_EQ t2, 77, 4

  /* Load pointer then immediately dereference it */
  addi t0, s0, 8
  sw   t0, 12(s0)
  lw   t1, 12(s0)
  lw   t2, 0(t1)               # load-use into load base address!
  ASSERT_EQ t2, 77, 5

  /* 5. Load-use -> Conditional Branch */
  li   t0, 99
  sw   t0, 16(s0)
  li   t2, 99
  lw   t1, 16(s0)
  beq  t1, t2, lu_br_ok        # branch immediately depends on lw!
  TEST_FAIL 6
lu_br_ok:

  /* 6. x0 false-forwarding trap (critical for hardware forwarding units!) */
  addi x0, x0, 0x7FF           # attempts to write non-zero to x0
  addi a0, x0, 5               # must read 0, NOT 0x7FF!
  ASSERT_EQ a0, 5, 7

  li   t0, 0xDEADBEEF
  sw   t0, 20(s0)
  lw   x0, 20(s0)              # load into x0
  add  a1, x0, a0              # must read 0 + 5 = 5, NOT 0xDEADBEEF + 5!
  ASSERT_EQ a1, 5, 8

  /* 7. Control hazard flush/squash verification */
  li   s1, 0
  beq  x0, x0, skip_poison
  addi s1, s1, 1               # MUST be squashed in pipelined cores
  addi s1, s1, 2               # MUST be squashed
  sw   s1, 24(s0)              # MUST NOT write memory
skip_poison:
  ASSERT_EQ s1, 0, 9
  lw   t3, 24(s0)
  ASSERT_EQ t3, 0, 10

  /* 8. JAL control hazard squash */
  li   s2, 0
  jal  ra, skip_jal_poison
  addi s2, s2, 1               # MUST be squashed
  addi s2, s2, 2               # MUST be squashed
skip_jal_poison:
  ASSERT_EQ s2, 0, 11

  TEST_PASS

.section .data
.align 2
haz_mem:
  .word 0, 0, 0, 0, 0, 0, 0, 0
