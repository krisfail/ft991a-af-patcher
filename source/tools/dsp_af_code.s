/* SPDX-License-Identifier: CC0-1.0 */
/* EDSP 01.12 AF snapshot hooks (C674x, little endian, link at DSP_AF_CODE).
   One unit/packet per line and generous NOPs: speed is irrelevant here.

   State at DSP_AF_STATE (word offsets):
     +0 fill    samples captured so far (0..256)
     +4 mode    0 collect, 1 send, 2 wait; capture owns 0->1 and 2->0,
                af_send owns 1->2, so no lock is needed (even across ISR/main)
     +8 seq     frame counter (low byte goes on the wire)
     +12 pos    next wire item (0 A6, 1 seq, 2..257 samples, 258 checksum)
     +16 accum  A6 + seq + sum(samples), only the low byte is sent
     +20 wait   samples left before the next capture (1488 ~= 124 ms at 12 kHz)
     +24 invalid  in-flight frame crossed a mode or RX/TX transition
     +28 last_mode receive modulation mode
     +32 pcm8[256]
     +288 CW key detector (tools/cw_model.py Detector): block power -1, block power -2, peak, noise,
          key, block counter, key history[7] (newest bit = bit 0 of the first word)
   Wire format: every item is F9,value.
   In CW, bit 0 of the 256 samples carries CW_MAGIC, the counter and the history, MSB first, oldest key first. */
        .nocmp
        .set    STATE,0x11838000
        .set    QCOUNT,0x11833346      /* UART0 TX ring: bytes waiting */
        .set    RX_COUNT,0x1183336E    /* UART0 RX ring: received command bytes */
        .set    RX_STAGE,0x11832008    /* stock three-byte command parser stage */
        .set    RX_MODE,0x1183206E     /* active receive modulation mode */
        .set    TX_FLAG,0x11825C86     /* halfword: 0=RX, nonzero=TX */
        /* Stock entry points, defined at link time (ld --defsym):
           STOCK_LAST    0x11810d38 last RX stage, a4=in b4=out (48 float)
           STOCK_LOOP    0x1180eb20 main-loop control item service
           ENQUEUE       0x1180f2e0 UART0 TX enqueue, a4=byte */
        .global STOCK_LAST,STOCK_LOOP,ENQUEUE
        .set    SCALE,0x43800000       /* 256.0f: +-0.5 full scale -> +-127 */
        .set    CW_MAGIC,0xC5A30000
        .set    WAIT_SAMPLES,1488      /* 31 * 48 = 124 ms at 12 kHz */

        .text
        .global af_capture
af_capture:
        addk    .S2 -16,b15
        stw     .D2T2 b3,*+b15(4)
        stw     .D2T2 b4,*+b15(8)
        callp   .S2 STOCK_LAST,b3
        ldw     .D2T2 *+b15(8),b4
        nop     4
        mv      .L1X b4,a8
        mvk     .S1 48,a3
        mvkl    .S1 TX_FLAG,a0
        mvkh    .S1 TX_FLAG,a0
        ldhu    .D1T1 *+a0(0),a0
        nop     4
 [a0]   bnop    .S1 .Ldone,5
        mvkl    .S1 RX_MODE,a0
        mvkh    .S1 RX_MODE,a0
        ldhu    .D1T1 *+a0(0),a6
        nop     4
        mvkl    .S1 STATE,a5
        mvkh    .S1 STATE,a5
        ldw     .D1T1 *+a5(4),a0
        ldw     .D1T1 *+a5(28),a1
        nop     4
        cmpeq   .L1 a1,a6,a2
 [a2]   bnop    .S1 .Lcapture_mode_same,5
        cmpeq   .L1 1,a0,a2
 [a2]   bnop    .S1 .Ldone,5       /* finish an already-started wire frame intact */
        mvk     .S1 0,a0
        stw     .D1T1 a0,*+a5(0)
        stw     .D1T1 a0,*+a5(4)
        stw     .D1T1 a0,*+a5(12)
        stw     .D1T1 a0,*+a5(16)
        stw     .D1T1 a0,*+a5(20)
        stw     .D1T1 a6,*+a5(28)
.Lcapture_mode_same:
        cmpeq   .L1 6,a6,a2
 [a2]   bnop    .S1 .Ldone,5       /* FM/C4FM audio bypasses this EDSP chain */

        /* CW: one key bit per 48 samples */
        cmpeq   .L1 2,a6,a0
        cmpeq   .L1 7,a6,a1
        or      .L1 a0,a1,a0
 [!a0]  bnop    .S1 .Lcw_done,5
        mv      .L1 a8,a7
        mvk     .S1 48,a2
        mvk     .S1 0,a9
