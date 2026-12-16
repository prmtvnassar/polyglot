; APA102 / DotStar LEDs (clock + data, no select): start frame of 32 zero bits, then 4 bytes per LED
; (0xE0 + brightness, blue, green, red) from the host, then an end frame of 32 one bits.
; Host sends: bytes - 1, then the LED bytes.
; check: {"kind":"clocked_bytes","pins":{"clk":0,"data":1},"host":[7,225,16,32,48,255,0,128,255],"expect":[0,0,0,0,225,16,32,48,255,0,128,255,255,255,255,255]}
.div 2
.side clk 0
.pin data 1
next:   pull            side 0  ; bytes - 1
        mov isr, osr    side 0  ; park it: y counts the start frame first
        ld y, 31        side 0
sf:     set data, 0     side 0  ; start frame
        jmp y--, sf     side 1
        mov y, isr      side 0
byte:   pull            side 0
        ld x, 7         side 0
bit:    out data, msb   side 0
        jmp x--, bit    side 1
        jmp y--, byte   side 0
        ld y, 31        side 0
ef:     set data, 1     side 0  ; end frame
        jmp y--, ef     side 1
        jmp next        side 0
