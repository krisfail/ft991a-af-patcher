! SPDX-License-Identifier: CC0-1.0
! CW decoder, SWR sweep import and the TUNE/SWEEP buttons for TFT 02.00.  Linked at 0x0C268520.
!
! Fixed entry table (verified by tft_af_patch.py):
!   +0  frame(R1=AF frame + 86): CW key bits (tools/cw_model.py Decoder) or the sweep block.  Keeps R1, R5.
!   +4  touch(R4=x, R5=y) on the SWR screen: R0=1 when used.  Keeps R1, R2.
!   +8  touch released.  Keeps R1, R2.
!   +12 sweep points(R3=SWR points): R0=1 while a sweep owns the plot
!   +16 buttons(R12=surface, R13=payload)
!   +20 CW screen(R12=surface, R13=payload)
    .equ SWEEP, 0x0c2681c2          ! copy of MAIN 0xFFB910: mode, points measured, first and step (u32 Hz), SWR[31]
    .equ BUTTON_DOWN, 0x0c2681c0
    .equ TX_ENABLE, 0x0c2681c1      ! MENU "TX TUNE" (tft_af_menu.s): 0 hides and disables TUNE and SWEEP
    .equ CW_STATE, 0x0c2692e0       ! see .Lcw_load
    .equ CW_POS, CW_STATE + 12      ! characters shown
    .equ CW_STATUS, CW_STATE + 13   ! 0 nothing yet, 1 decoding, 2 not CW, 3 the DSP sends no key bits
    .equ CW_TEXT, 0x0c269300
    .equ CW_COLUMNS, 38
    .equ CW_CELLS, 3 * CW_COLUMNS
    .equ CW_HISTORY, 224
    .text
    .balign 4
    .global tft_cw_frame
    .global tft_cw_touch
    .global tft_cw_release
    .global tft_cw_sweep
    .global tft_cw_buttons
    .global tft_cw_screen
tft_cw_frame:
    bra     .Lframe
    nop
tft_cw_touch:
    bra     .Ltouch
    nop
tft_cw_release:
    bra     .Lrelease
    nop
tft_cw_sweep:
    bra     .Lsweep_points
    nop
tft_cw_buttons:
    bra     .Lbuttons
    nop
tft_cw_screen:
    bra     .Lscreen
    nop

! ==================== FRAMES ====================
.Lframe:
    movmu.l r8,@-r15
    mov.l   r1,@-r15
    mov.l   r5,@-r15
    mov.l   .Lsweep_buffer,r3
    mov     r1,r0
    add     #-1,r0
    mov.b   @r0,r0
    cmp/eq  #2,r0
    bt      .Lmeter_frame
    mov     #0,r0
    mov.b   r0,@r3                  ! audio again: no sweep
    mov.b   @(4,r1),r0              ! receive mode in the high nibble
    and     #0xf0,r0
    cmp/eq  #0x20,r0
    bt      .Lcw_frame
    cmp/eq  #0x70,r0
    bt      .Lcw_frame
.Lnot_cw:
    bra     .Lset_status
    mov     #2,r0

.Lmeter_frame:
    mov     #0,r2
    movi20  #270,r0
    mov.b   @(r0,r1),r8             ! bit 7: transmitting
    mov     r1,r4
    add     #10,r4
    mov     #41,r7
.Lcopy_sweep:
    mov.b   @r4+,r0
    mov.b   r0,@r3
    dt      r7
    bf/s    .Lcopy_sweep
    add     #1,r3
    mov.l   .Lsweep_buffer,r3
    mov.b   @(1,r3),r0
    and     #31,r0                  ! never more than the plot holds
    mov.b   r0,@(1,r3)
    cmp/pz  r8
    bf      .Lflush
    mov.b   @r3,r0
    tst     r0,r0
    bt      .Lnot_cw                ! FM or C4FM
    bra     .Lframe_done
    nop
! Transmitting: finish the character and the word.
.Lflush:
    mov.l   .Lcw_state,r6
    mov.w   @r6,r0
    tst     r0,r0
    bf      .Lflush_started
    bra     .Lframe_done
    nop
.Lflush_started:
    bsr     .Lcw_load
    nop
    mov     r11,r0
    cmp/eq  #1,r0
    bt      .Lflush_word
    bsr     .Lput_code
    nop
.Lflush_word:
    tst     r13,r13
    bf      .Lflush_store
    bsr     .Lput
    mov     #0x20,r0
