; DShot600 motor-controller command, 600 kbit/s: 16-bit frames, 1 = 1.25 us high, 0 = 0.67 us high,
; 1.67 us a bit (0.083 us ticks). The host supplies throttle, telemetry bit and checksum (the engine
; cannot add or XOR): per frame it sends 1, then the two bytes. OSR holds 8 bits, so the second byte
; is pulled inside the low time of bit 8, which keeps every bit exactly 20 ticks.
; check: {"kind":"pwm_bits","pin":0,"us":{"t0h":0.625,"t1h":1.25,"t0l":1.042,"t1l":0.417,"tol":0.05},"resetUs":2,"frames":[[0,96],[7,207],[130,47]]}
.div 5
.pin d 0
        set d, 0
frame:  pull                    ; always 1 (bytes - 1)
        pull
        ld x, 6
b1:     set d, 1        [7]     ; 8 ticks high for every bit
        out d, msb      [6]     ; 7 ticks: the bit
        set d, 0        [3]     ; 4 ticks low
        jmp x--, b1             ; 1: 20 ticks a bit
        set d, 1        [7]     ; bit 8
        out d, msb      [6]
        set d, 0
        pull                    ; second byte, inside bit 8's low time
        ld x, 7         [2]     ; 1 + 1 + 3 = the same 5 ticks
b2:     set d, 1        [7]
        out d, msb      [6]
        set d, 0        [3]
        jmp x--, b2
        jmp frame       [31]    ; at least 2 us between frames
