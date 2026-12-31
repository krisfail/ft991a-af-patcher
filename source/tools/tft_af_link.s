! SPDX-License-Identifier: CC0-1.0
! TFT 02.00. The stock wire parser has already accepted a complete frame.
! Native 0x72 and all other commands go to the stock handler unchanged.
    .text
    .balign 4
    .global tft_af_set_cmd
    .global tft_af_receive
    .global tft_af_column
    .global tft_af_rf_marker
    .global tft_af_touch
    .global tft_af_softkeys
    .global tft_af_draw_scope
    .global tft_af_draw_menu
    .global tft_af_draw_meter
    .global tft_af_rf_shade
    .global tft_af_state

! Called at 0x0C01ACF2 (before tft_af_receive) with R4=command byte.
! Stock 0x0C01A568 writes R4 into the active screen-command cell 0x0C37D30C,
! which causes the UI dispatcher (0x0C0078FC) to switch to the 0x72 memory-list
! / MENU frame.  Skip that update for private AF frames so the active screen
! remains unchanged.
! Private AF 0x72 uses FF 41 46 01 for audio or FF 41 46 02 for meters only.
! Returns T=1 on match (with R1 advanced to +86), T=0 otherwise.
.Lis_af_frame:
    mov     r4,r0
    cmp/eq  #0x72,r0
    bf      .Lis_af_no
    add     #82,r1
    mov.b   @r1+,r0
    cmp/eq  #-1,r0
    bf      .Lis_af_no
    mov.b   @r1+,r0
    cmp/eq  #0x41,r0
    bf      .Lis_af_no
    mov.b   @r1+,r0
    cmp/eq  #0x46,r0
    bf      .Lis_af_no
    mov.b   @r1+,r0
    cmp/eq  #1,r0
    bt      .Lis_af_no
    cmp/eq  #2,r0
.Lis_af_no:
    rts/n

! R4 points to the common UI body. Byte 8 packs both VFO modes; byte 7
! selects the active VFO/memory. Byte 1 bits 5/6 are part of the C4FM type (MAIN 0x2CBE4), not a
! TX flag; TX frames arrive as meter-only packets. Byte 34 bit 7 selects
! the C4FM status panel. Preserve it separately from analog VFO modes.
.Lsource:
    mov.b   @(7,r4),r0
    and     #3,r0
    shll    r0
    mov     r0,r3
    mov.b   @(1,r4),r0
    tst     #0x60,r0
    movt    r0
    xor     #1,r0
    or      r0,r3
    mov.b   @(34,r4),r0
    and     #0x80,r0
    shlr2   r0
    shlr2   r0
    or      r0,r3
    mov.b   @(8,r4),r0
    rts/n

tft_af_set_cmd:
    sts.l   pr,@-r15
    mov.l   .Lrx_buf,r1
    bsr     .Lis_af_frame
    nop
    lds.l   @r15+,pr
    bt      .Lset_cmd_skip
    mov.l   .Lstock_set_cmd,r0
    jmp     @r0
    nop
.Lset_cmd_skip:
    rts/n

tft_af_receive:
    sts.l   pr,@-r15
    bsr     .Lis_af_frame
    mov     r5,r1
    lds.l   @r15+,pr
    bt      .Lwire_af
    bra     .Lwire_stock
    nop
.Lwire_af:

! Present the frame as 0x40 so the post-dispatch step does not post 0x1006.
    mov.l   .Lcmd_cell,r0
    mov     #0x40,r3
    mov.b   r3,@r0

    mov.b   @(1,r5),r0         ! Normal radio screen only (RX, TX, and CLAR all allowed).
    tst     r0,r0
    bf      .Lwire_drop

    sts.l   pr,@-r15
    mov.l   .Lcw_frame,r0
    jsr/n   @r0                 ! CW key bits, SWR sweep; keeps R1 and R5
    lds.l   @r15+,pr

