/* SPDX-License-Identifier: CC0-1.0 */
/* Tune carrier and SWR sweep for MAIN V02.07, included by main_af_metrics.asm.

   A long press (about 1 s) of touch code 5 (TUNE) or 6 (SWEEP) starts; the TFT sends these codes only
   from its SWR screen.  The carrier uses the flags of the stock antenna-tuner transmissions:
     FF202E b7  transmit request (as CAT TX1;), so every stock transmit gate still applies
     FF204F b7  carrier instead of the selected mode (0x2822C, 0x35B42)
     FF204E b5  10 W limit (0x31676) and panel keys locked
     FF2011 b3  stock time-out flag: ends the transmission until every PTT is released
   The transmitter itself checks the frequency against the stock transmit bands (0x35BFC).

   RAM 0xFFB910..B949.  B910..B938 is copied into the telemetry-only frame as it is. */
        .set    T_MODE,0xffb910         /* 0 idle, 1 tune, 2 sweep, 3 finished (result still shown) */
        .set    T_INDEX,0xffb911        /* points measured */
        .set    T_FIRST,0xffb912        /* first frequency, Hz (long) */
        .set    T_STEP,0xffb916         /* step, Hz (long) */
        .set    T_SWR,0xffb91a          /* one reading per point: 1..255, 0 = not measurable */
        .set    T_PHASE,0xffb93a        /* 0 wait before TX, 1 TX starting, 2 carrier on, 3 TX ending, 4 finishing */
        .set    T_FLAGS,0xffb93b        /* b0 starting key was released, b1 error */
        .set    T_TIMER,0xffb93c        /* ms (word) */
        .set    T_SCREEN,0xffb93e       /* ms until the display counts as lost (word) */
        .set    T_EXPECT,0xffb940       /* transmit frequency that must not change (long) */
        .set    T_ORIGINAL,0xffb944     /* dial frequency before the sweep (long) */
        .set    T_METERS,0xffb948       /* PO and SWR of the last sweep point, shown until the next one (word) */
        .set    DSP_QUEUE,0xff2c35      /* stock: commands waiting for the EDSP, at most 100, then the oldest are lost */
        .set    T_POINTS,31
        .set    T_FRAME,10+T_POINTS
        .set    TUNE_MS,30000           /* longest tune carrier */
        .set    POINT_MS,120            /* carrier per sweep point; the SWR reading is renewed every 10 ms */
        .set    START_MS,600            /* longest wait for the carrier */
        .set    GAP_MS,50               /* receive time before each point, for the PLL */
        .set    MIN_FORWARD,16          /* below 10 counts MAIN reports 1.0:1 whatever the antenna */

/* Last call of the stock main loop (0x2793C). */
        .global tune_stage
tune_stage:
        mov.b   @T_MODE:32,r0l
        beq     stage_stock
        bsr     tune_run:16
stage_stock:
        jmp     @0x511c:24

tune_run:
        mov.b   @0xff23fa:32,r1l        /* ms since the previous main loop */
        extu.w  r1
        mov.w   @T_TIMER:32,r2
        sub.w   r1,r2
        bcc     timer_store
        sub.w   r2,r2
timer_store:
        mov.w   r2,@T_TIMER:32          /* R2 = time left, also below */
        cmp.b   #3,r0l
        bne     not_shown
        mov.w   r2,r2
        bne     shown_wait
        mov.b   #0,r0l
        mov.b   r0l,@T_MODE:32
shown_wait:
        rts
not_shown:
        mov.b   @T_PHASE:32,r3l
        cmp.b   #4,r3l
        beq     finishing:16
        mov.w   @T_SCREEN:32,r0
        sub.w   r1,r0
        bcs     stop_error:16           /* the radio left the normal screen, or the display is gone */
        mov.w   r0,@T_SCREEN:32
        mov.b   @0xff2431:32,r0l        /* any panel or touch key stops, once the starting key is up */
        bne     key_down
        bset    #0,@T_FLAGS:32
        bra     key_checked