.Lflush_store:
    bsr     .Lcw_reset
    mov     #1,r13
    bsr     .Lcw_store
    nop
    bra     .Lframe_done
    nop

! PCM bit 0, MSB first: magic (16), block counter (16), key history (224, oldest first).
.Lcw_frame:
    mov     r1,r4
    add     #5,r4
    mov     #32,r7
.Lcw_header:
    mov.b   @r4+,r2
    shlr    r2
    rotcl   r3
    dt      r7
    bf      .Lcw_header
    mov     r3,r0
    shlr16  r0
    movi20  #0xc5a3,r2
    cmp/eq  r2,r0
    bt      .Lcw_data
    bra     .Lset_status
    mov     #3,r0
.Lcw_data:
    bsr     .Lcw_load
    extu.w  r3,r3
    mov     r3,r5
    sub     r2,r5
    extu.w  r5,r5                   ! new key bits
    mov.l   .Lcw_state,r6
    mov     r3,r0
    mov.w   r0,@(6,r6)
    tst     r8,r8
    bf      .Lcw_started
    movi20  #240,r8                 ! 20 WPM
    mov     #1,r13
    mov     #1,r11
.Lcw_started:
    movi20  #CW_HISTORY,r0
    cmp/hi  r0,r5
    bf      .Lcw_continuous
    mov     r0,r5
    bsr     .Lcw_reset
    nop
    movi20  #CW_HISTORY,r0
.Lcw_continuous:
    sub     r5,r0
    add     r0,r4
    tst     r5,r5
    bt      .Lcw_decoded
.Lcw_bit:
    mov.b   @r4+,r0
    and     #1,r0
    cmp/eq  r0,r10
    bt      .Lcw_same
! A level change counts once it has lasted a third of a dot (two bits at least).
    add     #1,r12
    mov     r0,r3
    mov     r8,r1
    mov     #48,r0
    divu    r0,r1
    mov     #2,r0
    cmp/hs  r0,r1
    bt      .Lcw_threshold
    mov     r0,r1
.Lcw_threshold:
    cmp/hs  r1,r12
    bf      .Lcw_next
    mov     r9,r2
    mov     r12,r9
    mov     r3,r10
    mov     #0,r12
    tst     r10,r10
    bf      .Lcw_next
    bsr     .Lcw_mark
    nop
    bra     .Lcw_next
    nop
.Lcw_same:
    add     #1,r9
    add     r12,r9
    mov     #0,r12
    movi20  #2000,r0
    cmp/hi  r0,r9
    bf      .Lcw_run
    mov     r0,r9
.Lcw_run:
    tst     r10,r10
    bf      .Lcw_next
    mov     r11,r0
    cmp/eq  #1,r0
    bt      .Lcw_word
    bsr     .Lcw_gap
    mov     #2,r0
    bf      .Lcw_word
    bsr     .Lput_code
    nop
.Lcw_word:
    tst     r13,r13
    bf      .Lcw_next
    bsr     .Lcw_gap
    mov     #5,r0
    bf      .Lcw_next
    bsr     .Lput
    mov     #0x20,r0
    mov     #1,r13
.Lcw_next:
    dt      r5
    bf      .Lcw_bit
.Lcw_decoded:
    bsr     .Lcw_store
    nop
! The spectrum must not see the key bits.
    mov.l   @(4,r15),r4
    add     #5,r4
    movi20  #256,r7
    mov     #-2,r2
.Lcw_clear:
    mov.b   @r4,r0
    and     r2,r0
    mov.b   r0,@r4
    dt      r7
    bf/s    .Lcw_clear
    add     #1,r4
    mov     #1,r0
.Lset_status:
    mov.l   .Lcw_status,r3
    mov.b   r0,@r3
.Lframe_done:
    mov.l   @r15+,r5
    mov.l   @r15+,r1
    movmu.l @r15+,r8
    rts/n

! T = the space so far has lasted R0 dots.
.Lcw_gap:
    mov     r8,r1
    mulr    r0,r1
    mov     r9,r0
    shll2   r0
    shll2   r0
    cmp/hs  r1,r0
    rts/n

! R8 dot (1/16 bit), R9 run (bits), R14 last mark, R2 counter, R10 key, R11 code, R12 pending, R13 space written
.Lcw_load:
    mov.l   .Lcw_state,r6
    mov.w   @r6+,r8
    mov.w   @r6+,r9
    mov.w   @r6+,r14
    mov.w   @r6+,r2
    mov.b   @r6+,r10
    mov.b   @r6+,r11
    mov.b   @r6+,r12
    mov.b   @r6+,r13
    extu.w  r14,r14
    extu.w  r2,r2
    extu.b  r11,r11
    rts/n
