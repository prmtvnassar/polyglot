; 1-Wire reset and presence detect: 482 us low, let go, look at the line 70 us later (a device pulls
; it low), then wait out the rest of the 480 us. Pushes b: 0 = a device is there. Runs once for each
; host byte. 1 us ticks; the line is open drain with a pull-up.
; check: {"kind":"onewire_reset","pin":0}
.div 60
.pin ow 0
        set ow, z
next:   pull
        set ow, 0
        ld y, 14
rst:    jmp y--, rst    [31]    ; 15 x 32 = 480 us low
        set ow, z       [31]
        jmp smp         [31]    ; 64 us after letting go...
smp:    wait 1, ow, 1           ; ...b = line level (0 = presence pulse)
        push b
        ld y, 12
rec:    jmp y--, rec    [31]    ; 416 us more: the presence pulse is over
        jmp next
