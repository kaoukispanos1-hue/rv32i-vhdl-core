# alu.S - register/immediate ALU instructions, including edge cases
.equ TOHOST, 0x10000008
start:
    li   gp, 1
    li   a0, 7
    li   a1, -3
    add  a2, a0, a1          # 4
    li   a3, 4
    bne  a2, a3, fail

    li   gp, 2
    sub  a2, a1, a0          # -10
    li   a3, -10
    bne  a2, a3, fail

    li   gp, 3               # 32-bit wrap-around
    li   a0, 0x7fffffff
    addi a2, a0, 1
    li   a3, 0x80000000
    bne  a2, a3, fail

    li   gp, 4
    li   a0, 0xf0f0f0f0
    li   a1, 0x0ff00ff0
    and  a2, a0, a1
    li   a3, 0x00f000f0
    bne  a2, a3, fail
    or   a2, a0, a1
    li   a3, 0xfff0fff0
    bne  a2, a3, fail
    xor  a2, a0, a1
    li   a3, 0xff00ff00
    bne  a2, a3, fail

    li   gp, 5               # immediates are sign-extended
    andi a2, a0, -1
    bne  a2, a0, fail
    ori  a2, x0, 0x7ff
    li   a3, 2047
    bne  a2, a3, fail
    xori a2, a0, -1          # not
    li   a3, 0x0f0f0f0f
    bne  a2, a3, fail

    li   gp, 6               # slt vs sltu
    li   a0, -1
    li   a1, 1
    slt  a2, a0, a1          # -1 < 1  -> 1
    li   a3, 1
    bne  a2, a3, fail
    sltu a2, a0, a1          # 0xffffffff < 1 -> 0
    bnez a2, fail
    slti a2, a0, 0
    bne  a2, a3, fail
    sltiu a2, x0, -1         # 0 < 0xffffffff -> 1
    bne  a2, a3, fail

    li   gp, 7               # shifts
    li   a0, 0x80000001
    slli a2, a0, 4
    li   a3, 0x00000010
    bne  a2, a3, fail
    srli a2, a0, 4
    li   a3, 0x08000000
    bne  a2, a3, fail
    srai a2, a0, 4
    li   a3, 0xf8000000
    bne  a2, a3, fail
    li   a1, 33              # register shifts use only the low 5 bits
    sll  a2, a0, a1
    li   a3, 0x00000002
    bne  a2, a3, fail
    srl  a2, a0, a1
    li   a3, 0x40000000
    bne  a2, a3, fail
    sra  a2, a0, a1
    li   a3, 0xc0000000
    bne  a2, a3, fail

    li   gp, 8               # x0 is hard-wired to zero
    addi x0, x0, 5
    bnez x0, fail
    add  a2, x0, x0
    bnez a2, fail

pass:
    li   t0, TOHOST
    li   t1, 1
    sw   t1, 0(t0)
    j    pass_loop
pass_loop:
    j    pass_loop
fail:
    slli gp, gp, 1
    ori  gp, gp, 1
    li   t0, TOHOST
    sw   gp, 0(t0)
fail_loop:
    j    fail_loop
