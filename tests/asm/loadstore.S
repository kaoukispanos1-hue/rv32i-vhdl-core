# loadstore.S - byte/half/word stores and sign/zero-extending loads
.equ TOHOST, 0x10000008
    la   s0, buf
    li   gp, 1
    li   a0, 0x8badf00d
    sw   a0, 0(s0)
    lw   a1, 0(s0)
    bne  a0, a1, fail

    li   gp, 2               # little-endian byte order
    lbu  a1, 0(s0)
    li   a2, 0x0d
    bne  a1, a2, fail
    lbu  a1, 3(s0)
    li   a2, 0x8b
    bne  a1, a2, fail
    lb   a1, 3(s0)           # sign-extended
    li   a2, 0xffffff8b
    bne  a1, a2, fail

    li   gp, 3
    lhu  a1, 2(s0)
    li   a2, 0x8bad
    bne  a1, a2, fail
    lh   a1, 2(s0)
    li   a2, 0xffff8bad
    bne  a1, a2, fail
    lh   a1, 0(s0)           # 0xf00d -> negative
    li   a2, 0xfffff00d
    bne  a1, a2, fail

    li   gp, 4               # byte stores only touch one byte
    li   a0, 0x11
    sb   a0, 1(s0)
    lw   a1, 0(s0)
    li   a2, 0x8bad110d
    bne  a1, a2, fail
    li   a0, 0x2233
    sh   a0, 2(s0)
    lw   a1, 0(s0)
    li   a2, 0x2233110d
    bne  a1, a2, fail

    li   gp, 5               # negative offsets
    addi s1, s0, 8
    li   a0, 1234
    sw   a0, -4(s1)
    lw   a1, 4(s0)
    bne  a0, a1, fail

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
.align 2
buf:
    .word 0, 0, 0, 0