key_down:
        btst    #0,@T_FLAGS:32
        beq     key_checked
        bset    #0,@0xff2009:32         /* this key does nothing else */
        bra     stop:16
key_checked:
        mov.b   @0xff2012:32,r0l        /* PTT, MOX, VOX or CW key */
        and.b   #0xfa,r0l
        bne     stop:16
        btst    #1,@0xff2013:32
        bne     stop:16
        btst    #1,@0xff2015:32
        bne     stop:16
        mov.b   @0xff2426:32,r0l        /* stock transmit sequencer: 0 receive, 3 transmitting */
        cmp.b   #1,r3l
        beq     starting
        bcs     waiting
        cmp.b   #2,r3l
        beq     carrier:16
        /* 3: this point is done, wait for receive */
        cmp.b   #0,r0l
        bne     still_ending
        mov.b   @T_INDEX:32,r0l
        cmp.b   #T_POINTS,r0l
        beq     stop:16
        mov.l   @T_EXPECT:32,er0
        mov.l   @T_STEP:32,er1
        add.l   er1,er0
        mov.l   er0,@T_EXPECT:32
        bsr     set_frequency:16
        mov.w   #GAP_MS,r0
        mov.b   #0,r1l
        bra     next_phase
still_ending:
        mov.w   r2,r2
        beq     stop_error:16
        rts

waiting:
        mov.w   r2,r2
        bne     run_done
        cmp.b   #0,r0l
        bne     stop_error:16
        mov.b   @DSP_QUEUE:32,r0l       /* a sweep point queues 12 commands: never let them pile up */
        bne     run_done
        bset    #7,@0xff204f:32
        bset    #7,@0xff202e:32
        mov.w   #START_MS,r0
        mov.b   #1,r1l
next_phase:                             /* R0 = time, R1L = phase */
        mov.w   r0,@T_TIMER:32
        mov.b   r1l,@T_PHASE:32
run_done:
        rts

starting:
        cmp.b   #3,r0l
        bne     not_started
        btst    #5,@0xff2011:32         /* clear outside the transmit bands: the stock code keeps RF off */
        beq     stop_error:16
        btst    #2,@0xfffba4:32
        beq     start_wait
        mov.b   @T_MODE:32,r0l
        cmp.b   #1,r0l
        bne     start_point
        mov.l   @0xff23d0:32,er0
        mov.l   er0,@T_EXPECT:32
        mov.w   #TUNE_MS,r0
        bra     started
start_point:
        mov.b   @DSP_QUEUE:32,r0l       /* the EDSP makes the carrier: time the point from its last command */
        bne     start_wait
        mov.w   #POINT_MS,r0
started:
        mov.b   #2,r1l
        bra     next_phase
not_started:
        cmp.b   #0x0b,r0l               /* refused by a stock transmit gate */
        bcc     stop_error:16
start_wait:
        mov.w   r2,r2
        beq     stop_error:16
        rts

carrier:
        cmp.b   #3,r0l
        bne     stop_error:16
        btst    #2,@0xfffba4:32
        beq     stop_error:16
        btst    #6,@0xff200d:32         /* PLL unlocked */
        bne     stop_error:16
        mov.l   @0xff23d0:32,er0
        mov.l   @T_EXPECT:32,er1
        cmp.l   er1,er0
        bne     stop:16
        mov.w   r2,r2
        bne     run_done:16
        mov.b   @T_MODE:32,r0l
        cmp.b   #1,r0l
        beq     stop                    /* longest tune carrier reached */
        mov.b   #0,r0l
        mov.b   @0xff24cf:32,r0h        /* raw forward power */
        cmp.b   #MIN_FORWARD,r0h
        bcs     point_store
        mov.b   #0xff,r0l
        btst    #3,@0xff200d:32         /* 5:1 or more */
        bne     point_store
        mov.b   @0xff9769:32,r0l
        bne     point_store
        mov.b   #1,r0l