! Compute the FFT into the private workspace (in-place staging at workspace[0..95])
! without clearing state[0], so a concurrent UI redraw never falls back to the stock
! RF scope while the FFT is running or while the render lock is held.
    mova    .Laf_state,r0
    mov     r0,r2
    mov     r1,r0
    add     #-1,r0
    mov.b   @r0,r0
    cmp/eq  #2,r0
    bt      .Lwire_publish
    mov.b   @(2,r5),r0          ! C4FM type
    tst     #0x60,r0
    bf      .Lwire_publish
    mov.b   @(35,r5),r0         ! C4FM uses a separate audio path
    tst     #0x80,r0
    bf      .Lwire_publish
    mov     r1,r4
    add     #5,r4              ! Skip passband (4B) and sequence (1B) to reach 256 PCM8 samples.
    movi20  #128,r6            ! 1024-byte workspace; also safe as 96-byte magnitude staging.
    add     r2,r6
    mov     r6,r5
    mov.b   @(1153,r2),r7      ! AF-FFT gain, 3 dB per step
    sts.l   pr,@-r15
    mov.l   r2,@-r15
    bsr     .Ltft_af_fft
    mov.l   r1,@-r15
    mov.l   @r15+,r1
    mov.l   @r15+,r2
    lds.l   @r15+,pr

.Lwire_publish:
    mov.b   @(1,r2),r0         ! If UI is currently rendering, keep the published buffer intact.
    tst     r0,r0
    bf      .Lwire_drop
    mov     r1,r4
    sts.l   pr,@-r15
    bsr     .Lsource
    add     #-85,r4            ! frame+86 -> first byte of common body
    lds.l   @r15+,pr
    mov     r0,r7
    mov     r1,r0
    add     #-1,r0
    mov.b   @r0,r0
    cmp/eq  #2,r0
    bf      .Lwire_source_flags
    add     #16,r3             ! mark meter-only packets alongside the UI signature
.Lwire_source_flags:
    mov     r7,r0
    mov.b   @(125,r2),r4
    cmp/eq  r0,r4
    bf      .Lwire_source_changed
    mov.b   @(126,r2),r4
    cmp/eq  r3,r4
    bt      .Lwire_source_ready
.Lwire_source_changed:
    mov.b   r0,@(125,r2)
    mov.b   r3,@(126,r2)
    mov     #1,r0
    mov.b   r0,@(127,r2)       ! clear time history on modulation/VFO/direction change
.Lwire_source_ready:
    mov     r3,r0
    mov     r2,r3
    add     #4,r3              ! Published 96-byte FFT + 4B passband + 17B telemetry.
    tst     #0x19,r0
    bt      .Lwire_fft_bins
    bra     .Lwire_band_fields
    add     #96,r3
.Lwire_fft_bins:
    movi20  #128,r6
    add     r2,r6
    mov     #96,r7
.Lwire_copy_bins:
    mov.b   @r6+,r0
    mov.b   r0,@r3
    dt      r7
    bf/s    .Lwire_copy_bins
    add     #1,r3
.Lwire_band_fields:
    mov     #4,r7
.Lwire_copy_band:
    mov.b   @r1+,r0
    mov.b   r0,@r3
    dt      r7
    bf/s    .Lwire_copy_band
    add     #1,r3
! Advance r1 past sequence (1B) + PCM8 (256B) to frame[347..363] (17B telemetry).
    movi20  #257,r0
    add     r0,r1
    mov     #17,r7
.Lwire_copy_extra:
    mov.b   @r1+,r0
    mov.b   r0,@r3
    dt      r7
    bf/s    .Lwire_copy_extra
    add     #1,r3
    mov     #1,r0
    mov.b   r0,@(124,r2)       ! one waterfall row per published snapshot
    mov     #100,r0            ! Expire after 100 normal-screen redraws without fresh audio.
    mov.b   r0,@r2
    mov.b   @(113,r2),r0       ! CONTOUR width; bit 7 = transmitting
    cmp/pz  r0
    bt/s    .Lwire_tx_store
    mov     #0,r3
    movi20  #-273,r0           ! frame[91..95]: TX frequency (u32, Hz) and raw forward power
    add     r0,r1
    mov     #4,r7
