/* SPDX-License-Identifier: CC0-1.0 */
/* MAIN V02.07 (H8SX/BE) AF snapshot receiver and 0x72 sender.
   Assembled position-independently by tools/main_af_metrics.py and placed at
   0x3D820 in the unused SFL tail.  Only fixed stock addresses are absolute.

   RAM (stock-unreferenced, inside the reset clear range FF2002-FFBFFF):
     bank0 0xFFB600..B6FF, bank1 0xFFB700..B7FF, metadata 0xFFB900..B947
     B900 state 0 idle/1 seq/2 samples/3 checksum   B901 pending: bit0 AF, bit1 stock escape
     B902 sequence   B903 running checksum          B904 write pointer (long)
     B908 active bank   B909 claimed bank+1 (0 none)   B90A fresh
     B90B published sequence   B90C drop (target bank was claimed)
     B90D telemetry-only screen ticks   B90E telemetry-only sequence
     B910..B949 tune carrier and SWR sweep (main_tune.asm) */

        .h8300sx
        .section .text
        .include "main_tune.asm"

/* Entered by JMP from 0x69FE (RDR2 byte in R0L; ER0 already pushed by the stock
   ISR; R0H is free).  The patched-out stock instruction is re-executed on the
   stock path so CCR is exactly what the BNE at 0x6A06 expects. */
        .global hook
hook:
        btst    #0,@0xffb901:32
        bne     tagged
        btst    #1,@0xffb901:32
        bne     escaped_stock
        btst    #4,@0xff2026:32        /* only at the first byte of a stock pair */
        bne     stock
        cmp.b   #0xf9,r0l
        beq     tag_af
        cmp.b   #0xfa,r0l
        bne     stock
        bset    #1,@0xffb901:32
        jmp     @0x6aa6:24
tag_af:
        bset    #0,@0xffb901:32
        jmp     @0x6aa6:24             /* stock ISR epilogue: pop ER0, RTE */
escaped_stock:
        bclr    #1,@0xffb901:32
stock:
        btst    #7,@0xff2026:32
        jmp     @0x6a06:24

tagged:
        bclr    #0,@0xffb901:32
        mov.l   er1,@-er7
        mov.l   er2,@-er7
        mov.b   @0xffb900:32,r1l
        beq     idle
        cmp.b   #1,r1l
        beq     seq:16
        cmp.b   #2,r1l
        beq     samples:16
        mov.b   #0,r1l                  /* state 3: this byte is the checksum */
        mov.b   r1l,@0xffb900:32
        mov.b   @0xffb903:32,r1h
        cmp.b   r1h,r0l
        bne     out
        btst    #0,@0xffb90c:32
        bne     out
        bnot    #0,@0xffb908:32         /* publish: the written bank becomes active */
        mov.b   @0xffb902:32,r1h
        mov.b   r1h,@0xffb90b:32
        bset    #0,@0xffb90a:32
out:
        mov.l   @er7+,er2
        mov.l   @er7+,er1
        jmp     @0x6aa6:24

idle:
        cmp.b   #0xa6,r0l
        bne     out
        mov.b   #1,r1l
        mov.b   r1l,@0xffb900:32
        mov.b   r0l,@0xffb903:32
        mov.b   @0xffb908:32,r1l
        xor.b   #1,r1l                  /* target bank = the inactive one */
        mov.l   #0xffb600,er2
        add.b   r1l,r2h
        mov.l   er2,@0xffb904:32
        mov.b   @0xffb909:32,r1h
        inc.b   r1l                     /* claimed value that would pin the target */
        mov.b   #0,r0l
        cmp.b   r1l,r1h
        bne     keep
        mov.b   #1,r0l
keep:
        mov.b   r0l,@0xffb90c:32
        bra     out

seq:
        mov.b   r0l,@0xffb902:32
        mov.b   #2,r1l
        mov.b   r1l,@0xffb900:32
        bra     sum

samples:
        mov.l   @0xffb904:32,er2
        btst    #0,@0xffb90c:32
        bne     skip
        mov.b   r0l,@er2
skip:
        adds    #1,er2
        mov.l   er2,@0xffb904:32
        mov.b   r2l,r1l
        bne     sum
        mov.b   #3,r1l
        mov.b   r1l,@0xffb900:32