point_store:
        mov.b   @0xff976b:32,r0h        /* PO as on the stock meter */
        mov.b   r0h,@T_METERS:32
        mov.b   r0l,@(T_METERS+1):32
        mov.b   @T_INDEX:32,r1l
        extu.w  r1
        extu.l  er1
        mov.b   r0l,@(T_SWR:32,er1)
        inc.b   r1l
        mov.b   r1l,@T_INDEX:32
        bsr     carrier_off
        mov.w   #1000,r0
        mov.b   #3,r1l
        bra     next_phase:16

carrier_off:
        bclr    #7,@0xff204f:32
        bclr    #7,@0xff202e:32
        jmp     @0x35ac4:24             /* RF off now */

stop_error:
        bset    #1,@T_FLAGS:32
stop:
        bsr     carrier_off
        btst    #7,@0xff200b:32
        beq     stop_receiving
        bset    #3,@0xff2011:32
stop_receiving:
        mov.b   #4,r1l
        mov.b   r1l,@T_PHASE:32
        rts

finishing:
        btst    #7,@0xff200b:32
        bne     finish_wait
        mov.b   @T_MODE:32,r0l
        cmp.b   #2,r0l
        bne     finish_unlock
        mov.l   @T_ORIGINAL:32,er0
        bsr     set_frequency
finish_unlock:
        bclr    #5,@0xff204e:32
        mov.w   #800,r0
        mov.w   r0,@T_TIMER:32
        mov.b   #3,r0l
        mov.b   r0l,@T_MODE:32
        btst    #1,@T_FLAGS:32
        bne     beep_error
        jmp     @0x49ec:24
beep_error:
        jmp     @0x4978:24
finish_wait:
        rts

/* Set the main dial to ER0 Hz, by the same steps as a dial click (0x28C74, 0x28D94). */
set_frequency:
        mov.l   er0,@-er7
        jsr     @0x975c:24              /* main dial VFO -> work area */
        mov.l   @er7+,er3
        bsr     dial_step
        jmp     @0x978e:24              /* work area -> VFO */
dial_step:                              /* 0x28E60 takes these four values off the stack */
        mov.l   @0xff2398:32,er0
        mov.l   er0,@-er7
        mov.l   @0xff20b6:32,er0
        mov.l   er0,@-er7
        mov.l   @0xff23b8:32,er0
        mov.l   er0,@-er7
        mov.l   @0xff23d0:32,er0
        mov.l   er0,@-er7
        mov.l   er3,@0xff2398:32
        jmp     @0x28e60:24

/* Long-press handlers of the free keys 53 and 54 (touch codes 5 and 6). */
        .global tune_key
        .global sweep_key
tune_key:
        mov.b   #1,r5l
        bra     start_common
sweep_key:
        mov.b   #2,r5l
start_common:
        bset    #0,@0xff2009:32
        mov.b   @T_MODE:32,r0l
        bne     start_done:16
        btst    #7,@0xff2048:32
        bne     beep_error
        jsr     @0x35bde:24             /* transmitting or inhibited */
        bne     beep_error
        mov.b   @0xff2426:32,r0l
        mov.b   @0xff2021:32,r0h        /* antenna tuner at work */
        and.b   #0xc0,r0h
        or.b    r0h,r0l
        mov.b   @0xff204e:32,r0h
        and.b   #0x30,r0h
        or.b    r0h,r0l
        mov.b   @0xff204f:32,r0h
        and.b   #0x80,r0h
        or.b    r0h,r0l
        mov.b   @0xff2012:32,r0h
        and.b   #0xfa,r0h
        or.b    r0h,r0l
        bne     beep_error:16
        sub.l   er0,er0
        mov.l   er0,@T_FIRST:32
        mov.l   er0,@T_STEP:32
        mov.w   r0,@T_METERS:32
        mov.l   #T_SWR,er1
        mov.b   #T_POINTS,r2l
        mov.b   r0l,@T_INDEX:32
