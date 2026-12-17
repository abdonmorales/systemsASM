; Name: Abdon Morales
; Date: April 18, 2026
; Lab #5
;


; BLOCK 1
; OPERATING SYSTEM CODE

.ORIG x500
        
        LD R0, VEC  ; VEC contains x0180 which is the address in the interrupt vector table that needs to contains the startung address of the ISR.
        LD R1, ISR  ; ISR contains the starting address of the ISR.
        ; (1) Initialize interrupt vector table with the starting address of ISR.
        STR R1, R0, #0


        ; (2) Set bit 14 of KBSR. [To Enable Interrupt]
        LD  R2, MASK
        LDI R3, KBSRPTR
        
        NOT R3, R3
        AND R3, R2, R3
        NOT R3, R3
        
        STI R3, KBSRPTR
        
    

        ; (3) Set up system stack to enter user space. So that PC can return to the main user program at x3000.
	      ;     R6 is the Stack Pointer. Remember to Push PC and PSR in the right order. Hint: Refer State Graph
        LD  R3, PSR
        LD  R4, PC
        LD  R6, PC
        
        ADD R6, R6, #-1
        STR R3, R6, #0
        ADD R6, R6, #-1
        STR R4, R6, #0
        
        
        ; (4) Enter user Program.
        RTI
        
VEC     	.FILL x0180
ISR     	.FILL x1700
KBSRPTR		.FILL xFE00
MASK    	.FILL xBFFF
PSR     	.FILL x8002
PC      	.FILL x3000
ENABLEBIT   	.FILL   x4000

.END


; BLOCK 2
; INTERRUPT SERVICE ROUTINE

.ORIG x1700

; Callee save

ST R0, SAVER0
ST R1, SAVER1
ST R2, SAVER2
ST R3, SAVER3
ST R4, SAVER4
ST R7, SAVER7

; CHECK THE KIND OF CHARACTER TYPED AND PRINT THE APPROPRIATE PROMPT

LDI R0, KBDR

LOOP1   LDI R1, DSR
        BRZP    LOOP1
        STI R0, DDR
        ; Check x/X vals for shutdown procedure
        LD R2, NEG_LOW_X
        ADD R4, R0, R2
        BRZ SHUTDOWN

        LD R2, NEG_CAP_X
        ADD R4, R0, R2
        BRZ SHUTDOWN
        ; Check for digits

        LD R2, NEG_ZERO
        ADD R4, R0, R2
        BRN CHECK_UPPER
        LD R2, NEG_NINE
        ADD R4, R0, R2
        BRp CHECK_UPPER
        LEA R0, STRING2
        JSR PRINT
        BR end

CHECK_UPPER
        ; Check uppercase letters
        LD R2, NEG_CAP_A
        ADD R4, R0, R2
        BRN CHECK_LOWER
        LD R2, NEG_CAP_Z
        ADD R4, R0, R2
        BRP CHECK_LOWER
        LEA R0, STRING1
        JSR PRINT
        BR end        

CHECK_LOWER
        ; Check lowercase letters
        LD R2, NEG_LOW_A
        ADD R4, R0, R2
        BRN INVALID
        LD R2, NEG_LOW_Z
        ADD R4, R0, R2
        BRP INVALID
        LEA R0, STRING1
        JSR PRINT
        BR end

INVALID
        LEA R0, STRING3
        JSR PRINT
        BR end

SHUTDOWN
        LEA R0, STRING4
        JSR PRINT
        HALT

end LD R0, SAVER0
    LD R1, SAVER1
    LD R2, SAVER2
    LD R3, SAVER3
    LD R4, SAVER4 
    LD R7, SAVER7
    RTI

PRINT
PR_LOOP
        LDR R1, R0, #0
        BRZ PRINT_DONE
PR_POLL
        LDI R3, DSR
        BRZP PR_POLL
        STI R1, DDR
        ADD R0, R0, #1
        BR PR_LOOP
PRINT_DONE
        RET

KBSR2 .FILL xFE00
KBDR  .FILL xFE02
DSR   .FILL xFE04
DDR   .FILL xFE06

NEG_LOW_X .FILL xFF88
NEG_CAP_X .FILL xFFA8
NEG_ZERO .FILL xFFD0
NEG_NINE .FILL xFFC7
NEG_CAP_A .FILL xFFBF
NEG_CAP_Z .FILL xFFA6
NEG_LOW_A .FILL xFF9F
NEG_LOW_Z .FILL xFF86

SAVER0 .BLKW x1
SAVER1 .BLKW x1
SAVER2 .BLKW x1
SAVER3 .BLKW x1
SAVER4 .BLKW x1
SAVER7 .BLKW x1

; To note, I made changes to the strings in order to match to the output as show in the example in the
; documentation/instruction PDF for the lab.
STRING1 .STRINGZ "\nOperator entered an alphabetic command."
STRING2 .STRINGZ "\nOperator entered a numeric code."
STRING3 .STRINGZ "\nALERT: Input is not a valid command."
STRING4 .STRINGZ "\n========== Control Console Shutdown Requested =========="

.END




; BLOCK 3
; USER PROGRAM

.ORIG x3000

UPPER_LOOP  LEA R0, MESSAGE
            PUTS
            LD  R1, COUNT
            
LOOP_MAIN   ADD R1, R1, #-1
            BRNP LOOP_MAIN
            
            LD  R1, COUNT
LOOP_MAIN2  ADD R1, R1, #-1
            BRNP    LOOP_MAIN2
            
            BR  UPPER_LOOP
            
            
            

; MAIN USER PROGRAM
; PRINT THE MESSAGE "\nConsole status input > " WITH A DELAY LOGIC





COUNT .FILL xFFFF
MESSAGE .STRINGZ  "\nConsole status input > "
.END