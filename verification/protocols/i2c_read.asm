; I2C controller read, standard mode: START, address with the read bit, n bytes (ACK each but the
; last, NACK the last), STOP. Host sends: n - 1, address byte (address << 1 | 1). Bytes to the host.
; check: {"kind":"i2c_read","pins":{"scl":0,"sda":1},"addr":80,"mode":"standard"}
.div 60
.side scl 0 od
.pin sda 1
        set sda, z      side 1
txn:    pull y          side 1  ; bytes to read - 1
        pull            side 1  ; address byte, read bit set
        set sda, 0      side 1 [4]
        ld x, 7         side 0
abit:   out sda, msb, od side 0 [3]
        wait 1, scl     side 1 [3]
        jmp x--, abit   side 0
        set sda, z      side 0 [3]
        wait 1, scl     side 1 [3]
        in sda, msb     side 1
        jmp b, stop     side 0          ; nobody answered
rbyte:  ld x, 7         side 0
rbit:   jmp rh          side 0 [3]      ; SCL low: the target shows its bit
rh:     wait 1, scl     side 1 [3]
        in sda, msb     side 1
        jmp x--, rbit   side 0
        push            side 0
        jmp y--, ack    side 0
        set sda, z      side 0 [3]      ; last byte: NACK
        wait 1, scl     side 1 [3]
        jmp stop        side 0
ack:    set sda, 0      side 0 [3]      ; ACK: send more
        wait 1, scl     side 1 [3]
        set sda, z      side 0
        jmp rbyte       side 0
stop:   set sda, 0      side 0 [3]
        wait 1, scl     side 1 [4]
        set sda, z      side 1 [4]
        jmp txn         side 1
