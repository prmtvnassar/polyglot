; UART send, inverted levels (idle low, start bit high), as on a direct RS-232 level line.
; There is no "out inverted": each bit goes to a scratch pin, is read back into b, and the opposite
; level is set on tx. Costs a pin and 3 ticks a bit.
; check: {"kind":"uart_tx","pin":0,"fmt":{"bits":8,"parity":"none","stop":1,"inv":true,"T":20}}
.div 26
.pin tx 0
.pin scr 7
        set tx, 0
next:   pull
        ld x, 7
        set tx, 1       [14]    ; start bit: 15 + 5 ticks until the first data bit = 20
bit:    out scr, lsb    [2]
        wait 1, scr, 1          ; b = the data bit
        jmp b, one
        set tx, 1       [12]    ; data 0 -> line high
        jmp x--, bit    [1]
        jmp stop        [4]
one:    set tx, 0       [12]    ; data 1 -> line low
        jmp x--, bit    [1]
        jmp stop        [4]
stop:   set tx, 0       [19]
        jmp next
