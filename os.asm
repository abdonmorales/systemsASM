; os.asm - a small LC-3 operating system and shell for LC3Tools
;
; One image. Start at x0500 in supervisor mode with privilege checks on.
;
;   keyboard -> ISR -> queue -> TRAP x30 -> READLINE -> shell -> utility
;   display  <- TRAP x31 <- PUTSTR <- shell or utility
;
; User calling convention: R0-R2 arguments, results and scratch,
; R3-R5 preserved by the callee, R6 stack pointer, R7 return address.

; ======================================================================
; Boot (supervisor)
; ======================================================================
.ORIG x0500
        LD   R6, SSPINIT
        LD   R1, QBOOT
        AND  R0, R0, #0
        STR  R0, R1, #16        ; HEAD = 0
        STR  R0, R1, #17        ; TAIL = 0
        STR  R0, R1, #18        ; DROPS = 0

        LD   R0, ISRADDR
        STI  R0, KBVEC          ; keyboard interrupt vector
        LD   R0, GETADDR
        STI  R0, GETVEC         ; TRAP x30
        LD   R0, PUTADDR
        STI  R0, PUTVEC         ; TRAP x31

        LD   R0, USERPSR
        ADD  R6, R6, #-1
        STR  R0, R6, #0
        LD   R0, USERPC
        ADD  R6, R6, #-1
        STR  R0, R6, #0
        LD   R0, IEBIT
        STI  R0, KBSRADDR       ; enable keyboard interrupts last
        RTI

SSPINIT  .FILL x3000
QBOOT    .FILL x2000
ISRADDR  .FILL x1700
KBVEC    .FILL x0180
GETADDR  .FILL x1800
GETVEC   .FILL x0030
PUTADDR  .FILL x1900
PUTVEC   .FILL x0031
USERPSR  .FILL x8002
USERPC   .FILL x3000
IEBIT    .FILL x4000
KBSRADDR .FILL xFE00
.END

; ======================================================================
; Keyboard ISR: the only reader of KBDR and the only writer of HEAD
; ======================================================================
.ORIG x1700
        ADD  R6, R6, #-5
        STR  R0, R6, #0
        STR  R1, R6, #1
        STR  R2, R6, #2
        STR  R3, R6, #3
        STR  R4, R6, #4

        LDI  R0, KBDRADDR       ; always read the key, even when full
        LD   R1, QISR
        LDR  R2, R1, #16        ; R2 = HEAD
        ADD  R3, R2, #1
        AND  R3, R3, #15        ; R3 = next HEAD
        LDR  R4, R1, #17        ; R4 = TAIL
        NOT  R4, R4
        ADD  R4, R4, #1
        ADD  R4, R3, R4         ; next HEAD - TAIL
        BRz  QFULL

        ADD  R4, R1, R2
        STR  R0, R4, #0         ; write the data first
        STR  R3, R1, #16        ; then publish it
        BRnzp ISRDONE

QFULL   LDR  R4, R1, #18        ; drop the newest key and count it
        ADD  R4, R4, #1
        STR  R4, R1, #18

ISRDONE LDR  R0, R6, #0
        LDR  R1, R6, #1
        LDR  R2, R6, #2
        LDR  R3, R6, #3
        LDR  R4, R6, #4
        ADD  R6, R6, #5
        RTI

KBDRADDR .FILL xFE02
QISR     .FILL x2000
.END

; ======================================================================
; TRAP x30, TRYGETC: R0 = character or xFFFF if empty, R1 = DROPS.
; Preserves R2-R7. RTI restores the caller's condition codes, so the
; caller must test R0 itself.
; ======================================================================
.ORIG x1800
        ADD  R6, R6, #-2
        STR  R2, R6, #0
        STR  R3, R6, #1

        LD   R1, QGET
        LDR  R2, R1, #17        ; R2 = TAIL
        LDR  R3, R1, #16        ; R3 = HEAD
        NOT  R3, R3
        ADD  R3, R3, #1
        ADD  R3, R3, R2         ; TAIL - HEAD
        BRz  QEMPTY

        ADD  R3, R1, R2
        LDR  R0, R3, #0         ; take the data before freeing the slot
        ADD  R2, R2, #1
        AND  R2, R2, #15
        STR  R2, R1, #17
        BRnzp GETDONE