.Lwire_tx_freq:
    mov.b   @r1+,r0
    extu.b  r0,r0
    shll8   r3
    dt      r7
    bf/s    .Lwire_tx_freq
    or      r0,r3
    mov.l   r3,@(1156,r2)      ! one write: the UI may be reading it
    mov.b   @r1,r0
    mov.b   r0,@(1155,r2)
    mov     #25,r3             ! dual meter for 25 redraws (about 1 s) unless renewed
.Lwire_tx_store:
    mov.b   r3,@(1154,r2)
.Lwire_drop:
    rts/n
.Lwire_stock:
    mov.l   .Lstock_receive,r0
    jmp     @r0
    nop

! RF columns must stay off the AF panel even when AF data stops, for example
! while switching modes. The selected native RF screen still draws as stock.
tft_af_column:
    mova    .Laf_state,r0
    mov     r0,r1
    mov.b   @(2,r1),r0
    cmp/eq  #2,r0
    bf      .Lhide_rf
    mov.l   .Lstock_column,r0
    jmp     @r0
    nop

! Only the RF frequency-marker bitmap calls share this stock literal.
tft_af_rf_marker:
    mova    .Laf_state,r0
    mov     r0,r1
    mov.b   @(2,r1),r0
    cmp/eq  #2,r0
    bf      .Lhide_rf
    mov.l   .Lstock_bitmap,r0
    jmp     @r0
    nop
.Lhide_rf:
    mov     #0,r0
    rts/n

! CMT0 timer ISR touch wrapper (0x0C003A08 -> 0x0C01CF70).
! Cycles display_mode (state[2]: 0=AF-FFT, 1=Multi-meter, 2=Stock RF scope, 3=SWR plot, 4=CW decoder) on a
! debounced rising-edge tap inside the unassigned SCP area (x=2..317, y=137..197)
! on normal-screen layouts (Layout 0..2).
! state[121] is an unsigned lockout counter:
!   0       = idle (ready for rising edge)
!   1       = touch held (wait for release)
!   2..200  = post-toggle debounce cooldown (decremented each CMT0 tick)
tft_af_touch:
    sts.l   pr,@-r15
    mov.l   .Lstock_touch,r0
    jsr/n   @r0
    mova    .Laf_state,r0
    mov     r0,r2
    mov     #121,r1
    mov.b   @(r0,r1),r5
    extu.b  r5,r5
    mov     #1,r0
    cmp/hi  r0,r5              ! cooldown active (counter >= 2)?
    bf      .Ltouch_active
    add     #-1,r5
    mov     r2,r0
    bra     .Ltouch_done
    mov.b   r5,@(r0,r1)
.Ltouch_active:
    mov.l   .Llayout_id,r0
    mov.l   @r0,r6
    mov     #13,r0
    cmp/eq  r0,r6              ! MENU layout, with a separate local button
    bt      .Ltouch_read
    mov     #2,r3
    cmp/hi  r3,r6              ! allow Layout 0, 1, 2 (all 4-softkey normal screens)
    bt      .Ltouch_clear
.Ltouch_read:
    mov.l   .Ltouch_hold,r0
    mov.l   @r0,r0
    cmp/pz  r0
    bt      .Ltouch_clear
    mov.l   .Ltouch_state,r3
    mov.l   @r3,r4             ! cur.touched (0/1)
    tst     r4,r4
    bt      .Ltouch_clear
    tst     r5,r5
    bf      .Ltouch_done       ! already saw this press
    mov     r2,r0
    mov     #1,r4
    mov.b   r4,@(r0,r1)        ! mark pressed (lockout=1)
    mov.w   @(4,r3),r4
    extu.w  r4,r4              ! x
    mov.w   @(6,r3),r5
    extu.w  r5,r5              ! y
    mov     #13,r0
    cmp/eq  r0,r6
    bt      .Ltouch_menu
    mov     #2,r0
    cmp/ge  r0,r4
    bf      .Ltouch_done
    mov.w   .Ltouch_xmax,r0
    cmp/gt  r0,r4
    bt      .Ltouch_done
    mov.w   .Ltouch_ymin,r0
    cmp/ge  r0,r5
    bf      .Ltouch_done
    mov.w   .Ltouch_ymax,r0
    cmp/gt  r0,r5
    bt      .Ltouch_done
    mov.b   @(2,r2),r0
    cmp/eq  #3,r0
    bf      .Ltouch_cycle
    mov.l   .Lcw_touch,r0       ! TUNE and SWEEP
    jsr/n   @r0
    tst     r0,r0
    bf      .Ltouch_done
    mov     #3,r0
