; *************************************************************************** 
;             Conway's Game of Life - x86 Boot Sector    
;
;            Copyright (C) 2026 By Ulrik Hørlyk Hjort
;
; Permission is hereby granted, free of charge, to any person obtaining
; a copy of this software and associated documentation files (the
; "Software"), to deal in the Software without restriction, including
; without limitation the rights to use, copy, modify, merge, publish,
; distribute, sublicense, and/or sell copies of the Software, and to
; permit persons to whom the Software is furnished to do so, subject to
; the following conditions:
;
; The above copyright notice and this permission notice shall be
; included in all copies or substantial portions of the Software.
;
; THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
; EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
; MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
; NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE
; LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
; OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION
; WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
; ***************************************************************************   

; Assemble:  nasm -f bin gol.asm -o gol.bin
;
; Grid: 80x25 text-mode characters, full-screen.
; Each cell is one character:
;   alive -> 0xDB white-on-black  (attr 0x0F)
;   dead  -> 0x20 gray-on-black   (attr 0x07)
; Seeded from the BIOS tick counter via a 16-bit Galois LFSR.

BITS 16
ORG  0x7C00

; ---------- constants ----------
W       equ 80              ; grid width  (characters)
H       equ 25              ; grid height (characters)
SZ      equ W * H           ; total cells = 2000

; Two cell buffers, safely below the boot sector in segment 0
BUF_A   equ 0x2000          ; current generation  (2000 bytes)
BUF_B   equ 0x2800          ; next generation     (2000 bytes)

; ============================================================
;  INITIALISE
; ============================================================
    cli
    xor  ax, ax
    mov  ds, ax
    mov  es, ax
    mov  ss, ax
    mov  sp, 0x7C00
    sti

    ; BIOS: set 80x25 16-colour text mode
    mov  ax, 0x0003
    int  0x10

    ; BIOS: hide blinking text cursor
    mov  ah, 0x01
    mov  cx, 0x2607
    int  0x10

; ---------- seed BUF_A with pseudo-random bits ----------
; Use BIOS timer low word as the LFSR starting state.
; XOR a constant so a zero timer still gives a useful seed.
    xor  ax, ax
    int  0x1A               ; -> CX:DX = tick count
    xor  dx, 0xACE1         ; fold in constant
    or   dx, 1              ; LFSR state must be nonzero

    mov  di, BUF_A
    mov  cx, SZ             ; 2000 cells
.seed:
    shr  dx, 1              ; Galois 16-bit LFSR step (maximal-length)
    jnc  .seed_next
    xor  dx, 0xB400         ; feedback taps at bits 15,13,12,10
.seed_next:
    mov  al, dl
    and  al, 1              ; LSB -> cell state (~50 % density)
    stosb                   ; [ES:DI] = AL, DI++
    loop .seed

; ============================================================
;  MAIN LOOP
; ============================================================
.main:

    ; ---- draw BUF_A to text video memory (0xB800:0) ----
    mov  ax, 0xB800
    mov  es, ax

    mov  si, BUF_A
    xor  di, di
    mov  cx, SZ
.draw:
    lodsb                   ; AL = cell, SI++   (uses DS:SI)
    test al, al
    mov  ax, 0x0720         ; dead  ->   attr=07 (gray)
    jz   .blit
    mov  ax, 0x0FDB         ; alive ->  attr=0F (white)
.blit:
    stosw                   ; [ES:DI] = AX, DI+=2
    loop .draw

    xor  ax, ax
    mov  es, ax             ; restore ES = segment 0

    ; ---- zero BUF_B (border cells will stay dead) ----
    mov  di, BUF_B
    mov  cx, SZ
    xor  al, al
    rep  stosb

    ; ---- compute next generation ----
    ; Walk interior cells only: rows 1..H-2, cols 1..W-2.
    ; SI -> BUF_A current cell, DI -> BUF_B destination.
    ; After each row's interior, advance past the two border bytes.
    mov  si, BUF_A + W + 1  ; (row=1, col=1)
    mov  di, BUF_B + W + 1
    mov  bx, H - 2          ; outer loop: H-2 interior rows

.row:
    mov  cx, W - 2          ; inner loop: W-2 interior cols

.col:
    push cx
    xor  cx, cx             ; CL = neighbour count

    ; 8 neighbours - all displacements are <= +/-81, fit in signed byte
    add  cl, [si - 81]      ; (r-1, c-1)
    add  cl, [si - 80]      ; (r-1, c  )
    add  cl, [si - 79]      ; (r-1, c+1)
    add  cl, [si -  1]      ; (r  , c-1)
    add  cl, [si +  1]      ; (r  , c+1)
    add  cl, [si + 79]      ; (r+1, c-1)
    add  cl, [si + 80]      ; (r+1, c  )
    add  cl, [si + 81]      ; (r+1, c+1)

    mov  al, [si]           ; current state
    test al, al
    jnz  .alive

    ; Dead cell: born only if exactly 3 neighbours
    cmp  cl, 3
    jne  .cell_done
    inc  al                 ; AL = 1 (birth)
    jmp  .cell_done

.alive:
    ; Live cell: survive with 2 or 3 neighbours, else die
    cmp  cl, 2
    je   .cell_done         ; AL = 1 (survives)
    cmp  cl, 3
    je   .cell_done         ; AL = 1 (survives)
    xor  al, al             ; AL = 0 (dies)

.cell_done:
    mov  [di], al
    inc  si
    inc  di
    pop  cx
    loop .col

    ; Skip right-border of this row + left-border of next row
    add  si, 2
    add  di, 2
    dec  bx
    jnz  .row

    ; ---- copy BUF_B -> BUF_A (commit next generation) ----
    mov  si, BUF_B
    mov  di, BUF_A
    mov  cx, SZ
    rep  movsb

    ; ---- ~100 ms delay (BIOS INT 15h wait) ----
    ; CX:DX = microseconds to wait = 100 000 = 0x0001_86A0
    mov  ah, 0x86
    mov  cx, 1
    mov  dx, 0x86A0
    int  0x15

    jmp  .main

; ============================================================
;  BOOT SECTOR SIGNATURE
; ============================================================
    times 510 - ($ - $$) db 0
    dw 0xAA55
