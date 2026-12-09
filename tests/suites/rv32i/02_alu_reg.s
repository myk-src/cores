#include "test_macros.h"

TEST_INIT
  /* ADD: positive, negative, overflow wrap */
  li   a0, 12345
  li   a1, 67890
  add  a2, a0, a1
  ASSERT_EQ a2, 80235, 1

  li   a0, 0x7FFFFFFF
  li   a1, 1
  add  a2, a0, a1
  ASSERT_EQ a2, 0x80000000, 2

  li   a0, -1
  li   a1, 1
  add  a2, a0, a1
  ASSERT_EQ a2, 0, 3

  /* SUB */
  li   a0, 100
  li   a1, 250
  sub  a2, a0, a1
  ASSERT_EQ a2, -150, 4

  li   a0, 0x80000000
  li   a1, 1
  sub  a2, a0, a1
  ASSERT_EQ a2, 0x7FFFFFFF, 5

  /* SLL (shift amount masked to lower 5 bits) */
  li   a0, 1
  li   a1, 31
  sll  a2, a0, a1
  ASSERT_EQ a2, 0x80000000, 6

  li   a0, 0x12345678
  li   a1, 32                  # lower 5 bits = 0 -> no shift
  sll  a2, a0, a1
  ASSERT_EQ a2, 0x12345678, 7

  li   a0, 0x0000000F
  li   a1, 36                  # lower 5 bits = 4
  sll  a2, a0, a1
  ASSERT_EQ a2, 0x000000F0, 8

  /* SLT (signed) */
  li   a0, -1
  li   a1, 1
  slt  a2, a0, a1
  ASSERT_EQ a2, 1, 9

  slt  a2, a1, a0
  ASSERT_EQ a2, 0, 10

  li   a0, 0x80000000
  li   a1, 0x7FFFFFFF
  slt  a2, a0, a1
  ASSERT_EQ a2, 1, 11

  slt  a2, a0, a0
  ASSERT_EQ a2, 0, 12

  /* SLTU (unsigned) */
  li   a0, -1                  # 0xFFFFFFFF
  li   a1, 1
  sltu a2, a0, a1
  ASSERT_EQ a2, 0, 13

  sltu a2, a1, a0
  ASSERT_EQ a2, 1, 14

  sltu a2, x0, a1
  ASSERT_EQ a2, 1, 15

  /* XOR */
  li   a0, 0xAA55FF00
  li   a1, 0x0F0F0F0F
  xor  a2, a0, a1
  ASSERT_EQ a2, 0xA55AF00F, 16

  xor  a2, a0, a0
  ASSERT_EQ a2, 0, 17

  /* SRL (logical right shift) */
  li   a0, 0x80000000
  li   a1, 31
  srl  a2, a0, a1
  ASSERT_EQ a2, 1, 18

  li   a0, 0xF0000000
  li   a1, 36                  # lower 5 bits = 4
  srl  a2, a0, a1
  ASSERT_EQ a2, 0x0F000000, 19

  /* SRA (arithmetic right shift) */
  li   a0, 0x80000000
  li   a1, 31
  sra  a2, a0, a1
  ASSERT_EQ a2, 0xFFFFFFFF, 20

  li   a0, 0x80000000
  li   a1, 4
  sra  a2, a0, a1
  ASSERT_EQ a2, 0xF8000000, 21

  li   a0, 0x40000000
  li   a1, 4
  sra  a2, a0, a1
  ASSERT_EQ a2, 0x04000000, 22

  /* OR */
  li   a0, 0x12340000
  li   a1, 0x00005678
  or   a2, a0, a1
  ASSERT_EQ a2, 0x12345678, 23

  /* AND */
  li   a0, 0x12345678
  li   a1, 0x0F0F0F0F
  and  a2, a0, a1
  ASSERT_EQ a2, 0x02040608, 24

  /* x0 hardwired zero protection */
  li   a0, 0xDEADBEEF
  add  x0, a0, a0
  ASSERT_EQ x0, 0, 25

  TEST_PASS
