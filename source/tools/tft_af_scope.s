! SPDX-License-Identifier: CC0-1.0
! AF spectrum (FTDX10-style filter overlay) and IC-7300-style 2-column Multi-meter
! with PA TEMP for TFT 02.00.  Linked at 0x0C261000 (28 KB unused waterfall LMA).
!
! Fixed entry table (verified by tft_af_patch.py):
!   +0 (0x0C261000): tft_af_render(R4=surface, R5=payload, R6=valid AF snapshot)
!   +4 (0x0C261004): tft_af_meters(R4=surface, R5=payload)
!
! Payload (state + 4, 117 bytes):
!   [0..95]    unsigned bar heights (0..56)
!   [96..97]   signed SHIFT Hz BE, [98..99] unsigned WIDTH Hz BE
!   [100..105] PO(0..255), SWR(0..255), ALC(0..255), COMP(0..30 dB), IDD(0..255), VDD(0..255)
!   [106..109] CONTOUR freq(u16 BE, 0=OFF), gain(s8), width(u8, 1..11)
!   [110..111] NOTCH freq(u16 BE, Hz, 0=OFF)
!   [112..113] APF word(u16 BE, 0=OFF)
!   [114]      DNR level(u8, 0..15)
!   [115]      PA TH raw ADC (0xFF24C6, LM20BIM7 negative slope)
!   [116]      RX passband centre in 20 Hz units (0 unavailable)
!   [119]      local AF waterfall enable (state[123], bit 0)
!   [120]      fresh AF snapshot flag (state[124], consumed by renderer)
!   [123]      source-transition reset flag (state[127], bit 0, consumed)
! AF_DY: byte at tft_af_state+1152 (payload+1148). y offset applied by the line/rect/text helpers;
! 31 while the AF-FFT plot is drawn below an upper waterfall, 0 at all other times.
    .equ AF_DY, 1148
! AF_GAIN: signed byte at tft_af_state+1153 (payload+1149), AF-FFT gain in 3 dB steps, -7..+7.
    .equ AF_GAIN, 1149
    .text
    .balign 4
    .global tft_af_render
    .global tft_af_meters
    .global tft_af_menu
    .global tft_af_menu_touch
tft_af_render:
    bra     .Lcommon_entry
    mov     #0,r0
tft_af_meters:
    bra     .Lcommon_entry
    mov     #1,r0
tft_af_menu:
    bra     .Ldraw_menu_option
    nop
tft_af_menu_touch:
    bra     .Lmenu_touch
    nop
.Lcommon_entry:
    movmu.l r8,@-r15
    add     #-16,r15                ! @(0..3): hex buf, @(4..7): saved color
    mov     r0,r11                  ! 0=AF-FFT, 1=Multi-meter
    mov     r4,r12                  ! TFT drawing surface (HGDRAW)
    mov     r5,r13                  ! payload
    mov.b   r6,@(8,r15)             ! R6=valid snapshot for AF-FFT only
    mov.b   @(119,r13),r0
    and     #1,r0
    mov.b   r0,@(9,r15)             ! waterfall enabled
    mov     #0,r1
    mov.b   r1,@(AF_DY,r13)
    movi20  #640,r0
    add     r12,r0
    mov.l   @r0,r0
    mov.l   r0,@(4,r15)             ! preserve stock logical color

! Ensure solid brush (0, 0) and clear whole stock SCP plot (2,137)..(317,197).
    mov     #0,r5
    mov     #0,r6
    bsr     .Lset_brush
    mov     r12,r4
    mov     #0,r5
    bsr     .Lcol
    mov     r12,r4
    movi20  #137,r6
    tst     r11,r11
    bf      .Lclear_panel
    add     #-8,r6                  ! remove RF badge pixels on return from the stock scope
.Lclear_panel:
    movi20  #317,r7
    movi20  #197,r0
    bsr     .Lfill_rect
    mov     #2,r5

    tst     r11,r11
    bt      .Ldo_af_fft
    bra     .Ldo_meters
    nop

! ==================== MODE 0: AF-FFT + FTDX10-STYLE FILTER DISPLAY ====================
.Ldo_af_fft:
! If the source is stale or no AF snapshot is available, show that explicitly.
! Do not render stale filter data or advance waterfall history.
    mov.b   @(8,r15),r0
    tst     r0,r0
    bf      .Laf_data
    bra     .Laf_no_data
    nop
.Laf_data:
    movi20  #195,r0
    mov.b   r0,@(10,r15)            ! plot baseline (unsigned)
    mov.b   @(9,r15),r0
    tst     r0,r0
    bt      .Lpassband
    movi20  #164,r0
    mov.b   r0,@(10,r15)
    mov.b   @(119,r13),r0
    tst     #2,r0                   ! bit 1: waterfall above, spectrum shifted down by 31 px
    bt      .Lpassband
    mov     #31,r1
    mov.b   r1,@(AF_DY,r13)
