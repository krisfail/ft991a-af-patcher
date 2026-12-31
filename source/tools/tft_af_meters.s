! SPDX-License-Identifier: CC0-1.0
! Multi-meter (display mode 1), included by tft_af_scope.s.
!
! Five table-driven rows and the supply voltage.  Bars are 3 px LED segments like the stock meter above
! them (same left edge and, except for ID, the same 75 segments).  Unlit segments keep a dim zone color, and a white
! segment holds the peak.  The numbers use the same reading; none of the scales is calibrated.
    .equ SEG_X, 49
.Ldo_meters:
    add     #-20,r15                ! @0 peak, @4 zone table, @8 zone start, @12 zone end, @16 zones left
    movi20  #140,r9
    mova    .Lmeter_rows,r0
    mov     r0,r14
    mov     r0,r8
    mov     #5,r11
.Lmeter_row:
    mov.l   .Lmeter_white,r5
    bsr     .Lcol
    mov     r12,r4
    mov     #10,r5
    mov     r9,r6
    add     #-5,r6                  ! center the 10 px capitals on the bar
    bsr     .Ldraw_text
    mov     r8,r7
    mov.b   @(14,r8),r0
    extu.b  r0,r0
    mov.b   @(r0,r13),r10
    extu.b  r10,r10                 ! reading
    mov.l   @(4,r8),r7              ! unit
    mov.b   @(TX_LEFT,r13),r1       ! PO, SWR, ALC and CMP are empty while receiving
    tst     r1,r1
    bf      .Lmeter_sending
    mov     #104,r1
    cmp/hs  r1,r0
    bt      .Lmeter_text
    bra     .Lmeter_bar
    mov     #0,r10
.Lmeter_sending:
    cmp/eq  #101,r0
    bf      .Lmeter_text
    movi20  #255,r1
    cmp/eq  r1,r10
    bf      .Lmeter_text
    mov.l   .Lmeter_over,r7         ! "5.0+"
.Lmeter_text:
    mov.w   @(10,r8),r0
    tst     r0,r0
    bt      .Lmeter_bar             ! no number for this row
    mov     r0,r4
    add     r14,r4
    bsr     .Linterpolate
    mov     r10,r0
    mov     r0,r2
    mov.b   @(15,r8),r0
    mov     r0,r1
    movi20  #280,r5
    mov     #1,r0
    cmp/eq  r0,r11
    bf      .Lmeter_number
    movi20  #150,r5                 ! ID: short bar
.Lmeter_number:
    mov     r9,r6
    add     #-5,r6
    bsr     .Ldraw_number
    mov     r2,r0
.Lmeter_bar:
    mov.w   @(8,r8),r0
    mov     r0,r4
    add     r14,r4
    bsr     .Linterpolate
    mov     r10,r0
    mov     r0,r10                  ! lit segments
    mov.l   .Lmeter_peaks,r1        ! peak falls one segment per redraw
    add     r11,r1
    mov.b   @r1,r0
    add     #-1,r0
    cmp/gt  r0,r10
    bf      .Lmeter_peak
    mov     r10,r0
.Lmeter_peak:
    mov.b   r0,@r1
    mov.l   r0,@r15
    mov.w   @(12,r8),r0
    add     r14,r0
    mov.l   r0,@(4,r15)
    mov     #0,r0
    mov.l   r0,@(8,r15)
    mov     #3,r0
    mov.l   r0,@(16,r15)
.Lmeter_zone:
    mov.l   @(4,r15),r1             ! zone: end segment, lit color, dim color
    mov.l   @r1,r0
    mov.l   r0,@(12,r15)
    mov.l   @(4,r1),r5
    mov     r0,r1
    cmp/gt  r10,r1
    bf      .Lmeter_lit
    mov     r10,r1                  ! min(zone end, lit)
.Lmeter_lit:
    bsr     .Lsegments
    mov.l   @(8,r15),r0
    mov.l   @(4,r15),r1
    mov.l   @(8,r1),r5
    mov.l   @(8,r15),r0
    cmp/gt  r0,r10
    bf      .Lmeter_dim
    mov     r10,r0                  ! max(zone start, lit)