sum:
        mov.b   @0xffb903:32,r1l
        add.b   r0l,r1l
        mov.b   r1l,@0xffb903:32
        bra     out:16

/* ER3 = four writable bytes: SHIFT16_BE, WIDTH16_BE.  Preserves nothing else. */
metrics:
        jsr     @0x2b34e:24             /* active-mode IF SHIFT -> R0 */
        mov.b   r0h,@(0:16,er3)
        mov.b   r0l,@(1:16,er3)
        jsr     @0x5c72:24              /* mode-dependent IF WIDTH -> R1 */
        mov.b   r1h,@(2:16,er3)
        mov.b   r1l,@(3:16,er3)
        rts

/* RX passband centre on the positive AF axis, in 20 Hz units (0 unavailable).
   The stock 0x41 command sends FF2382 as a signed offset in 10 Hz units.
   The EDSP adds a WIDTH-indexed correction for SSB (opcodes 0x32/0x33).
   Only show a centre for modes whose AF mapping has been traced. */
af_center:
        sub.w   r0,r0
        btst    #6,@0xff200b:32
        bne     center_done:16
        mov.b   @0xff206a:32,r0l
        and.b   #0x0f,r0l
        cmp.b   #3,r0l
        bls     center_supported
        cmp.b   #6,r0l
        bcc     center_mode_ge6
        bra     center_unknown:16
center_mode_ge6:
        cmp.b   #9,r0l
        bls     center_supported
        bra     center_unknown:16
center_supported:
        mov.w   @0xff2384:32,r2
        bpl     center_positive
        neg.w   r2
center_positive:
        cmp.b   #1,r0l
        bhi     center_scale
        mov.w   r2,@-er7
        jsr     @0x5c86:24
        mov.w   @er7+,r2
        cmp.b   #20,r1l
        bls     center_index
        mov.b   #20,r1l                  /* EDSP clamps its WIDTH table lookup */
center_index:
        extu.w  r1
        extu.l  er1
        shll.l  er1
        bsr     center_table
        /* EDSP 01.12 0x1182D218, sign-normalized for both sidebands. */
        .word   -500,-450,-400,-325,-250,-175,-150,-125,-100,-75,-50,-25
        .word   0,5,10,20,30,40,50,0,100
center_table:
        mov.l   @er7+,er0
        add.l   er1,er0
        mov.w   @er0,r1
        add.w   r1,r2
center_scale:
        /* A negative signed EDSP centre is the mirrored bin on real AF FFT. */
        bpl     center_nonnegative
        neg.w   r2
center_nonnegative:
        cmp.w   #10,r2
        bge     center_scale_valid
        mov.w   #10,r2                   /* 0 means unavailable on the wire */
center_scale_valid:
        cmp.w   #4500,r2
        ble     center_in_range
        bra     center_unknown:16
center_in_range:
        mov.w   r2,r0
        extu.l  er0
        add.w   #10,r0
        mov.w   #20,r1
        divxu.w r1,er0
center_done:
        rts
center_unknown:
        sub.w   r0,r0
        rts

/* Entered by JMP from 0x2C676, which the stock scheduler calls (and returns
   from with RTS) when SCI5 is idle.  Falls back to the stock 0x20 path. */
        .global wrapper
wrapper:
        jsr     @0x2cb70:24             /* stock 0x72 prologue: zero 0xFF2707.. */
        mov.l   #0xff2707,er2
        mov.b   #0x72,@er2+
        jsr     @0x2cbaa:24             /* 81-byte common body at 0xFF2708 */
        mov.b   @0xff2708:32,r0l
        bne     reject:16                /* normal radio screen only (RX, TX, and CLAR allowed) */
        btst    #7,@0xff200b:32         /* transmitting (set at 0x3546E, cleared at 0x358C8) */
        bne     meters_without_audio:16
        mov.b   @T_MODE:32,r0l          /* tune or sweep: the frame carries its state, also between points */
        bne     meters_without_audio:16
        mov.b   @0xff206a:32,r0l        /* active MAIN mode */
        and.b   #0x0f,r0l
        cmp.b   #5,r0l                  /* FM */
        beq     meters_without_audio:16
        cmp.b   #10,r0l                 /* DTFM */
        beq     meters_without_audio:16
        cmp.b   #11,r0l                 /* C4FM */
        beq     meters_without_audio:16
        bhi     reject:16
        mov.b   #0,@0xffb90d:32         /* restart divider after ordinary modes */
        btst    #0,@0xffb90a:32
        beq     stock20:16
        bclr    #0,@0xffb90a:32         /* consume; a later publish sets it again */