QEMPTY  AND  R0, R0, #0
        ADD  R0, R0, #-1

GETDONE LDR  R1, R1, #18
        LDR  R2, R6, #0
        LDR  R3, R6, #1
        ADD  R6, R6, #2
        RTI

QGET    .FILL x2000
.END

; ======================================================================
; TRAP x31, PUTC: print the character in R0. Preserves R0-R7.
; ======================================================================
.ORIG x1900
        ADD  R6, R6, #-1
        STR  R1, R6, #0
PUTWAIT LDI  R1, DSRADDR
        BRzp PUTWAIT
        STI  R0, DDRADDR
        LDR  R1, R6, #0
        ADD  R6, R6, #1
        RTI

DSRADDR .FILL xFE04
DDRADDR .FILL xFE06
.END

; ======================================================================
; Keyboard queue: 16 slots, 15 usable
; ======================================================================
.ORIG x2000
QSLOTS  .BLKW #16
QHEAD   .FILL #0                ; x2010, next write (ISR only)
QTAIL   .FILL #0                ; x2011, next read (TRYGETC only)
QDROPS  .FILL #0                ; x2012, keys lost to a full queue
.END

; ======================================================================
; Shell and shared routines (user)
; ======================================================================
.ORIG x3000
        LD   R6, USERSP
        LEA  R0, BANNER
        JSR  PUTSTR

SHELL   LEA  R0, PROMPT
        JSR  PUTSTR
        JSR  READLINE           ; R0 = 0 ok, 1 too long, 2 keys lost
        ADD  R0, R0, #0
        BRz  LINEOK
        ADD  R0, R0, #-1
        BRz  TOOLONG
        LEA  R0, MSGLOST
        BRnzp REPORT
TOOLONG LEA  R0, MSGLONG
REPORT  JSR  PUTSTR
        BRnzp SHELL

LINEOK  LD   R0, LINEPTR
        JSR  SKIPSP
        LDR  R1, R0, #0
        BRz  SHELL              ; blank line
        ADD  R3, R0, #0         ; R3 = start of the command word
        LEA  R4, COMMANDS       ; R4 -> (name, entry) pairs
FIND    LDR  R1, R4, #0
        BRz  UNKNOWN
        ADD  R0, R3, #0
        JSR  MATCH              ; R0 = argument text, or 0
        ADD  R0, R0, #0
        BRnp DISPATCH
        ADD  R4, R4, #2
        BRnzp FIND
DISPATCH
        JSR  SKIPSP
        LDR  R2, R4, #1
        JSRR R2                 ; command gets R0 = arguments
        BRnzp SHELL
UNKNOWN LEA  R0, MSGWHAT
        BRnzp REPORT

USERSP  .FILL xFE00
LINEPTR .FILL x5000

COMMANDS
        .FILL NHELP
        .FILL CMDHELP
        .FILL NECHO
        .FILL CMDECHO
        .FILL NHALT
        .FILL CMDHALT
        .FILL NHEX
        .FILL x4800
        .FILL NCALC
        .FILL x4000
        .FILL #0

NHELP   .STRINGZ "help"
NECHO   .STRINGZ "echo"
NHALT   .STRINGZ "halt"
NHEX    .STRINGZ "hex"
NCALC   .STRINGZ "calc"

BANNER  .STRINGZ "\nsystemsASM shell. Type help.\n"
PROMPT  .STRINGZ "lc3> "
MSGWHAT .STRINGZ "unknown command\n"
MSGLONG .STRINGZ "line too long\n"
MSGLOST .STRINGZ "keys lost, line discarded\n"

; ---- built-in commands -----------------------------------------------
CMDHELP LEA  R0, MSGHELP
        BRnzp PUTSTR            ; PUTSTR returns for us

CMDECHO ADD  R6, R6, #-1
        STR  R7, R6, #0
        JSR  PUTSTR
        AND  R0, R0, #0
        ADD  R0, R0, #10
        TRAP x31
        LDR  R7, R6, #0
        ADD  R6, R6, #1
        RET

