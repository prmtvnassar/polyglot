; WS2811 LED driver, 400 kHz mode: 0 = 0.5 us high + 2.0 low, 1 = 1.2 + 1.3.
; Host sends per frame: bytes - 1, then the bytes (highest bit first). After a frame the line is
; held low for the reset/latch time. Each bit: high, then the bit itself, then low.
; check: {"kind":"pwm_bits","pin":0,"us":{"t0h":0.5,"t1h":1.2,"t0l":2.0,"t1l":1.3,"tol":0.15},"resetUs":50,"frames":[[255,0,0,0,255,0],[16,32,48]]}
.div 3
.pin d 0
        set d, 0
frame:  pull y                  ; bytes - 1
byte:   pull
        ld x, 7
bit:    set d, 1        [9]
        out d, msb      [13]
        set d, 0        [24]
        jmp x--, bit
        jmp y--, byte
        mov x, 40
rst:    jmp x--, rst    [31]    ; reset / latch: line low
        jmp frame