.Lpassband:
! 1. PASSBAND silhouette, on the same positive audio-frequency axis as the FFT.
    mov     r13,r0
    add     #116,r0
    mov.b   @r0,r8
    extu.b  r8,r8
    tst     r8,r8
    bt      .Ldraw_grid
    mov     r13,r0
    add     #98,r0
    mov.w   @r0,r9                  ! unsigned WIDTH
    extu.w  r9,r9
    tst     r9,r9
    bt      .Ldraw_grid
    shlr    r9                      ! half width
    mov     #20,r0
    mulu.w  r8,r0
    sts     macl,r0                 ! centre Hz (already includes IF SHIFT)
    mov     r0,r10
    sub     r9,r10                  ! left Hz
    add     r9,r0                   ! right Hz
    mov     r0,r8
    bsr     .Lhz_to_x
    mov     r10,r0
    mov     r0,r10                  ! x1
    bsr     .Lhz_to_x
    mov     r8,r0
    mov     r0,r8                   ! x2
    cmp/gt  r10,r8
    bf      .Ldraw_grid
! Inner dark-blue fill (x1..x2, y=141..baseline).
    mov.l   .Lpassband_fill,r5
    bsr     .Lcol
    mov     r12,r4
    movi20  #141,r6
    mov     r8,r7
    mov.b   @(10,r15),r0
    extu.b  r0,r0
    bsr     .Lfill_rect
    mov     r10,r5
! Bright trapezoid outline: (s1,195)->(x1,141)->(x2,141)->(s2,195), skirt=5 px.
    mov.l   .Lpassband_edge,r5
    bsr     .Lcol
    mov     r12,r4
    mov     r10,r5
    add     #-5,r5
    mov     #16,r0
    cmp/ge  r0,r5
    bt      .Ls1_ok
    mov     r0,r5
.Ls1_ok:
    mov.b   @(10,r15),r0
    extu.b  r0,r6
    mov     r10,r7
    movi20  #141,r0
    bsr     .Ldraw_line
    nop                             ! (s1,195)->(x1,141)
    mov     r10,r5
    movi20  #141,r6
    mov     r8,r7
    movi20  #141,r0
    bsr     .Ldraw_line
    nop                             ! (x1,141)->(x2,141)
    mov     r8,r5
    movi20  #141,r6
    mov     r8,r7
    add     #5,r7
    movi20  #302,r0
    cmp/gt  r0,r7
    bf      .Ls2_ok
    mov     r0,r7
.Ls2_ok:
    mov.b   @(10,r15),r0
    extu.b  r0,r0
    bsr     .Ldraw_line
    nop                             ! (x2,141)->(s2,195)

! 2. Grid lines (1 kHz verticals at x=80,144,208,272; 2 horizontals + baseline).
.Ldraw_grid:
    mov.l   .Lgrid_color,r5
    bsr     .Lcol
    mov     r12,r4
    mov     #80,r8
    mov     #4,r9
.Lvgrid_loop:
    mov     r8,r5
    movi20  #138,r6
    mov     r8,r7
    mov.b   @(10,r15),r0
    extu.b  r0,r0
    bsr     .Lfill_rect
    nop
    add     #64,r8
    dt      r9
    bf      .Lvgrid_loop
    mov.b   @(9,r15),r0
    tst     r0,r0
    bf      .Lgrid_compact
    movi20  #158,r8
    bsr     .Ldraw_hline
    nop
    movi20  #176,r8
    bsr     .Ldraw_hline
    nop
    movi20  #196,r8
    bra     .Lgrid_baseline
    nop
.Lgrid_compact:
    movi20  #152,r8
    bsr     .Ldraw_hline
    nop
    movi20  #165,r8
.Lgrid_baseline:
    bsr     .Ldraw_hline
    nop

! 3. AF-FFT spectrum bars (96 bins, 2 px wide + 1 px gap, x=16..302, bottom y=195).
    mov.l   .Lspectrum_color,r5
    bsr     .Lcol
    mov     r12,r4
    mov     r13,r14
    mov     #16,r8
    mov     #96,r9
.Lbar_loop:
    mov.b   @r14+,r10
    extu.b  r10,r10
    tst     r10,r10
    bt      .Lbar_next
    mov.b   @(9,r15),r0
    tst     r0,r0
    bt      .Lbar_height
    shlr    r10                     ! Keep live FFT in the upper half.
.Lbar_height:
    mov.b   @(10,r15),r0
    extu.b  r0,r6
    sub     r10,r6
    movi20  #138,r0
    cmp/ge  r0,r6
    bt      .Lbar_top_ok
    mov     r0,r6
.Lbar_top_ok:
    mov     r8,r5
    mov     r8,r7
    add     #1,r7
    mov.b   @(10,r15),r0
    extu.b  r0,r0
    bsr     .Lfill_rect
    nop
.Lbar_next:
    add     #3,r8
    dt      r9
    bf      .Lbar_loop

! 4. CONTOUR U-curve / peak curve (FTDX10 style, overlaid on spectrum).
! payload[106..109]: freq(u16 BE, 0=OFF), gain(s8), width(u8 1..11).
    mov     r13,r1
    add     #106,r1
    mov.w   @r1,r0
    extu.w  r0,r0
    tst     r0,r0
    bf      .Lcontour_go
    bra     .Lnotch_overlay
    nop
