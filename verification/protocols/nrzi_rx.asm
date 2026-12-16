; NRZI receive (USB convention, no stuffing): a change = 0, no change = 1. The last level is kept in
; the program counter (h_ / l_); bits are shifted in from two pins held at 0 and 1. Frame: 0 start
; bit + 8 data bits lowest first; idle low. Samples the middle of each bit.
; check: {"kind":"line_rx","pin":0,"code":"nrzi","T":16,"idle":0,"start":[0]}
.div 6
.pin rx 0
.pin zero 6
.pin one 7
        set zero, 0
        set one, 1
start:  ld x, 7
        wait 0, rx              ; idle first (at reset every pin reads 1)
        wait 1, rx      [23]    ; start bit (a change); then to the middle of the first bit
h_bit:  wait 1, rx, 1           ; last level high
        jmp b, h_same
        in zero, lsb    [12]    ; changed: 0
        jmp x--, l_bit
        jmp done
h_same: in one, lsb     [12]    ; same: 1
        jmp x--, h_bit
        jmp done
l_bit:  wait 1, rx, 1           ; last level low
        jmp b, l_chg
        in one, lsb     [12]
        jmp x--, l_bit
        jmp done
l_chg:  in zero, lsb    [12]
        jmp x--, h_bit
done:   push
        wait 0, rx
        jmp start
