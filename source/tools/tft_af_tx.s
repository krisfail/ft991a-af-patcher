! SPDX-License-Identifier: CC0-1.0
! TX dual meter and SWR plot, included by tft_af_scope.s.
!
! state (payload + offset - 4): +1154 TX countdown (redraws), +1155 raw forward power,
! +1156 TX frequency in Hz (u32).  Written by tft_af_receive from the telemetry-only frame.
    .equ TX_LEFT, 1150
    .equ TX_FWD, 1151
    .equ TX_FREQ, 1152
! SWR points, 0x0C268000..0x0C2681BF: 16-byte header, then up to 54 records of 8 bytes sorted by
! frequency (u32 Hz, u8 SWR reading 0..255).
!   header +0 count, +1 settled redraws, +2 highest forward power of this transmission, +4 frequency
    .equ SWR_MAX, 54
    .equ SWR_SETTLE, 8              ! redraws (about 40 ms each) to skip after TX starts
    .equ SWR_MIN_FWD, 16            ! below 10 counts MAIN reports 1.0:1 regardless of the antenna

! ==================== TX DUAL METER ====================
! Replaces the meter call at the end of the normal-screen scope callback.  R4=common body, R5=state.
! While transmitting, the S scale above the bar becomes the SWR scale (or the PO scale when the
! selected meter is SWR), and the bar is split: upper half for that reading, lower half stock.
.Ldual_meter:
    movmu.l r8,@-r15
    add     #-32,r15                ! @(0..27): 14 pixels, @(28): saved color
    mov     r4,r8
    mov     r5,r13
    add     #4,r13
    bsr     .Lswr_track
    nop
    mov.l   .Ltx_surface,r0
    mov.l   @r0,r12
    movi20  #640,r0
    add     r12,r0
    mov.l   @r0,r0
    mov.l   r0,@(28,r15)
    mov.b   @(TX_LEFT,r13),r9
    tst     r9,r9
    bt      .Ldual_stock
    add     #-1,r9
    mov.b   r9,@(TX_LEFT,r13)
    mov.b   @(2,r8),r0              ! selected meter in the high nibble: 2 = SWR
    and     #0xf0,r0
    cmp/eq  #0x20,r0
    bt      .Ldual_po
    movi20  #140,r10                ! SWR scale image
    mova    .Lswr_segments,r0
    bra     .Ldual_scale
    mov     #101,r1
.Ldual_po:
    movi20  #139,r10                ! PO scale image
    mova    .Lpo_segments,r0
    mov     #100,r1
.Ldual_scale:
    mov     r0,r11
    add     r13,r1
    mov.b   @r1,r14
    extu.b  r14,r14                 ! reading
! The stock image has its lower scale in rows 23..36.  Show those rows at y=90..103 ...
    mov     #90,r6
    bsr     .Lclip_rows
    mov     #104,r0
    mov     r10,r0
    mov     #67,r7
    movi20  #314,r1
    bsr     .Lblit_scale
    nop
! ... then turn the scale over (numbers on top, ticks and axis next to the bar), leaving the name.
    mov.l   .Ldual_fb,r1            ! (42,90): the 0 of the PO scale starts left of the axis
    movi20  #640,r7
    movi20  #275,r6
.Lflip_column:
    mov     r1,r3
    mov     r15,r4
    mov     #14,r2
.Lflip_read:
    mov.w   @r3,r0
    mov.w   r0,@r4
    add     r7,r3
    dt      r2
    bf/s    .Lflip_read
    add     #2,r4
    mov     r1,r3
    mov     r15,r4
    add     #12,r4                  ! rows 6..13: numbers
    mov     #8,r2
.Lflip_numbers:
    mov.w   @r4+,r0
    mov.w   r0,@r3
    dt      r2
    bf/s    .Lflip_numbers
    add     r7,r3
    mov     r15,r4
    add     #12,r4                  ! rows 5..0: ticks, axis last
    mov     #6,r2