.Lcontour_go:
    bsr     .Lhz_to_x
    nop
    mov     r0,r10                  ! cx
    mov     r13,r1
    add     #108,r1
    mov.b   @r1+,r8                 ! signed gain (-40..+20)
    mov.b   @r1,r9                  ! width (1..11)
    extu.b  r9,r9
    mov     #14,r0
    sub     r9,r0                   ! 3..13
    mov     #4,r1
    cmp/ge  r1,r0
    bt      .Lcw_lo
    mov     r1,r0
.Lcw_lo:
    mov     #12,r1
    cmp/gt  r1,r0
    bf      .Lcw_ok
    mov     r1,r0
.Lcw_ok:
    shll    r0                      ! half-width hw = 8..24 px
    mov     r0,r9
    cmp/pz  r8
    bt      .Lcontour_pos
! Negative gain (attenuation): amber U-shaped dip from y=141 down by depth (10..32 px).
    neg     r8,r8
    mov     r8,r0
    shlr    r0                      ! |gain|/2 (0..20)
    add     #10,r0                  ! depth = 10..30 px
    mov     #32,r1
    mov.b   @(AF_DY,r13),r2
    tst     r2,r2
    bt      .Lcd_limit
    mov     #23,r1                  ! shifted plot: keep the dip inside the panel (141+31+23=195)
.Lcd_limit:
    cmp/gt  r1,r0
    bf      .Lcd_ok
    mov     r1,r0
.Lcd_ok:
    mov     r0,r8                   ! depth
    mov.l   .Lcontour_neg_edge,r5
    bsr     .Lcol
    mov     r12,r4
! Draw 4-segment U curve: (cx-hw,141)->(cx-hw/2,141+3/4d)->(cx,141+d)->(cx+hw/2,141+3/4d)->(cx+hw,141)
    mov     r9,r11
    shlr    r11                     ! hw/2
    mov     r8,r14
    shlr2   r14                     ! d/4
    mov     r8,r0
    sub     r14,r0                  ! 3/4 d
    mov     r0,r14
    movi20  #141,r0
    add     r0,r8                   ! y_bot = 141 + d
    add     r0,r14                  ! y_mid = 141 + 3/4 d
! Seg 1: (cx-hw, 141) -> (cx-hw/2, y_mid)
    mov     r10,r5
    sub     r9,r5
    bsr     .Lclamp_x
    mov     r5,r0
    mov     r0,r5
    movi20  #141,r6
    mov     r10,r7
    sub     r11,r7
    bsr     .Lclamp_x
    mov     r7,r0
    mov     r0,r7
    bsr     .Ldraw_line
    mov     r14,r0
! Seg 2: (cx-hw/2, y_mid) -> (cx, y_bot)
    mov     r10,r5
    sub     r11,r5
    bsr     .Lclamp_x
    mov     r5,r0
    mov     r0,r5
    mov     r14,r6
    mov     r10,r7
    bsr     .Ldraw_line
    mov     r8,r0
! Seg 3: (cx, y_bot) -> (cx+hw/2, y_mid)
    mov     r10,r5
    mov     r8,r6
    mov     r10,r7
    add     r11,r7
    bsr     .Lclamp_x
    mov     r7,r0
    mov     r0,r7
    bsr     .Ldraw_line
    mov     r14,r0
! Seg 4: (cx+hw/2, y_mid) -> (cx+hw, 141)
    mov     r10,r5
    add     r11,r5
    bsr     .Lclamp_x
    mov     r5,r0
    mov     r0,r5
    mov     r14,r6
    mov     r10,r7
    add     r9,r7
    bsr     .Lclamp_x
    mov     r7,r0
    mov     r0,r7
    movi20  #141,r0
    bsr     .Ldraw_line
    nop
    bra     .Lnotch_overlay
    nop
.Lcontour_pos:
! Positive gain (boost): green peak from y=141+depth up to y=138.
    mov     r8,r0
    shlr    r0
    add     #6,r0
    mov     #18,r1
    cmp/gt  r1,r0
    bf      .Lcp_ok
    mov     r1,r0
.Lcp_ok:
    movi20  #141,r1
    add     r1,r0
    mov     r0,r8                   ! base y
    mov.l   .Lcontour_pos_edge,r5
    bsr     .Lcol
    mov     r12,r4
    mov     r10,r5
    sub     r9,r5
    bsr     .Lclamp_x
    mov     r5,r0
    mov     r0,r5
    mov     r8,r6
    mov     r10,r7
    movi20  #138,r0
    bsr     .Ldraw_line
    nop
    mov     r10,r5
    movi20  #138,r6
    mov     r10,r7
    add     r9,r7
    bsr     .Lclamp_x
    mov     r7,r0
    mov     r0,r7
    bsr     .Ldraw_line
    mov     r8,r0

