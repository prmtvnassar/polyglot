; PS/2 host receive (reading a keyboard): the keyboard drives clock and data; read each data bit just
; after the clock falls. Start, parity and stop bits are skipped; each byte goes to the host. 1 us ticks.
; check: {"kind":"ps2_rx","pins":{"clk":0,"dat":1}}
.div 60
.pin clk 0
.pin dat 1
start:  wait 1, clk
        wait 0, clk             ; start bit
        ld x, 7
bit:    wait 1, clk
        wait 0, clk
        in dat, lsb
        jmp x--, bit
        push
        wait 1, clk             ; parity
        wait 0, clk
        wait 1, clk             ; stop
        wait 0, clk
        jmp start