.Lcw_power:
        ldw     .D1T1 *a7++(4),a4
        nop     4
        mpysp   .M1 a4,a4,a4
        nop     3
        addsp   .L1 a9,a4,a9
        nop     3
        sub     .L1 a2,1,a2
 [a2]   bnop    .S1 .Lcw_power,5
        mv      .L1 a5,a7
        addk    .S1 288,a7
        ldw     .D1T1 *+a7(0),a16
        ldw     .D1T1 *+a7(4),a17
        ldw     .D1T1 *+a7(8),a18      /* peak */
        ldw     .D1T1 *+a7(12),a19     /* noise */
        ldw     .D1T1 *+a7(16),a1      /* key */
        nop     4
        stw     .D1T1 a9,*+a7(0)
        stw     .D1T1 a16,*+a7(4)
        addsp   .L1 a16,a17,a4
        nop     3
        addsp   .L1 a9,a4,a9           /* level: 12 ms of power */
        nop     3
        mvk     .S1 0,a6
        mvkh    .S1 0x71000000,a6
        cmpltsp .S1 a9,a6,a0           /* false for NaN and infinity, which must not reach the state */
 [!a0]  mvk     .S1 0,a9
        cmpeq   .L1 0,a19,a0
 [a0]   mv      .L1 a9,a19
        mvk     .S1 0,a6
        mvkh    .S1 0xBB000000,a6      /* -1/512 */
        mv      .L1 a18,a4
        cmpgtsp .S1 a9,a18,a0
 [a0]   subsp   .L1 a9,a18,a4
        nop     3
 [a0]   mvkh    .S1 0x3E800000,a6      /* 1/4 */
        mpysp   .M1 a4,a6,a4
        nop     3
        addsp   .L1 a18,a4,a18
        nop     3
        mvkh    .S1 0x3B800000,a6      /* 1/256 */
 [a1]   mvkh    .S1 0x3A000000,a6      /* 1/2048 */
        cmpltsp .S1 a9,a19,a0
 [a0]   mvkh    .S1 0x3E000000,a6      /* 1/8 */
        subsp   .L1 a9,a19,a4
        nop     3
        mpysp   .M1 a4,a6,a4
        nop     3
        addsp   .L1 a19,a4,a19
        nop     3
        stw     .D1T1 a18,*+a7(8)
        stw     .D1T1 a19,*+a7(12)
        mvkh    .S1 0x3EB30000,a6      /* 0.35 */
 [a1]   mvkh    .S1 0x3E4D0000,a6      /* 0.2 */
        mpysp   .M1 a18,a6,a16
        nop     3
        mvkh    .S1 0x41200000,a6      /* 10 */
 [a1]   mvkh    .S1 0x40400000,a6      /* 3 */
        mpysp   .M1 a19,a6,a17
        nop     3
        cmpgtsp .S1 a9,a16,a1
 [a1]   cmpgtsp .S1 a9,a17,a1
        stw     .D1T1 a1,*+a7(16)
        ldw     .D1T1 *+a7(20),a0
        nop     4
        add     .L1 1,a0,a0
        stw     .D1T1 a0,*+a7(20)
        addk    .S1 24,a7
        mvk     .S1 7,a2
.Lcw_shift:
        ldw     .D1T1 *+a7(0),a4
        nop     4
        extu    .S1 a4,0,31,a0
        add     .L1 a4,a4,a4
        or      .L1 a4,a1,a4
        stw     .D1T1 a4,*a7++(4)
        mv      .L1 a0,a1
        sub     .L1 a2,1,a2
 [a2]   bnop    .S1 .Lcw_shift,5
.Lcw_done:
        ldw     .D1T1 *+a5(4),a0
        nop     4
        cmpeq   .L1 2,a0,a1
 [a1]   bnop    .S1 .Lwait,5
 [a0]   bnop    .S1 .Ldone,5
        ldw     .D1T1 *+a5(0),a4
        nop     4
        mvk     .S1 256,a2
        sub     .L1 a2,a4,a2
        cmplt   .L1 a3,a2,a1
 [a1]   mv      .L1 a3,a2
        mvk     .S1 0,a0
        cmpeq   .L1 0,a4,a1
 [a1]   stw     .D1T1 a0,*+a5(16)
        ldw     .D1T1 *+a5(16),a9
        add     .L1 a5,a4,a7
        addk    .S1 32,a7
        mvkl    .S1 SCALE,a6
        mvkh    .S1 SCALE,a6
        nop     4