.Lflip_ticks:
    add     #-2,r4
    mov.w   @r4,r0
    mov.w   r0,@r3
    dt      r2
    bf/s    .Lflip_ticks
    add     r7,r3
    dt      r6
    bf/s    .Lflip_column
    add     #2,r1
    bsr     .Lclip_full
    nop
.Ldual_stock:
    mov.l   .Lstock_meter,r0
    jsr/n   @r0
    mov     r8,r4
    tst     r9,r9
    bt      .Ldual_done             ! last TX redraw (or RX): plain stock meter
! Upper half of the bar: rows 105..107, one blank row, stock rows 109..111.
    mov     #0,r1
    mov.b   r1,@(AF_DY,r13)
    bsr     .Lhalf_bar
    mov     #105,r9
! Sweep: the stock bar shows the instant of this redraw, often between two points.  Draw the last point instead.
    mov.l   .Ldual_sweep,r1
    mov.b   @r1,r0
    cmp/eq  #2,r0
    bf      .Ldual_restore
    mov.b   @(2,r8),r0
    and     #0xf0,r0
    cmp/eq  #0x20,r0
    bt      .Ldual_held_swr
    tst     r0,r0
    bf      .Ldual_restore          ! ALC, CMP, ID, VD: leave the stock bar
    mov     #100,r1
    mova    .Lpo_segments,r0
    bra     .Ldual_held
    nop
.Ldual_held_swr:
    mov     #101,r1
    mova    .Lswr_segments,r0
.Ldual_held:
    mov     r0,r11
    add     r13,r1
    mov.b   @r1,r14
    extu.b  r14,r14
    bsr     .Lhalf_bar
    mov     #109,r9
.Ldual_restore:
    mov.l   @(28,r15),r5
    bsr     .Lcol_restore
    mov     r12,r4
.Ldual_done:
    add     #32,r15
    movmu.l @r15+,r8
    rts/n

! Three rows of the segment bar from row R9: reading R14 on the scale at R11, and a blank row.  R12=surface.
.Lhalf_bar:
    sts.l   pr,@-r15
    bsr     .Lclip_full
    nop
    mov     #0,r5
    bsr     .Lcol
    mov     r12,r4
    mov     #46,r5
    mov     r9,r6
    movi20  #316,r7
    mov     r9,r0
    bsr     .Lfill_rect
    add     #3,r0
    mov     r9,r6
    mov     r9,r0
    bsr     .Lclip_rows
    add     #3,r0
    mov     r14,r0
    bsr     .Linterpolate
    mov     r11,r4
    mov     r0,r1
    shll    r1
    add     r0,r1
    add     #46,r1                  ! 3 px per segment, as the stock bar
    movi20  #135,r0                 ! white segments
    mov     r9,r7
    bsr     .Lblit_scale
    add     #-16,r7                 ! rows 16.. of the segment image; both halves look the same
    bsr     .Lclip_full
    nop
    lds.l   @r15+,pr
    rts/n

! Clip to full-width rows R6..R0-1.  R12=surface.
.Lclip_full:
    mov     #0,r6
    movi20  #240,r0
.Lclip_rows:
    sts.l   pr,@-r15
    add     #-12,r15
    mov.l   r0,@r15
    mov     r15,r4
    add     #4,r4
    mov     #0,r5
    movi20  #320,r7
    mov.l   .Ltx_rect,r0
    jsr/n   @r0
    mov     r15,r5
    add     #4,r5
    mov.l   .Lset_clip,r0
    mov     r12,r4
    jsr/n   @r0
    add     #12,r15
    lds.l   @r15+,pr
    rts/n