.Lmeter_dim:
    bsr     .Lsegments
    mov.l   @(12,r15),r1
    mov.l   @(12,r15),r0
    mov.l   r0,@(8,r15)
    mov.l   @(4,r15),r0
    add     #12,r0
    mov.l   r0,@(4,r15)
    mov.l   @(16,r15),r0
    add     #-1,r0
    tst     r0,r0
    bf/s    .Lmeter_zone
    mov.l   r0,@(16,r15)
    mov.l   @r15,r1
    cmp/gt  r10,r1
    bf      .Lmeter_gaps
    mov     r1,r0
    mov.l   .Lmeter_white,r5
    bsr     .Lsegments
    add     #-1,r0
! Cut the runs into segments: one black column in three.
.Lmeter_gaps:
    movi20  #320,r0
    mov     r9,r2
    mulr    r0,r2
    mov     #SEG_X + 2,r0
    add     r0,r2
    shll    r2
    mov.l   .Lmeter_fb,r0
    add     r0,r2                   ! first gap
    mov.l   @(8,r15),r3             ! segments in this row
    movi20  #640,r7
    mov     #0,r0
.Lmeter_gap:
    mov     r2,r4
    mov     #7,r5
.Lmeter_gap_row:
    mov.w   r0,@r4
    dt      r5
    bf/s    .Lmeter_gap_row
    add     r7,r4
    dt      r3
    bf/s    .Lmeter_gap
    add     #6,r2
    add     #16,r8
    dt      r11
    bt/s    .Lmeter_rows_done
    add     #12,r9
    bra     .Lmeter_row
    nop
.Lmeter_rows_done:
    add     #20,r15

! Supply voltage, red below 11.7 V or above 15.9 V (13.8 V +-15 %).
    mov     #105,r0
    mov.b   @(r0,r13),r10
    extu.b  r10,r10
    mov     r10,r0
    movi20  #-165,r1
    add     r1,r0
    mov     #60,r1                  ! 165..225
    cmp/hi  r1,r0
    bf/s    .Lmeter_vd_color
    mov.l   .Lmeter_green,r5
    mov.l   .Lmeter_red,r5
.Lmeter_vd_color:
    bsr     .Lcol
    mov     r12,r4
    mova    .Lnum_vd,r0
    mov     r0,r4
    bsr     .Linterpolate
    mov     r10,r0
    mov     #1,r1
    movi20  #198,r5
    movi20  #183,r6
    mov.l   .Lmeter_volt,r7
    bsr     .Ldraw_number
    nop

! Raw temperature sensor reading (0xFF24C6), not converted to degrees; '--' when 0.
    mov.l   .Lmeter_gray,r5
    bsr     .Lcol
    mov     r12,r4
    movi20  #252,r5
    movi20  #183,r6
    mova    .Lstr_tmp,r0
    bsr     .Ldraw_text
    mov     r0,r7
    mov     #115,r0
    mov.b   @(r0,r13),r10
    extu.b  r10,r10
    mov     #0x2d,r0
    mov.b   r0,@r15
    mov.b   r0,@(1,r15)
    tst     r10,r10
    bt      .Lmeter_tmp
    mov     r10,r0
    shlr2   r0
    shlr2   r0
    bsr     .Lnibble_hex
    nop
    mov.b   r0,@r15
    mov     r10,r0
    and     #0x0f,r0
    bsr     .Lnibble_hex
    nop
    mov.b   r0,@(1,r15)
.Lmeter_tmp:
    mov     #0,r0
    mov.b   r0,@(2,r15)
    movi20  #290,r5
    movi20  #183,r6
    bsr     .Ldraw_text
    mov     r15,r7
    bra     .Lrestore_color
    nop

! Fill segments R0..R1-1 of the row at R9 with color R5.
.Lsegments:
    cmp/gt  r0,r1
    bf      .Lsegments_none
    sts.l   pr,@-r15
    mov     r0,r2
    shll    r2
    add     r0,r2
    add     #SEG_X,r2
    mov.l   r2,@-r15
    mov     r1,r2
    shll    r2
    add     r1,r2
    add     #SEG_X - 1,r2
    mov.l   r2,@-r15
    bsr     .Lcol
    mov     r12,r4
    mov.l   @r15+,r7
    mov.l   @r15+,r5
    mov     r9,r6
    mov     r9,r0
    bsr     .Lfill_rect
    add     #6,r0
    lds.l   @r15+,pr
