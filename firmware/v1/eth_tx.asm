; Ethernet 10BASE-T send. Host sends: frame length, low byte then high byte (60-1514), then the
; frame (destination to the end of the data). The chip adds preamble, Manchester code, CRC-32,
; the end of frame and link pulses. .div 1: one bit = 6 ticks = 100 ns, 10 Mbit/s.
.div 1
.pin tdp 0                      ; TD+ ("pair" drives TD-, pin 1, opposite)
.pin tdm 1

rest:   set tdp, 0, both        ; idle: 0 V
idle:   mov y, 110              ; link pulse every 111 x 256 x 34 ticks = 16.1 ms
outer:  mov x, 255
inner:  pull x, nowait          ; length low byte -> x
        jmp b, frame
        jmp x--, inner   [31]
        jmp y--, outer
        set tdp, 1       [4]    ; link pulse: 5 + jmp = 6 ticks, 100 ns
        jmp rest

frame:  pull y                  ; length high byte now, so the host can queue byte 1
        crc eth
        code manchester, 6
        mov osr, 0x55           ; preamble: 7 x 0x55, unrolled (x and y hold the length)
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0xD5           ; start of frame
        out tdp, lsb, pair, rep
next:   jmp x--, byte           ; x bytes, then 256 per y
        jmp y--, more
        ld y, 3                 ; CRC-32, 4 bytes
crcb:   mov osr, crc
        out tdp, lsb, pair, rep
        jmp y--, crcb
        mov osr, 0xFF           ; start of idle: TD+ high
        code none, 6
        out tdp, lsb, pair [16] ; 17 + jmp = 18 ticks, 300 ns
        jmp rest
more:   mov x, 255
byte:   pull                    ; at most 5 instructions between bits
        out tdp, lsb, pair, crc, rep
        jmp next
