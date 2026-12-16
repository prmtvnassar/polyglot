; I2C target (the chip is the device) at address 0x50, receiving one data byte per transfer; each byte
; goes to the host. The address byte is read like any byte and matched with `cmp isr, y`.
; Other addresses and reads are ignored (no ACK).
; check: {"kind":"i2c_target","pins":{"scl":0,"sda":1},"addr":80,"half":4}
.div 6
.pin scl 0
.pin sda 1
        set scl, z
        set sda, z
        mov y, 160              ; 0x50 << 1, write
idle:   wait 1, sda
        wait 0, sda
        wait 1, scl, 1          ; START = SDA fell while SCL was high
        jmp b, start
        jmp idle
start:  ld x, 7
        wait 0, scl
abit:   wait 1, scl
        in sda, msb
        wait 0, scl
        jmp x--, abit
        cmp isr, y
        jmp b, ack
        jmp idle
ack:    set sda, 0              ; ACK the address
        wait 1, scl
        wait 0, scl
        set sda, z
        ld x, 7
data:   wait 1, scl
        in sda, msb
        wait 0, scl
        jmp x--, data
        set sda, 0              ; ACK the byte
        wait 1, scl
        wait 0, scl
        set sda, z
        push
        jmp idle