.Lloop:
        ldw     .D1T1 *a8++(4),a0
        nop     4
        mpysp   .M1 a0,a6,a0
        nop     3
        spint   .L1 a0,a0
        nop     3
        sshl    .S1 a0,24,a0
        shr     .S1 a0,24,a0
        stb     .D1T1 a0,*a7++(1)
        extu    .S1 a0,24,24,a1
        add     .L1 a9,a1,a9
        sub     .L1 a2,1,a2
 [a2]   bnop    .S1 .Lloop,5
        sub     .L1 a7,a5,a4
        addk    .S1 -32,a4
        stw     .D1T1 a4,*+a5(0)
        stw     .D1T1 a9,*+a5(16)
        mvk     .S1 256,a1
        cmpeq   .L1 a4,a1,a1
 [!a1]  bnop    .S1 .Ldone,5

        ldw     .D1T1 *+a5(28),a4
        nop     4
        cmpeq   .L1 2,a4,a0
        cmpeq   .L1 7,a4,a1
        or      .L1 a0,a1,a0
 [!a0]  bnop    .S1 .Lframe_ready,5
        mv      .L1 a5,a7
        addk    .S1 32,a7              /* samples */
        mv      .L1 a7,a6
        addk    .S1 276,a6
        ldw     .D1T1 *+a6(0),a4       /* counter */
        nop     4
        addk    .S1 28,a6              /* oldest history word */
        mvkh    .S1 CW_MAGIC,a4
        mvk     .S1 8,a1
.Lcw_word:
        mvk     .S1 32,a2
.Lcw_bit:
        ldbu    .D1T1 *+a7(0),a0
        nop     4
        sub     .L1 a9,a0,a9
        extu    .S1 a0,0,1,a0
        add     .L1 a0,a0,a0
        extu    .S1 a4,0,31,a16
        add     .L1 a4,a4,a4
        or      .L1 a0,a16,a0
        add     .L1 a9,a0,a9
        stb     .D1T1 a0,*a7++(1)
        sub     .L1 a2,1,a2
 [a2]   bnop    .S1 .Lcw_bit,5
        ldw     .D1T1 *+a6(0),a4
        addk    .S1 -4,a6
        nop     4
        sub     .L1 a1,1,a1
 [a1]   bnop    .S1 .Lcw_word,5
.Lframe_ready:
        ldw     .D1T1 *+a5(8),a0
        nop     4
        extu    .S1 a0,28,28,a0
        ldw     .D1T1 *+a5(28),a1
        nop     4
        sshl    .S1 a1,4,a1
        add     .L1 a0,a1,a0
        stw     .D1T1 a0,*+a5(8)
        add     .L1 a9,a0,a9
        addk    .S1 166,a9
        stw     .D1T1 a9,*+a5(16)
        mvk     .S1 0,a0
        stw     .D1T1 a0,*+a5(12)
        stw     .D1T1 a0,*+a5(24)
        mvk     .S1 1,a0
        stw     .D1T1 a0,*+a5(4)
        bnop    .S1 .Ldone,5
.Lwait:
        ldw     .D1T1 *+a5(20),a2
        nop     4
        sub     .L1 a2,a3,a2
        mvk     .S1 0,a0
        cmplt   .L1 a0,a2,a1           /* true if a2 > 0 */
 [a1]   stw     .D1T1 a2,*+a5(20)
 [a1]   bnop    .S1 .Ldone,5
        stw     .D1T1 a0,*+a5(20)
        stw     .D1T1 a0,*+a5(0)
        stw     .D1T1 a0,*+a5(4)
.Ldone:
        ldw     .D2T2 *+b15(4),b3
        nop     4
        addk    .S2 16,b15
        bnop    .S2 b3,5

        .global af_send
af_send:
        addk    .S2 -32,b15
        stw     .D2T2 b3,*+b15(4)
        stw     .D2T1 a10,*+b15(12)
        stw     .D2T1 a11,*+b15(16)
        stw     .D2T1 a12,*+b15(20)
        callp   .S2 STOCK_LOOP,b3
        stw     .D2T1 a4,*+b15(8)
        mvkl    .S1 STATE,a10
        mvkh    .S1 STATE,a10
        mvkl    .S1 TX_FLAG,a0
        mvkh    .S1 TX_FLAG,a0
        ldhu    .D1T1 *+a0(0),a0
        nop     4
        cmpeq   .L1 0,a0,a1
 [!a1]  bnop    .S1 .Lsource_changed,5
        mvkl    .S1 RX_MODE,a0
        mvkh    .S1 RX_MODE,a0
        ldhu    .D1T1 *+a0(0),a0
        ldw     .D1T1 *+a10(28),a2
        nop     4
        cmpeq   .L1 a2,a0,a1
 [!a1]  bnop    .S1 .Lsource_changed,5
        bnop    .S1 .Lrx_ready,5
.Lsource_changed:
        ldw     .D1T1 *+a10(4),a2
        ldw     .D1T1 *+a10(12),a1
        nop     4
        cmpeq   .L1 1,a2,a0
 [!a1]  mvk     .S1 0,a0
 [!a0]  bnop    .S1 .Ldiscard,5
        mvk     .S1 1,a1
        stw     .D1T1 a1,*+a10(24)   /* let MAIN finish framing, but reject the checksum */
        bnop    .S1 .Lsend_ready,5