CMDHALT LDR  R1, R0, #0
        BRnp HALTUSE            ; "halt now" must not stop the machine
        HALT
        BRnzp SHELL
HALTUSE LEA  R0, MSGHUSE
        BRnzp PUTSTR

MSGHELP .STRINGZ "help echo calc hex halt\n"
MSGHUSE .STRINGZ "usage: halt\n"

; ---- PUTSTR: print the string at R0. Uses R0, R1. ---------------------
PUTSTR  ADD  R1, R0, #0
PSLOOP  LDR  R0, R1, #0
        BRz  PSDONE
        TRAP x31
        ADD  R1, R1, #1
        BRnzp PSLOOP
PSDONE  RET

; ---- SKIPSP: advance R0 past spaces. Uses R1, R2. ---------------------
SKIPSP  LD   R2, NEGSP
SKLOOP  LDR  R1, R0, #0
        ADD  R1, R1, R2
        BRnp SKDONE
        ADD  R0, R0, #1
        BRnzp SKLOOP
SKDONE  RET
NEGSP   .FILL #-32

; ---- MATCH: is the word at R0 the name at R1? -------------------------
; Returns R0 = address just after the word, or 0.
MATCH   ADD  R6, R6, #-1
        STR  R5, R6, #0
MLOOP   LDR  R2, R1, #0
        BRz  MNAMEEND
        LDR  R5, R0, #0
        NOT  R5, R5
        ADD  R5, R5, #1
        ADD  R5, R2, R5
        BRnp MFAIL
        ADD  R0, R0, #1
        ADD  R1, R1, #1
        BRnzp MLOOP
MNAMEEND
        LDR  R2, R0, #0         ; the input word must end here too
        BRz  MDONE
        ADD  R2, R2, #-16
        ADD  R2, R2, #-16
        BRz  MDONE
MFAIL   AND  R0, R0, #0
MDONE   LDR  R5, R6, #0
        ADD  R6, R6, #1
        RET

; ---- READLINE: read one edited line into x5000 ------------------------
; Returns R0 = 0 ok, 1 too long, 2 keys lost. R3 = length, R4 = status,
; R5 = buffer. Accepts LF, CR or CRLF, and Backspace or Delete.
READLINE
        ADD  R6, R6, #-4
        STR  R3, R6, #0
        STR  R4, R6, #1
        STR  R5, R6, #2
        STR  R7, R6, #3
        AND  R3, R3, #0
        AND  R4, R4, #0
        LD   R5, RLBUF

RLWAIT  TRAP x30
        LD   R2, LASTDROPS
        NOT  R2, R2
        ADD  R2, R2, #1
        ADD  R2, R1, R2         ; did DROPS change?
        BRz  RLSAME
        ST   R1, LASTDROPS
        AND  R4, R4, #0
        ADD  R4, R4, #2
RLSAME  ADD  R0, R0, #0
        BRn  RLWAIT

        ADD  R2, R0, #-13       ; CR
        BRnp RLNOTCR
        AND  R2, R2, #0
        ADD  R2, R2, #1
        ST   R2, SAWCR
        BRnzp RLEND
RLNOTCR ADD  R2, R0, #-10       ; LF
        BRnp RLNOTLF
        LD   R2, SAWCR
        BRz  RLEND
        AND  R2, R2, #0         ; second half of CRLF
        ST   R2, SAWCR
        BRnzp RLWAIT
RLNOTLF AND  R2, R2, #0
        ST   R2, SAWCR
        ADD  R2, R0, #-8        ; Backspace
        BRz  RLERASE
        LD   R2, NEGDEL
        ADD  R2, R0, R2
        BRz  RLERASE
        BRp  RLWAIT             ; above Delete: ignore
        ADD  R2, R0, #-16
        ADD  R2, R2, #-16
        BRn  RLWAIT             ; other control keys: ignore

        LD   R2, NEGMAX
        ADD  R2, R3, R2
        BRn  RLSTORE
        ADD  R4, R4, #0
        BRnp RLWAIT
        ADD  R4, R4, #1         ; too long: keep reading until Enter
        BRnzp RLWAIT