.Lcw_store:
    mov.l   .Lcw_state,r6
    add     #12,r6
    mov.b   r13,@-r6
    mov.b   r12,@-r6
    mov.b   r11,@-r6
    mov.b   r10,@-r6
    add     #-2,r6                  ! the counter is already stored
    mov.w   r14,@-r6
    mov.w   r9,@-r6
    mov.w   r8,@-r6
    rts/n
.Lcw_reset:
    mov     #0,r9
    mov     #0,r10
    mov     #1,r11
    mov     #0,r12
    rts/n

! A mark of R2 bits ended.
.Lcw_mark:
    shll2   r2
    shll2   r2
    mov     r14,r1                  ! shorter
    mov     r2,r3                   ! longer
    cmp/hs  r1,r3
    bt      .Lmark_sorted
    mov     r2,r1
    mov     r14,r3
.Lmark_sorted:
    mov     r2,r14
    mov     r1,r0
    shll    r0
    cmp/hs  r0,r3
    bf      .Lmark_alone
    shll    r0
    add     r1,r0
    cmp/hi  r0,r3
    bt      .Lmark_alone
    mov     r1,r0                   ! a dot and a dash side by side
    add     r3,r0
    shlr2   r0
    sub     r8,r0
    shar    r0
    bra     .Lmark_dash
    add     r0,r8
.Lmark_alone:
    mov     r2,r0
    shll    r0
    cmp/hs  r8,r0
    bt      .Lmark_slow
    bra     .Lmark_dash             ! much faster than believed
    mov     r2,r8
.Lmark_slow:
    mov     r8,r0
    shll2   r0
    add     r8,r0
    cmp/hi  r0,r2
    bf      .Lmark_dash
    mov     r2,r8                   ! much slower
    mov     #3,r0
    divu    r0,r8
.Lmark_dash:
    mov     r8,r0
    shll    r0
    cmp/hs  r0,r2
    movt    r1
    mov     #64,r0
    cmp/hs  r0,r8
    bt      .Lmark_not_low
    mov     r0,r8
.Lmark_not_low:
    movi20  #1200,r0
    cmp/hi  r0,r8
    bf      .Lmark_not_high
    mov     r0,r8
.Lmark_not_high:
    movi20  #128,r0
    cmp/hs  r0,r11
    bt      .Lmark_long
    shll    r11
    or      r1,r11
    rts/n
.Lmark_long:
    movi20  #255,r11
    rts/n

! Write the character for code R11 / the character R0.  Change R0-R3, R6, R7.
.Lput_code:
    mov     #0x2a,r0
    movi20  #128,r1
    cmp/hs  r1,r11
    bt      .Lput_known
    mov.l   .Lcw_table,r1
    mov     r11,r0
    mov.b   @(r0,r1),r0
.Lput_known:
    mov     #1,r11
    mov     #0,r13
.Lput:
    mov.l   .Lcw_text,r2
    mov.l   .Lcw_pos,r6
    mov.b   @r6,r1
    extu.b  r1,r1
    movi20  #CW_CELLS,r3
    cmp/hs  r3,r1
    bf      .Lput_room
    mov     r2,r3                   ! full: scroll one line
    add     #CW_COLUMNS,r3
    mov     #CW_CELLS - CW_COLUMNS,r7
    mov.l   r2,@-r15
.Lput_scroll:
    mov.b   @r3+,r1
    mov.b   r1,@r2
    dt      r7
    bf/s    .Lput_scroll
    add     #1,r2
    mov     #CW_COLUMNS,r7
    mov     #0,r1
.Lput_blank:
    mov.b   r1,@r2
    dt      r7
    bf/s    .Lput_blank
    add     #1,r2
    mov.l   @r15+,r2
    mov     #CW_CELLS - CW_COLUMNS,r1
.Lput_room:
    add     r1,r2
    mov.b   r0,@r2
    add     #1,r1
    mov.b   r1,@r6
    rts/n

    .balign 4
.Lsweep_buffer: .long SWEEP
.Lcw_state:     .long CW_STATE
.Lcw_status:    .long CW_STATUS
.Lcw_pos:       .long CW_POS
.Lcw_text:      .long CW_TEXT
.Lcw_table:     .long 0x0c268520 + .Lmorse - tft_cw_frame