! Draw meter image R0 (314x38) at (3,R7), R1 pixels wide.  R12=surface.
.Lblit_scale:
    sts.l   pr,@-r15
    add     #-12,r15
    mov.l   r1,@r15
    mov     #38,r1
    mov.l   r1,@(4,r15)
    mov     #0,r1
    mov.l   r1,@(8,r15)
    mov.l   r7,@-r15
    mov     r0,r4
    mov.l   .Lget_image,r1
    jsr/n   @r1
    mov.l   @r15+,r7
    mov     r0,r5
    mov     r12,r4
    mov     #3,r6
    mov.l   .Ldraw_image,r1
    jsr/n   @r1
    add     #12,r15
    lds.l   @r15+,pr
    rts/n

! R0 = piecewise-linear value at R0 (0..255) from the byte pairs (x, y) at R4; x starts at 0,
! ends at 255 and rises, y never falls.  Changes R1-R6.
.Linterpolate:
    mov.b   @r4+,r1
    mov.b   @r4+,r2
    extu.b  r1,r1
    extu.b  r2,r2
.Linterp_next:
    mov.b   @r4+,r3
    mov.b   @r4+,r5
    extu.b  r3,r3
    extu.b  r5,r5
    cmp/hi  r3,r0
    bf      .Linterp_found
    mov     r3,r1
    bra     .Linterp_next
    mov     r5,r2
.Linterp_found:
    sub     r1,r0
    sub     r2,r5
    mulr    r0,r5
    sub     r1,r3
    mov     r3,r0
    shlr    r3
    add     r3,r5                   ! round to nearest
    divu    r0,r5
    mov     r5,r0
    add     r2,r0
    rts/n

    .balign 4
.Ltx_surface:   .long 0x0c31cea0
.Lstock_meter:  .long 0x0c014ebe
.Lget_image:    .long 0x0c037354
.Ldraw_image:   .long 0x0c025a00
.Lset_clip:     .long 0x0c0287bc
.Ltx_rect:      .long 0x0c03740c
.Ldual_sweep:   .long 0x0c2681c2       ! copy of the MAIN sweep mode (tft_cw.s)
.Ldual_fb:      .long 0x3c080000 + (90 * 320 + 42) * 2
! Reading -> lit segments (1..75), aligned with the ticks of the stock scale images.
.Lswr_segments: .byte 0,1, 65,16, 95,24, 130,37, 254,49, 255,60   ! 1.0 1.5 2.0 3.0 5.0, over
.Lpo_segments:  .byte 0,1, 35,14, 59,19, 85,27, 150,43, 208,58, 255,70 ! 0 5 10 20 50 100 W
    .balign 4

! ==================== SWR PLOT (display mode 3) ====================
! Runs on every normal-screen redraw.  R13=payload.  Outside mode 3 the points are dropped, so the
! plot always starts empty.  Records one point per transmission at the highest forward power.
.Lswr_track:
    mov.l   .Lswr_points,r3
    mov     r13,r0
    add     #-2,r0
    mov.b   @r0,r0                  ! state[2]: display mode
    cmp/eq  #3,r0
    bt      .Lswr_mode
    mov     #0,r0
    mov.l   r0,@r3
    rts/n
.Lswr_mode:
    sts.l   pr,@-r15
    mov.l   .Lcw_sweep,r0
    jsr/n   @r0
    lds.l   @r15+,pr
    tst     r0,r0
    bf      .Lswr_track_done        ! MAIN is sweeping: its points replace ours
    mov.b   @(TX_LEFT,r13),r0
    tst     r0,r0
    bt      .Lswr_restart
    mov.l   @(TX_FREQ,r13),r5
    mov.l   @(4,r3),r0
    cmp/eq  r0,r5
    bf      .Lswr_restart_freq
    mov.b   @(1,r3),r0
    cmp/eq  #SWR_SETTLE,r0
    bt      .Lswr_settled
    add     #1,r0
    mov.b   r0,@(1,r3)
    rts/n
.Lswr_restart_freq:
    mov.l   r5,@(4,r3)
