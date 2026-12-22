# LC-3 shell · Four-week build plan

**Phase 0 | Design and baseline complete**
Target the LC-3 in Patt and Patel, third edition, using LC3Tools with privilege checks enabled. Preserve the original console at commit `b43e0ff`. Develop on `worktree`.

## What to demonstrate in four weeks

Boot in supervisor mode, enter user mode, accept an edited line, dispatch a command and run two resident utilities. Demonstrate one rejected input followed by a successful command. Trace a keyboard interrupt and a custom TRAP back to the interrupted code.

A sample session for the finished build follows. These commands are planned.

```text
lc3> echo x
x
lc3> calc 12 + 8
20
lc3> hex 42
x002A
lc3> calc 32767 + 1
overflow
lc3> help
help echo calc hex halt
lc3> halt
```

The first release uses a fixed memory map. Both utilities ship in the same assembled image and return to the shell. A loader, processes, multitasking, heap allocation, a file system and a full editor can wait until after the demo.

## Four weekly milestones

### Week 1 · Capture keys and read one line

- [ ] Create `shell.asm` with the boot block first. Keep the original lab files unchanged. Use one source with multiple origin blocks so only one object needs to load.
- [ ] Initialize the supervisor stack, queue and vectors before enabling keyboard interrupts. Enter user mode at `x3000` and initialize the user stack there.
- [ ] Implement the keyboard ISR and a nonblocking `TRAP x30` to read one queued character. Keep LC3Tools `OUT`, `PUTS` and `HALT`.
- [ ] Print one prompt, read up to 63 characters, echo each printable character once and display the completed line on Enter. Handle a blank line and Backspace at column zero.

**Pass when** typing `echo x` returns the entire line unchanged. Command parsing begins in Week 2. Repeated input must cross a queue wrap without losing order. Fill the queue deliberately with consumption paused and verify the overflow behavior below.

### Week 2 · Interpret commands

- [ ] Implement `READLINE`, string comparison and token splitting as user subroutines. Skip leading spaces, compare whole command names and preserve spaces inside the argument text.
- [ ] Dispatch lowercase `help`, `echo` and `halt`. Only an exact `halt` with no arguments may stop the machine. A blank line reprompts. Unknown commands report an error.
- [ ] Handle CR, LF, CRLF, Backspace and Delete. Check the actual keys LC3Tools delivers on your machine. Treat a CRLF pair as one Enter.

**Pass when** `echo x` prints only `x` as the result. Try `halted`, `halt now`, an empty line, a 63-character line and a 64-character line. Each must return to a usable prompt. Reject overlong input through Enter without executing its prefix.

### Week 3 · Own console output

- [ ] Add `TRAP x31` for character output. Poll the display status register before writing each character. Keep a user-mode string routine that walks a zero-terminated string and calls `x31`.
- [ ] Switch shell output to the new routine. Keep LC3Tools `HALT` for shutdown. Check a keyboard interrupt arriving during a long print.
- [ ] Document each routine's inputs, outputs and saved registers. Capture a trace of user → TRAP → ISR → TRAP → user.

**Pass when** a prompt and an echo work with no direct `OUT` or `PUTS` in the shell. Break at `x1900` and verify that the return restores the caller's PC, PSR and stack pointer. The stock halt message may still use stock services.

### Week 4 · Run utilities and package the demo

- [ ] Share decimal parsing and number formatting. Implement `hex` for unsigned decimal 0–65535 and `calc` for signed 16-bit addition and subtraction. Reject invalid text, missing operands and overflow.
- [ ] Call resident entry points with `JSRR`. Each receives the argument string in R0, prints a result or error, restores the stack and returns with `RET`.
- [ ] Run both utilities repeatedly. Test `hex 0`, `hex 65535`, `hex 65536`, `calc -2 - 3` and `calc 32767 + 1`. Record results, build instructions and a short demo.

**Pass when** a clean simulator session reproduces the sample transcript and each utility returns to the same shell with the same user stack depth. If time runs short, keep the verified I/O path and finish `hex` first.

## First coding session

1. Load the original object and inspect the baseline below. Then start a new image with the same three entry addresses. Keep the first checkpoint small enough to single-step.
2. At `x0500`, initialize R6 to `x3000`, clear head, tail and the dropped-key counter, install the keyboard vector and the read service, and enable KBSR bit 14 last. Construct the saved PSR and PC on the supervisor stack and execute `RTI`.
3. At `x3000`, set the user R6 to `xFE00` and stop in a temporary loop. Set a breakpoint in the ISR at `x1700`. Type `x`, step through one interrupt, then inspect the queue.
4. Expect `M[x2000] = x0078`, head = 1, tail = 0 and no shutdown. Verify return to the loop and unchanged user registers. Only then add the dequeue loop and line editing.

## Planned memory map

All addresses are word addresses. These are reservations for the new image. Verify section ends after each build.

