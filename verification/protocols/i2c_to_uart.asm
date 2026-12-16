; Translator: I2C in -> UART out. Polls a sensor: reads one byte from the device at 0x48 (fast mode)
; and sends it as UART (8N1, 117,188 baud), again and again. No host.
; check: {"kind":"xlate","src":{"kind":"i2c_sensor","pins":{"scl":0,"sda":1},"addr":72},"dst":{"kind":"uart","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":32}}}
.div 16
.pin scl 0
.pin sda 1
.pin tx 4
        set scl, z
        set sda, z
        set tx, 1
next:   mov osr, 145            ; 0x48, read
        set sda, 0      [4]     ; START
        set scl, 0
        ld x, 7
abit:   out sda, msb, od [3]
        set scl, z
        wait 1, scl     [3]
        set scl, 0
        jmp x--, abit
        set sda, z      [3]     ; the sensor acknowledges
        set scl, z
        wait 1, scl     [3]
        set scl, 0
        ld x, 7
rbit:   jmp rh          [3]
rh:     set scl, z
        wait 1, scl     [3]
        in sda, msb
        set scl, 0
        jmp x--, rbit
        set sda, z      [3]     ; NACK: one byte
        set scl, z
        wait 1, scl     [3]
        set scl, 0
        set sda, 0      [3]
        set scl, z
        wait 1, scl     [4]
        set sda, z      [4]     ; STOP
        mov osr, isr
        set tx, 0       [31]
        out tx, lsb, rep [31]
        set tx, 1       [31]
        jmp next