.Lsegments_none:
    rts/n

    .balign 4
.Lmeter_peaks:  .long 0x0c268009    ! +1..+6 (rows left): spare bytes of the SWR header
.Lmeter_fb:     .long 0x3c080000
.Lmeter_white:  .long 0x00e8f0f8
.Lmeter_gray:   .long 0x0090a0b0
.Lmeter_green:  .long 0x0040e860
.Lmeter_red:    .long 0x00ff3838
.Lmeter_volt:   .ascii "V\0\0\0"
.Lmeter_over:   .ascii "+\0\0\0"
.Lstr_tmp:      .asciz "TMP"
.Lnum_vd:       .byte 0,0, 255,180                                       ! 141 = 10.0 V, 226 = 16.0 V
    .balign 4
! label, unit, segment map, number map (0: none), zones, payload index, decimals
.Lmeter_rows:
    .ascii  "PO\0\0", "W\0\0\0"
    .word   .Lseg_po - .Lmeter_rows, .Lnum_po - .Lmeter_rows, .Lzone_po - .Lmeter_rows
    .byte   100, 0
    .ascii  "SWR\0", "\0\0\0\0"
    .word   .Lseg_swr - .Lmeter_rows, .Lnum_swr - .Lmeter_rows, .Lzone_swr - .Lmeter_rows
    .byte   101, 1
    .ascii  "ALC\0", "\0\0\0\0"
    .word   .Lseg_full - .Lmeter_rows, 0, .Lzone_alc - .Lmeter_rows
    .byte   102, 0
    .ascii  "CMP\0", "dB\0\0"
    .word   .Lseg_cmp - .Lmeter_rows, .Lnum_cmp - .Lmeter_rows, .Lzone_cmp - .Lmeter_rows
    .byte   103, 0
    .ascii  "ID\0\0", "A\0\0\0"
    .word   .Lseg_id - .Lmeter_rows, .Lnum_id - .Lmeter_rows, .Lzone_id - .Lmeter_rows
    .byte   104, 0
! reading -> lit segments / shown number, for .Linterpolate
.Lseg_po:   .byte 0,0, 35,14, 59,19, 85,27, 150,43, 208,58, 255,70  ! 0 5 10 20 50 100 W: as the stock scale
.Lnum_po:   .byte 0,0, 35,5, 59,10, 85,20, 150,50, 208,100, 255,140
.Lseg_swr:  .byte 0,0, 65,16, 95,24, 130,37, 254,60, 255,75         ! 1.0 1.5 2.0 3.0 5.0, over
.Lnum_swr:  .byte 0,10, 65,15, 95,20, 130,30, 254,50, 255,50
.Lseg_full: .byte 0,0, 255,75
.Lseg_cmp:  .byte 0,0, 30,75, 255,75                                 ! 0..30 dB
.Lnum_cmp:  .byte 0,0, 255,255
.Lnum_id:   .byte 0,0, 255,25
.Lseg_id:   .byte 0,0, 255,32                                        ! 0..25 A
    .balign 4
! three zones: end segment, lit color, dim color
.Lzone_po:  .long 58,0x0030c8ff,0x00082834, 75,0x00ff3838,0x00380c0c, 75,0,0
.Lzone_swr: .long 16,0x0040e860,0x000c3016, 37,0x00ffb020,0x00342408, 75,0x00ff3838,0x00380c0c
.Lzone_alc: .long 43,0x0030c8ff,0x00082834, 75,0x00ff3838,0x00380c0c, 75,0,0
.Lzone_cmp: .long 50,0x00ffcc30,0x00302808, 75,0x00ff3838,0x00380c0c, 75,0,0
.Lzone_id:  .long 28,0x00b8e8ff,0x001c2830, 32,0x00ff3838,0x00380c0c, 32,0,0
