# sort.S - bubble sort of 16 signed words, then verify order and checksum
.equ TOHOST, 0x10000008
.equ N, 16
    la   s0, data
    li   s1, N
outer:
    li   t0, 0               # swapped flag
    li   t1, 1               # index i
    mv   t2, s0
inner:
    bge  t1, s1, inner_done
    lw   a0, 0(t2)
    lw   a1, 4(t2)
    ble  a0, a1, no_swap
    sw   a1, 0(t2)
    sw   a0, 4(t2)
    li   t0, 1
no_swap:
    addi t1, t1, 1
    addi t2, t2, 4
    j    inner
inner_done:
    bnez t0, outer

    li   gp, 1               # ascending order
    li   t1, 1
    mv   t2, s0
check:
    bge  t1, s1, check_sum
    lw   a0, 0(t2)
    lw   a1, 4(t2)
    bgt  a0, a1, fail
    addi t1, t1, 1
    addi t2, t2, 4
    j    check
check_sum:
    li   gp, 2               # sum unchanged
    li   t1, 0
    li   a2, 0
    mv   t2, s0
sum_loop:
    bge  t1, s1, sum_done
    lw   a0, 0(t2)
    add  a2, a2, a0
    addi t1, t1, 1
    addi t2, t2, 4
    j    sum_loop
sum_done:
    li   a3, 279
    bne  a2, a3, fail
    li   gp, 3               # min and max in place
    lw   a0, 0(s0)
    li   a1, -185
    bne  a0, a1, fail
    lw   a0, 60(s0)
    li   a1, 250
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
data:
    .word 42, -7, 250, 13, 0, 99, -100, 5, 77, 3, -1, 64, 8, -20, 31, -185