! 5. NOTCH sharp V-cut (FTDX10 style, amber V + red center line).
.Lnotch_overlay:
    mov     r13,r1
    add     #110,r1
    mov.w   @r1,r0
    extu.w  r0,r0
    tst     r0,r0
    bt      .Lapf_overlay
    bsr     .Lhz_to_x
    nop
    mov     r0,r10                  ! nx
    mov.l   .Lnotch_edge,r5
    bsr     .Lcol
    mov     r12,r4
    mov     r10,r5
    add     #-4,r5
    bsr     .Lclamp_x
    mov     r5,r0
    mov     r0,r5
    movi20  #141,r6
    mov     r10,r7
    mov.b   @(10,r15),r0
    extu.b  r0,r0
    bsr     .Ldraw_line
    nop                             ! (nx-4,141)->(nx,195)
    mov     r10,r5
    mov.b   @(10,r15),r0
    extu.b  r0,r6
    mov     r10,r7
    add     #4,r7
    bsr     .Lclamp_x
    mov     r7,r0
    mov     r0,r7
    movi20  #141,r0
    bsr     .Ldraw_line
    nop                             ! (nx,195)->(nx+4,141)
    mov.l   .Lred_fft,r5
    bsr     .Lcol
    mov     r12,r4
    mov     r10,r5
    movi20  #141,r6
    mov     r10,r7
    mov.b   @(10,r15),r0
    extu.b  r0,r0
    bsr     .Lfill_rect
    nop

! 6. APF indicator: cyan center line + top 'P' badge.
.Lapf_overlay:
    mov     r13,r1
    add     #112,r1
    mov.w   @r1,r0
    extu.w  r0,r0
    tst     r0,r0
    bt      .Lrestore_jump
    and     #0xff,r0                ! APF word low byte is the pitch in 10 Hz units
    mov     #10,r1
    mulu.w  r1,r0
    sts     macl,r0
    bsr     .Lhz_to_x
    nop
    mov     r0,r10
    mov.l   .Lapf_color,r5
    bsr     .Lcol
    mov     r12,r4
    mov     r10,r5
    movi20  #141,r6
    mov     r10,r7
    mov.b   @(10,r15),r0
    extu.b  r0,r0
    bsr     .Lfill_rect
    nop                             ! thin center line
    mov     r10,r5
    add     #-4,r5
    movi20  #138,r6
    mov     r10,r7
    add     #4,r7
    movi20  #146,r0
    bsr     .Lfill_rect
    nop
    mov     #0,r5                   ! black 'P' on cyan badge
    bsr     .Lcol
    mov     r12,r4
    mov     r10,r5
    add     #-2,r5
    movi20  #138,r6
    mova    .Lstr_p,r0
    bsr     .Ldraw_text
    mov     r0,r7
.Lrestore_jump:
    bsr     .Ldraw_waterfall
    nop
    bra     .Lrestore_color
    nop
.Laf_no_data:
    mov.l   .Lwhite_color,r5
    bsr     .Lcol
    mov     r12,r4
    movi20  #107,r5
    movi20  #162,r6
    mova    .Lstr_af_no_data,r0
    bsr     .Ldraw_text
    mov     r0,r7
    bra     .Lrestore_color
    nop

    .balign 4
.Lgrid_color:         .long 0x00182838
.Lpassband_fill:      .long 0x00163048
.Lpassband_edge:      .long 0x00b0c4d8
.Lspectrum_color:     .long 0x00ffd060
.Lcontour_neg_edge:   .long 0x00ffaa20
.Lcontour_pos_edge:   .long 0x0040e860
.Lnotch_edge:         .long 0x00ffcc00
.Lred_fft:            .long 0x00ff3838
.Lapf_color:          .long 0x0030d8ff
.Lstr_p:              .asciz "P"
    .balign 4
.Lstr_af_no_data:      .asciz "AF NO DATA"
    .balign 4

! ==================== MODE 1: IC-7300-STYLE 2-COLUMN MULTI-METER ====================
! Left column (5 rows, y=138,150,162,174,186; bar x=38..213, width 176 px):
!   0: PO   (0..208 -> 0..100W, 50W=127px)
!   1: ALC  (0..255, ALC zone 0..145=100px red underline)
!   2: CMP  (0..30 dB, 0..25 dB -> 7 px/dB)
!   3: SWR  (0..255, 1.0..3.0=0..89px cyan, >3.0 red)
!   4: ID   (0..255, 0..25A)
! Right column (2 framed boxes, x=220..315, bar x=225..310 width 86 px):
!   Top (y=138..166): VD 10-16V  (VDD 141..226 -> 0..85 px, <11.5V red underline)
!   Bot (y=169..197): TMP + hex  (raw temperature sensor reading at 0xFF24C5, '--' when 0)
.Ldo_meters:
! --- Row 0: PO (payload[100]) ---
    movi20  #138,r9
    mova    .Lstr_po,r0
    bsr     .Lmeter_label
    mov     r0,r7
    bsr     .Lleft_track
    nop
    mov     r13,r0
    add     #100,r0
    mov.b   @r0,r10
    extu.b  r10,r10
    movi20  #217,r0                 ! (val * 217) >> 8 maps 208->176, 150->127
    mulu.w  r10,r0
    sts     macl,r10
    shlr8   r10
    mov.l   .Lcyan_color,r5
    mov     #127,r0
    cmp/gt  r0,r10
    bf      .Lpo_col_ok
    mov.l   .Lorange_color,r5
