! SPDX-License-Identifier: CC0-1.0
! Local AF waterfall setting on the stock 0x40 settings screen (layout 13).
! The native content begins at y=133 and its touch table (0x0C25A308)
! assigns only two controls at y=209..237. Leave those controls untouched.
! Draw after the stock callback, before the stock screen commit.
.Ldraw_menu_option:
    movmu.l r8,@-r15
    mov     r5,r13
    add     #4,r13                  ! payload view, as used by the drawing helpers
    mov.l   .Lstock_menu,r0
    jsr/n   @r0
    mov     r0,r8
    mov.l   .Lmenu_surface,r0
    mov.l   @r0,r12
    movi20  #640,r0
    add     r12,r0
    mov.l   @r0,r9
    mov.l   .Lmenu_bg,r5
    bsr     .Lcol
    mov     r12,r4
    movi20  #134,r5
    mov     #105,r6
    movi20  #226,r7
    mov     #126,r0
    bsr     .Lfill_rect
    nop
    mov.l   .Lmenu_fg,r5
    bsr     .Lcol
    mov     r12,r4
    mov.b   @(119,r13),r0
    tst     #1,r0
    bf      .Lmenu_on
    mova    .Lmenu_text_wf_off,r0
    bra     .Lmenu_label
    mov     r0,r7
.Lmenu_on:
    tst     #2,r0
    bf      .Lmenu_above
    mova    .Lmenu_text_wf_on,r0
    bra     .Lmenu_label
    mov     r0,r7
.Lmenu_above:
    mova    .Lmenu_text_above,r0
    mov     r0,r7
.Lmenu_label:
    movi20  #140,r5
    mov     #112,r6
    bsr     .Ldraw_text
    nop

! Permission for the TUNE and SWEEP buttons (tft_cw.s).  0 in the image, so OFF at every power-on.
    mov.l   .Lmenu_tx_enable,r10
    mov.b   @r10,r10
    mov.l   .Lmenu_bg,r5
    tst     r10,r10
    bt      .Lmenu_tx_box
    mov.l   .Lmenu_armed,r5
.Lmenu_tx_box:
    bsr     .Lcol
    mov     r12,r4
    movi20  #230,r5
    mov     #105,r6
    movi20  #311,r7
    mov     #126,r0
    bsr     .Lfill_rect
    nop
    mov.l   .Lmenu_fg,r5
    bsr     .Lcol
    mov     r12,r4
    movi20  #243,r5
    mov     #105,r6
    mova    .Lmenu_text_tx,r0
    bsr     .Ldraw_text
    mov     r0,r7
    mova    .Lmenu_text_off,r0
    tst     r10,r10
    bt      .Lmenu_tx_state
    mova    .Lmenu_text_on,r0
.Lmenu_tx_state:
    mov     r0,r7
    movi20  #259,r5
    mov     #115,r6
    bsr     .Ldraw_text
    nop

! AF-FFT gain: label above the value on the left, "-" and "+" buttons (3 dB per step, -7..+7).
! The idea of a user-adjustable spectrum gain comes from SP9TKN/ft991a-spectrum-gain (GPL-3.0);
! this implementation is independent and uses none of its code.
    mov.l   .Lmenu_bg,r5
    bsr     .Lcol
    mov     r12,r4
    mov     #2,r5
    mov     #105,r6
    mov     #62,r7
    mov     #126,r0
    bsr     .Lfill_rect
    nop
    mov.l   .Lmenu_btn,r5
    bsr     .Lcol
    mov     r12,r4
    mov     #66,r5
    mov     #105,r6
    mov     #96,r7
    mov     #126,r0
    bsr     .Lfill_rect
    nop
    mov     #100,r5
    mov     #105,r6
    movi20  #130,r7
    mov     #126,r0
    bsr     .Lfill_rect
    nop
    mov.l   .Lmenu_fg,r5
    bsr     .Lcol
    mov     r12,r4
    mov     #4,r5
    mov     #105,r6
    mova    .Lmenu_text_gain,r0
    bsr     .Ldraw_text
    mov     r0,r7
    mov     #77,r5
    mov     #112,r6
    mova    .Lmenu_text_minus,r0
    bsr     .Ldraw_text
    mov     r0,r7
    mov     #111,r5
    mov     #112,r6
    mova    .Lmenu_text_plus,r0
    bsr     .Ldraw_text
    mov     r0,r7
    mov.b   @(AF_GAIN,r13),r1       ! signed steps
    mov     #0x2b,r2                ! '+'
    cmp/pz  r1
    bt      .Lgain_sign_done
    neg     r1,r1
    mov     #0x2d,r2                ! '-'
.Lgain_sign_done:
    mov     r1,r0
    shll    r0
    add     r1,r0                   ! dB = 3 x steps (0..21)
    mov     #0,r4
    mov     #10,r1
.Lgain_tens:
    cmp/ge  r1,r0
    bf      .Lgain_digits
    sub     r1,r0
    bra     .Lgain_tens
    add     #1,r4
