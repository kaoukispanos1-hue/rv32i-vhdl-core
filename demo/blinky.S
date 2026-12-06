# blinky.S - DE10-Lite demo: a light runs back and forth on LEDR,
# HEX shows how many bounces so far, SW[9:0] sets the speed (higher = slower).
.equ LEDS,   0x10000000
.equ HEX,    0x10000004
.equ SWITCH, 0x10000010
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
    slli t0, t0, 12          # delay = (sw+1) * 4096 iterations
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
