; Stepper motor driver (STEP / DIR, as on DRV8825 and A4988): host sends the direction (bit 0) and
; steps - 1. DIR is set 5 us before the first step; STEP high 2 us, 66 us a step. 1 us ticks.
; check: {"kind":"stepper","pins":{"step":0,"dir":1}}
.div 60
.pin step 0
.pin dir 1
        set step, 0
next:   pull
        out dir, lsb    [4]
        pull x
pulse:  set step, 1     [1]
        set step, 0     [31]
        jmp x--, pulse  [31]
        jmp next
