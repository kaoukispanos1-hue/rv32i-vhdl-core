# blinky.S - DE10-Lite demo: a light runs back and forth on LEDR,
# HEX shows how many bounces so far, SW[9:0] sets the speed (higher = slower).
.equ LEDS,   0x10000000
.equ HEX,    0x10000004
.equ SWITCH, 0x10000010
# The delay loop below is 2 instructions x 3 clocks = 6 clocks per iteration.
# DELAY_SHIFT = 18: (SW+1) * 2^18 iterations * 6 clocks / 50 MHz = 31 ms per LED
# step with SW = 0. (tools/run_tests.py assembles a copy with a shift of 12 so the
# simulation stays short.)
.equ DELAY_SHIFT, 18
    li   s0, LEDS
    li   s1, HEX
    li   s2, SWITCH
    li   s3, 1               # current LED pattern
    li   s4, 0               # direction: 0 = left, 1 = right
    li   s5, 0               # bounce counter
loop:
    sw   s3, 0(s0)
    sw   s5, 0(s1)
    lw   t0, 0(s2)           # switches
    addi t0, t0, 1
    slli t0, t0, DELAY_SHIFT # delay = (sw+1) << DELAY_SHIFT iterations
delay:
    addi t0, t0, -1
    bnez t0, delay
    bnez s4, go_right
go_left:
    slli s3, s3, 1
    li   t1, 0x200           # reached LEDR9?
    bne  s3, t1, loop
    li   s4, 1
    addi s5, s5, 1
    j    loop
go_right:
    srli s3, s3, 1
    li   t1, 1
    bne  s3, t1, loop
    li   s4, 0
    addi s5, s5, 1
    j    loop
