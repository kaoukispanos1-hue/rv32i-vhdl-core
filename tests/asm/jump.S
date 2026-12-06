# jump.S - jal / jalr / call / ret / lui / auipc
.equ TOHOST, 0x10000008
    li   sp, 0x1000
    li   gp, 1
    lui  a0, 0x12345
    li   a1, 0x12345000
    bne  a0, a1, fail

    li   gp, 2               # auipc gives the address of itself
here:
    auipc a0, 0
    la   a1, here
    bne  a0, a1, fail

    li   gp, 3               # jal writes pc+4
    jal  t0, after
after_ret:
    j    fail
after:
    la   t1, after_ret
    bne  t0, t1, fail

    li   gp, 4               # call / ret, nested
    li   a0, 5
    call double_plus_one     # 11
    li   a1, 11
    bne  a0, a1, fail

    li   gp, 5               # jalr clears bit 0 of the target
    la   t0, target
    addi t0, t0, 1
    jalr ra, 0(t0)
    li   a1, 99
    bne  a0, a1, fail
    j    pass

target:
    li   a0, 99
    ret

double_plus_one:             # a0 = 2*a0 + 1, uses the stack
    addi sp, sp, -8
    sw   ra, 4(sp)
    sw   s0, 0(sp)
    mv   s0, a0
    call twice
    addi a0, a0, 1
    lw   s0, 0(sp)
    lw   ra, 4(sp)
    addi sp, sp, 8
    ret
twice:
    add  a0, a0, a0
    ret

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
