; I2C controller write, standard mode (100 kHz): START, address, data bytes, STOP. Host sends: bytes
; including the address - 1, the address byte (address << 1), the data. Pushes 0 if every byte was
; acknowledged, 1 if not (then the rest of that transfer's bytes are dropped). SCL is an open-drain
; side-set pin; `wait 1, scl` lets a slow target stretch the clock. 1 us ticks.
; check: {"kind":"i2c_write","pins":{"scl":0,"sda":1},"addr":80,"mode":"standard"}
.div 60
.side scl 0 od
.pin sda 1
        set sda, z      side 1
txn:    pull y          side 1  ; bytes including the address - 1
        set sda, 0      side 1 [4]      ; START: SDA falls while SCL is high
byte:   pull            side 0
        ld x, 7         side 0
bit:    out sda, msb, od side 0 [3]     ; SCL low: 0 pulls SDA low, 1 lets go
        wait 1, scl     side 1 [3]      ; let go of SCL and wait for it: clock stretching
        jmp x--, bit    side 0
        set sda, z      side 0 [3]      ; 9th clock: the target acknowledges
        wait 1, scl     side 1 [3]
        in sda, msb     side 1          ; b = 0 ACK, 1 NACK
        jmp b, nack     side 0
        jmp y--, byte   side 0
        jmp stop        side 0
nack:   jmp y--, drop   side 0          ; refused: drop the rest of this transfer's bytes
        jmp stop        side 0
drop:   pull            side 0
        jmp nack        side 0
stop:   set sda, 0      side 0 [3]
        wait 1, scl     side 1 [4]
        set sda, z      side 1 [4]      ; STOP: SDA rises while SCL is high; then bus free
        push b          side 1          ; 0 = every byte acknowledged
        jmp txn         side 1
