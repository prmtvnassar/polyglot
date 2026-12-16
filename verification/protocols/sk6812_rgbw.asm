; SK6812 RGBW LEDs: 0 = 0.3 us high + 0.9 low, 1 = 0.6 + 0.6; four bytes per LED (G, R, B, W).
; Host sends per frame: bytes - 1, then the bytes (highest bit first). After a frame the line is
; held low for the reset/latch time. Each bit: high, then the bit itself, then low.
; check: {"kind":"pwm_bits","pin":0,"us":{"t0h":0.3,"t1h":0.6,"t0l":0.9,"t1l":0.6,"tol":0.15},"resetUs":80,"frames":[[255,0,0,0,0,255,0,128],[1,2,3,4]]}
.div 3
.pin d 0
        set d, 0
frame:  pull y                  ; bytes - 1
byte:   pull
        ld x, 7
bit:    set d, 1        [5]
        out d, msb      [5]
        set d, 0        [10]
        jmp x--, bit
        jmp y--, byte
        mov x, 60
rst:    jmp x--, rst    [31]    ; reset / latch: line low
        jmp frame
