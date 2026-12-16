; SPI transaction engine for flash memory and sensors: in one select, write n bytes then read m bytes.
; Host sends: n - 1, m - 1, the n bytes. E.g. Read ID (9F) then 3 bytes, or Read (03 + 3 address
; bytes) then m bytes. x counts bits and y bytes, so m waits in ISR while the writes go out.
; check: {"kind":"spi_flash","pins":{"sck":0,"mosi":1,"miso":2,"cs":3},"txns":[[[159],3],[[3,0,1,0],5],[[3,0,0,250],2]]}
.div 2
.side sck 0
.pin mosi 1
.pin miso 2
.pin cs 3
        set cs, 1       side 0
txn:    pull y          side 0  ; writes - 1
        pull            side 0  ; reads - 1
        mov isr, osr    side 0  ; park it
        set cs, 0       side 0
wbyte:  pull            side 0
        ld x, 7         side 0
wbit:   out mosi, msb   side 0 [1]
        set cs, 0       side 1
        jmp x--, wbit   side 1 [1]
        jmp y--, wbyte  side 0
        mov y, isr      side 0
rbyte:  mov osr, 0      side 0  ; send zeros while reading
        ld x, 7         side 0
rbit:   out mosi, msb   side 0 [1]
        set cs, 0       side 1
        in miso, msb    side 1
        jmp x--, rbit   side 1
        push            side 0
        jmp y--, rbyte  side 0
        set cs, 1       side 0
        jmp txn         side 0
