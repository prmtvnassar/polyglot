; PS/2 device send (the chip as a keyboard): it drives the clock (about 12.5 kHz) and data, both open
; drain. 11-bit frames: start 0, 8 data bits lowest first, odd parity, stop 1. Data changes while the
; clock is high; the host reads on the falling edge. Parity is kept in the program counter (e_ / o_),
; each bit read back from the data pin. Does not watch for the host holding the clock low. 5 us ticks.
; check: {"kind":"ps2_tx","pins":{"clk":0,"dat":1}}
.div 300
.side clk 0 od
.pin dat 1
        set dat, z      side 1
next:   pull            side 1
        ld x, 7         side 1
        set dat, 0      side 1 [3]      ; start bit
        jmp e_bit       side 0 [7]      ; clock low 40 us
e_bit:  out dat, lsb, od side 1 [2]     ; clock high 40 us: change data
        wait 1, dat, 1  side 1
        jmp b, o_cnt    side 1 [3]
e_cnt:  jmp x--, e_bit  side 0 [7]
        set dat, z      side 1 [7]      ; even so far: parity 1
        jmp stop        side 0 [7]
o_bit:  out dat, lsb, od side 1 [2]
        wait 1, dat, 1  side 1
        jmp b, e_cnt    side 1 [3]
o_cnt:  jmp x--, o_bit  side 0 [7]
        set dat, 0      side 1 [7]      ; odd so far: parity 0
        jmp stop        side 0 [7]
stop:   set dat, z      side 1 [7]      ; stop bit
        jmp next        side 0 [7]
