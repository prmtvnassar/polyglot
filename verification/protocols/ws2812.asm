; WS2812B / NeoPixel LEDs, 800 kHz: 0 = 0.4 us high + 0.8 low, 1 = 0.8 high + 0.4 low (0.05 us ticks). Reset 290 us.
; Host sends per frame: bytes - 1, then the bytes (highest bit first). After a frame the line is
; held low for the reset/latch time. Each bit: high, then the bit itself, then low.
; check: {"kind":"pwm_bits","pin":0,"us":{"t0h":0.4,"t1h":0.8,"t0l":0.85,"t1l":0.45,"tol":0.15},"resetUs":280,"frames":[[255,0,0,0,255,0],[16,32,48]]}
.div 3
.pin d 0
        set d, 0
frame:  pull y                  ; bytes - 1
byte:   pull
        ld x, 7
bit:    set d, 1        [7]
        out d, msb      [7]
        set d, 0        [6]
        jmp x--, bit
        jmp y--, byte
        mov x, 180
rst:    jmp x--, rst    [31]    ; reset / latch: line low
        jmp frame
