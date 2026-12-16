; Translator: UART in (8N1, 117,188 baud) -> I2C out: each byte written to the device at 0x50
; (fast mode, ~300 kHz). No host. The I2C write takes about 8 UART bit times, so the sender must
; leave 8 idle bit times between bytes (measured: 7 fails). SCL is driven with `set` (side-set would cap delays at 15).
; check: {"kind":"xlate","src":{"kind":"uart","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":32},"gap":10},"dst":{"kind":"i2c_target","pins":{"scl":0,"sda":1},"addr":80,"mode":"fast"},"extra":3000}
.div 16
.pin scl 0
.pin sda 1
.pin rx 4
        set scl, z
        set sda, z
next:   wait 0, rx      [31]
        jmp s1          [16]    ; first sample 1.5 bits after the edge
s1:     in rx, lsb, rep [31]
        mov osr, 160            ; address 0x50, write
        ld y, 1
        set sda, 0      [4]     ; START
        set scl, 0
byte:   ld x, 7
bit:    out sda, msb, od [3]
        set scl, z
        wait 1, scl     [3]
        set scl, 0
        jmp x--, bit
        set sda, z      [3]     ; acknowledge clock (not checked)
        set scl, z
        wait 1, scl     [3]
        set scl, 0
        mov osr, isr            ; then the data byte
        jmp y--, byte
        set sda, 0      [3]
        set scl, z
        wait 1, scl     [4]
        set sda, z      [4]     ; STOP
        wait 1, rx
        jmp next