.Lswr_restart:
    mov     #0,r0
    mov.b   r0,@(1,r3)
    mov.b   r0,@(2,r3)
    rts/n
.Lswr_settled:
    mov.b   @(TX_FWD,r13),r0
    extu.b  r0,r0
    mov     #SWR_MIN_FWD,r1
    cmp/hs  r1,r0
    bf      .Lswr_track_done
    mov.b   @(2,r3),r1
    extu.b  r1,r1
    cmp/hs  r1,r0
    bf      .Lswr_track_done
    mov.b   r0,@(2,r3)
    mov     #101,r0
    mov.b   @(r0,r13),r6            ! SWR reading
    mov.b   @r3,r7                  ! count
    tst     r7,r7
    bt      .Lswr_append_first
! Another band: start again.
    mov     r3,r4
    add     #16,r4                  ! lowest
    mov     r7,r0
    add     #-1,r0
    shll2   r0
    shll    r0
    add     r4,r0                   ! highest
    mov.l   .Lswr_band,r1
    mov.l   @r0,r2
    sub     r5,r2                   ! highest - new
    cmp/gt  r1,r2
    bt      .Lswr_append_first
    mov.l   @r4,r2
    sub     r5,r2
    neg     r2,r2                   ! new - lowest
    cmp/gt  r1,r2
    bt      .Lswr_append_first
! Find the slot: replace a point within 500 Hz, otherwise insert in order.
    movi20  #500,r1
.Lswr_find:
    mov.l   @r4,r2
    sub     r5,r2                   ! point - new
    cmp/gt  r1,r2
    bt      .Lswr_insert
    neg     r2,r2
    cmp/gt  r1,r2
    bf      .Lswr_store
    dt      r7
    bf/s    .Lswr_find
    add     #8,r4
.Lswr_insert:                       ! R7 = points after the slot
    mov.b   @r3,r0
    cmp/eq  #SWR_MAX,r0
    bf      .Lswr_room
    tst     r7,r7                   ! full: overwrite the nearest higher (or the last) point
    bf      .Lswr_store
    bra     .Lswr_store
    add     #-8,r4
.Lswr_room:
    add     #1,r0
    mov.b   r0,@r3
    mov     r7,r0
    shll2   r0
    shll    r0
    add     r4,r0                   ! one past the last point
.Lswr_shift:
    cmp/eq  r4,r0
    bt      .Lswr_store
    add     #-8,r0
    mov.l   @r0,r1
    mov.l   r1,@(8,r0)
    mov.l   @(4,r0),r1
    bra     .Lswr_shift
    mov.l   r1,@(12,r0)
.Lswr_append_first:
    mov     #1,r0
    mov.b   r0,@r3
    mov     r3,r4
    add     #16,r4
.Lswr_store:
    mov.l   r5,@r4
    mov.b   r6,@(4,r4)
.Lswr_track_done:
    rts/n

! Called from the common entry (panel already cleared).  R12=surface, R13=payload.
! Plot x=34..246, y=142..184; buttons to the right, frequencies below.
.Ldo_swr:
    mov     r13,r0
    add     #-2,r0
    mov.b   @r0,r0                  ! display mode
    cmp/eq  #4,r0
    bf      .Lswr_plot
    mov.l   .Lcw_screen,r0
    jsr/n   @r0
    bra     .Lrestore_color
    nop
.Lswr_plot:
    mov.l   .Lcw_buttons,r0
    jsr/n   @r0
    add     #-16,r15                ! @(0..11): number text, @(12): lowest point
! SWR grid: 1.0, 1.5, 3.0, 5.0, evenly spaced
    mova    .Lswr_grid,r0
    mov     r0,r10
    mov     #4,r11
