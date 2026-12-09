#include "test_macros.h"

TEST_INIT
  /* ADDI positive and negative 12-bit sign extension */
  addi a0, x0, 2047
  ASSERT_EQ a0, 2047, 1

  addi a1, x0, -2048
  ASSERT_EQ a1, -2048, 2

  addi a2, a0, -2047
  ASSERT_EQ a2, 0, 3

  /* SLTI (signed) */
  li   a0, -10
  slti a1, a0, -5
  ASSERT_EQ a1, 1, 4

  slti a1, a0, -10
  ASSERT_EQ a1, 0, 5

  slti a1, a0, -20
  ASSERT_EQ a1, 0, 6

  /* SLTIU (unsigned compare against sign-extended imm) */
  li    a0, 5
  sltiu a1, a0, 10
  ASSERT_EQ a1, 1, 7

  li    a0, 0x7FFFFFFF
  sltiu a1, a0, -1             # imm = 0xFFFFFFFF -> 0x7FFFFFFF < 0xFFFFFFFF is true
  ASSERT_EQ a1, 1, 8

  li    a0, -1
  sltiu a1, a0, -1
  ASSERT_EQ a1, 0, 9

  /* XORI */
  li   a0, 0x12345678
  xori a1, a0, -1              # bitwise NOT
  ASSERT_EQ a1, 0xEDCBA987, 10

  xori a1, a0, 0x555
  ASSERT_EQ a1, 0x1234532D, 11

  /* ORI */
  li   a0, 0x12345000
  ori  a1, a0, 0x7AB
  ASSERT_EQ a1, 0x123457AB, 12

  ori  a1, a0, -1
  ASSERT_EQ a1, 0xFFFFFFFF, 13

  /* ANDI */
  li   a0, 0xABCDEF12
  andi a1, a0, 0x0FF
  ASSERT_EQ a1, 0x00000012, 14

  andi a1, a0, -16             # 0xFFFFFFF0
  ASSERT_EQ a1, 0xABCDEF10, 15

  /* SLLI */
  li   a0, 0x00000001
  slli a1, a0, 0
  ASSERT_EQ a1, 1, 16

  slli a1, a0, 31
  ASSERT_EQ a1, 0x80000000, 17

  /* SRLI */
  li   a0, 0x80000001
  srli a1, a0, 1
  ASSERT_EQ a1, 0x40000000, 18

  srli a1, a0, 31
  ASSERT_EQ a1, 1, 19

  /* SRAI */
  li   a0, 0x80000000
  srai a1, a0, 1
  ASSERT_EQ a1, 0xC0000000, 20

  srai a1, a0, 31
  ASSERT_EQ a1, 0xFFFFFFFF, 21

  li   a0, 0x40000000
  srai a1, a0, 2
  ASSERT_EQ a1, 0x10000000, 22

  /* x0 destination ignored */
  addi x0, x0, 123
  ASSERT_EQ x0, 0, 23

  TEST_PASS
