; 74HC165 shift register (8 more input pins): PL low loads the inputs, QH shows the top bit, each
; rising CLK shifts. Every pattern read goes to the host.
; check: {"kind":"hc165","pins":{"pl":3,"clk":0,"qh":2}}
.div 2
.side clk 0
.pin qh 2
.pin pl 3
        set pl, 1       side 0
next:   set pl, 0       side 0  ; load
        set pl, 1       side 0
        ld x, 7         side 0
bit:    in qh, msb      side 0
        jmp x--, bit    side 1 [2]      ; rise shifts; QH is seen 2 ticks later
        push            side 0
        jmp next        side 0
