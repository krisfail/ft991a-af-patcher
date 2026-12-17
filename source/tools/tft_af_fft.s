! SPDX-License-Identifier: CC0-1.0
! R4 = 256 signed PCM8 samples, R5 = 96 output heights, R6 = 1024-byte aligned workspace,
! R7 = gain in 3 dB steps (signed, -7..+7).
! Hann window, in-place Q15 radix-2 FFT with one bit of scaling per stage.
    .text
    .balign 4
    .global tft_af_fft
tft_af_fft:
.Ltft_af_fft:
    movmu.l r8,@-r15
    mov.l   r5,@-r15
    mov.l   r7,@-r15
    mov     r6,r14
    mova    .Laf_window,r0
    mov     r0,r9
    mov     #0,r7
    mov     #1,r8
    shll8   r8
    mov     r8,r10
    shlr    r10
    mov     #-15,r11
.Laf_load:
    mov.b   @r4+,r0
    shll8   r0
    mov.w   @r9+,r1
    muls.w  r0,r1
    sts     macl,r0
    shad    r11,r0
    mov     r7,r2
    shll2   r2
    add     r14,r2
    mov.w   r0,@r2
    mov     #0,r0
    mov.w   r0,@(2,r2)
    dt      r8
    bt      .Laf_setup
    mov     r10,r1
.Laf_reverse:
    tst     r1,r7
    bt      .Laf_reverse_done
    xor     r1,r7
    bra     .Laf_reverse
    shlr    r1
.Laf_reverse_done:
    bra     .Laf_load
    or      r1,r7

.Laf_setup:
    mova    .Laf_twiddles,r0
    mov     r0,r13
    mov     #8,r12
    mov     #4,r11
    mov     #2,r10
    shll8   r10
.Laf_stage:
    mov     r14,r8
.Laf_group:
    mov     r8,r7
    mov     r8,r6
    add     r11,r6
    mov     r6,r9
    mov     r13,r5
.Laf_butterfly:
    mov.w   @r6,r4
    mov.w   @(2,r6),r0
    mov     r0,r3
    mov.w   @r5,r0
    muls.w  r4,r0
    sts     macl,r2
    muls.w  r3,r0
    sts     macl,r1
    mov.w   @(2,r5),r0
    muls.w  r3,r0
    sts     macl,r3
    sub     r3,r2
    muls.w  r4,r0
    sts     macl,r4
    add     r4,r1
    mov     #-15,r0
    shad    r0,r2
    shad    r0,r1

    mov.w   @r7,r4
    mov     r4,r0
    sub     r2,r0
    shar    r0
    mov.w   r0,@r6
    add     r2,r4
    shar    r4
    mov.w   r4,@r7
    mov.w   @(2,r7),r0
    mov     r0,r4
    sub     r1,r0
    shar    r0
    mov.w   r0,@(2,r6)
    add     r1,r4
    mov     r4,r0
    shar    r0
    mov.w   r0,@(2,r7)

    add     #4,r7
    add     #4,r6
    cmp/eq  r7,r9
    bf/s    .Laf_butterfly
    add     r10,r5
    add     r12,r8
    mov     #4,r0
    shll8   r0
    add     r14,r0
    cmp/eq  r0,r8
    bf      .Laf_group
    mov     #4,r0
    shll8   r0
    cmp/eq  r0,r12
    bt      .Laf_magnitudes
    shll    r12
    shll    r11
    bra     .Laf_stage
    shlr    r10

.Laf_magnitudes:
    mov.l   @r15+,r3
    add     #-7,r3                  ! power >> (7 - gain): one bit per 3 dB
    mov.l   @r15+,r5
    mov     r14,r6
    mov     #96,r7
.Laf_bin:
    mov.w   @r6+,r1
    mov.w   @r6+,r2
    muls.w  r1,r1
    sts     macl,r1
    muls.w  r2,r2
    sts     macl,r2
    add     r1,r2
    mov     r3,r1
    shld    r1,r2          ! Compress dynamic range (~65 dB across 56 px).
    tst     r2,r2
    bt      .Laf_zero
    mov     #0,r0
.Laf_height:
    mov     #3,r1
    cmp/gt  r1,r2          ! While r2 >= 4, shift right and add 5 half-pixels (2.5 px / 3 dB).
    bf      .Laf_interp
    shlr    r2
    bra     .Laf_height
    add     #5,r0
.Laf_interp:
    add     r2,r0          ! Smooth 1-pixel interpolation using the top mantissa bit.
    shlr    r0
    add     #-1,r0
    cmp/pz  r0
    bt      .Laf_cap
.Laf_zero:
    mov     #0,r0
.Laf_cap:
    mov     #56,r1
    cmp/gt  r1,r0
    bf      .Laf_write
    mov     r1,r0
.Laf_write:
    mov.b   r0,@r5
    dt      r7
    bf/s    .Laf_bin
    add     #1,r5
    movmu.l @r15+,r8
    rts/n

    .balign 4
    .include "tft_af_fft_tables.s"