.Ldiscard:
        mvk     .S1 0,a1
        stw     .D1T1 a1,*+a10(0)
        stw     .D1T1 a1,*+a10(4)
        stw     .D1T1 a1,*+a10(12)
        stw     .D1T1 a1,*+a10(16)
        stw     .D1T1 a1,*+a10(20)
        bnop    .S1 .Lsdone,5
.Lrx_ready:
        ldw     .D1T1 *+a10(4),a0
        nop     4
        cmpeq   .L1 1,a0,a1
 [!a1]  bnop    .S1 .Lsdone,5
.Lsend_ready:
        ldw     .D1T1 *+a10(12),a11
        nop     4
        mvkl    .S1 QCOUNT,a0
        mvkh    .S1 QCOUNT,a0
        ldhu    .D1T1 *+a0(0),a0
        nop     4
        cmpeq   .L1 0,a0,a1
 [!a1]  bnop    .S1 .Lstore,5
        mvkl    .S1 RX_COUNT,a0
        mvkh    .S1 RX_COUNT,a0
        ldhu    .D1T1 *+a0(0),a0
        nop     4
        cmpeq   .L1 0,a0,a1
 [!a1]  bnop    .S1 .Lstore,5
        mvkl    .S1 RX_STAGE,a0
        mvkh    .S1 RX_STAGE,a0
        ldbu    .D1T1 *+a0(0),a0
        nop     4
        cmpeq   .L1 0,a0,a1
 [!a1]  bnop    .S1 .Lstore,5
        add     .L1 a10,a11,a6
        ldbu    .D1T1 *+a10(8),a2
        ldbu    .D1T1 *+a10(16),a3
        ldbu    .D1T1 *+a6(30),a7
        ldbu    .D1T1 *+a10(24),a8
        nop     4
        mvk     .S1 166,a12
        cmplt   .L1 1,a11,a1
 [a1]   mv      .L1 a7,a12
        cmpeq   .L1 1,a11,a1
 [a1]   mv      .L1 a2,a12
        mvk     .S1 258,a0
        cmpeq   .L1 a0,a11,a1
 [a1]   xor     .L1 a3,a8,a12
        mvk     .S1 249,a4
        callp   .S2 ENQUEUE,b3
        mv      .L1 a12,a4
        callp   .S2 ENQUEUE,b3
        add     .L1 1,a11,a11
        mvk     .S1 259,a0
        cmpeq   .L1 a0,a11,a1
 [a1]   bnop    .S1 .Lfinish,5
.Lstore:
        stw     .D1T1 a11,*+a10(12)
        bnop    .S1 .Lsdone,5
.Lfinish:
        mvk     .S1 WAIT_SAMPLES,a0
        stw     .D1T1 a0,*+a10(20)
        ldw     .D1T1 *+a10(8),a1
        nop     4
        add     .L1 1,a1,a1
        stw     .D1T1 a1,*+a10(8)
        mvk     .S1 0,a0
        stw     .D1T1 a0,*+a10(12)
        mvk     .S1 2,a0
        stw     .D1T1 a0,*+a10(4)
.Lsdone:
        ldw     .D2T1 *+b15(8),a4
        ldw     .D2T1 *+b15(12),a10
        ldw     .D2T1 *+b15(16),a11
        ldw     .D2T1 *+b15(20),a12
        ldw     .D2T2 *+b15(4),b3
        nop     4
        addk    .S2 32,b15
        bnop    .S2 b3,5

        .global af_stock_reply
af_stock_reply:
        /* Replaces the low byte enqueue of a stock 16-bit register reply.
           Its parallel EXTU is retained, so A4 is the unmodified low byte.
           Escape reserved first-byte tags before passing them to MAIN. */
        mvk     .S1 249,a1
        cmpeq   .L1 a4,a1,a0
        mvk     .S1 250,a1
        cmpeq   .L1 a4,a1,a2
        or      .L1 a0,a2,a0
 [!a0]  bnop    .S1 .Lreply_tail,5
        addk    .S2 -16,b15
        stw     .D2T2 b3,*+b15(4)
        stw     .D2T1 a4,*+b15(8)
        mv      .L1 a1,a4
        callp   .S2 ENQUEUE,b3
        ldw     .D2T2 *+b15(4),b3
        ldw     .D2T1 *+b15(8),a4
        nop     4
        addk    .S2 16,b15
.Lreply_tail:
        mvkl    .S2 ENQUEUE,b0
        mvkh    .S2 ENQUEUE,b0
        bnop    .S2 b0,5

        .global af_version
af_version:
        /* First number of the version reply; the caller put the stock value in A4. */
        mvk     .S1 AF_LOW,a4
        bnop    .S1 .Lreply_tail,5