.Lpo_col_ok:
    bsr     .Lleft_bar
    mov     r10,r11
! PO baseline + ticks at 5W(30), 10W(50), 20W(72), 50W(127), 100W(175).
    mov.l   .Lscale_gray,r5
    mov     #0,r8
    movi20  #176,r10
    bsr     .Lleft_under
    nop
    mov.l   .Lwhite_color,r5
    bsr     .Lcol
    mov     r12,r4
    bsr     .Lleft_tick
    mov     #30,r8
    bsr     .Lleft_tick
    mov     #50,r8
    bsr     .Lleft_tick
    mov     #72,r8
    bsr     .Lleft_tick
    mov     #127,r8
    movi20  #175,r8
    bsr     .Lleft_tick
    nop

! --- Row 1: ALC (payload[102]) ---
    movi20  #150,r9
    mova    .Lstr_alc,r0
    bsr     .Lmeter_label
    mov     r0,r7
    bsr     .Lleft_track
    nop
    mov     r13,r0
    add     #102,r0
    mov.b   @r0,r10
    extu.b  r10,r10
    movi20  #176,r0
    mulu.w  r10,r0
    sts     macl,r10
    shlr8   r10                     ! 0..175 px (ALC zone 145 -> 99 px)
    mov.l   .Lcyan_color,r5
    mov     #100,r0
    cmp/gt  r0,r10
    bf      .Lalc_col_ok
    mov.l   .Lred_color,r5
.Lalc_col_ok:
    bsr     .Lleft_bar
    mov     r10,r11
! ALC red zone underline (0..100 px) + gray tail.
    mov.l   .Lred_color,r5
    mov     #0,r8
    bsr     .Lleft_under
    mov     #100,r10
    mov.l   .Lscale_gray,r5
    mov     #100,r8
    bsr     .Lleft_under
    mov     #76,r10

! --- Row 2: COMP (payload[103], 0..30 dB) ---
    movi20  #162,r9
    mova    .Lstr_cmp,r0
    bsr     .Lmeter_label
    mov     r0,r7
    bsr     .Lleft_track
    nop
    mov     r13,r0
    add     #103,r0
    mov.b   @r0,r10
    extu.b  r10,r10
    mov     #7,r0
    mulu.w  r10,r0
    sts     macl,r10                ! 7 px/dB (25 dB = 175 px)
    mov.l   .Lyellow_color,r5
    bsr     .Lleft_bar
    mov     r10,r11
! COMP baseline + 5/10/15/20/25 dB ticks (35,70,105,140,175).
    mov.l   .Lscale_gray,r5
    mov     #0,r8
    movi20  #176,r10
    bsr     .Lleft_under
    nop
    mov.l   .Lwhite_color,r5
    bsr     .Lcol
    mov     r12,r4
    bsr     .Lleft_tick
    mov     #35,r8
    bsr     .Lleft_tick
    mov     #70,r8
    bsr     .Lleft_tick
    mov     #105,r8
    movi20  #140,r8
    bsr     .Lleft_tick
    nop
    movi20  #175,r8
    bsr     .Lleft_tick
    nop

! --- Row 3: SWR (payload[101], 1.5=65->44px, 2.0=95->65px, 3.0=130->89px) ---
    movi20  #174,r9
    mova    .Lstr_swr,r0
    bsr     .Lmeter_label
    mov     r0,r7
    bsr     .Lleft_track
    nop
    mov     r13,r0
    add     #101,r0
    mov.b   @r0,r10
    extu.b  r10,r10
    movi20  #176,r0
    mulu.w  r10,r0
    sts     macl,r10
    shlr8   r10                     ! 0..175 px
! Split bar: 0..89 px cyan (SWR 1.0..3.0), 89..w red (SWR > 3.0).
    mov     r10,r11
    mov     #89,r0
    cmp/gt  r0,r11
    bf      .Lswr_cyan_only
    mov.l   .Lcyan_color,r5
    bsr     .Lleft_bar
    mov     #89,r11
! Red upper segment (x = 38+89 .. 38+r10-1).
    mov.l   .Lred_color,r5
    bsr     .Lcol
    mov     r12,r4
    mov     #127,r5                 ! 38 + 89
    mov     r9,r6
    add     #1,r6
    mov     #37,r7
    add     r10,r7
    mov     r9,r0
    add     #6,r0
    bsr     .Lfill_rect
    nop
    bra     .Lswr_scale
    nop
.Lswr_cyan_only:
    mov.l   .Lcyan_color,r5
    bsr     .Lleft_bar
    nop
