! SPDX-License-Identifier: CC0-1.0
! Additions to the stock RF scope, included by tft_af_scope.s.

! ==================== RF WATERFALL SHADING ====================
! Replaces abs(index - 28) in the stock waterfall column writer (0x0C016026), which picks one of 29
! palette colors for the reading at the caller's @(4,r15).  Blends the two nearest colors instead.
! R12 = selected palette (0 = strongest).  Returns the blended color's index relative to R12.
.Lshade:
    mov.b   @(4,r15),r0
    extu.b  r0,r1
    movi20  #29 * 32,r0
    mulr    r0,r1
    movi20  #255,r0
    divu    r0,r1
    add     #-32,r1                 ! 32 steps per color; equals the stock color at each lower bin edge
    cmp/pz  r1
    bt      .Lshade_low
    mov     #0,r1
.Lshade_low:
    movi20  #28 * 32,r2
    cmp/gt  r2,r1
    bf      .Lshade_high
    mov     r2,r1
.Lshade_high:
    sub     r1,r2                   ! 0 = strongest .. 896 = weakest
    mov     r2,r0
    and     #31,r0                  ! weight of the next weaker color
    mov     r0,r4
    shlr2   r2
    shlr2   r2
    shlr    r2
    shll    r2
    add     r12,r2
    mov.w   @r2,r1
    tst     r4,r4
    bt      .Lshade_exact           ! also keeps the read inside the 29 colors
    mov.w   @(2,r2),r0
    mov.l   .Lshade_mask,r3
    extu.w  r1,r1
    extu.w  r0,r0
    swap.w  r1,r5
    or      r5,r1
    and     r3,r1
    swap.w  r0,r5
    or      r5,r0
    and     r3,r0
    sub     r1,r0
    mulr    r0,r4
    shlr2   r4
    shlr2   r4
    shlr    r4
    add     r4,r1
    and     r3,r1
    swap.w  r1,r5
    or      r5,r1
.Lshade_exact:
    mov.l   .Lshade_color,r3
    mov.w   r1,@r3
    mov     r3,r0
    sub     r12,r0
    shar    r0
    rts/n

    .balign 4
.Lshade_mask:   .long 0x07e0f81f
.Lshade_color:  .long 0x0c268008    ! unused bytes of the SWR header

! ==================== 5/10/20 kHz SPAN LABELS ====================
! The stock image set has edge labels for 50 kHz and up only.  R4=state, R5=0x21 record.
.Lspan_labels:
    movmu.l r8,@-r15
    add     #-4,r15
    mov     r4,r13
    add     #4,r13
    mov.w   @(2,r5),r0              ! big-endian span at +1..+2
    extu.w  r0,r0
    shlr8   r0
    mov     r0,r2
    mov.b   @(1,r5),r0
    tst     r0,r0
    bf      .Lspan_done
    mova    .Lspan_table,r0
    mov     r0,r8
    mov     #3,r1
.Lspan_find:
    mov.b   @r8,r0
    cmp/eq  r0,r2
    bt      .Lspan_draw
    dt      r1
    bf/s    .Lspan_find
    add     #14,r8
    bra     .Lspan_done
    nop
.Lspan_draw:
    mov.l   .Lspan_surface,r0
    mov.l   @r0,r12
    movi20  #640,r0
    add     r12,r0
    mov.l   @r0,r0
    mov.l   r0,@r15
    mov     #0,r1
    mov.b   r1,@(AF_DY,r13)
    mov     #0,r5
    bsr     .Lcol
    mov     r12,r4
    mov     #11,r5
    movi20  #186,r6
    mov     #52,r7
    movi20  #196,r0
    bsr     .Lfill_rect
    nop
    movi20  #267,r5
    movi20  #186,r6
    movi20  #308,r7
    movi20  #196,r0
    bsr     .Lfill_rect
    nop
    mov.l   .Lspan_color,r5
    bsr     .Lcol
    mov     r12,r4
    mov     #12,r5
    movi20  #183,r6
    mov     r8,r7
    bsr     .Ldraw_text
    add     #2,r7
    movi20  #268,r5
    movi20  #183,r6
    mov     r8,r7
    bsr     .Ldraw_text
    add     #8,r7
    mov.l   @r15,r5
    bsr     .Lcol_restore
    mov     r12,r4
.Lspan_done:
    add     #4,r15
    movmu.l @r15+,r8
    rts/n

    .balign 4
.Lspan_surface: .long 0x0c31cea0
.Lspan_color:   .long 0x00e8f0f8
.Lspan_table:                       ! span (kHz), pad, left and right labels
    .byte   5,0
    .ascii  "-2.5k\0+2.5k\0"
    .byte   10,0
    .ascii  " -5k\0\0 +5k\0\0"
    .byte   20,0
    .ascii  "-10k\0\0 +10k\0"
    .balign 4
