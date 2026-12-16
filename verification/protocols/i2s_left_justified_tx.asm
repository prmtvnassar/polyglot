; Left-justified audio send, 16-bit stereo: like I2S, but WS changes with the top bit of each word.
; check: {"kind":"i2s","pins":{"bclk":0,"ws":1,"sd":2},"format":"left"}
.div 12
.side bclk 0
.pin ws 1
.pin sd 2
        set ws, 1       side 0 [1]
        jmp frame       side 1 [1]      ; a clock with WS high, so the first change is seen
frame:  pull            side 0          ; left, high byte
        set ws, 0       side 0          ; WS changes with the top bit
        out sd, msb     side 0
        ld x, 6         side 1 [1]
lh:     out sd, msb     side 0 [1]
        jmp x--, lh     side 1 [1]
        pull            side 0
        ld x, 7         side 0
ll:     out sd, msb     side 0 [1]
        jmp x--, ll     side 1 [1]
        pull            side 0          ; right
        set ws, 1       side 0
        out sd, msb     side 0
        ld x, 6         side 1 [1]
rh:     out sd, msb     side 0 [1]
        jmp x--, rh     side 1 [1]
        pull            side 0
        ld x, 7         side 0
rl:     out sd, msb     side 0 [1]
        jmp x--, rl     side 1 [1]
        jmp frame       side 0
