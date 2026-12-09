#include "test_macros.h"

TEST_INIT
  li   x1, 10
  li   x2, 20
  add  x3, x1, x2              # x3 = 30
  ASSERT_EQ x3, 30, 1

  lui  x5, %hi(DMEM_BASE)
  sw   x3, 0(x5)               # Store 30 to DMEM[0]
  lw   x4, 0(x5)               # Load back into x4
  ASSERT_REG_EQ x3, x4, 2

  beq  x3, x4, pass_branch
  TEST_FAIL 3

pass_branch:
  TEST_PASS
