# systemsASM · LC-3 operating system and shell

A small operating system for the LC-3, written in LC-3 assembly and run in LC3Tools with privilege checks on. It grew out of an interrupt-driven console lab (`lab5.asm`, kept unchanged).

This branch is a complete implementation written with Claude. The hand-written learning version is developed separately.

## What it does

- Boots in supervisor mode, installs its vectors and drops to user mode.
- Captures keys in an interrupt service routine into a 15-character circular queue.
- Adds two services: `TRAP x30` (nonblocking read) and `TRAP x31` (character output).
- Runs a shell with line editing and five commands.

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

`calc` adds or subtracts signed 16-bit numbers. `hex` converts 0 to 65535. Lines hold up to 63 characters. A longer line, or one that lost keys to a full queue, is discarded and never run.

## Run it

In LC3Tools, open `os.asm` and assemble it. In the simulator, open `os.obj`, set the PC to `x0500`, click **Run**, then click the console and type.

## Test it

```sh
tests/run.sh
```

This uses the simulator inside `/Applications/LC3Tools.app` (tested with 2.1.0 on Apple silicon). Set `LC3TOOLS_APP` if the app is elsewhere. It covers the commands, line editing, both line-length limits, queue overflow, register preservation in the ISR and `halt`.

`tests/baseline.cpp` checks the original lab and needs the LC3Tools source to build.

## Layout

| Address | Contents |
| --- | --- |
| `x0500` | Boot |
| `x1700` | Keyboard ISR |
| `x1800` | `TRAP x30`: R0 = character or `xFFFF`, R1 = dropped-key count; keeps R2–R7 |
| `x1900` | `TRAP x31`: print R0; keeps R0–R7 |
| `x2000`–`x2012` | Queue slots, HEAD, TAIL, DROPS |
| `x3000` | Shell and shared routines |
| `x4000` | `calc` |
| `x4800` | `hex` |
| `x5000` | Line buffer |

Supervisor stack grows down from `x3000`, user stack from `xFE00`. User routines take arguments in R0–R2, preserve R3–R5, use R6 as the stack pointer and return through R7.

The design follows the plan in [docs/phase-0.md](docs/phase-0.md).