clear_points:
        mov.b   r0l,@er1
        inc.l   #1,er1
        dec.b   r2l
        bne     clear_points
        cmp.b   #1,r5l
        beq     start_now:16

/* Sweep: the part of the stock transmit band around the dial frequency that is allocated in Japan.
   The stock table is wider (7.0-7.3, 3.5-4.0, 1.8-2.0 MHz) and has no gaps. */
        btst    #4,@0xffb313:32         /* split */
        bne     beep_error:16
        mov.b   @0xffb310:32,r0l        /* not a plain VFO */
        and.b   #0x7e,r0l
        bne     beep_error:16
        jsr     @0x975c:24
        jsr     @0x284c2:24             /* ER2 = table of (lowest, highest) Hz, R4L = entries */
        bcc     beep_error:16
        mov.l   @0xff20b6:32,er0
        mov.l   er0,@T_ORIGINAL:32
find_band:
        mov.l   @er2+,er1
        mov.l   @er2+,er3
        cmp.l   er1,er0
        bcs     next_band
        cmp.l   er3,er0
        bls     band_found
next_band:
        dec.b   r4l
        bne     find_band
        bra     beep_error:16
band_found:
        mov.l   er1,er5
        mov.l   er3,er4
        sub.l   er1,er3
        cmp.l   #20000000,er3           /* expanded transmit range */
        bcc     beep_error:16
        bsr     find_segment:16
        /* JARL band plan of 2025-07-17, ascending.  Satellite (29.3-29.51, 145.8-146, 435-438 MHz) and
           repeater segments are left out: a sweep must not key them. */
        .long   1800000,1875000, 1907500,1912500
        .long   3500000,3580000, 3599000,3612000, 3662000,3687000
        .long   3702000,3716000, 3745000,3770000, 3791000,3805000
        .long   7000000,7200000, 10100000,10150000, 14000000,14350000, 18068000,18168000
        .long   21000000,21450000, 24890000,24990000, 28000000,29300000
        .long   50000000,54000000, 144000000,145800000, 430000000,434000000, 438000000,439000000
        .long   0xffffffff
find_segment:
        mov.l   @er7+,er2
next_segment:
        mov.l   @er2+,er1
        mov.l   @er2+,er3
        cmp.l   er1,er0
        bcs     beep_error:16           /* between two segments */
        cmp.l   er3,er0
        bhi     next_segment
        cmp.l   er5,er1                 /* never beyond the stock band */
        bcc     low_edge
        mov.l   er5,er1
low_edge:
        cmp.l   er4,er3
        bls     high_edge
        mov.l   er4,er3
high_edge:
        sub.l   er1,er3
        mov.w   #T_POINTS,r2            /* ER0 = width / points */
        mov.w   e3,r0
        extu.l  er0
        divxu.w r2,er0
        mov.w   e0,e3
        divxu.w r2,er3
        mov.w   r0,e0
        mov.w   r3,r0
        mov.l   er0,@T_STEP:32
        shlr.l  er0                     /* points in the middle of each step, never on a band edge */
        add.l   er1,er0
        mov.l   er0,@T_FIRST:32
        mov.l   er0,@T_EXPECT:32
        bsr     set_frequency:16
        mov.b   #2,r5l                  /* the stock calls may have changed R5 */
start_now:
        sub.w   r0,r0
        mov.b   r0l,@T_PHASE:32
        mov.b   r0l,@T_FLAGS:32
        mov.w   #GAP_MS,r0
        mov.w   r0,@T_TIMER:32
        mov.w   #1500,r0
        mov.w   r0,@T_SCREEN:32
        bset    #5,@0xff204e:32
        mov.b   r5l,@T_MODE:32
start_done:
        rts