.Lgain_digits:
    add     #-8,r15
    mov.b   r2,@(0,r15)
    add     #0x30,r4
    mov.b   r4,@(1,r15)
    add     #0x30,r0
    mov.b   r0,@(2,r15)
    mov     #0x64,r1                ! 'd'
    mov.b   r1,@(3,r15)
    mov     #0x42,r1                ! 'B'
    mov.b   r1,@(4,r15)
    mov     #0,r1
    mov.b   r1,@(5,r15)
    mov     #12,r5
    mov     #115,r6
    bsr     .Ldraw_text
    mov     r15,r7
    add     #8,r15
    mov     r9,r5
    bsr     .Lcol_restore
    mov     r12,r4
    mov     r8,r0
    movmu.l @r15+,r8
    rts/n

! No drawing or MAIN event in the touch ISR. Return 1 when the local button
! consumed this tap, so the caller uses the existing debounce cooldown.
! R4/R5 = x/y, R2 = state; preserve R1 and R2 for the touch wrapper.
.Lmenu_touch:
    mov.l   .Lmenu_screen,r0
    mov.b   @r0,r0
    cmp/eq  #0x40,r0
    bf      .Lmenu_miss
    mov     #105,r0
    cmp/hs  r0,r5
    bf      .Lmenu_miss
    mov     #126,r0
    cmp/hi  r0,r5
    bt      .Lmenu_miss
    movi20  #230,r0
    cmp/hs  r0,r4
    bf      .Lmenu_wf_zone
    movi20  #311,r0
    cmp/hi  r0,r4
    bt      .Lmenu_miss
    mov.l   .Lmenu_tx_enable,r3
    mov.b   @r3,r0
    xor     #1,r0
    mov.b   r0,@r3
    mov     #1,r0
    rts/n
.Lmenu_wf_zone:
    movi20  #134,r0
    cmp/hs  r0,r4
    bf      .Lmenu_gain_zone
    movi20  #226,r0
    cmp/hi  r0,r4
    bt      .Lmenu_miss
    mov.b   @(123,r2),r0           ! cycle OFF (0) -> below (1) -> above (3) -> OFF
    tst     #1,r0
    bt      .Lmenu_set_below
    tst     #2,r0
    bt      .Lmenu_set_above
    bra     .Lmenu_store
    mov     #0,r0
.Lmenu_set_below:
    bra     .Lmenu_store
    mov     #1,r0
.Lmenu_set_above:
    mov     #3,r0
.Lmenu_store:
    mov.b   r0,@(123,r2)
    mov     #1,r0
    mov.b   r0,@(127,r2)
    rts/n
.Lmenu_gain_zone:                       ! "+" at x 100..130, "-" at x 66..96
    mov     #100,r0
    cmp/hs  r0,r4
    bf      .Lmenu_gain_minus
    movi20  #130,r0
    cmp/hi  r0,r4
    bt      .Lmenu_miss
    bra     .Lmenu_gain_step
    mov     #1,r3
.Lmenu_gain_minus:
    mov     #66,r0
    cmp/hs  r0,r4
    bf      .Lmenu_miss
    mov     #96,r0
    cmp/hi  r0,r4
    bt      .Lmenu_miss
    mov     #-1,r3
.Lmenu_gain_step:
    mov.b   @(AF_GAIN + 4,r2),r0    ! state view: payload offset + 4
    add     r3,r0                   ! R1 and R2 stay intact for the touch wrapper
    cmp/eq  #8,r0
    bf      .Lmenu_gain_hi
    mov     #7,r0
.Lmenu_gain_hi:
    cmp/eq  #-8,r0
    bf      .Lmenu_gain_lo
    mov     #-7,r0
.Lmenu_gain_lo:
    mov.b   r0,@(AF_GAIN + 4,r2)
    mov     #1,r0
    rts/n
.Lmenu_miss:
    mov     #0,r0
    rts/n

    .balign 4
.Lstock_menu: .long 0x0c00b300
.Lmenu_screen: .long 0x0c37d30c
.Lmenu_surface: .long 0x0c31cea0
.Lmenu_bg: .long 0x00163048
.Lmenu_fg: .long 0x00e0e8f0
.Lmenu_btn: .long 0x00305878
.Lmenu_armed: .long 0x00a02818
.Lmenu_tx_enable: .long 0x0c2681c1
.Lmenu_text_gain: .asciz "AF GAIN"
    .balign 4
.Lmenu_text_minus: .asciz "-"
    .balign 4
.Lmenu_text_plus: .asciz "+"
    .balign 4
.Lmenu_text_wf_off: .asciz "AF WF: OFF"
    .balign 4
.Lmenu_text_wf_on: .asciz "AF WF: BTM"
    .balign 4
.Lmenu_text_above: .asciz "AF WF: TOP"
    .balign 4
.Lmenu_text_tx: .asciz "TX TUNE"
    .balign 4
.Lmenu_text_off: .asciz "OFF"
    .balign 4
.Lmenu_text_on: .asciz "ON"
    .balign 4