RLSTORE ADD  R2, R5, R3
        STR  R0, R2, #0
        ADD  R3, R3, #1
        TRAP x31                ; echo
        BRnzp RLWAIT

RLERASE ADD  R3, R3, #0
        BRz  RLWAIT             ; nothing to erase
        ADD  R3, R3, #-1
        AND  R0, R0, #0
        ADD  R0, R0, #8
        TRAP x31
        BRnzp RLWAIT

RLEND   AND  R0, R0, #0
        ADD  R0, R0, #10
        TRAP x31
        ADD  R2, R5, R3
        AND  R0, R0, #0
        STR  R0, R2, #0         ; terminate the line
        ADD  R0, R4, #0
        LDR  R3, R6, #0
        LDR  R4, R6, #1
        LDR  R5, R6, #2
        LDR  R7, R6, #3
        ADD  R6, R6, #4
        RET

RLBUF     .FILL x5000
NEGDEL    .FILL #-127
NEGMAX    .FILL #-63
LASTDROPS .FILL #0
SAWCR     .FILL #0

; ---- PARSEU: unsigned decimal at R0, 0 to 65535 -----------------------
; Returns R0 = value, R1 = first unread character,
; R2 = 0 ok, 1 no digits, 2 out of range.
PARSEU  ADD  R6, R6, #-3
        STR  R3, R6, #0
        STR  R4, R6, #1
        STR  R5, R6, #2
        ADD  R1, R0, #0
        AND  R3, R3, #0         ; value
        AND  R4, R4, #0         ; digit count
PULOOP  LDR  R0, R1, #0
        LD   R2, NEGZERO
        ADD  R2, R0, R2         ; R2 = digit
        BRn  PUEND
        ADD  R5, R2, #-10
        BRzp PUEND
        ADD  R3, R3, #0
        BRn  PURANGE            ; already at least 32768
        LD   R0, NEG6553
        ADD  R5, R3, R0
        BRn  PUMUL
        BRp  PURANGE
        ADD  R5, R2, #-6        ; value = 6553: last digit must be <= 5
        BRzp PURANGE
PUMUL   ADD  R3, R3, R3         ; 2v
        ADD  R5, R3, R3         ; 4v
        ADD  R5, R5, R5         ; 8v
        ADD  R3, R3, R5         ; 10v
        ADD  R3, R3, R2
        ADD  R4, R4, #1
        ADD  R1, R1, #1
        BRnzp PULOOP
PUEND   AND  R2, R2, #0
        ADD  R4, R4, #0
        BRp  PUOUT
        ADD  R2, R2, #1
        BRnzp PUOUT
PURANGE AND  R2, R2, #0
        ADD  R2, R2, #2
PUOUT   ADD  R0, R3, #0
        LDR  R3, R6, #0
        LDR  R4, R6, #1
        LDR  R5, R6, #2
        ADD  R6, R6, #3
        RET
NEGZERO .FILL #-48
NEG6553 .FILL #-6553

; ---- PARSES: signed decimal at R0, -32768 to 32767 --------------------
; Same outputs as PARSEU.
PARSES  ADD  R6, R6, #-2
        STR  R3, R6, #0
        STR  R7, R6, #1
        AND  R3, R3, #0         ; 1 if negative
        LDR  R1, R0, #0
        LD   R2, NEGMINUS
        ADD  R1, R1, R2
        BRnp PSGO
        ADD  R3, R3, #1
        ADD  R0, R0, #1
PSGO    JSR  PARSEU
        ADD  R2, R2, #0
        BRnp PSOUT
        ADD  R3, R3, #0
        BRp  PSNEG
        ADD  R0, R0, #0
        BRn  PSRANGE
        BRnzp PSOK
PSNEG   ADD  R0, R0, #0
        BRzp PSFLIP
        LD   R2, MINNEG
        ADD  R2, R0, R2         ; only 32768 (x8000) is allowed
        BRnp PSRANGE
PSFLIP  NOT  R0, R0
        ADD  R0, R0, #1
PSOK    AND  R2, R2, #0
        BRnzp PSOUT
PSRANGE AND  R2, R2, #0
        ADD  R2, R2, #2