.Lswr_grid_loop:
    mov.l   .Lswr_gray,r5
    bsr     .Lcol
    mov     r12,r4
    mov     #34,r5
    mov.w   @r10,r6
    movi20  #246,r7
    mov     r6,r0
    bsr     .Lfill_rect
    nop
    mov.l   .Lswr_white,r5
    bsr     .Lcol
    mov     r12,r4
    mov.w   @r10+,r6
    add     #-7,r6                  ! capitals start 3 px below the text origin
    mov     #8,r5
    mov     r10,r7
    bsr     .Ldraw_text
    add     #4,r10
    dt      r11
    bf      .Lswr_grid_loop
    mov.l   .Lswr_points,r10
    mov.b   @r10,r11
    tst     r11,r11
    bf      .Lswr_have_points
    mov     #64,r5
    movi20  #184,r6
    mova    .Lstr_swr_empty,r0
    bsr     .Ldraw_text
    mov     r0,r7
    bra     .Lswr_end
    nop
.Lswr_have_points:
    add     #16,r10
! Axis: lowest..highest frequency, at least 20 kHz.  R8=left edge, R9=span
    mov.l   @r10,r8
    mov     r11,r0
    add     #-1,r0
    shll2   r0
    shll    r0
    add     r10,r0
    mov.l   @r0,r9
    sub     r8,r9
    movi20  #20000,r1
    cmp/ge  r1,r9
    bt      .Lswr_span_ok
    mov     r1,r0
    sub     r9,r0
    shlr    r0
    sub     r0,r8
    mov     r1,r9
.Lswr_span_ok:
    mov     r8,r0
    mov     #3,r1
    mov     #34,r5
    movi20  #184,r6
    bsr     .Ldraw_number
    mov     #0,r7
    mov     r8,r0
    add     r9,r0
    mov     #3,r1
    movi20  #196,r5
    movi20  #184,r6
    bsr     .Ldraw_number
    mov     #0,r7
    mov.l   r10,@(12,r15)
! Points: R14 = previous x (0: none), previous y in @(0)
    mov     #0,r14
.Lswr_point_loop:
    mov.b   @(4,r10),r0
    extu.b  r0,r0
    mov.l   @(12,r15),r1            ! keep the lowest SWR (first one wins)
    mov.b   @(4,r1),r1
    extu.b  r1,r1
    cmp/hs  r1,r0
    bt      .Lswr_not_lower
    mov.l   r10,@(12,r15)
.Lswr_not_lower:
    mova    .Lswr_heights,r0
    mov     r0,r4
    mov.b   @(4,r10),r0
    bsr     .Linterpolate
    extu.b  r0,r0
    movi20  #184,r7
    sub     r0,r7
    mov.l   r7,@(8,r15)             ! y
    mov.l   @r10,r1
    sub     r8,r1
    movi20  #212,r0
    mulr    r0,r1
    mov     r9,r0
    divu    r0,r1
    add     #34,r1
    mov.l   r1,@(4,r15)             ! x
    tst     r14,r14
    bt      .Lswr_first
    mov.l   .Lswr_line,r5
    bsr     .Lcol
    mov     r12,r4
    mov     r14,r5
    mov.l   @(0,r15),r6
    mov.l   @(4,r15),r7
    mov.l   @(8,r15),r0
    bsr     .Ldraw_line
    nop
.Lswr_first:
    mov.b   @(4,r10),r0
    extu.b  r0,r0
    mov.l   .Lswr_good,r5
    mov     #65,r1                  ! up to 1.5
    cmp/hi  r1,r0
    bf      .Lswr_dot
    mov.l   .Lswr_fair,r5
    movi20  #130,r1                 ! up to 3.0
    cmp/hi  r1,r0
    bf      .Lswr_dot
    mov.l   .Lswr_bad,r5
.Lswr_dot:
    bsr     .Lcol
    mov     r12,r4
    mov.l   @(4,r15),r5
    mov     r5,r14
    mov     r5,r7
    mov.l   @(8,r15),r6
    mov.l   r6,@(0,r15)
    mov     r6,r0
    add     #-1,r5
    add     #1,r7
    add     #-1,r6
    bsr     .Lfill_rect
    add     #1,r0
    add     #8,r10
    dt      r11
    bf      .Lswr_point_loop
