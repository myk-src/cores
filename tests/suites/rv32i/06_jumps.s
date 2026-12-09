#include "test_macros.h"

TEST_INIT
  /* JAL forward + verify link address PC+4 */
  li   s0, 0
jal_site:
  jal  ra, target_fwd
jal_ret_expected:
  ASSERT_EQ s0, 0x1234, 1

  /* Verify ra equaled jal_ret_expected */
  la   t0, jal_ret_expected
  ASSERT_REG_EQ s1, t0, 2

  /* JAL with rd = x0 (must not corrupt x0) */
  jal  x0, skip_dead
  TEST_FAIL 3
skip_dead:
  ASSERT_EQ x0, 0, 4

  /* JALR LSB clearing: jump to odd address (target | 1) must land cleanly on target */
  la   t1, odd_target
  ori  t1, t1, 1
  jalr ra, 0(t1)
odd_ret_expected:
  ASSERT_EQ s2, 0x5678, 5

  /* JALR with negative offset and self-register overwrite: jalr t2, -4(t2) */
  la   t2, self_jalr_target
  addi t2, t2, 4
  jalr t2, -4(t2)
self_jalr_ret:
  ASSERT_EQ s3, 0x9ABC, 6
  la   t3, self_jalr_ret
  ASSERT_REG_EQ s4, t3, 7

  TEST_PASS

target_fwd:
  mv   s1, ra
  li   s0, 0x1234
  jalr x0, 0(ra)

odd_target:
  li   s2, 0x5678
  jalr x0, 0(ra)

self_jalr_target:
  mv   s4, t2
  li   s3, 0x9ABC
  jalr x0, 0(t2)
