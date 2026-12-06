# fib.S - recursive Fibonacci (stress test for the stack and jalr)
.equ TOHOST, 0x10000008
    li   sp, 0x1000
    li   gp, 1
    li   a0, 15
    call fib                 # fib(15) = 610
    li   a1, 610
    bne  a0, a1, fail
    j    pass

fib:                         # a0 = fib(a0), naive recursion
    li   t0, 2
    blt  a0, t0, fib_base
    addi sp, sp, -12
    sw   ra, 8(sp)
    sw   s0, 4(sp)
    sw   s1, 0(sp)
    mv   s0, a0
    addi a0, s0, -1
    call fib
    mv   s1, a0
    addi a0, s0, -2
    call fib
    add  a0, a0, s1
    lw   s1, 0(sp)
    lw   s0, 4(sp)
    lw   ra, 8(sp)
    addi sp, sp, 12
fib_base:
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
