! SPDX-License-Identifier: CC0-1.0
! AF-FFT history renderer, included by tft_af_scope.s.
! History RAM: 0x0C267A00..0x0C267F4F (16-byte header + 28x48-byte rows).
! Each of the 96 FFT bins occupies one four-bit level and three screen pixels.
!
! Header: +0 active, +1 next ring row (0..27), +2 valid row count (0..28).
.Ldraw_waterfall:
    sts.l   pr,@-r15
    movmu.l r8,@-r15
    add     #-16,r15
    mov.l   .Lwf_history,r10

! Turning the option off invalidates its ring; enabling starts a clean history.
    mov.b   @(119,r13),r0
    and     #1,r0
    tst     r0,r0
    bf      .Lwf_enabled
    mov.b   r0,@r10
    bra     .Lwf_done
    nop
.Lwf_enabled:
    mov.b   @r10,r0
    tst     r0,r0
    bf      .Lwf_active
    bsr     .Lwf_clear
    nop
    mov     #1,r0
    mov.b   r0,@r10
.Lwf_active:

! A radio source transition starts a new waterfall and is consumed once.
    mov.b   @(123,r13),r0
    and     #1,r0
    tst     r0,r0
    bt      .Lwf_check_fresh
    bsr     .Lwf_clear
    nop
    mov     #1,r0
    mov.b   r0,@r10
    mov     #0,r0
    mov.b   r0,@(123,r13)
.Lwf_check_fresh:
    mov.b   @(120,r13),r0
    tst     r0,r0
    bt      .Lwf_draw
    mov     #0,r0
    mov.b   r0,@(120,r13)           ! consume fresh snapshot

! Pack adjacent FFT magnitudes in pairs, retaining each bin independently.
    mov.b   @(1,r10),r0
    extu.b  r0,r0
    mov     #48,r1
    mulr    r0,r1
    mov     r1,r0
    add     #16,r0
    mov     r10,r9
    add     r0,r9                   ! destination row
    mov     r13,r11                 ! source FFT bins
    mov     #48,r8                  ! 48 packed bytes per row
.Lwf_pack_loop:
    mov.b   @r11+,r0
    extu.b  r0,r0
    shll2   r0                      ! (level >> 2) << 4, nibble truncates low bits
    and     #0xf0,r0
    mov     r0,r7
    mov.b   @r11+,r0
    extu.b  r0,r0
    shlr2   r0
    or      r0,r7
    mov.b   r7,@r9
    add     #1,r9
    dt      r8
    bf      .Lwf_pack_loop
    mov.b   @(1,r10),r0             ! advance next-row index modulo 28
    add     #1,r0
    cmp/eq  #28,r0
    bf      .Lwf_index_ok
    mov     #0,r0
.Lwf_index_ok:
    mov.b   r0,@(1,r10)
    mov.b   @(2,r10),r0
    extu.b  r0,r0
    cmp/eq  #28,r0
    bt      .Lwf_draw
    add     #1,r0
    mov.b   r0,@(2,r10)

.Lwf_draw:
! Below the spectrum the newest row is the top one (y=168), next to the spectrum baseline, and
! older rows flow down to y=195.  Above it (waterfall bit 1) the newest row is y=165 and older rows
! flow up to y=138.  The ring remains intact across UI redraws.
    mov.b   @(2,r10),r9
    extu.b  r9,r9                   ! rows to draw
    tst     r9,r9
    bt      .Lwf_done
    mov.l   r9,@(4,r15)             ! rows remaining
    mov.b   @(1,r10),r11
    extu.b  r11,r11
    tst     r11,r11
    bf      .Lwf_newest_ok
    mov     #28,r11
.Lwf_newest_ok:
    add     #-1,r11                 ! newest row = next - 1
    mov     #48,r0
    mulr    r0,r11
    add     #16,r11
    add     r10,r11                 ! pointer to packed row
    movi20  #168,r7                 ! destination y, newest row
    mov.b   @(119,r13),r0
    mov     #1,r1                   ! older rows step down
    tst     #2,r0
    bt      .Lwf_step_set
    movi20  #165,r7                 ! above the spectrum: newest row at the bottom, older rows go up
    mov     #-1,r1
.Lwf_step_set:
    mov.l   r1,@(12,r15)
