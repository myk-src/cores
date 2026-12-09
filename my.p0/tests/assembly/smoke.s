.global _start
_start:
    li x1, 10        # ADDI x1, x0, 10
    li x2, 20        # ADDI x2, x0, 20
    add x3, x1, x2   # Should be 30
    sw x3, 0(x0)     # Store to data memory address 0
    lw x4, 0(x0)     # Load back into x4
    beq x3, x4, pass # Branch test
    j fail
pass:
    li x30, 1        # Success indicator
    j pass
fail:
    li x30, -1
    j fail