.Ltouch_cycle:
    add     #1,r0
    cmp/eq  #5,r0
    bf      .Ltouch_store
    mov     #0,r0
.Ltouch_store:
    mov.b   r0,@(2,r2)
.Ltouch_cooldown:
    mov     r2,r0
    mov     #-56,r4            ! 200-tick unsigned debounce lockout
    bra     .Ltouch_done
    mov.b   r4,@(r0,r1)
.Ltouch_menu:
    mov.l   .Lext_menu_touch,r0
    jsr/n   @r0                 ! x, y; R2 = state, R1 = debounce offset (preserved)
    tst     r0,r0
    bf      .Ltouch_cooldown
    bra     .Ltouch_done
    nop
.Ltouch_clear:
    mov.l   .Lcw_release,r0
    jsr/n   @r0
    mov     r2,r0
    mov     #0,r4
    mov.b   r4,@(r0,r1)
.Ltouch_done:
    lds.l   @r15+,pr
    rts/n

tft_af_draw_menu:
    mova    .Laf_state,r0
    mov     r0,r5
    mov.l   .Lext_menu,r0
    jmp     @r0
    nop

! Meter call at the end of the normal-screen scope callback (R4=common body).
tft_af_draw_meter:
    mova    .Laf_state,r0
    mov     r0,r5
    mov.l   .Lext_meter,r0
    jmp     @r0
    nop

! Color choice of the stock RF waterfall writer; needs the caller's R12 and stack unchanged.
tft_af_rf_shade:
    mov.l   .Lext_shade,r0
    jmp     @r0
    nop

tft_af_softkeys:
    mov.l   .Lstock_softkeys,r0
    bra     .Laf_draw_after
    mov     #0,r1
tft_af_draw_scope:
    mov.l   .Lstock_scope,r0
    mov     #1,r1
.Laf_draw_after:
    sts.l   pr,@-r15
    mov.l   r8,@-r15
    mov.l   r9,@-r15
    mov.l   r10,@-r15
    mov     r1,r10
    jsr     @r0
    mov     r4,r8
    mov     r0,r9
    mova    .Laf_state,r0
    mov     r0,r1
! One-time clear of the stock 299x59 waterfall VMA (0x0C374888, 17641 halfwords)
! because _INITSCT copied our extended renderer LMA (0x0C261000..) into it at boot.
    mov     #122,r2
    mov.b   @(r0,r2),r0
    tst     r0,r0
    bf      .Lwf_clean
    mov     #1,r0
    mov     r1,r3
    mov.b   r0,@(122,r3)
    mov.l   .Lwf_vma,r3
    movi20  #17641,r2
    mov     #0,r0
.Lwf_zero:
    mov.w   r0,@r3
    dt      r2
    bf/s    .Lwf_zero
    add     #2,r3
.Lwf_clean:
    mov.b   @r8,r0             ! body[0] == 0: normal radio screen (RX/TX/CLAR allowed)
    tst     r0,r0
    bf      .Laf_draw_return
    mov.b   @(2,r1),r0         ! mode: 0=AF-FFT, 1=Multi-meter, 2=stock RF scope, 3=SWR plot, 4=CW decoder
    cmp/eq  #2,r0
    bf      .Laf_draw_local
    tst     r10,r10
    bt      .Laf_draw_return
    mov     r1,r8
    mov.l   .Lstock_get_frame,r0
    jsr     @r0
    mov     #0x21,r4
    tst     r0,r0
    bt      .Laf_draw_return
    mov     r0,r5
    mov.l   .Lext_span,r0
    jsr     @r0
    mov     r8,r4
    bra     .Laf_draw_return
    nop
