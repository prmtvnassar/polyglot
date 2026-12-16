; UART send, 7 data bits + even parity + 1 stop, parity worked out on the chip. The engine has no XOR,
; so the parity so far is kept in the program counter: two copies of the bit loop (e_ = even so far,
; o_ = odd so far). Each bit is read back from the tx pin with a 1-tick timed wait to get it into b.
; check: {"kind":"uart_tx","pin":0,"fmt":{"bits":7,"parity":"even","stop":1,"T":20}}
.div 26
.pin tx 0
        set tx, 1
next:   pull
        ld x, 6
        set tx, 0       [19]    ; start bit
e_bit:  out tx, lsb     [5]     ; 6 ticks
        wait 1, tx, 1           ; b = the bit just sent (pins are seen 2-3 ticks late; it has been out 6)
        jmp b, o_cnt            ; a 1 flips the parity
e_cnt:  jmp x--, e_bit  [11]    ; 6 + 1 + 1 + 12 = 20 ticks a bit
        set tx, 0       [19]    ; parity bit when the count of ones is even
        set tx, 1       [19]    ; stop bit
        jmp next
o_bit:  out tx, lsb     [5]
        wait 1, tx, 1
        jmp b, e_cnt
o_cnt:  jmp x--, o_bit  [11]
        set tx, 1       [19]    ; parity bit when the count is odd
        set tx, 1       [19]
        jmp next
