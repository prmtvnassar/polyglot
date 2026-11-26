; I2C controller: START, address byte, data byte, STOP, 100 kHz
; Open drain: "0" pulls the line low, "z" releases it and the pull-up makes it 1.
; 60 MHz / 60 = 1 MHz ticks. SCL low 5 ticks + high 5 ticks = 10 us = 100 kHz.
.div 60
.pin scl 0
.pin sda 1

        set scl, z
        set sda, z
start:  ld y, 1                 ; two bytes per transfer: address, then data
        pull                    ; first byte from the host: (address << 1) | R/W
        set sda, 0      [4]     ; START: SDA falls while SCL is high
        set scl, 0
byte:   ld x, 7
bit:    out sda, msb, od [2]    ; SCL low: put the bit on SDA (0 = pull, 1 = release)
        set scl, z              ; release SCL
        wait 1, scl     [3]     ; clock stretching: wait until SCL really is high
        set scl, 0
        jmp x--, bit
        set sda, z      [2]     ; 9th clock: let go of SDA so the target can ACK
        set scl, z
        wait 1, scl     [2]
        in sda, msb             ; sample ACK (0) or NACK (1); also sets flag b
        set scl, 0
        jmp b, stop             ; NACK: give up
        jmp y--, more
        jmp stop
more:   pull                    ; next byte from the host
        jmp byte
stop:   set sda, 0      [2]     ; SDA low while SCL is low...
        set scl, z
        wait 1, scl     [3]
        set sda, z      [4]     ; STOP: SDA rises while SCL is high
        push                    ; ACK bits -> host (0 = all acknowledged)
        jmp start
