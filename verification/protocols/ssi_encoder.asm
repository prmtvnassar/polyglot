; SSI absolute encoder, 16 bits: the clock idles high; the first fall freezes the position, each rise
; shows the next bit (MSB first). After 17 clocks the encoder holds data low for its monoflop time,
; then high: that is the ready signal. 1 us ticks, 143 kHz clock. Two bytes per position to the host.
; check: {"kind":"ssi","pins":{"clk":0,"data":1}}
.div 60
.side clk 0
.pin data 1
next:   wait 1, data    side 1  ; monoflop over: ready
        ld y, 1         side 1
byte:   ld x, 7         side 1
bit:    jmp hi          side 0 [1]
hi:     jmp rd          side 1 [2]
rd:     in data, msb    side 1
        jmp x--, bit    side 1
        push            side 1
        jmp y--, byte   side 1
        jmp e1          side 0 [1]      ; 17th clock: the encoder lets go of the data line
e1:     wait 0, data    side 1  ; the line goes low first: without this, the stale last bit (pins are
        jmp next        side 1  ; seen 2 ticks late) passes for "ready"
