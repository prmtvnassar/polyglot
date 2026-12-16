; HX711 load-cell converter: wait for DOUT low (ready), clock out 24 bits MSB first, then a 25th
; pulse to keep channel A at gain 128. 1 us ticks. Three bytes per reading to the host.
; There is no "nop": `jmp` to the next line is one.
; check: {"kind":"hx711","pins":{"sck":0,"dout":1}}
.div 60
.side sck 0
.pin dout 1
next:   wait 0, dout    side 0
        ld y, 2         side 0
byte:   ld x, 7         side 0
bit:    jmp rd          side 1 [2]      ; SCK high 3 us; DOUT changes after the rise
rd:     in dout, msb    side 0
        jmp x--, bit    side 0
        push            side 0
        jmp y--, byte   side 0
        jmp p25         side 1 [2]      ; 25th pulse
p25:    jmp next        side 0
