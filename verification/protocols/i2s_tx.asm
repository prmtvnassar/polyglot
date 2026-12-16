; I2S (Philips) audio send, 16-bit stereo: BCLK is a side-set pin; WS changes with the last bit of
; the previous word, the next word's top bit follows one clock later. Host sends left high, left low,
; right high, right low. 4 ticks a bit: .div 12 gives a 1.25 MHz BCLK (39 kHz stereo).
; check: {"kind":"i2s","pins":{"bclk":0,"ws":1,"sd":2},"format":"philips"}
.div 12
.side bclk 0
.pin ws 1
.pin sd 2
        set ws, 1       side 0 [1]
        jmp lead        side 1 [1]      ; a clock with WS high, so the first change is seen
lead:   set ws, 0       side 0 [1]      ; one clock before the first word
        jmp frame       side 1 [1]
frame:  pull            side 0          ; left, high byte
        ld x, 7         side 0
lh:     out sd, msb     side 0 [1]
        jmp x--, lh     side 1 [1]
        pull            side 0          ; left, low byte
        ld x, 6         side 0
ll:     out sd, msb     side 0 [1]
        jmp x--, ll     side 1 [1]
        set ws, 1       side 0          ; WS changes with the last bit
        out sd, msb     side 0
        jmp right       side 1 [1]
right:  pull            side 0
        ld x, 7         side 0
rh:     out sd, msb     side 0 [1]
        jmp x--, rh     side 1 [1]
        pull            side 0
        ld x, 6         side 0
rl:     out sd, msb     side 0 [1]
        jmp x--, rl     side 1 [1]
        set ws, 0       side 0
        out sd, msb     side 0
        jmp frame       side 1 [1]
