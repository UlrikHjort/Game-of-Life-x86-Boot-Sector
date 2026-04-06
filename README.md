# Game of Life - x86 Boot Sector

Conway's Game of Life in 512 bytes of x86 real-mode assembly.
Boot directly in QEMU.

![gof](./gof.png)

## Build and Run

```bash
make          # assemble
make run      # assemble + boot in QEMU
```

Or manually:

```bash
nasm -f bin gol.asm -o gol.bin
qemu-system-i386 -L /usr/local/share/qemu gol.bin
```

## How it works

| Detail | Value |
|---|---|
| Mode | BIOS text mode 3 - 80*25 characters |
| Alive cell |  (0xDB) white on black |
| Dead cell |  (0x20) gray on black |
| Grid | 80*25 = 2 000 cells, border always dead |
| Seed | BIOS tick counter -> 16-bit Galois LFSR (~50 % density) |
| Speed | ~10 gen/s (100 ms delay via INT 15h) |
| Code size | ~204 bytes (308 bytes of padding before signature) |

### Memory layout (segment 0)

```
0x0000-0x04FF   BIOS IVT + data area
0x2000-0x27CF   BUF_A - current generation
0x2800-0x2FCF   BUF_B - next generation
0x7C00-0x7DFF   Boot sector (this code)
0xB800:0000     Text video memory
```

### Main loop

1. **Draw** - copy BUF_A to `0xB800:0` as char+attribute word pairs
2. **Compute** - walk interior cells, sum 8 neighbours, apply rules into BUF_B
3. **Swap** - `rep movsb` BUF_B -> BUF_A
4. **Delay** - INT 15h AH=86h, 100 ms
5. Repeat

The 8-neighbour sum use direct `add cl, [si +/- N]` with +/-81 max displacement,
which fit in a signed 8-bit ModRM byte (3 bytes per access, 24 bytes total).

## Tuning

**Speed** - change the delay in `gol.asm`:
```nasm
; CX:DX = microseconds.  Examples:
mov cx, 0  \
mov dx, 0      ; no delay (as fast as QEMU can go)

mov cx, 0  \
mov dx, 0xD400 ; ~54 ms  (~18 gen/s)

mov cx, 1  \
mov dx, 0x86A0 ; 100 ms  (~10 gen/s)  <- default

mov cx, 3  \
mov dx, 0xD090 ; 250 ms  (~4  gen/s)
```

**Seed** - the LFSR constant `0xACE1` in `.seed` can be changed to get a
different deterministic start pattern when the BIOS timer reads zero.
