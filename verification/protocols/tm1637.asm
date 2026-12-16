; TM1637 4-digit LED display driver: two wires like I2C but no address and lowest bit first; the
; driver acknowledges every byte. Host sends per transfer: bytes - 1, then the bytes (e.g. 40 / C0
; and four digit patterns / 8F). Pushes 0 if every byte was acknowledged. 1 us ticks, 100 kHz.
; check: {"kind":"tm1637","pins":{"clk":0,"dio":1}}
.div 60
.side clk 0 od
.pin dio 1
        set dio, z      side 1
txn:    pull y          side 1
        set dio, 0      side 1 [4]      ; START
byte:   pull            side 0
        ld x, 7         side 0
bit:    out dio, lsb, od side 0 [3]
        wait 1, clk     side 1 [3]
        jmp x--, bit    side 0
        set dio, z      side 0 [3]
        wait 1, clk     side 1 [3]
        in dio, lsb     side 1          ; b = ACK
        jmp y--, byte   side 0
        set dio, 0      side 0 [3]
        wait 1, clk     side 1 [4]
        set dio, z      side 1 [4]      ; STOP
        push b          side 1
        jmp txn         side 1