.Lswr_scale:
    mov.l   .Lscale_gray,r5
    mov     #0,r8
    bsr     .Lleft_under
    mov     #89,r10
    mov.l   .Lred_color,r5
    mov     #89,r8
    bsr     .Lleft_under
    mov     #87,r10
    mov.l   .Lwhite_color,r5
    bsr     .Lcol
    mov     r12,r4
    bsr     .Lleft_tick
    mov     #44,r8                  ! SWR 1.5
    bsr     .Lleft_tick
    mov     #65,r8                  ! SWR 2.0
    bsr     .Lleft_tick
    mov     #89,r8                  ! SWR 3.0

! --- Row 4: ID (payload[104], 0..255) ---
    movi20  #186,r9
    mova    .Lstr_id,r0
    bsr     .Lmeter_label
    mov     r0,r7
    bsr     .Lleft_track
    nop
    mov     r13,r0
    add     #104,r0
    mov.b   @r0,r10
    extu.b  r10,r10
    movi20  #176,r0
    mulu.w  r10,r0
    sts     macl,r10
    shlr8   r10
    mov.l   .Lid_color,r5
    bsr     .Lleft_bar
    mov     r10,r11
    mov.l   .Lscale_gray,r5
    mov     #0,r8
    movi20  #176,r10
    bsr     .Lleft_under
    nop
    mov.l   .Lwhite_color,r5
    bsr     .Lcol
    mov     r12,r4
    bsr     .Lleft_tick
    mov     #35,r8
    bsr     .Lleft_tick
    mov     #70,r8
    bsr     .Lleft_tick
    mov     #105,r8
    movi20  #140,r8
    bsr     .Lleft_tick
    nop
    movi20  #175,r8
    bsr     .Lleft_tick
    nop

! --- Right Top Box: VD 10-16V (x=220..315, y=138..166) ---
    movi20  #138,r8
    movi20  #166,r9
    bsr     .Ldraw_rbox
    nop
    mov.l   .Lwhite_color,r5
    bsr     .Lcol
    mov     r12,r4
    movi20  #224,r5
    movi20  #141,r6
    mova    .Lstr_vd,r0
    bsr     .Ldraw_text
    mov     r0,r7
! VD track (x=225..310, y=153..159, width 86 px).
    movi20  #153,r9
    bsr     .Lright_track
    nop
! Map VDD (payload[105], 141=10.0V .. 226=16.0V) -> 0..86 px (1:1).
    mov     r13,r0
    add     #105,r0
    mov.b   @r0,r10
    extu.b  r10,r10
    movi20  #141,r0                 ! 10.0V
    sub     r0,r10
    cmp/pz  r10
    bt      .Lvd_lo_ok
    mov     #0,r10
.Lvd_lo_ok:
    mov     #86,r0
    cmp/gt  r0,r10
    bf      .Lvd_hi_ok
    mov     r0,r10
.Lvd_hi_ok:
    mov.l   .Lcyan_color,r5
    mov     #21,r0                  ! <11.5V warning
    cmp/ge  r0,r10
    bt      .Lvd_col_ok
    mov.l   .Lred_color,r5
.Lvd_col_ok:
    bsr     .Lright_bar
    mov     r10,r11
! VD underline: 0..21 px red (10..11.5V), 21..86 px gray.
    mov.l   .Lred_color,r5
    mov     #0,r8
    bsr     .Lright_under
    mov     #21,r10
    mov.l   .Lscale_gray,r5
    mov     #21,r8
    bsr     .Lright_under
    mov     #65,r10

! --- Right Bottom Box: PA TEMP (x=220..315, y=169..197) ---
    movi20  #169,r8
    movi20  #197,r9
    bsr     .Ldraw_rbox
    nop
    mov.l   .Lwhite_color,r5
    bsr     .Lcol
    mov     r12,r4
    movi20  #224,r5
    movi20  #172,r6
    mova    .Lstr_tmp,r0
    bsr     .Ldraw_text
    mov     r0,r7
! Show the ADC for diagnostics. A zero reading has no calibrated temperature.
    mov     r13,r0
    add     #115,r0
    mov.b   @r0,r10
    extu.b  r10,r10
    tst     r10,r10
    bt      .Ltmp_unavailable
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
    bra     .Ltmp_text
    nop
.Ltmp_unavailable:
    mov     #45,r0
    mov.b   r0,@r15
    mov.b   r0,@(1,r15)
.Ltmp_text:
    mov     #0,r0
    mov.b   r0,@(2,r15)
    mov.l   .Lscale_gray,r5
    bsr     .Lcol
    mov     r12,r4
    movi20  #294,r5
    movi20  #172,r6
    bsr     .Ldraw_text
    mov     r15,r7

.Lrestore_color:
    mov     #0,r1
    mov.b   r1,@(AF_DY,r13)
    mov     #0,r5
    mov     #0,r6
    bsr     .Lset_brush
    mov     r12,r4
    mov.l   @(4,r15),r5
    bsr     .Lcol
    mov     r12,r4
    mov     #1,r0
    add     #16,r15
    movmu.l @r15+,r8
    rts/n

    .balign 4