| Inclusive range | Owner and purpose |
| --- | --- |
| `x0000–x00FF` | TRAP table. Patch only `x0030` and later `x0031` during boot. |
| `x0100–x01FF` | Interrupt and exception table. Set `M[x0180] = x1700`. |
| `x0200–x04FF` | Reserve for LC3Tools startup, services and exception handlers. |
| `x0500–x16FF` | Project bootstrap and supervisor helpers. |
| `x1700–x17FF` | Keyboard ISR. |
| `x1800–x18FF` | Read service at `x1800`. |
| `x1900–x1FFF` | Output service at `x1900` and future supervisor routines. |
| `x2000–x20FF` | Supervisor queue, indices and diagnostics. |
| `x2100–x2BFF` | Reserve for growth. |
| `x2C00–x2FFF` | Supervisor stack, predecrement from `x3000`. |
| `x3000–x3FFF` | User shell, parser and shared routines. |
| `x4000–x47FF` | Calculator entry at `x4000`. |
| `x4800–x4FFF` | Hex converter entry at `x4800`. |
| `x5000–xEFFF` | User data. Reserve `x5000–x503F` for 63 characters and a terminating zero. |
| `xF000–xFDFF` | User stack, predecrement from `xFE00`. Never dereference the empty stack pointer. |
| `xFE00–xFFFF` | Device and reserved addresses. KBSR, KBDR, DSR and DDR are at `xFE00`, `xFE02`, `xFE04` and `xFE06`. |

These stack limits are software conventions. Place a sentinel at the low end of each stack during testing. Load distant addresses from nearby `.FILL` constants. Use `JSRR` for calls outside the signed PC-relative range of `JSR`.

## Input and service contracts

```text
keyboard → ISR → supervisor queue → TRAP x30 → READLINE → command dispatcher
                                                              ↓
display  ← TRAP x31 ← user string routine ← shell or resident utility
```

**One keyboard reader.** Only the ISR reads KBDR. Save the registers it touches, read the character even when the queue is full, enqueue or count the drop, restore registers and return with `RTI`. Do no printing or command parsing inside the ISR. Avoid stock `GETC` and `IN` once interrupts own the keyboard because those services also consume KBDR.

**Queue.** Use 16 words at `x2000–x200F`. Head at `x2010` names the next write slot. Tail at `x2011` names the next read slot. The ISR alone advances head and the read service alone advances tail. Compute the next index with `(index + 1) AND x000F`. Equal indices mean empty. When next head equals tail, all 15 usable slots are occupied. Write data before publishing head. Read data before advancing tail.

**Overflow.** On a full queue, drop the newest key and increment a 16-bit counter at `x2012`. Return a snapshot of the counter with every read. On a change, discard the damaged line through the next Enter and print a warning. If Enter was lost, another Enter may be needed. For a wrap test, enqueue A through O, try P while full, consume A through J, then enqueue Q through Z. Expect K through O followed by Q through Z, with exactly one drop.

| Service | Contract |
| --- | --- |
| `TRAP x30` · `TRYGETC` | Set `M[x0030] = x1800`. Return R0 = character or `xFFFF` if empty, R1 = drop counter. Preserve R2–R7. The user loop checks the counter and executes `ADD R0,R0,#0` before branching on the negative sentinel. |
| `TRAP x31` · `PUTC` | Set `M[x0031] = x1900`. Accept one ASCII character in R0. Preserve R0–R7. Wait for DSR bit 15 and write to DDR. |

Use `RTI` for both services. It restores the saved PSR, including condition codes, so test returned values explicitly. Save scratch registers on the supervisor stack so an interrupt can nest during output. In user subroutines, R0–R2 are arguments/results or scratch, R3–R5 are callee-saved, R6 is the stack pointer and R7 is the return link. Save R7 before nested subroutine calls.

**After the demo.** To replace standard services, first test a blocking input wrapper over the queue and test output independently. Then redirect compatible standard vectors one at a time. The nonblocking `x30` contract differs from blocking `GETC`. Keep the default halt and exception handling until replacements have their own tests.

## Evidence and reading

The Phase 0 run used [LC3Tools revision 1afe7a0](https://github.com/chiragsakhuja/lc3tools/tree/1afe7a098f61590bd7ec569b753c01abaebb715a) on macOS, with privilege checks enabled. The rebuilt lab object matched the tracked file byte for byte. Boot began at PC `x0500`, PSR `x0002`. At user entry, PC was `x3000`, PSR was `x8002`, `M[x0180]` was `x1700` and KBSR was `x4000`. Input `Az9?x` produced five interrupts, four returns and shutdown. Rapid input can put the next key directly after the previous message because the original prompt runs on a timer.

The [stock OS source](https://github.com/chiragsakhuja/lc3tools/blob/1afe7a098f61590bd7ec569b753c01abaebb715a/src/backend/lc3os.cpp) assigns `x20–x25` to standard services. In this build, `x30` and `x31` both pointed to the undefined-service handler at `x038C` before boot. Recheck these entries when changing simulator versions.

Use [Patt and Patel, third edition](https://www.mheducation.com/highered/product/introduction-to-computing-systems-from-bits-and-gates-to-c-c%2B%2B-and-beyond-patt.html). Read Chapters 8 and 9 for the queue and I/O, Chapter 7 for the parser and call conventions, Appendix A for instruction semantics, Appendix C for interrupt tracing and Chapter 10 for calculator design.