.Laf_draw_local:
    tst     r10,r10
    bf      .Laf_draw_gate
    mov.l   .Lstock_get_frame,r0
    jsr     @r0
    mov     #0x21,r4
    tst     r0,r0
    bf      .Laf_draw_return   ! The subsequent scope callback will draw once.
.Laf_draw_gate:
    bsr     .Lsource
    mov     r8,r4
    mov     r0,r7
    mov     r3,r6
    mova    .Laf_state,r0
    mov     r0,r8
    mov     #1,r0
    mov.b   r0,@(1,r8)
    mov.l   .Laf_surface,r4
    mov.l   @r4,r4
    mov     r8,r5
    add     #4,r5
    mov.b   @(2,r8),r0
    tst     r0,r0
    bf      .Laf_draw_meters
    mov.b   @(125,r8),r0
    cmp/eq  r0,r7
    bf      .Laf_draw_empty
    mov.b   @(126,r8),r0
    mov     r0,r7
    and     #0x0f,r0
    cmp/eq  r0,r6
    bf      .Laf_draw_empty
    mov     r7,r0
    tst     #0x19,r0           ! meter-only snapshot, TX or separate C4FM audio path
    bf      .Laf_draw_empty
    mov.b   @r8,r0
    tst     r0,r0
    bt      .Laf_draw_empty
    add     #-1,r0
    mov.b   r0,@r8
    bra     .Laf_draw_fft
    mov     #1,r6
.Laf_draw_empty:
    mov     #0,r6
    mov.b   r6,@r8
    mov.b   r6,@(124,r8)
    mov     #1,r0
    mov.b   r0,@(127,r8)
.Laf_draw_fft:
    mov.l   .Lext_render,r0
    jsr/n   @r0
    bra     .Laf_draw_unlock
    nop
.Laf_draw_meters:
    cmp/eq  #1,r0
    mov.l   .Lext_meters,r0
    bt      .Laf_draw_panel
    mov.l   .Lext_swr,r0
.Laf_draw_panel:
    jsr/n   @r0
.Laf_draw_unlock:
    mov     #0,r0
    mov.b   r0,@(1,r8)
.Laf_draw_return:
    mov     r9,r0
    mov.l   @r15+,r10
    mov.l   @r15+,r9
    mov.l   @r15+,r8
    lds.l   @r15+,pr
    rts/n

.Ltouch_xmax:      .word 317
.Ltouch_ymin:      .word 137
.Ltouch_ymax:      .word 197
    .balign 4
.Lrx_buf:          .long 0x0c31e089
.Lstock_set_cmd:   .long 0x0c01a568
.Lcmd_cell:        .long 0x0c31e084
.Lstock_receive:   .long 0x0c01a00a
.Lstock_column:    .long 0x0c0159e0
.Lstock_bitmap:    .long 0x0c025a00
.Lstock_touch:     .long 0x0c01cf70
.Llayout_id:       .long 0x0c37fed4
.Ltouch_hold:      .long 0x0c37fed8
.Ltouch_state:     .long 0x0c31f1d4
.Lstock_softkeys:  .long 0x0c00aa28
.Lstock_scope:     .long 0x0c00ac28
.Lstock_get_frame: .long 0x0c019d02
.Laf_surface:      .long 0x0c31cea0
.Lwf_vma:          .long 0x0c374888
.Lext_render:      .long 0x0c261000
.Lext_meters:      .long 0x0c261004
.Lext_menu:        .long 0x0c261008
.Lext_menu_touch:  .long 0x0c26100c
.Lext_meter:       .long 0x0c261010
.Lext_shade:       .long 0x0c261014
.Lext_span:        .long 0x0c261018
.Lext_swr:         .long 0x0c26101c
.Lcw_frame:        .long 0x0c268520
.Lcw_touch:        .long 0x0c268524
.Lcw_release:      .long 0x0c268528
tft_af_state:
.Laf_state:
    .space 128 + 1024 + 8           ! +1152: AF_DY, +1153: AF gain (signed, 3 dB steps), +1154..: TX (tft_af_tx.s)

    .include "tft_af_fft.s"