.Lscale_gray:         .long 0x00607080
.Lwhite_color:        .long 0x00e8f0f8
.Lcyan_color:         .long 0x0030b8ff
.Lorange_color:       .long 0x00ff8820
.Lyellow_color:       .long 0x00ffcc30
.Lid_color:           .long 0x00b8e8ff
.Lred_color:          .long 0x00ff3838
.Lstr_po:             .asciz "PO"
    .balign 4
.Lstr_alc:            .asciz "ALC"
    .balign 4
.Lstr_cmp:            .asciz "CMP"
    .balign 4
.Lstr_swr:            .asciz "SWR"
    .balign 4
.Lstr_id:             .asciz "ID"
    .balign 4
.Lstr_vd:             .asciz "VD 10-16V"
    .balign 4
.Lstr_tmp:            .asciz "TMP"
    .balign 4

! ==================== HELPERS ====================
.Lcol:
    mov.l   .Lset_color,r0
    jmp     @r0
    nop
.Lset_brush:
    mov.l   .Lbrush_fn,r0
    jmp     @r0
    nop

! Draw line (r5=x1, r6=y1) -> (r7=x2, r0=y2) using current color.
.Ldraw_line:
    mov.b   @(AF_DY,r13),r1
    add     r1,r6
    add     r1,r0
    sts.l   pr,@-r15
    mov.l   r7,@-r15
    mov.l   r0,@-r15
    mov     r12,r4
    mov.l   .Lmove_to,r0
    jsr/n   @r0
    mov     r12,r4
    mov.l   @r15+,r6                ! y2
    mov.l   @r15+,r5                ! x2
    mov.l   .Lline_to,r0
    jsr/n   @r0
    lds.l   @r15+,pr
    rts/n

! Draw 8px transparent text at (r5=x, r6=y), r7=char*, using current color.
.Ldraw_text:
    mov.b   @(AF_DY,r13),r1
    add     r1,r6
    sts.l   pr,@-r15
    mov.l   r5,@-r15
    mov.l   r6,@-r15
    mov.l   r7,@-r15
    mov     #3,r4                   ! font_id 3 = 8 px smallest font
    mov.l   .Lget_font,r0
    jsr/n   @r0
    mov     r0,r5
    mov     r12,r4
    mov.l   .Lload_font,r0
    jsr/n   @r0
    mov     r0,r5
    mov     r12,r4
    mov.l   .Lset_font,r0
    jsr/n   @r0
    mov     #-1,r5                  ! transparent background
    mov     #-1,r6
    mov     r12,r4
    mov.l   .Lbrush_fn,r0
    jsr/n   @r0
    mov.l   @(4,r15),r6             ! y
    mov.l   @(8,r15),r5             ! x
    mov     r12,r4
    mov.l   .Lmove_to,r0
    jsr/n   @r0
    mov.l   @r15+,r5                ! str
    mov     r12,r4
    mov.l   .Ldraw_str,r0
    jsr/n   @r0
    add     #8,r15                  ! pop x, y
    mov     #0,r5                   ! restore solid brush (0, 0)
    mov     #0,r6
    mov     r12,r4
    mov.l   .Lbrush_fn,r0
    jsr/n   @r0
    lds.l   @r15+,pr
    rts/n

.Lmeter_label:
    sts.l   pr,@-r15
    mov.l   r7,@-r15
    mov.l   .Lwhite_hlp,r5
    bsr     .Lcol
    mov     r12,r4
    mov     #4,r5
    mov     r9,r6
    mov.l   @r15+,r7
    bsr     .Ldraw_text
    nop
    lds.l   @r15+,pr
    rts/n

! Left-column bar helpers (r9=row_y, x=38..213 width 176).
.Lleft_track:
    sts.l   pr,@-r15
    mov.l   .Ltrack_color,r5
    bsr     .Lcol
    mov     r12,r4
    mov     #38,r5
    mov     r9,r6
    add     #1,r6
    movi20  #213,r7
    mov     r9,r0
    add     #6,r0
    bsr     .Lfill_rect
    nop
    lds.l   @r15+,pr
    rts/n

! r5=color, r9=row_y, r11=width (0..176).
.Lleft_bar:
    sts.l   pr,@-r15
    movi20  #176,r0
    cmp/gt  r0,r11
    bf      .Llb_ok
    mov     r0,r11
.Llb_ok:
    tst     r11,r11
    bt      .Llb_done
    bsr     .Lcol
    mov     r12,r4
    mov     #38,r5
    mov     r9,r6
    add     #1,r6
    mov     #37,r7
    add     r11,r7
    mov     r9,r0
    add     #6,r0
    bsr     .Lfill_rect
    nop
.Llb_done:
    lds.l   @r15+,pr
    rts/n

! r5=color, r8=x_offset (0..175), r9=row_y, r10=width.
.Lleft_under:
    sts.l   pr,@-r15
    bsr     .Lcol
    mov     r12,r4
    mov     #38,r5
    add     r8,r5
    mov     r9,r6
    add     #8,r6
    mov     r5,r7
    add     r10,r7
    add     #-1,r7
    mov     r6,r0
    bsr     .Lfill_rect
    nop
    lds.l   @r15+,pr
    rts/n