.Lwf_row_loop:
    mov.l   r7,@(8,r15)             ! row y
    mov     #0,r8                   ! column index
    mov     #16,r9                  ! x=16
    mov     #0,r4                   ! active run length
.Lwf_col_loop:
    mov     r8,r0
    shlr    r0                      ! byte index = column / 2
    mov.b   @(r0,r11),r0
    extu.b  r0,r0
    mov     r8,r1
    shlr    r1                      ! even columns are packed into the high nibble
    bt      .Lwf_low_nibble
    shlr2   r0
    shlr2   r0
.Lwf_low_nibble:
    and     #0x0f,r0
    tst     r4,r4
    bf      .Lwf_run_active
    tst     r0,r0
    bt      .Lwf_col_next            ! black pixels are already cleared
    mov     r0,r2                   ! start a nonzero run
    mov     r9,r3                   ! run start x
    mov     #1,r4
    bra     .Lwf_col_next
    nop
.Lwf_run_active:
    cmp/eq  r2,r0
    bf      .Lwf_run_change
    add     #1,r4                   ! same color extends current run
    bra     .Lwf_col_next
    nop
.Lwf_run_change:
    mov     r0,r14                  ! preserve pending color across draw helper
    bsr     .Lwf_draw_run
    nop
    mov     #0,r4
    mov     r14,r0
    tst     r0,r0
    bt      .Lwf_col_next
    mov     r0,r2
    mov     r9,r3
    mov     #1,r4
.Lwf_col_next:
    add     #3,r9
    add     #1,r8
    mov     #96,r0
    cmp/eq  r0,r8
    bf      .Lwf_col_loop
    tst     r4,r4
    bt      .Lwf_row_finished
    bsr     .Lwf_draw_run
    nop
.Lwf_row_finished:
    mov.l   @(8,r15),r7
    mov.l   @(12,r15),r0
    add     r0,r7
    mov.l   r7,@(8,r15)
    mov.l   @(4,r15),r0
    add     #-1,r0
    mov.l   r0,@(4,r15)
    tst     r0,r0
    bt      .Lwf_done
    mov     r10,r0
    add     #16,r0
    cmp/eq  r0,r11                 ! step to the next older ring row
    bf      .Lwf_prev_ok
    movi20  #1360,r11
    add     r10,r11
.Lwf_prev_ok:
    add     #-48,r11
    bra     .Lwf_row_loop
    nop

.Lwf_done:
    add     #16,r15
    movmu.l @r15+,r8
    lds.l   @r15+,pr
    rts/n

! Draw a same-intensity run; r2=level, r3=start x, r4=column count.
.Lwf_draw_run:
    sts.l   pr,@-r15
    add     #-8,r15
    mov     r3,r0
    mov.w   r0,@(0,r15)             ! RECT: left, top, right, bottom
    mov.l   @(20,r15),r0            ! row y in the caller's frame
    mov.w   r0,@(2,r15)
    mov.w   r0,@(6,r15)
    mov     r4,r0
    mov     #3,r1
    mulu.w  r1,r0
    sts     macl,r7
    mov     r3,r0
    add     r7,r0
    add     #-1,r0
    movi20  #302,r1
    cmp/gt  r1,r0
    bf      .Lwf_run_right_ok
    mov     r1,r0
.Lwf_run_right_ok:
    mov.w   r0,@(4,r15)
    mov     r2,r0
    shll2   r0
    shll2   r0
    mov     r0,r1
    mova    .Lwf_palette,r0
    add     r1,r0
    mov.l   @r0,r5
    bsr     .Lcol
    mov     r12,r4
    mov.l   .Lwf_fill,r0            ! coordinates are already ordered and clipped
    mov     r12,r4
    jsr     @r0
    mov     r15,r5
    add     #8,r15
    lds.l   @r15+,pr
    rts/n

! The count bounds all reads, so a reset only needs to clear the header.
.Lwf_clear:
    mov     #0,r0
    mov.l   r0,@r10
    rts/n

    .balign 4
.Lwf_history: .long 0x0c267a00
.Lwf_fill:    .long GD_FILL
.Lwf_palette:
    .long 0x00000000,0x00000820,0x00001040,0x00001860
    .long 0x00002080,0x000028a0,0x000030c0,0x000038e0
    .long 0x000040ff,0x000050ff,0x000060ff,0x000080ff
    .long 0x0000a0ff,0x0000c0ff,0x0000e0ff,0x0000ffff