! ==================== TUNE / SWEEP ====================
! The buttons are touch codes 5 and 6; MAIN (tools/main_tune.asm) starts on a long press and stops on any key.
.Ltouch:
    mov.l   r1,@-r15
    mov.l   r2,@-r15
    sts.l   pr,@-r15
    mov.l   .Ltouch_sweep,r1
    mov.b   @r1,r0
    mov     #5,r1
    add     #-1,r0
    extu.b  r0,r0
    mov     #2,r2
    cmp/hs  r2,r0
    bf      .Ltouch_send            ! running: the whole panel is a stop button
    mov.l   .Ltx_enable,r2
    mov.b   @r2,r0
    tst     r0,r0
    bt      .Ltouch_done            ! R0=0: the tap changes the screen
    movi20  #254,r0
    cmp/hs  r0,r4
    movt    r0
    bf      .Ltouch_done
    movi20  #167,r0
    cmp/hs  r0,r5
    bf      .Ltouch_send
    mov     #6,r1
.Ltouch_send:
    mov.l   .Lbutton_down,r2
    mov     #1,r0
    mov.b   r0,@r2
    mov     #1,r4
    mov.l   .Lsend_touch,r0
    jsr     @r0
    mov     r1,r5
    mov     #1,r0
.Ltouch_done:
    lds.l   @r15+,pr
    mov.l   @r15+,r2
    mov.l   @r15+,r1
    rts/n
.Lrelease:
    mov.l   r1,@-r15
    mov.l   r2,@-r15
    sts.l   pr,@-r15
    mov.l   .Lbutton_down,r2
    mov.b   @r2,r0
    tst     r0,r0
    bt      .Ltouch_done
    mov     #0,r4
    mov.b   r4,@r2
    mov.l   .Lsend_touch,r0
    jsr     @r0
    mov     #0,r5
    bra     .Ltouch_done
    nop

.Lsweep_points:
    mov.l   .Ltouch_sweep,r1
    mov.b   @r1,r0
    add     #-2,r0
    extu.b  r0,r0
    mov     #2,r2
    cmp/hs  r2,r0
    bt      .Lsweep_none            ! only modes 2 and 3
    mov.b   @(1,r1),r0
    mov     r0,r7
    mov     r1,r2
    add     #2,r2
    mov.l   @r2+,r5                 ! first
    mov.l   @r2+,r6                 ! step
    mov     r3,r4
    add     #16,r4
    mov     #0,r1
    tst     r7,r7
    bt      .Lsweep_store
.Lsweep_loop:
    mov.b   @r2+,r0
    tst     r0,r0
    bt      .Lsweep_skip            ! no usable reading
    mov.l   r5,@r4
    mov.b   r0,@(4,r4)
    add     #8,r4
    add     #1,r1
.Lsweep_skip:
    dt      r7
    bf/s    .Lsweep_loop
    add     r6,r5
.Lsweep_store:
    mov.b   r1,@r3
    mov     #1,r0
    rts/n
.Lsweep_none:
    mov     #0,r0
    rts/n

.Lbuttons:
    movmu.l r8,@-r15
    mov.l   .Ltouch_sweep,r1
    mov.b   @r1,r8                  ! mode
    mov     r8,r0
    add     #-1,r0
    extu.b  r0,r0
    mov     #2,r2
    cmp/hs  r2,r0
    bf      .Lbuttons_shown         ! running: always offer STOP
    mov.l   .Ltx_enable,r2
    mov.b   @r2,r0
    tst     r0,r0
    bt      .Lbuttons_done
.Lbuttons_shown:
    mov     #1,r9                   ! button
    movi20  #139,r10
    mova    .Lbutton_text,r0
    mov     r0,r11
.Lbutton:
    mov.l   .Lbutton_color,r5
    cmp/eq  r8,r9
    bf      .Lbutton_fill
    mov.l   .Lstop_color,r5
.Lbutton_fill:
    mov.l   .Lx_color,r2
    jsr     @r2
    mov     r12,r4
    movi20  #254,r5
    mov     r10,r6
    movi20  #314,r7
    mov     r10,r0
    add     #26,r0
    mov.l   .Lx_fill,r2
    jsr/n   @r2
    mov.l   .Lwhite,r5
    mov.l   .Lx_color,r2
    jsr     @r2
    mov     r12,r4
    mov     r11,r7
    movi20  #266,r5
    mov     r10,r6
    add     #-2,r6
    mov.l   .Lx_text,r2
    jsr/n   @r2
    movi20  #256,r5
    mov     r10,r6
    add     #11,r6
    mova    .Lhold_text,r0
    cmp/eq  r8,r9
    bf      .Lbutton_hint
    mova    .Lstop_text,r0