PSOUT   LDR  R3, R6, #0
        LDR  R7, R6, #1
        ADD  R6, R6, #2
        RET
NEGMINUS .FILL #-45
MINNEG   .FILL x8000

; ---- PRINTS: print R0 as signed decimal -------------------------------
PRINTS  ADD  R0, R0, #0
        BRzp PRINTU
        ADD  R1, R0, #0
        LD   R0, CHMINUS
        TRAP x31
        NOT  R0, R1
        ADD  R0, R0, #1         ; x8000 stays x8000 = 32768 unsigned

; ---- PRINTU: print R0 as unsigned decimal -----------------------------
; R3 = remainder, R4 -> negated powers of ten, R5 = printed something.
PRINTU  ADD  R6, R6, #-3
        STR  R3, R6, #0
        STR  R4, R6, #1
        STR  R5, R6, #2
        ADD  R3, R0, #0
        LEA  R4, POWERS
        AND  R5, R5, #0
PDNEXT  LDR  R1, R4, #0
        BRz  PDDONE
        AND  R2, R2, #0         ; digit
PDSUB   ADD  R3, R3, #0
        BRn  PDTAKE             ; unsigned >= 32768 >= any power
        ADD  R0, R3, R1
        BRn  PDEMIT
PDTAKE  ADD  R3, R3, R1
        ADD  R2, R2, #1
        BRnzp PDSUB
PDEMIT  ADD  R0, R2, R5
        BRp  PDPRINT
        ADD  R0, R1, #1         ; always print the ones digit
        BRnp PDSKIP
PDPRINT LD   R0, CHZERO
        ADD  R0, R0, R2
        TRAP x31
        AND  R5, R5, #0
        ADD  R5, R5, #1
PDSKIP  ADD  R4, R4, #1
        BRnzp PDNEXT
PDDONE  LDR  R3, R6, #0
        LDR  R4, R6, #1
        LDR  R5, R6, #2
        ADD  R6, R6, #3
        RET
POWERS  .FILL #-10000
        .FILL #-1000
        .FILL #-100
        .FILL #-10
        .FILL #-1
        .FILL #0
CHZERO  .FILL #48
CHMINUS .FILL #45

; ---- PRINTHEX: print R0 as x followed by four hex digits --------------
PRINTHEX
        ADD  R6, R6, #-2
        STR  R3, R6, #0
        STR  R4, R6, #1
        ADD  R3, R0, #0
        LD   R0, CHX
        TRAP x31
        AND  R4, R4, #0
        ADD  R4, R4, #4         ; four digits
PHDIGIT AND  R2, R2, #0
        AND  R1, R1, #0
        ADD  R1, R1, #4         ; four bits per digit
PHBIT   ADD  R2, R2, R2
        ADD  R3, R3, #0
        BRzp PHSHIFT
        ADD  R2, R2, #1
PHSHIFT ADD  R3, R3, R3
        ADD  R1, R1, #-1
        BRp  PHBIT
        ADD  R0, R2, #-10
        BRn  PHNUM
        LD   R1, CHA
        BRnzp PHOUT
PHNUM   LD   R1, CHZ
        ADD  R0, R2, #0
PHOUT   ADD  R0, R0, R1
        TRAP x31
        ADD  R4, R4, #-1
        BRp  PHDIGIT
        LDR  R3, R6, #0
        LDR  R4, R6, #1
        ADD  R6, R6, #2
        RET
CHX     .FILL #120
CHA     .FILL #65
CHZ     .FILL #48
.END

; ======================================================================
; calc A + B | calc A - B   (signed 16-bit). R0 = arguments.
; R3 = A, R4 = 1 for subtract, R5 = B.
; ======================================================================
.ORIG x4000
        ADD  R6, R6, #-4
        STR  R3, R6, #0
        STR  R4, R6, #1
        STR  R5, R6, #2
        STR  R7, R6, #3

        LD   R2, CPARSES
        JSRR R2
        ADD  R2, R2, #0
        BRnp CERR
        ADD  R3, R0, #0
        ADD  R0, R1, #0
        LD   R2, CSKIP
        JSRR R2

        AND  R4, R4, #0
        LDR  R1, R0, #0
        LD   R2, CNEGPLUS
        ADD  R2, R1, R2
        BRz  COPOK
        LD   R2, CNEGSUB
        ADD  R2, R1, R2
        BRnp CBAD
        ADD  R4, R4, #1
