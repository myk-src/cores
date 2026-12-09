#ifndef TEST_MACROS_H
#define TEST_MACROS_H

#define DMEM_BASE    0x00010000
#define TOHOST_ADDR  0x10000000

/* Initialize stack pointer */
.macro TEST_INIT
  .section .text.init
  .global _start
_start:
  lui  sp, %hi(_stack_top)
  addi sp, sp, %lo(_stack_top)
.endm

/* Signal PASS (writes 1 to TOHOST_ADDR) */
.macro TEST_PASS
  lui  t6, %hi(TOHOST_ADDR)
  addi t5, x0, 1
  sw   t5, %lo(TOHOST_ADDR)(t6)
.L_pass_halt_\@:
  jal  x0, .L_pass_halt_\@
.endm

/* Signal FAIL with a specific non-1 subtest ID (0xDEAD0000 | code) */
.macro TEST_FAIL code
  lui  t6, %hi(TOHOST_ADDR)
  li   t5, (0xDEAD0000 | (\code))
  sw   t5, %lo(TOHOST_ADDR)(t6)
.L_fail_halt_\@:
  jal  x0, .L_fail_halt_\@
.endm

/* Assert reg == immediate; fail with fail_code otherwise (clobbers t4, t5, t6) */
.macro ASSERT_EQ reg, expected, fail_code
  li   t4, \expected
  beq  \reg, t4, .L_assert_ok_\@
  TEST_FAIL \fail_code
.L_assert_ok_\@:
.endm

/* Assert reg1 == reg2; fail with fail_code otherwise (clobbers t5, t6) */
.macro ASSERT_REG_EQ reg1, reg2, fail_code
  beq  \reg1, \reg2, .L_assert_reg_ok_\@
  TEST_FAIL \fail_code
.L_assert_reg_ok_\@:
.endm

#endif /* TEST_MACROS_H */
