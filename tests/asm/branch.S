# branch.S - every branch, taken and not taken, signed and unsigned
.equ TOHOST, 0x10000008
    li   a0, -5
    li   a1, 3
    li   gp, 1
    beq  a0, a1, fail
    beq  a0, a0, ok1
    j    fail
ok1:
    li   gp, 2
    bne  a0, a0, fail
    bne  a0, a1, ok2
    j    fail
ok2:
    li   gp, 3
    blt  a1, a0, fail        # 3 < -5 ? no
    blt  a0, a1, ok3         # -5 < 3 signed
    j    fail
ok3:
    li   gp, 4
    bge  a0, a1, fail
    bge  a1, a0, ok4
    j    fail
ok4:
    bge  a1, a1, ok4b        # equal -> taken
    j    fail
ok4b:
    li   gp, 5
    bltu a0, a1, fail        # 0xfffffffb < 3 unsigned? no
    bltu a1, a0, ok5
    j    fail
ok5:
    li   gp, 6
    bgeu a1, a0, fail
    bgeu a0, a1, ok6
    j    fail
ok6:
    li   gp, 7               # backward branch: count down loop
    li   t2, 10
    li   t3, 0
loop:
    addi t3, t3, 2
    addi t2, t2, -1
    bnez t2, loop
    li   t4, 20
    bne  t3, t4, fail

pass:
    li   t0, TOHOST
    li   t1, 1
    sw   t1, 0(t0)
pass_loop:
    j    pass_loop
fail:
    slli gp, gp, 1
    ori  gp, gp, 1
    li   t0, TOHOST
    sw   gp, 0(t0)
fail_loop:
    j    fail_loop