pin:                                    /* lock-free: pin the active bank, retry if a publish raced */
        mov.b   @0xffb90b:32,r0h        /* sequence */
        mov.b   @0xffb908:32,r0l        /* active bank */
        mov.b   r0l,r1l
        inc.b   r1l
        mov.b   r1l,@0xffb909:32        /* claimed = bank + 1 */
        mov.b   @0xffb908:32,r1l
        cmp.b   r1l,r0l
        bne     pin
        mov.b   @0xffb90b:32,r1l
        cmp.b   r1l,r0h
        bne     pin
        mov.b   @0xff206a:32,r1l
        and.b   #0x0f,r1l
        extu.w  r1
        extu.l  er1
        add.l   #0x6584,er1             /* same MAIN-to-EDSP mode table as stock 0x6590 */
        mov.b   @er1,r1l
        mov.b   @0xff2c1d:32,r1h       /* last mode placed in the stock EDSP command queue */
        cmp.b   r1h,r1l
        bne     release_rejected:16
        mov.b   r0h,r1l                 /* source mode of the pinned snapshot */
        and.b   #0xf0,r1l
        shll.b  #4,r1h
        cmp.b   r1h,r1l
        bne     release_rejected:16
        inc.b   r0l                     /* r0l = claimed */
        mov.l   #0xffb500,er4
        add.b   r0l,r4h                 /* ER4 = pinned bank */
        mov.l   #0xff2759,er3
        mov.b   #0xff,@er3+
        mov.b   #0x41,@er3+
        mov.b   #0x46,@er3+
        mov.b   #0x01,@er3+
        mov.w   r0,@-er7
        mov.l   er3,@-er7
        mov.l   er4,@-er7
        bsr     metrics:16
        mov.l   @er7+,er4
        mov.l   @er7+,er3
        mov.w   @er7+,r0
        adds    #4,er3
        mov.b   r0h,@er3+
        mov.w   #256,r1
copy:
        mov.b   @er4+,r0l
        mov.b   r0l,@er3+
        dec.w   #1,r1
        bne     copy
        mov.b   #0,r0l
        mov.b   r0l,@0xffb909:32        /* release the pinned bank */
pack_telemetry:
        /* Pack 17-byte tail telemetry at 0xFF2862..0xFF2872:
           [0..5]   PO, SWR, ALC, COMP(0..30), IDD, VDD
           [6..9]   CONTOUR freq(BE16, 0=OFF), gain(s8), width(1..11) | TX << 7
           [10..11] NOTCH freq(BE16, Hz, 0=OFF)
           [12..13] APF word(BE16, 0=OFF)
           [14]     DNR level(0=OFF, 1..15)
           [15]     PA TH raw ADC (0xFF24C6, Q3014 Y1 -> AN3)
           [16]     RX AF passband centre (20 Hz units, 0 unavailable) */
        mov.b   @T_MODE:32,r0l          /* sweep: the live meters drop to 0 between the points */
        cmp.b   #2,r0l
        bne     live_meters
        mov.w   @T_METERS:32,r0
        mov.b   r0h,@er3+
        bra     swr_in_range
live_meters:
        mov.b   @0xff976b:32,r0l        /* PO (0..255) */
        mov.b   r0l,@er3+
        mov.b   @0xff9769:32,r0l        /* SWR (0..255) */
        btst    #3,@0xff200d:32         /* 5:1 or more: the stock 8-bit scaling wraps above 7:1 */
        beq     swr_in_range
        mov.b   #0xff,r0l
