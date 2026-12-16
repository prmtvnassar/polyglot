; UART receive, 8O1 with the parity checked on the chip. Pushes the byte, then 1 if the parity
; was right or 0 if not. The parity so far is kept in the program counter (e_ / o_ copies).
; check: {"kind":"uart_rx_parity","pin":0,"fmt":{"bits":8,"parity":"odd","stop":1,"T":20}}
.div 26
.pin rx 0
start:  ld x, 7
        wait 0, rx      [29]
e_bit:  in rx, lsb      [16]
        jmp b, o_nx             ; b = the bit just read
e_nx:   jmp x--, e_bit  [1]     ; 17 + 1 + 2 = 20
        wait 1, rx, 1           ; b = parity bit
        jmp b, good
        jmp bad
o_bit:  in rx, lsb      [16]
        jmp b, e_nx
o_nx:   jmp x--, o_bit  [1]
        wait 1, rx, 1
        jmp b, bad
        jmp good
bad:    push
        push                    ; ISR is 0 after a push: status 0
        jmp stop
good:   push
        ld x, 1
        mov isr, x
        push                    ; status 1
stop:   wait 1, rx
        jmp start