! Lowest SWR, between the two upper grid lines: "MIN 14.205 1.2"
    mov.l   .Lswr_good,r5
    bsr     .Lcol
    mov     r12,r4
    mov     #88,r5
    movi20  #141,r6
    mova    .Lstr_swr_min,r0
    bsr     .Ldraw_text
    mov     r0,r7
    mov.l   @(12,r15),r10
    mov.l   @r10,r0
    mov     #3,r1
    mov     #118,r5
    movi20  #141,r6
    bsr     .Ldraw_number
    mov     #0,r7
    mova    .Lswr_tenths,r0
    mov     r0,r4
    mov.b   @(4,r10),r0
    bsr     .Linterpolate
    extu.b  r0,r0
    mov     #1,r1
    movi20  #178,r5
    movi20  #141,r6
    bsr     .Ldraw_number
    mov     #0,r7
.Lswr_end:
    add     #16,r15
    bra     .Lrestore_color
    nop

! Draw R0 at (R5,R6) with the unit characters packed in R7 (0: none).
! R1=3: Hz as MHz with 3 decimals, R1=1: tenths with 1 decimal, R1=0: integer.
.Ldraw_number:
    sts.l   pr,@-r15
    mov.l   r5,@-r15
    add     #-16,r15
    mov.l   r7,@(12,r15)
    mov     r0,r2
    mov     #3,r0
    cmp/eq  r0,r1
    bf      .Lnumber_scaled
    movi20  #500,r0
    add     r0,r2
    movi20  #1000,r0
    divu    r0,r2
.Lnumber_scaled:
    mov     r15,r7
    add     #12,r7
    mov     #10,r0
.Lnumber_digit:
    mov     r2,r3
    divu    r0,r2                   ! quotient
    mov     r2,r5
    mulr    r0,r5
    sub     r5,r3
    add     #0x30,r3
    add     #-1,r7
    mov.b   r3,@r7
    add     #-1,r1
    tst     r1,r1
    bf      .Lnumber_more
    mov     #0x2e,r3
    add     #-1,r7
    mov.b   r3,@r7
    bra     .Lnumber_digit          ! at least one integer digit
    nop
.Lnumber_more:
    cmp/pl  r1
    bt      .Lnumber_digit
    tst     r2,r2
    bf      .Lnumber_digit
    mov.l   @(16,r15),r5
    bsr     .Ldraw_text
    nop
    add     #20,r15
    lds.l   @r15+,pr
    rts/n

    .balign 4
.Lswr_points:   .long 0x0c268000
.Lcw_sweep:     .long 0x0c26852c
.Lcw_buttons:   .long 0x0c268530
.Lcw_screen:    .long 0x0c268534
.Lswr_band:     .long 1700000       ! widest plot: 28.0-29.7 MHz
.Lswr_gray:     .long 0x00304050
.Lswr_white:    .long 0x00e8f0f8
.Lswr_line:     .long 0x007890a8
.Lswr_good:     .long 0x0040e860
.Lswr_fair:     .long 0x00ffcc30
.Lswr_bad:      .long 0x00ff3838
.Lswr_grid:                         ! y, label
    .word   184
    .asciz  "1.0"
    .word   170
    .asciz  "1.5"
    .word   156
    .asciz  "3.0"
    .word   142
    .asciz  "5.0"
    .balign 4
.Lswr_heights:  .byte 0,0, 65,14, 95,21, 130,28, 254,42, 255,42
    .balign 4
.Lswr_tenths:   .byte 0,10, 65,15, 95,20, 130,30, 254,50, 255,50
    .balign 4
.Lstr_swr_empty: .asciz "SWR: TRANSMIT TO PLOT"
    .balign 4
.Lstr_swr_min:  .asciz "MIN"
    .balign 4
