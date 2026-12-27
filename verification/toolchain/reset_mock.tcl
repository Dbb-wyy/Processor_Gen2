# Exercise the production Tcl without OpenOCD, USB or an adapter.
source config/openocd/boot-reset.cfg

proc echo {message} {}
proc poll {state} { lappend ::poll_history $state }
proc expect {condition} {
    if {![uplevel 1 [list expr $condition]]} { error "$::fault failed: $condition" }
}
proc riscv {op address args} {
    if {$op eq "dmi_read"} {
        switch -- $address {
            0x10 { return $::control }
            0x11 { return [expr {$::control & 2 ? 0xc3082 : 0xc0c82}] }
            0x70 { return [expr {$::fault eq "bad-signature" ? 0 : 0x47325231}] }
            0x71 {
                if {$::fault in {wrong-readback cleanup-error}} { return 1 }
                if {$::fault eq "read-error"} { error "injected read error" }
                return $::pending
            }
        }
    }
    if {$op ne "dmi_write"} { error "unexpected command: $op $address" }
    set value [lindex $args 0]
    lappend ::writes [list $address $value]
    switch -- $address {
        0x71 {
            if {$value == 0 && $::fault eq "cleanup-error"} { error "injected cleanup error" }
            set ::pending $value
            if {$value == 4 && $::fault eq "write-error"} { error "injected arm error" }
        }
        0x10 {
            if {$value == 3 && $::fault in {pulse-error both-errors}} {
                error "injected pulse error"
            }
            if {$value == 1 && $::fault in {release-error both-errors}} {
                error "injected release error"
            }
            set ::control [expr {$value & 3}]
            if {$value == 3} { set ::pending 0 }
        }
    }
}

foreach {fault expected} {
    bad-signature {lacks the Gen2} held {already held}
    wrong-readback {readback mismatch} read-error {injected read error}
    cleanup-error {readback mismatch; clearing pending failed: injected cleanup error}
    write-error {injected arm error} pulse-error {injected pulse error}
    release-error {injected release error}
    both-errors {injected pulse error; reset release also failed: injected release error}
    ok {}
} {
    set pending 0
    set control [expr {$fault eq "held" ? 3 : 1}]
    set poll_history {}
    set writes {}
    set failed [catch {gen2_reset 4} detail]
    expect {$failed == ($fault ne "ok")}
    if {$failed} { expect {[string first $expected $detail] >= 0} }
    if {$fault in {bad-signature held}} {
        expect {$writes eq {} && $poll_history eq {}}
        continue
    }
    expect {$poll_history eq {off on}}
    expect {$pending == ($fault eq "cleanup-error" ? 4 : 0)}
    expect {$failed == ({0x71 0} in $writes)}
    if {$fault in {wrong-readback read-error write-error cleanup-error}} {
        expect {{0x10 3} ni $writes && {0x10 1} ni $writes}
    } else {
        expect {{0x10 3} in $writes && {0x10 1} in $writes}
    }
}
puts "PASS boot reset Tcl fault injection"
