; I2C register read (most sensors): START, address W, register, repeated START, address R, n bytes,
; STOP. Host sends: address << 1, register, address << 1 | 1, n - 1. There is no call/return, so the
; byte-sending loop is written twice. A refused byte ends the transfer; the host must then reset.
; check: {"kind":"i2c_reg_read","pins":{"scl":0,"sda":1},"addr":80,"mode":"standard"}
.div 60
.side scl 0 od
.pin sda 1
        set sda, z      side 1
txn:    pull            side 1          ; address W: have it before START, so a slow host cannot hold the bus
        ld y, 1         side 1          ; two bytes: address W, register
        set sda, 0      side 1 [4]      ; START
        jmp wfirst      side 0
wbyte:  pull            side 0
wfirst: ld x, 7         side 0
wbit:   out sda, msb, od side 0 [3]
        wait 1, scl     side 1 [3]
        jmp x--, wbit   side 0
        set sda, z      side 0 [3]
        wait 1, scl     side 1 [3]
        in sda, msb     side 1
        jmp b, stop     side 0
        jmp y--, wbyte  side 0
        set sda, z      side 0 [4]      ; repeated START: SDA high while SCL is low,
        wait 1, scl     side 1 [4]      ; SCL high (setup 6 us),
        set sda, 0      side 1 [4]      ; then SDA falls
        pull            side 0          ; address R
        ld x, 7         side 0
abit:   out sda, msb, od side 0 [3]
        wait 1, scl     side 1 [3]
        jmp x--, abit   side 0
        set sda, z      side 0 [3]
        wait 1, scl     side 1 [3]
        in sda, msb     side 1
        jmp b, stop     side 0
        pull y          side 0          ; bytes to read - 1
rbyte:  ld x, 7         side 0
rbit:   jmp rh          side 0 [3]
rh:     wait 1, scl     side 1 [3]
        in sda, msb     side 1
        jmp x--, rbit   side 0
        push            side 0
        jmp y--, ack    side 0
        set sda, z      side 0 [3]      ; NACK the last byte
        wait 1, scl     side 1 [3]
        jmp stop        side 0
ack:    set sda, 0      side 0 [3]
        wait 1, scl     side 1 [3]
        set sda, z      side 0
        jmp rbyte       side 0
stop:   set sda, 0      side 0 [3]
        wait 1, scl     side 1 [4]
        set sda, z      side 1 [4]
        jmp txn         side 1
