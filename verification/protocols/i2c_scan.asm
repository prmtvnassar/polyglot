; I2C bus scan: try every address 127..0 (START, address W, STOP) and push b for each: 0 = a device
; answered. The address comes from the y counter: `mov osr, y`, then one `out` to a scratch pin drops
; bit 7, which leaves OSR = y << 1 (there is no shift instruction).
; check: {"kind":"i2c_scan","pins":{"scl":0,"sda":1},"addr":80,"mode":"standard"}
.div 60
.side scl 0 od
.pin sda 1
.pin scr 7
        set sda, z      side 1
        mov y, 127      side 1
addr:   mov osr, y      side 1
        out scr, msb    side 1 [4]      ; OSR <<= 1; also bus free before START
        set sda, 0      side 1 [4]      ; START
        ld x, 7         side 0
bit:    out sda, msb, od side 0 [3]
        wait 1, scl     side 1 [3]
        jmp x--, bit    side 0
        set sda, z      side 0 [3]
        wait 1, scl     side 1 [3]
        in sda, msb     side 1          ; b = 0 if a device answered
        set sda, 0      side 0 [4]
        wait 1, scl     side 1 [4]
        set sda, z      side 1 [4]      ; STOP
        push b          side 1
        jmp y--, addr   side 1
done:   jmp done        side 1
