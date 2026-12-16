; Translator: PS/2 keyboard in -> UART out (8N1, 115,385 baud): every scan code byte is forwarded.
; No host. Sending takes 87 us, well inside the keyboard's gap between bytes.
; check: {"kind":"xlate","src":{"kind":"ps2","pins":{"clk":0,"dat":1}},"dst":{"kind":"uart","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":20}}}
.div 26
.pin clk 0
.pin dat 1
.pin tx 4
        set tx, 1
start:  wait 1, clk
        wait 0, clk             ; start bit
        ld x, 7
bit:    wait 1, clk
        wait 0, clk
        in dat, lsb
        jmp x--, bit
        wait 1, clk             ; parity
        wait 0, clk
        wait 1, clk             ; stop
        wait 0, clk
        mov osr, isr
        set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 1       [19]
        jmp start