COPOK   ADD  R0, R0, #1
        LD   R2, CSKIP
        JSRR R2
        LD   R2, CPARSES
        JSRR R2
        ADD  R2, R2, #0
        BRnp CERR
        ADD  R5, R0, #0
        ADD  R0, R1, #0
        LD   R2, CSKIP
        JSRR R2
        LDR  R1, R0, #0
        BRnp CBAD               ; trailing text

        ; R1 = 1 if the value being added to A is negative
        AND  R1, R1, #0
        ADD  R4, R4, #0
        BRp  CSUB
        ADD  R0, R3, R5
        ADD  R5, R5, #0
        BRzp CCHECK
        ADD  R1, R1, #1
        BRnzp CCHECK
CSUB    NOT  R2, R5
        ADD  R2, R2, #1
        ADD  R0, R3, R2
        ADD  R5, R5, #0
        BRnz CCHECK
        ADD  R1, R1, #1
        ; overflow only when both addends share a sign the result lacks
CCHECK  ADD  R3, R3, #0
        BRn  CANEG
        ADD  R1, R1, #0
        BRp  CPRINT
        ADD  R0, R0, #0
        BRn  COVER
        BRnzp CPRINT
CANEG   ADD  R1, R1, #0
        BRz  CPRINT
        ADD  R0, R0, #0
        BRzp COVER

CPRINT  LD   R2, CPRINTS
        JSRR R2
        AND  R0, R0, #0
        ADD  R0, R0, #10
        TRAP x31
        BRnzp CDONE

CERR    ADD  R2, R2, #-2
        BRz  COVER
CBAD    LEA  R0, CMSGBAD
        BRnzp CSAY
COVER   LEA  R0, CMSGOVER
CSAY    LD   R2, CPUTSTR
        JSRR R2
CDONE   LDR  R3, R6, #0
        LDR  R4, R6, #1
        LDR  R5, R6, #2
        LDR  R7, R6, #3
        ADD  R6, R6, #4
        RET

CPARSES  .FILL PARSES
CSKIP    .FILL SKIPSP
CPRINTS  .FILL PRINTS
CPUTSTR  .FILL PUTSTR
CNEGPLUS .FILL #-43
CNEGSUB  .FILL #-45
CMSGBAD  .STRINGZ "usage: calc A + B or calc A - B\n"
CMSGOVER .STRINGZ "overflow\n"
.END

; ======================================================================
; hex N   (unsigned decimal 0 to 65535). R0 = arguments.
; ======================================================================
.ORIG x4800
        ADD  R6, R6, #-2
        STR  R3, R6, #0
        STR  R7, R6, #1

        LD   R2, HPARSEU
        JSRR R2
        ADD  R2, R2, #0
        BRnp HERR
        ADD  R3, R0, #0
        ADD  R0, R1, #0
        LD   R2, HSKIP
        JSRR R2
        LDR  R1, R0, #0
        BRnp HBAD
        ADD  R0, R3, #0
        LD   R2, HPRINT
        JSRR R2
        AND  R0, R0, #0
        ADD  R0, R0, #10
        TRAP x31
        BRnzp HDONE

HERR    ADD  R2, R2, #-2
        BRz  HOVER
HBAD    LEA  R0, HMSGBAD
        BRnzp HSAY
HOVER   LEA  R0, HMSGOVER
HSAY    LD   R2, HPUTSTR
        JSRR R2
HDONE   LDR  R3, R6, #0
        LDR  R7, R6, #1
        ADD  R6, R6, #2
        RET

HPARSEU  .FILL PARSEU
HSKIP    .FILL SKIPSP
HPRINT   .FILL PRINTHEX
HPUTSTR  .FILL PUTSTR
HMSGBAD  .STRINGZ "usage: hex N\n"
HMSGOVER .STRINGZ "overflow\n"
.END