.Lbutton_hint:
    mov     r0,r7
    mov.l   .Lx_text,r2
    jsr/n   @r2
    add     #8,r11
    add     #30,r10
    mov     r9,r0
    cmp/eq  #2,r0
    bf/s    .Lbutton
    add     #1,r9
.Lbuttons_done:
    movmu.l @r15+,r8
    rts/n

! ==================== CW SCREEN ====================
.Lscreen:
    movmu.l r8,@-r15
    add     #-40,r15
    mov.l   .Lwhite,r5
    mov.l   .Lx_color,r2
    jsr     @r2
    mov     r12,r4
    mov.l   .Lscreen_status,r1
    mova    .Lcw_messages,r0
    mov.b   @r1,r1
    shll2   r1
    shll2   r1
    shll    r1
    add     r1,r0
    mov     r0,r7
    mov     #8,r5
    movi20  #138,r6
    mov.l   .Lx_text,r2
    jsr/n   @r2
    mov.l   .Lscreen_status,r1
    mov.b   @r1,r0
    cmp/eq  #1,r0
    bf      .Lscreen_text
    mov.l   .Lscreen_state,r1
    mov.w   @r1,r1                  ! dot
    movi20  #4800,r2
    mov     r1,r0
    divu    r0,r2
    mov     r2,r0
    mov     #0,r1
    movi20  #266,r5
    movi20  #138,r6
    mov.l   .Lwpm,r7
    mov.l   .Lx_number,r2
    jsr/n   @r2
.Lscreen_text:
    mov.l   .Ltext_color,r5
    mov.l   .Lx_color,r2
    jsr     @r2
    mov     r12,r4
    mov.l   .Lscreen_cells,r8
    movi20  #152,r9
    mov     #3,r10
.Lscreen_line:
    mov     r15,r1
    mov     #CW_COLUMNS,r3
.Lscreen_copy:
    mov.b   @r8+,r0
    mov.b   r0,@r1
    dt      r3
    bf/s    .Lscreen_copy
    add     #1,r1
    mov     #0,r0
    mov.b   r0,@r1
    mov     #8,r5
    mov     r9,r6
    mov     r15,r7
    mov.l   .Lx_text,r2
    jsr/n   @r2
    add     #14,r9
    dt      r10
    bf      .Lscreen_line
    add     #40,r15
    movmu.l @r15+,r8
    rts/n

    .balign 4
.Ltouch_sweep:  .long SWEEP
.Lbutton_down:  .long BUTTON_DOWN
.Ltx_enable:    .long TX_ENABLE
.Lsend_touch:   .long 0x0c01bbe8    ! (R4: 1 pressed, 0 released; R5=code), as the stock touch keys
.Lbutton_color: .long 0x00204870
.Lstop_color:   .long 0x00c02020
.Lwhite:        .long 0x00e8f0f8
.Ltext_color:   .long 0x00ffd060
.Lscreen_status: .long CW_STATUS
.Lscreen_state: .long CW_STATE
.Lscreen_cells: .long CW_TEXT
.Lwpm:          .ascii " WPM"
.Lx_color:      .long 0x0c261020
.Lx_fill:       .long 0x0c261024
.Lx_text:       .long 0x0c261028
.Lx_number:     .long 0x0c26102c
.Lbutton_text:  .asciz "TUNE\0\0\0"
                .asciz "SWEEP\0\0"
.Lstop_text:    .asciz " STOP"
    .balign 4
.Lhold_text:    .asciz "HOLD 1S"
.Lcw_messages:                      ! 32 bytes each
    .asciz  "CW: WAITING FOR AUDIO\0\0\0\0\0\0\0\0\0\0"
    .asciz  "CW DECODER\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0"
    .asciz  "CW: SELECT CW MODE\0\0\0\0\0\0\0\0\0\0\0\0\0"
    .asciz  "CW: NO KEY DATA (OLD DSP)\0\0\0\0\0\0"
! Elements after a leading 1 bit, dot 0, dash 1 (tools/cw_model.py TABLE)
.Lmorse:        .ascii "**ETIANMSURWDKGOHVF*L*PJBXCYZQ**54*3***2**+****16=/*****7***8*90*****#******?********.****@******-*****************,************"
    .balign 4