swr_in_range:
        mov.b   r0l,@er3+
        mov.b   @0xff24da:32,r0l        /* ALC (0..255) */
        mov.b   r0l,@er3+
        mov.b   @0xff2c2b:32,r0l        /* COMP (0..30) */
        mov.b   r0l,@er3+
        mov.b   @0xff24dd:32,r0l        /* IDD (0..255) */
        mov.b   r0l,@er3+
        mov.b   @0xff976a:32,r0l        /* VDD (0..255) */
        mov.b   r0l,@er3+
        mov.w   @0xff2d74:32,r0         /* CONTOUR frequency in 10 Hz units */
        mov.w   #10,r1
        mulxu.w r1,er0                  /* Hz on the wire */
        mov.b   r0h,@er3+
        mov.b   r0l,@er3+
        mov.b   @0xffb3f6:32,r0l        /* CONTOUR gain (-40..+20 dB) */
        mov.b   r0l,@er3+
        mov.b   @0xffb3f2:32,r0l        /* CONTOUR width (1..11) */
        and.b   #0x0f,r0l
        btst    #7,@0xff200b:32
        bne     width_tx
        mov.b   @T_MODE:32,r0h          /* keep the TX meters between the points of a sweep */
        beq     width_rx
        cmp.b   #3,r0h
        beq     width_rx
width_tx:
        bset    #7,r0l                  /* transmitting */
width_rx:
        mov.b   r0l,@er3+
        mov.l   er3,@-er7
        jsr     @0x6892:24              /* stock DSP NOTCH word (0=OFF) */
        and.w   #0x0fff,r1              /* strip the width flag */
        shll.w  r1
        mov.w   r1,r0
        shll.w  #2,r1
        add.w   r0,r1                   /* R1 = freq_10hz * 10 = Hz */
        mov.l   @er7+,er3
        mov.b   r1h,@er3+
        mov.b   r1l,@er3+
        mov.w   @0xff2d76:32,r0         /* APF word (0=OFF) */
        mov.b   r0h,@er3+
        mov.b   r0l,@er3+
        mov.b   @0xff2c34:32,r0l        /* DNR level (0=OFF, 1..15) */
        mov.b   r0l,@er3+
        mov.b   @0xff24c6:32,r0l        /* PA TH raw ADC */
        mov.b   r0l,@er3+
        bsr     af_center:16
        mov.b   r0l,@er3+
        /* Stock compare/copy/checksum/send. */
        jmp     @0x2c750:24
reject:
        bclr    #0,@0xffb90a:32         /* never show a stale snapshot later */
        bra     stock20:16
release_rejected:
        mov.b   #0,@0xffb909:32
        bra     stock20:16
meters_without_audio:
        bclr    #0,@0xffb90a:32
        mov.w   #1500,r0
        mov.w   r0,@T_SCREEN:32         /* the normal screen is being served */
telemetry_tick:
        mov.b   @0xffb90d:32,r0l
        inc.b   r0l
        cmp.b   #3,r0l                  /* one telemetry frame per 3 stock screen ticks */
        bne     telemetry_wait
        mov.b   #0,@0xffb90d:32
        mov.l   #0xff2759,er3
        mov.b   #0xff,@er3+
        mov.b   #0x41,@er3+
        mov.b   #0x46,@er3+
        mov.b   #0x02,@er3+             /* telemetry-only: rest of PCM stays zero from 0x2CB70 */
        mov.w   #0,@er3+                /* SHIFT unavailable */
        mov.w   #0,@er3+                /* WIDTH unavailable */
        mov.b   @0xffb90e:32,r0l        /* independent telemetry sequence */
        mov.b   r0l,@er3+
        inc.b   r0l
        mov.b   r0l,@0xffb90e:32
        mov.l   @0xff23d0:32,er0        /* PCM[0..3]: TX frequency (Hz), PCM[4]: raw forward power */
        mov.w   e0,@er3+
        mov.w   r0,@er3+
        mov.b   @0xff24cf:32,r0l
        mov.b   r0l,@er3+
        mov.l   #T_MODE,er2             /* PCM[5..45]: tune and sweep state */
        mov.b   #T_FRAME,r1l
copy_tune:
        mov.b   @er2+,r0l
        mov.b   r0l,@er3+
        dec.b   r1l
        bne     copy_tune
        mov.l   #0xff2862,er3
        bra     pack_telemetry:16
telemetry_wait:
        mov.b   r0l,@0xffb90d:32
stock20:
        jsr     @0x2cb9c:24
        jmp     @0x2c67a:24