! r8=x_offset (0..175), r9=row_y, current color.
.Lleft_tick:
    sts.l   pr,@-r15
    mov     #38,r5
    add     r8,r5
    mov     r9,r6
    add     #8,r6
    mov     r5,r7
    mov     r6,r0
    add     #1,r0
    bsr     .Lfill_rect
    nop
    lds.l   @r15+,pr
    rts/n

! Right-column framed box (r8=top, r9=bottom, x=220..315).
.Ldraw_rbox:
    sts.l   pr,@-r15
    mov.l   .Lbox_color,r5
    bsr     .Lcol
    mov     r12,r4
    movi20  #220,r5
    mov     r8,r6
    movi20  #315,r7
    bsr     .Ldraw_line
    mov     r8,r0                   ! top
    movi20  #220,r5
    mov     r9,r6
    movi20  #315,r7
    bsr     .Ldraw_line
    mov     r9,r0                   ! bottom
    movi20  #220,r5
    mov     r8,r6
    movi20  #220,r7
    bsr     .Ldraw_line
    mov     r9,r0                   ! left
    movi20  #315,r5
    mov     r8,r6
    movi20  #315,r7
    bsr     .Ldraw_line
    mov     r9,r0                   ! right
    lds.l   @r15+,pr
    rts/n

! Right-column bar helpers (r9=bar_y, x=225..310 width 86).
.Lright_track:
    sts.l   pr,@-r15
    mov.l   .Ltrack_color,r5
    bsr     .Lcol
    mov     r12,r4
    movi20  #225,r5
    mov     r9,r6
    movi20  #310,r7
    mov     r9,r0
    add     #5,r0
    bsr     .Lfill_rect
    nop
    lds.l   @r15+,pr
    rts/n

.Lright_bar:
    sts.l   pr,@-r15
    tst     r11,r11
    bt      .Lrb_done
    bsr     .Lcol
    mov     r12,r4
    movi20  #225,r5
    mov     r9,r6
    mov     r5,r7
    add     r11,r7
    add     #-1,r7
    mov     r9,r0
    add     #5,r0
    bsr     .Lfill_rect
    nop
.Lrb_done:
    lds.l   @r15+,pr
    rts/n

.Lright_under:
    sts.l   pr,@-r15
    bsr     .Lcol
    mov     r12,r4
    movi20  #225,r5
    add     r8,r5
    mov     r9,r6
    add     #7,r6
    mov     r5,r7
    add     r10,r7
    add     #-1,r7
    mov     r6,r0
    bsr     .Lfill_rect
    nop
    lds.l   @r15+,pr
    rts/n

.Lnibble_hex:
    mov     #10,r1
    cmp/ge  r1,r0
    bt      .Lhex_a
    add     #0x30,r0
    rts/n
.Lhex_a:
    add     #0x37,r0
    rts/n

.Ldraw_hline:
    mov     #16,r5
    mov     r8,r6
    movi20  #302,r7
    mov     r8,r0
.Lfill_rect:
    mov.b   @(AF_DY,r13),r1
    add     r1,r6
    add     r1,r0
    sts.l   pr,@-r15
    add     #-16,r15
    mov.l   r0,@r15
    mov     r15,r4
    add     #8,r4
    mov.l   .Lrect,r0
    jsr/n   @r0
    mov     r12,r4
    mov     r15,r5
    add     #8,r5
    mov.l   .Lfill,r0
    jsr/n   @r0
    add     #16,r15
    lds.l   @r15+,pr
    rts/n

.Lclamp_x:
    mov     #16,r1
    cmp/ge  r1,r0
    bt      .Lcx_hi
    mov     r1,r0
.Lcx_hi:
    movi20  #302,r1
    cmp/gt  r1,r0
    bf      .Lcx_done
    mov     r1,r0
.Lcx_done:
    rts/n

.Lhz_to_x:
    cmp/pz  r0
    bt      .Lhz_lo_ok
    mov     #0,r0
.Lhz_lo_ok:
    movi20  #4500,r1
    cmp/gt  r1,r0
    bf      .Lhz_hi_ok
    mov     r1,r0
.Lhz_hi_ok:
    movi20  #262,r1
    muls.w  r1,r0
    sts     macl,r0
    shlr8   r0
    shlr2   r0
    shlr2   r0
    add     #16,r0
    bra     .Lclamp_x
    nop

    .balign 4
.Lwhite_hlp:          .long 0x00e8f0f8
.Ltrack_color:        .long 0x0018222c
.Lbox_color:          .long 0x00788898
.Lbrush_fn:           .long 0x0c02886c
.Lset_color:          .long 0x0c0288b0
.Lmove_to:            .long 0x0c028780
.Lline_to:            .long 0x0c055720
.Lget_font:           .long 0x0c037314
.Lload_font:          .long 0x0c0289ac
.Lset_font:           .long 0x0c028898
.Ldraw_str:           .long 0x0c025c8c
.Lrect:               .long 0x0c03740c
    .equ GD_FILL, 0x0c025b1c
.Lfill:               .long GD_FILL

    .include "tft_af_waterfall.s"
    .include "tft_af_menu.s"
