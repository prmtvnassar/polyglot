; Translator: 74HC165 inputs (8 buttons) -> UART out (8N1, 115,385 baud): reads the inputs and sends
; them, over and over. No host.
; check: {"kind":"xlate","src":{"kind":"hc165","pins":{"pl":3,"clk":0,"qh":2}},"dst":{"kind":"uart","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":20}}}
.div 26
.pin clk 0
.pin qh 2
.pin pl 3
.pin tx 4
        set clk, 0
        set pl, 1
        set tx, 1
next:   set pl, 0               ; load
        set pl, 1
        ld x, 7
bit:    in qh, msb
        set clk, 1      [2]     ; shift; QH is seen 2 ticks later
        set clk, 0
        jmp x--, bit
        mov osr, isr
        set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 1       [19]
        jmp next
