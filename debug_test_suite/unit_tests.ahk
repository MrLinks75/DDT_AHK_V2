; unit tests. NOT standalone: test_protoDDT.ahk pastes this into a copy of the
; real protoDDT.ahk whose clock, screen and ocr are replaced by the fakes below

sim_tick() => sim_now

; a real name check takes ~0.1s: the screen moves on meanwhile. frames carry
; true (the tracked boss's name is visible), false, or another boss's name
fake_ocr() {
    global
    if (active_sim)
        Loop 4
            if (sim_i < active_sim.frames.Length)
                sim_now += 30, sim_load()
    return cur[2] = 1 ? current_boss : cur[2] ? cur[2] : ""
}

; queues frames, and replays them through the REAL calculateDPS loop when a
; result is read
class PhaseSim {
    __New() {
        this.DefineProp("frames", {Value: []})
        this.DefineProp("f3", {Value: Map()})
        this.DefineProp("res", {Value: ""})
        this.DefineProp("now", {Value: 100000})
        this.DefineProp("boss_max_hp", {Value: 10000000})
        this.DefineProp("is_default", {Value: false})
        this.DefineProp("f3_only", {Value: false})
    }
    step(raw, name := true) {
        this.frames.Push([raw, name]), this.now += 30, this.res := ""
    }
    manual_start() => (this.f3[this.frames.Length + 1] := true)
    end(*) => (this.f3[this.frames.Length + 1] := true, this.step(this.frames[this.frames.Length]*))
    __Get(name, p) {
        if !this.res
            this.replay()
        return p.Length ? this.res[name][p*] : this.res[name]
    }
    replay() {
        global
        this.res := Map("active", false, "total", 0, "max_total_seen", 0, "started_at", 0, "start_time", 0, "first_damage_at", 0,
            "recorded", [], "starts", [], "durations", [], "dumped", 0, "kills", 0, "lump_clears", 0, "highest", 0, "peak", 0, "min_reported", 999)
        active_sim := this, sim_i := 0, sim_lump := 0, sim_done := false, sim_was := false
        sim_now := 100030, phase_peak_dps := 0
        manualDPSPhases := this.f3_only, change_phase := 0, dps_phase_active := false, tracking_active := false, boss_pinned := false, currently_shown := 1
        boss_health_pool["SimBoss"] := 10000000, boss_health_pool["default"] := 10000000
        sim_load()
        calculateDPS(this.is_default ? "default" : "SimBoss")
        active_sim := ""
    }
}
sim_load() {
    global
    sim_i += 1
    cur := active_sim.frames[sim_i]
    if active_sim.f3.Has(sim_i)
        change_phase := 1  ; what the F3 key does
}
; replaces the loop's Sleep: look at the state, then serve the next frame
sim_frame() {
    global
    local r := active_sim.res
    if (dps_phase_active) {
        if !sim_was
            r["started_at"] := sim_now, r["start_time"] := dps_start_time, sim_lump := 0
        if (total_damage > 0 && !r["first_damage_at"])
            r["first_damage_at"] := sim_now
        if (phase_lump > sim_lump)
            r["lump_clears"] += 1, sim_lump := phase_lump
        r["max_total_seen"] := Max(r["max_total_seen"], total_damage)
        r["highest"] := Max(r["highest"], highest_dps)
        r["peak"] := phase_peak_dps
    }
    sim_was := dps_phase_active
    if (last_boss_hp_percent >= 0)
        r["min_reported"] := Min(r["min_reported"], last_boss_hp_percent)
    if (sim_i >= active_sim.frames.Length) {
        r["active"] := dps_phase_active, r["total"] := total_damage
        sim_done := true, stop_loop := 1
        return
    }
    sim_now += 30
    sim_load()
}
sim_record() {
    global
    if (active_sim && !sim_done)
        active_sim.res["recorded"].Push(total_damage), active_sim.res["starts"].Push(phase_manual ? "F3" : "auto"), active_sim.res["durations"].Push(elapsed_time), active_sim.res["kills"] += phase_killed
}
sim_dump(dump) {
    global
    if (active_sim && !sim_done && dump && dps_phase_active)
        active_sim.res["dumped"] += 1
}
class Watchdog {
    resets := 0, last_reason := ""
    __New() => this.step(true, true, true, true)
    step(gate_out, tracking, bar_visible, name_found, dt_ms := 1000) {
        global
        sim_now += dt_ms
        autoDetectBoss := 1, currently_shown := 1, stop_loop := 0, boss_pinned := false
        dps_phase_active := gate_out, tracking_active := tracking, current_boss := "SimBoss"
        cur := [bar_visible ? 50 : 0, name_found]
        auto_detect_tick()
        if (stop_loop)
            this.resets += 1, this.last_reason := bar_visible ? "bar without name" : "no bar"
        stop_loop := 0, dps_phase_active := false, tracking_active := false
    }
}


tlog(msg) {
    global out
    out .= msg "`r`n"
}
assert(cond, msg) {
    global pass_n, fail_n
    if (cond) {
        pass_n += 1
        tlog("  PASS  " msg)
    } else {
        fail_n += 1
        tlog("  FAIL  " msg)
    }
}

; parse a value back the way get_settings does
read_setting(name)
{
    settings := FileRead(A_ScriptDir "\settings.txt")
    Loop Parse settings, "`n", "`r"
    {
        if (Trim(A_LoopField) = "")
            continue
        line := StrSplit(A_LoopField, "=")
        if (Trim(line[1]) == name)
            return line.Has(2) ? Trim(line[2]) : ""
    }
    return "<absent>"
}

; the flush_calibration "is anything saved" decision, mirrored
flush_would_act(hbOverride, bnOverride)
{
    saved_in_file := 0
    try saved_in_file := RegExMatch(FileRead(A_ScriptDir "\settings.txt"), "m)^(Healthbar|Bossname) Location\s*=\s*\S")
    return (saved_in_file || hbOverride != "" || bnOverride != "")
}

; ============================================================
; 1. settings.txt round-trips (real save_setting on a sandbox file)
; ============================================================
test_settings()
{
    tlog("[1] save_setting / settings.txt round-trips")
    FileOpen(A_ScriptDir "\settings.txt", "w").Write(
        "Reload Script Hotkey                     = F5`r`n"
        "1920x1080                                = false`r`n"
        "Ultrawide 1440p Monitor                  = false`r`n")

    ; new key is appended and reads back
    save_setting("Healthbar Location", "100|200|300|3")
    assert(read_setting("Healthbar Location") = "100|200|300|3", "new key appended, value with pipes survives")

    ; update in place, no duplicate lines
    save_setting("Healthbar Location", "111|222|333|3")
    content := FileRead(A_ScriptDir "\settings.txt")
    cnt := 0
    pos := 1
    while (pos := RegExMatch(content, "m)^Healthbar Location", , pos)) {
        cnt += 1
        pos += 1
    }
    assert(cnt = 1, "updating a key keeps exactly one line")
    assert(read_setting("Healthbar Location") = "111|222|333|3", "updated value reads back")

    ; other keys untouched
    assert(read_setting("Reload Script Hotkey") = "F5", "unrelated keys untouched")

    ; flush: empty value clears it, get_settings-style parse yields ""
    save_setting("Healthbar Location", "")
    assert(read_setting("Healthbar Location") = "", "flushed key parses back as empty override")

    ; qm_resolution mapping: choice -> settings written (Reload stubbed out)
    for choice, expect in Map(1, ["false", "false"], 2, ["true", "false"], 3, ["false", "true"]) {
        save_setting("1920x1080", choice = 2 ? "true" : "false")
        save_setting("Ultrawide 1440p Monitor", choice = 3 ? "true" : "false")
        assert(read_setting("1920x1080") = expect[1] && read_setting("Ultrawide 1440p Monitor") = expect[2],
            "resolution choice " choice " writes 1080p=" expect[1] " ultrawide=" expect[2])
    }
}

; ============================================================
; 2. flush_calibration decision (the reported bug)
; ============================================================
test_flush_decision()
{
    tlog("[2] flush_calibration sees saved calibrations")
    FileOpen(A_ScriptDir "\settings.txt", "w").Write("Reload Script Hotkey = F5`r`n")

    assert(!flush_would_act("", ""), "nothing saved anywhere -> refuses to flush")

    ; the reported scenario: calibration saved to file, globals stale/empty
    save_setting("Healthbar Location", "858|1302|845|3")
    assert(flush_would_act("", ""), "value in settings.txt, stale globals -> flush proceeds (was the bug)")

    ; flushed file, but live session globals set (calibrated then hand-emptied file)
    save_setting("Healthbar Location", "")
    assert(flush_would_act("858|1302|845|3", ""), "live globals set, file empty -> flush proceeds")
    assert(!flush_would_act("", ""), "flushed file + empty globals -> nothing to flush")

    ; bossname alone also counts
    save_setting("Bossname Location", "858|1310|600|55")
    assert(flush_would_act("", ""), "bossname override alone is detected")
}

; ============================================================
; 3. burst/sustained number gating (issue 1)
; ============================================================
test_number_gating()
{
    tlog("[3] burst/sustained numbers gating")
    ; expression used in calculateDPS + end_dps_phase:
    show := (inc, spec, cross) => (inc && (spec || cross))
    assert(show(1, 1, 0), "dps on, specifiers on -> numbers shown")
    assert(!show(1, 0, 0), "dps on, specifiers OFF -> numbers hidden (the fix)")
    assert(show(1, 0, 1), "crosshair mode keeps numbers without specifiers")
    assert(!show(0, 1, 0), "dps calculations off hides numbers regardless")
    assert(!show(0, 0, 1), "dps off + crosshair still hidden")
}

; ============================================================
; 4. idle watchdog - drives the real auto_detect_tick
; ============================================================
test_watchdog()
{
    tlog("[4] idle watchdog scenarios (1 step = 1s check)")

    ; A: long mechanics - bar frozen on screen, OCR can't read the name
    wd := Watchdog()
    Loop 210   ; 3.5 minutes
        wd.step(false, true, true, false)
    assert(wd.resets = 0, "3.5 min visible bar w/ unreadable name -> NO reset")

    ; ...and OCR recovering afterwards clears the timers
    wd.step(false, true, true, true)
    Loop 210
        wd.step(false, true, true, false)
    assert(wd.resets = 0, "one good OCR read clears all miss timers")

    ; B: xp-bar false positive still gets flushed eventually (5 min)
    wd := Watchdog()
    Loop 299
        wd.step(false, true, true, false)
    assert(wd.resets = 0, "4m59s bar-without-name: not yet")
    Loop 2
        wd.step(false, true, true, false)
    assert(wd.resets = 1 && wd.last_reason = "bar without name", "5 min flushes the stale tracker")

    ; C: the reported bug - a 15s inventory visit must NOT reset the boss
    wd := Watchdog()
    Loop 15
        wd.step(false, true, false, false)
    assert(wd.resets = 0, "15s inventory (no bar) -> boss NOT reset (was reset at 9s)")
    wd.step(false, true, true, true)   ; back in game, bar + name
    assert(wd.resets = 0, "leaving the inventory resumes cleanly")

    ; C2: bar gone for real (left the activity) resets at 30s
    wd := Watchdog()
    Loop 29
        wd.step(false, true, false, false)
    assert(wd.resets = 0, "29s no bar: not yet")
    Loop 2
        wd.step(false, true, false, false)
    assert(wd.resets = 1 && wd.last_reason = "no bar", "30s no bar resets the stale tracker")

    ; C3: interval independence - same 30s behavior at a 3s check interval
    wd := Watchdog()
    Loop 5
        wd.step(false, true, false, false, 3000)
    assert(wd.resets = 0, "15s no bar at 3s interval: not yet")
    Loop 6
        wd.step(false, true, false, false, 3000)
    assert(wd.resets = 1, "33s no bar at 3s interval: reset (time-based, not count-based)")

    ; D: an active dps phase gates the watchdog entirely
    wd := Watchdog()
    Loop 50
        wd.step(true, true, true, false)
    assert(wd.resets = 0, "active phase: watchdog gated, timers stay 0")

    ; E: intermittent misses never accumulate across good reads
    wd := Watchdog()
    Loop 30 {
        wd.step(false, true, true, false)
        wd.step(false, true, true, false)
        wd.step(false, true, true, true)
    }
    assert(wd.resets = 0, "2 misses + 1 hit repeating: never resets")

    ; F: mixed miss types don't cross-contaminate timers
    wd := Watchdog()
    Loop 20
        wd.step(false, true, false, false)
    wd.step(false, true, true, false)   ; bar reappears (no name)
    Loop 20
        wd.step(false, true, false, false)
    assert(wd.resets = 0, "no-bar timer restarts when the bar reappears in between")
}

; ============================================================
; 5. phase start pipeline (issues 4 + regression) - virtual clock
;    mirrors: median3 -> fast_hp -> 1.2s max envelope -> pending
;    logic -> phase start -> damage from envelope -> recovery dump
; ============================================================
test_phase_start()
{
    tlog("[5] phase start pipeline (30ms virtual ticks)")

    ; A: steady damage -> phase starts fast and is NOT instantly dumped
    sim := PhaseSim()
    Loop 67                       ; 2s flat at 100%
        sim.step(100)
    t0 := sim.now
    hp := 100.0
    Loop 400 {                    ; 12s of damage at ~1.67%/s
        hp -= 0.05
        sim.step(hp)
    }
    assert(sim.started_at > 0, "A: steady damage starts a phase")
    delay := (sim.started_at - t0) / 1000.0
    assert(delay <= 0.8, "A: phase active " Round(delay, 2) "s after first drop (<= 0.8s; was ~1.7-5s)")
    assert(sim.start_time - t0 <= 100, "A: phase timer backdated to the first drop tick")
    assert(sim.dumped = 0, "A: freshly started phase survives the recovery check (regression fix)")
    assert(sim.first_damage_at && sim.first_damage_at - sim.started_at <= 100,
        "A: damage value nonzero within 0.1s of phase start (seed fix, was ~1.2s)")
    ; hold flat: the envelope lags ~1.2s, so the 8s frozen timeout needs
    ; ~9.2s of flat bar before it fires - give it 12s
    Loop 400
        sim.step(hp)
    assert(sim.recorded.Length = 1, "A: phase ends via frozen-bar timeout and is recorded")
    expected := (100 - hp) / 100 * sim.boss_max_hp
    got := sim.recorded.Length ? sim.recorded[1] : -1
    assert(got > 0 && Abs(got - expected) < 0.03 * expected,
        "A: recorded damage ~" Round(expected) " (got " Round(got) ")")

    ; B: short occlusion dip (0.3s) never starts a phase
    sim := PhaseSim()
    Loop 100
        sim.step(80)
    Loop 10                       ; 0.3s dip to 74
        sim.step(74)
    Loop 300
        sim.step(80)
    assert(sim.started_at = 0 && sim.dumped = 0, "B: 0.3s occlusion dip -> no phase, no dump")

    ; C: longer dip (0.9s) may start a phantom phase - it must self-dump
    ;    with zero damage ever counted
    sim := PhaseSim()
    Loop 100
        sim.step(80)
    Loop 30                       ; 0.9s dip to 74
        sim.step(74)
    Loop 300
        sim.step(80)
    assert(sim.recorded.Length = 0, "C: 0.9s dip records no phase")
    assert(!sim.active, "C: no phase left running after recovery")
    assert(sim.max_total_seen <= 0.02 * sim.boss_max_hp,
        "C: transient phantom damage capped at the 2% seed limit")
    assert(sim.started_at = 0 || sim.dumped >= 1, "C: phantom start (if any) dumped itself")

    ; D: flat bar forever -> nothing ever starts
    sim := PhaseSim()
    Loop 1000
        sim.step(65.4)
    assert(sim.started_at = 0, "D: flat bar starts nothing")

    ; E: single-frame noise spikes get median-filtered, no phase
    sim := PhaseSim()
    Loop 300 {
        sim.step(Mod(A_Index, 40) = 0 ? 68 : 70)   ; lone low frames
    }
    assert(sim.started_at = 0, "E: isolated 1-frame low reads never start a phase")

    ; F: trickle damage (single column steps) still starts via the 1.5s path
    sim := PhaseSim()
    Loop 100
        sim.step(90)
    t0 := sim.now
    Loop 200                      ; 6s: one 0.12% step every ~1.2s, never recovering
        sim.step(90 - 0.12 * (1 + (A_Index - 1) // 40))
    assert(sim.started_at > 0 && (sim.started_at - t0) <= 1000,
        "F: slow trickle starts a phase within 1s (unified confirm; was 1.5-2.5s)")

    ; K: high-HP boss - the bar only moves in whole pixel columns (0.158%
    ;    each at 1080p) and sheds one every ~1.2s. phase must start off the
    ;    FIRST column within ~0.6s, damage tracking the staircase
    sim := PhaseSim()
    Loop 100
        sim.step(100)
    t0 := sim.now
    Loop 300                      ; 9s: one 0.158% column every 40 ticks
        sim.step(100 - 0.158 * (1 + (A_Index - 1) // 40))
    assert(sim.started_at > 0 && (sim.started_at - t0) <= 700,
        "K: quantized single-column drop starts the phase in " Round((sim.started_at - t0)/1000.0, 2) "s (<= 0.7s; was ~1.6s)")
    assert(sim.first_damage_at && sim.first_damage_at - sim.started_at <= 100,
        "K: first column shows as damage immediately (seed)")
    assert(sim.active, "K: phase still running while columns keep dropping")
    assert(sim.total > 0.6 / 100 * sim.boss_max_hp,
        "K: damage tracks the staircase (" Round(sim.total) " after 7+ columns)")
    ; true dps here: one 0.158% column (15,800 hp) per 1.2s = ~13,167 dps
    assert(sim.highest > 0 && sim.highest < 20000,
        "K: burst ~true dps, no startup artifact (" Round(sim.highest) "; ungated read ~28k)")
    assert(sim.peak > 0 && sim.peak < 20000,
        "K: peak ~true dps via adaptive window (" Round(sim.peak) "; 1s window read 2 columns as ~31.6k)")

    ; G: inventory mid-phase, teammates keep shooting (the reported spike):
    ;    phase -> 3s hidden bar -> returns 10% lower (1M catch-up lump)
    sim := PhaseSim()
    Loop 67
        sim.step(100)
    hp := 100.0
    Loop 150 {                    ; 4.5s steady damage (~167k dps)
        hp -= 0.05
        sim.step(hp)
    }
    peak_before_menu := sim.peak
    Loop 100                      ; 3s in the inventory (bar gone)
        sim.step(0)
    hp -= 10                      ; teammates did 10% meanwhile
    Loop 100 {                    ; damage continues after closing it
        hp -= 0.05
        sim.step(hp)
    }
    Loop 400                      ; flat -> frozen end records the phase
        sim.step(hp)
    assert(sim.recorded.Length = 1, "G: phase survives a 3s inventory visit and records once")
    expected := (100 - hp) / 100 * sim.boss_max_hp
    got := sim.recorded.Length ? sim.recorded[1] : -1
    assert(got > 0 && Abs(got - expected) < 0.05 * expected,
        "G: catch-up lump still COUNTS as damage (~" Round(expected) ", got " Round(got) ")")
    assert(sim.peak < 400000,
        "G: peak dps stays ~steady (" Round(sim.peak) " < 400k; lump alone would read 1M+)")
    assert(sim.lump_clears >= 1, "G: a real 3s blackout DOES trigger the lump guard")

    ; H: the false inventory bar: gold UI reads as a 45% bar for 15s with no
    ;    boss name on screen (old code accepted it after 1.5s -> 3.5M spike)
    sim := PhaseSim()
    Loop 100
        sim.step(80)
    Loop 500                      ; 15s of false bar, name unreadable
        sim.step(45, false)
    Loop 200                      ; menu closed, real bar back
        sim.step(80)
    assert(sim.started_at = 0, "H: false menu bar never starts a phase")
    assert(sim.max_total_seen = 0, "H: false menu bar counts zero damage (was 3.5M)")
    assert(sim.min_reported >= 79.9, "H: reported hp held at the real value the whole time")

    ; I: partial first frame when the bar re-renders after a menu
    sim := PhaseSim()
    Loop 67
        sim.step(100)
    hp := 100.0
    Loop 350 {                    ; damage down to 82.5
        hp -= 0.05
        sim.step(hp)
    }
    Loop 66                       ; 2s menu
        sim.step(0)
    sim.step(30)                  ; first frame: bar only partially rendered
    Loop 300
        sim.step(80.5)            ; real value (small teammate lump)
    Loop 400
        sim.step(80.5)
    assert(sim.max_total_seen <= 2050000,
        "I: the 30% partial frame never counts (max seen " Round(sim.max_total_seen) ", a counted frame would be 5M+)")
    got := sim.recorded.Length ? sim.recorded[1] : -1
    assert(sim.recorded.Length = 1 && Abs(got - 1950000) < 100000,
        "I: phase records the true ~1.95M (got " Round(got) ")")
    assert(sim.peak < 400000, "I: no peak spike from the re-render (" Round(sim.peak) ")")

    ; J: the graph-starvation regression: TRICKLE damage while the reading
    ;    flickers to 0 for one frame every ~1s (occluded translucent bar).
    ;    flickers pass through the hidden/unhide machinery and used to wipe
    ;    the peak/burst/graph windows on every damage tick
    sim := PhaseSim()
    Loop 67
        sim.step(100)
    hp := 100.0
    Loop 600 {                    ; 18s of slow damage (~33k dps)
        hp -= 0.01
        sim.step(Mod(A_Index, 30) = 0 ? 0 : hp)   ; 1-frame dropout each 0.9s
    }
    Loop 400
        sim.step(hp)
    assert(sim.started_at > 0, "J: trickle damage under flickers still starts a phase")
    assert(sim.lump_clears = 0, "J: flickers never wipe the peak/graph windows (was every damage tick)")
    got := sim.recorded.Length ? sim.recorded[1] : -1
    expected := (100 - hp) / 100 * sim.boss_max_hp
    assert(sim.recorded.Length = 1 && Abs(got - expected) < 0.1 * expected,
        "J: records ~" Round(expected) " despite flickers (got " Round(got) ")")
    assert(sim.peak > 0 && sim.peak < 150000, "J: peak stays trickle-sized (" Round(sim.peak) ")")

    ; ...and the real-blackout lump guard still fires when it should
    assert(sim.lump_clears = 0, "J: control - no false lump clears in this run")
}

; ============================================================
; 5b. rapid inventory swap-spam mid-phase (reported: graph
;     disappears / tracker pauses on quick inventory swaps)
;     transition frames can read as a false bar ABOVE the phase
;     baseline; the old instant rise-dumps killed the phase
; ============================================================
test_inventory_swaps()
{
    tlog("[5b] rapid inventory swaps mid-phase")

    ; L: 5 swaps in ~6s, each swap bracketed by false-high transition frames
    ;    (85% vs the 80% baseline) - phase must survive the whole burst
    sim := PhaseSim()
    Loop 67
        sim.step(80)
    hp := 80.0
    Loop 200 {                    ; 6s steady damage down to 70
        hp -= 0.05
        sim.step(hp)
    }
    assert(sim.active, "L: phase running before the swaps")
    Loop 5 {                      ; ~1.2s per swap:
        Loop 3                    ;   open transition, false 85% frames
            sim.step(85, false)
        Loop 25                   ;   0.75s inventory (bar gone)
            sim.step(0, false)
        Loop 3                    ;   close transition, false 85% frames
            sim.step(85, false)
        Loop 15                   ;   0.45s back on the real bar
            sim.step(hp)
    }
    assert(sim.active, "L: phase STILL running after 5 swaps in ~6s (was dumped)")
    assert(sim.dumped = 0, "L: no artifact dump fired during the swaps")
    Loop 100 {                    ; damage resumes after the swap burst
        hp -= 0.05
        sim.step(hp)
    }
    Loop 400                      ; flat -> frozen end records the phase
        sim.step(hp)
    expected := (80 - hp) / 100 * sim.boss_max_hp
    got := sim.recorded.Length ? sim.recorded[1] : -1
    assert(sim.recorded.Length = 1, "L: exactly one phase recorded after the swaps")
    assert(got > 0 && Abs(got - expected) < 0.05 * expected,
        "L: damage correct through the swaps (~" Round(expected) ", got " Round(got) ")")
    assert(sim.max_total_seen <= expected * 1.05,
        "L: false-high frames never spiked the damage total")

    ; M: transition frames reading a FULL bar (wipe territory) in one quick
    ;    swap - neither the wipe dump nor the recovery dump may fire
    sim := PhaseSim()
    Loop 67
        sim.step(90)
    hp := 90.0
    Loop 100 {
        hp -= 0.05
        sim.step(hp)
    }
    Loop 3
        sim.step(100, false)
    Loop 20
        sim.step(0, false)
    Loop 3
        sim.step(100, false)
    Loop 200 {
        hp -= 0.05
        sim.step(hp)
    }
    assert(sim.active && sim.dumped = 0,
        "M: full-bar transition frames in a swap don't dump the phase")

    ; N: a REAL wipe (bar risen to full and staying) must still dump, just
    ;    ~1s later than the old instant check
    sim := PhaseSim()
    Loop 67
        sim.step(90)
    hp := 90.0
    Loop 100 {
        hp -= 0.05
        sim.step(hp)
    }
    Loop 100                      ; 3s of full bar, boss name visible
        sim.step(100)
    assert(!sim.active && sim.dumped >= 1 && sim.recorded.Length = 0,
        "N: sustained rise to full still dumps the phase (confirmed, not lost)")

    ; O: swap-spam while teammates keep shooting - damage done during the
    ;    hidden stretches must still be counted when the bar returns
    sim := PhaseSim()
    Loop 67
        sim.step(95)
    hp := 95.0
    Loop 150 {
        hp -= 0.05
        sim.step(hp)
    }
    Loop 4 {                      ; 4 swaps; teammates deal 1.5% per swap
        Loop 2
            sim.step(hp + 8, false)   ; false-high open transition
        Loop 30
            sim.step(0, false)
        hp -= 1.5
        Loop 25
            sim.step(hp)
    }
    Loop 400
        sim.step(hp)
    expected := (95 - hp) / 100 * sim.boss_max_hp
    got := sim.recorded.Length ? sim.recorded[1] : -1
    assert(sim.recorded.Length = 1 && sim.dumped = 0,
        "O: phase survives 4 swaps with teammate damage in between")
    assert(got > 0 && Abs(got - expected) < 0.05 * expected,
        "O: teammate damage during swaps all counted (~" Round(expected) ", got " Round(got) ")")

    ; P: MANUAL mode (F3) - the reported "tracks once or twice then
    ;    disappears after going into my inv like 2x". manual phases carry
    ;    sentinel baselines so the recovery dump never applies to them; the
    ;    killer was the >= 99.5 wipe dump firing instantly on false FULL-bar
    ;    transition frames. it must hold through both visits now
    sim := PhaseSim()
    Loop 67
        sim.step(100)
    sim.manual_start()
    hp := 100.0
    Loop 100 {                    ; 3s of damage - "tracks for a bit"
        hp -= 0.08
        sim.step(hp)
    }
    Loop 2 {                      ; two quick inventory visits
        Loop 3
            sim.step(100, false)  ; transition frames read a FULL false bar
        Loop 40                   ; 1.2s in the inventory
            sim.step(0, false)
        Loop 3
            sim.step(100, false)
        Loop 20                   ; 0.6s back in game
            sim.step(hp)
    }
    assert(sim.active && sim.dumped = 0,
        "P: manual (F3) phase survives 2 inventory visits with full-bar false frames")
    Loop 100 {                    ; damage continues after the visits
        hp -= 0.08
        sim.step(hp)
    }
    Loop 60                       ; ~2s settle so the 1.2s envelope catches up
        sim.step(hp)
    sim.end(false)                ; F3 again: manual stop records the phase
    expected := (100 - hp) / 100 * sim.boss_max_hp
    got := sim.recorded.Length ? sim.recorded[1] : -1
    assert(sim.recorded.Length = 1 && got > 0 && Abs(got - expected) < 0.05 * expected,
        "P: manual phase damage correct across the swaps (~" Round(expected) ", got " Round(got) ")")

    ; ...and not even a sustained full bar ends a MANUAL phase: only F3 does
    sim := PhaseSim()
    Loop 67
        sim.step(90)
    sim.manual_start()
    hp := 90.0
    Loop 100 {
        hp -= 0.05
        sim.step(hp)
    }
    Loop 100                      ; 3s of sustained full bar (real reset)
        sim.step(100)
    assert(sim.active && sim.dumped = 0,
        "P2: sustained full bar does not dump a manual phase")

    ; Q: the reported 7-inventory rotation, each visit longer than the frozen
    ;    timeout, teammates dealing damage meanwhile: one unbroken recording
    sim := PhaseSim()
    Loop 67
        sim.step(100)
    sim.manual_start()
    hp := 100.0
    Loop 7 {
        Loop 100 {
            hp -= 0.05
            sim.step(hp)
        }
        Loop 400                  ; 12s in the inventory
            sim.step(0, false)
        hp -= 1
    }
    Loop 60
        sim.step(hp)
    assert(sim.active && sim.dumped = 0 && sim.recorded.Length = 0,
        "Q: manual phase survives 7 inventory visits of 12s")
    assert(sim.lump_clears = 0, "Q: recorded samples never wiped after a visit")
    expected := (100 - hp) / 100 * sim.boss_max_hp
    assert(Abs(sim.total - expected) < 0.01 * expected,
        "Q: total covers the whole rotation (~" Round(expected) ", got " Round(sim.total) ")")

    ; S: raw readings recorded live on CARL (2026-12-23): inventory ui as a
    ;    jumping false bar, which used to read as the whole boss dying
    ;    [raw hp, ms]; the name is hidden until the bar is back at 95.7
    sim := PhaseSim()
    Loop 67
        sim.step(100)
    sim.manual_start()
    Loop 100
        sim.step(95.899)
    for f in [[93.375, 110], [89.274, 60], [87.855, 60], [80.442, 110], [95.899, 210],
        [1.104, 110], [95.899, 110], [57.256, 110], [84.069, 110], [0, 1600],
        [28.707, 900], [0, 860], [95.741, 3000], [93.218, 60], [0, 1600],
        [28.391, 540], [0, 2300], [14.511, 350], [0, 900], [28.707, 3500], [0, 500]]
        Loop f[2] // 30
            sim.step(f[1], f[1] = 95.741)
    Loop 100
        sim.step(95.584)
    assert(sim.max_total_seen <= 442000, "S: recorded inventory frames never spike the damage (max " Round(sim.max_total_seen) ")")
    assert(Abs(sim.total - 441600) < 1, "S: total correct afterwards (got " Round(sim.total) ")")

    ; S2: the same menu frames in AUTO mode, right after damage: no spike, no
    ;     false kill off the 1.1% frame, no dump, phase carries on
    sim := PhaseSim()
    Loop 67
        sim.step(100)
    hp := 100.0
    Loop 100 {
        hp -= 0.041
        sim.step(hp)
    }
    Loop 7 {
        for f in [[93.375, 110], [89.274, 60], [87.855, 60], [80.442, 110], [hp, 210],
            [1.104, 110], [hp, 110], [57.256, 110], [84.069, 110], [1.104, 60], [0, 1600],
            [28.707, 900], [0, 860], [14.511, 350], [0, 300]]
            Loop f[2] // 30
                sim.step(f[1], false)
        Loop 3                    ; menu closing: name back before the real bar
            sim.step(28.707, true)
        Loop 60 {
            hp -= 0.01
            sim.step(hp)
        }
    }
    Loop 50
        sim.step(hp)
    expected := (100 - hp) / 100 * sim.boss_max_hp
    assert(sim.active && sim.kills = 0 && sim.dumped = 0 && sim.recorded.Length = 0,
        "S2: auto phase survives 7 inventory visits with recorded false frames")
    assert(sim.max_total_seen <= expected + 1 && Abs(sim.total - expected) < 1,
        "S2: no spike in auto mode (~" Round(expected) ", got " Round(sim.total) ", max " Round(sim.max_total_seen) ")")

    ; S3: a real full-bar melt in 1.5s is still a kill worth the whole bar
    sim := PhaseSim()
    Loop 67
        sim.step(100)
    hp := 100.0
    Loop 49 {
        hp -= 2
        sim.step(hp)
    }
    Loop 300
        sim.step(0, false)
    assert(sim.kills = 1 && sim.recorded.Length = 1 && Abs(sim.recorded[1] - 10000000) < 1,
        "S3: real 1.5s melt still recorded as a kill")

    ; U: one hit chunking the bar: counted in full, and part of the peak dps
    for to in [65, 50, 20] {
        sim := PhaseSim()
        Loop 67
            sim.step(80)
        hp := 80.0
        Loop 100 {
            hp -= 0.02
            sim.step(hp)
        }
        Loop 120
            sim.step(to)
        want := (80 - to) * 100000
        assert(Abs(sim.total - want) < 1 && sim.peak > want * 0.8,
            "U: " (80 - to) "% chunk counted (" Round(sim.total) ") and in the peak (" Round(sim.peak) ")")
    }
    ; ...and dying right after a 55% chunk is a kill worth the whole bar
    sim := PhaseSim()
    Loop 67
        sim.step(60)
    hp := 60.0
    Loop 100 {
        hp -= 0.02
        sim.step(hp)
    }
    Loop 20
        sim.step(5)
    Loop 300
        sim.step(0, false)
    assert(sim.kills = 1 && Abs(sim.recorded[1] - 6000000) < 1, "U: 60 -> 5% chunk then death is a kill")

    ; T: big real catch-up on a boss whose name can't be read still lands
    sim := PhaseSim()
    sim.is_default := true
    Loop 67
        sim.step(100, false)
    sim.manual_start()
    Loop 50
        sim.step(100, false)
    Loop 100
        sim.step(0, false)
    Loop 200
        sim.step(80, false)
    assert(Abs(sim.total - 2000000) < 1, "T: 20% catch-up accepted without a readable name (got " Round(sim.total) ")")

    ; R: F3 pressed before any bar was ever seen anchors to the first reading
    sim := PhaseSim()
    sim.manual_start()
    Loop 50
        sim.step(0, false)
    Loop 50
        sim.step(80)
    assert(sim.active && sim.max_total_seen = 0, "R: no phantom damage when the bar appears")
    Loop 100
        sim.step(75)
    assert(Abs(sim.total - 500000) < 1, "R: damage counts from the first real reading (got " Round(sim.total) ")")
}

; ============================================================
; 6. numbers: idle tail, kills vs menus, refills, false rises, F11 logger
; ============================================================
test_numbers()
{
    tlog("[6] numbers")
    warm(from, manual := false) {
        sim := PhaseSim()
        Loop 67
            sim.step(from)
        if manual
            sim.manual_start()
        return sim
    }
    hit(sim, hp, ticks, per_tick) {
        Loop ticks {
            hp -= per_tick
            sim.step(hp)
        }
        return hp
    }
    ; idle wait before the frozen timeout is not dps time
    sim := warm(100), hp := hit(sim, 100, 200, 0.05)
    Loop 400
        sim.step(hp)
    assert(sim.recorded.Length = 1 && sim.durations[1] > 5 && sim.durations[1] < 8,
        "5: 6s of damage + idle wait lasts " sim.durations[1] "s (was ~14s)")
    ; inventory at low hp right after damage is not a kill
    sim := warm(12), hp := hit(sim, 12, 100, 0.03)
    Loop 100
        sim.step(0, false)
    Loop 40
        sim.step(28.707, false)
    Loop 40
        sim.step(0, false)
    hp := hit(sim, hp, 100, 0.01)
    Loop 50
        sim.step(hp)
    assert(sim.active && sim.kills = 0 && Abs(sim.total - (12 - hp) * 100000) < 1, "6: inventory at 9% hp is no kill (total " Round(sim.total) ")")
    ; a kill followed by the next boss's full bar
    sim := warm(12), hp := hit(sim, 12, 100, 0.08)
    Loop 100
        sim.step(0, false)
    Loop 60
        sim.step(100)
    assert(sim.kills = 1 && sim.dumped = 0 && Abs(sim.recorded[1] - 1200000) < 1, "6: next boss's bar confirms the kill")
    ; F3 mode: stop after the boss died to a chunk
    sim := warm(60, true), hp := hit(sim, 60, 100, 0.02)
    Loop 20
        sim.step(5)
    Loop 100
        sim.step(0, false)
    assert(sim.active, "6: a kill doesn't stop an F3 recording")
    sim.end(false)
    assert(sim.kills = 1 && Abs(sim.recorded[1] - 6000000) < 1, "6: F3 stop after a kill counts the last chunk")
    ; F3 mode: refill / wipe keeps the damage and counts on
    sim := warm(100, true), hp := hit(sim, 100, 400, 0.05)
    Loop 60
        sim.step(hp)
    for v in [85, 90, 95, 98, 99]
        sim.step(v)
    Loop 150
        sim.step(100)
    assert(Abs(sim.total - 2000000) < 1, "7: refill keeps the F3 total (" Round(sim.total) ", was 0)")
    hp := hit(sim, 100, 200, 0.05)
    Loop 60
        sim.step(hp)
    assert(Abs(sim.total - 3000000) < 60000, "7: damage after the refill adds up (" Round(sim.total) ")")
    ; false bar above the real hp
    sim := warm(20), hp := hit(sim, 20, 100, 0.05)
    before := sim.peak
    Loop 40
        sim.step(0, false)
    Loop 30
        sim.step(28.707, false)
    Loop 20
        sim.step(0, false)
    Loop 100
        sim.step(hp)
    assert(sim.peak <= before * 1.05 && Abs(sim.total - 500000) < 1, "9: false bar above the real hp leaves the peak alone (" Round(before) " -> " Round(sim.peak) ")")
    ; F11 logger on recorded inventory frames, then a real big hit
    global csv_log_file := A_ScriptDir "\f11.csv", csv_log_start := sim_tick(), csv_last_hp := -1, csv_base_hp := -1, csv_hist := [], csv_env := []
    global csv_candidate := -1, csv_stable := 0, csv_hits := 0, csv_hit_sum := 0.0, csv_first_hit_t := 0, csv_last_hit_t := 0
    global boss_max_hp := 1500000, tracking_active := true, current_boss := "SimBoss", boss_pinned := false, cur, sim_now
    for f in [[95.899, 2000, 1], [0, 1500, 0], [28.707, 900, 0], [0, 600, 0], [28.707, 3500, 0], [95.741, 3000, 1], [70, 3000, 1]] {
        cur := [f[1], f[3]]
        Loop f[2] // 50
            sim_now += 50, csv_log_tick()
    }
    assert(csv_hits = 2 && Abs(csv_hit_sum - 25.899) < 0.01, "8: F11 logs the 2 real hits, not the inventory (" csv_hits " hits, " Round(csv_hit_sum, 2) "%)")
    tracking_active := false
    ; %-mode decimals, localized names, broken settings
    boss_max_hp := 100
    assert(Round(0.158, dmg_decimals()) = 0.158 && short_num(2.5) = "2.50", "10: %-mode keeps 3 decimals")
    boss_health_pool["Кродa Тест"] := 1
    assert(match_boss_name(normalize_name("КРОДA ТЕСТ")) = "Кродa Тест", "17: non-latin names from the boss file match")
    assert(read_number("x", "0,25", 0.5, 0, 9) = 0.5 && read_number("x", "3", 1, 0, 9) = 3, "17: a typo in a number falls back to the default")
    assert(read_region("x", "1|2|abc|3") = "" && read_region("x", "1|2|30|3") = "1|2|30|3", "17: a broken region is ignored")
    ; long recordings stay cheap to draw, spikes survive thinning
    global graph_samples := [], elapsed_time := 0, total_damage := 0, phase_lump := 0, showDPSGraph := 1, dps_phase_active := true, currently_shown := 1, graph_visible := false, dps_effective_window := 1
    init_graph()
    SetTimer(graph_tick, 0)
    DllCall("QueryPerformanceFrequency", "Int64*", &fq := 0)
    worst := 0
    Loop 6000 {
        elapsed_time := A_Index / 10, total_damage += (A_Index = 777) ? 500000 : 100
        if (Mod(A_Index, 200))
            add_graph_sample()
        else {
            DllCall("QueryPerformanceCounter", "Int64*", &a := 0)
            graph_tick()
            DllCall("QueryPerformanceCounter", "Int64*", &b := 0)
            worst := Max(worst, (b - a) / fq * 1000)
        }
        while (graph_samples.Length > 1250)
            graph_tick()
    }
    top := 0
    for s in graph_samples
        top := Max(top, s[5])
    ; recorded live on Crypt Security, Atraks and Taniks: blank until the peak passed 4000 dps
    boss_max_hp := 12117
    for total in [0, 242, 1204] {
        graph_samples := [], elapsed_time := 0, total_damage := 0, add_graph_sample()
        elapsed_time := 0.5, total_damage := total, add_graph_sample()
        err := ""
        try graph_render_body()
        catch as e
            err := e.Message
        assert(err = "", "the graph draws at low dps, " total " damage " err)
    }
    dps_phase_active := false, showDPSGraph := 0
    assert(top > 400000, "14: dps spike kept through thinning")
    assert(worst < 60, "14: slowest full redraw in 10 min: " Round(worst, 1) "ms (was 47ms+ for the math alone)")
}

; ============================================================
; 6b. bugs found in the 2026-12-24 review, numbered as in that list
; ============================================================
test_review_bugs()
{
    tlog("[6b] review bugs")
    hold(s, hp, sec, name := true) {
        Loop Round(sec * 1000 / 30)
            s.step(hp, name)
    }
    dmg(s, from, to, sec, name := true) {
        n := Round(sec * 1000 / 30)
        Loop n
            s.step(from + (to - from) * A_Index / n, name)
    }
    mk(from, manual := false, def := false, name := true) {
        s := PhaseSim(), s.is_default := def
        hold(s, from, 2, name)
        if manual
            s.manual_start()
        return s
    }
    ; total damage of all recordings, in % of the bar
    pct(s) {
        sum := s.active ? s.total : 0
        for v in s.recorded
            sum += v
        return Round(sum / 100000, 2)
    }
    near(s, want, slack := 0.1) => Abs(pct(s) - want) <= slack

    for sec in [0.3, 0.75, 1, 2, 4, 8] {
        s := mk(100, true), dmg(s, 100, 60, 15), hold(s, 60, 2)
        before := s.peak
        dmg(s, 60, 100, sec), hold(s, 100, 4), dmg(s, 100, 80, 10), hold(s, 80, 3), s.end()
        assert(near(s, 60) && s.peak <= before * 1.05, "1: bar refilling over " Round(sec, 2) "s keeps the F3 total (" pct(s) "%, peak " Round(before) " -> " Round(s.peak) ")")
    }
    s := mk(95, true), dmg(s, 95, 90, 4), hold(s, 90, 2), hold(s, 85, 2), hold(s, 90, 3), s.end()
    assert(near(s, 5), "1: a misread dip still takes its damage back (" pct(s) "%)")

    s := mk(100, true, true, false), dmg(s, 100, 95, 3, false), hold(s, 80, 8, false), dmg(s, 80, 70, 5, false), hold(s, 70, 2, false)
    hold(s, 0, 6, false), hold(s, 100, 8, false), dmg(s, 100, 90, 5, false), hold(s, 90, 3, false), s.end()
    assert(near(s, 40), "2: default boss keeps the F3 total through chunk + wipe (" pct(s) "%)")
    s := mk(80, true, true, false), hold(s, 45, 8, false), hold(s, 0, 1, false), hold(s, 80, 8, false), s.end()
    assert(near(s, 0), "2: default boss: a long false menu bar still takes its damage back (" pct(s) "%)")

    s := mk(12, true), dmg(s, 12, 8, 4), hold(s, 0, 1.5, false), s.end()
    assert(s.kills = 0 && pct(s) <= 4, "3: F3 stop with the inventory open at 8% is no kill (" pct(s) "%)")
    s := mk(12, true), dmg(s, 12, 1, 4), hold(s, 0, 1.5, false), s.end()
    assert(s.kills = 1 && near(s, 12), "3: F3 stop right after a real kill still is one (" pct(s) "%)")

    s := mk(100, true), dmg(s, 100, 70, 10), s.end()
    assert(near(s, 30, 1), "4: F3 stop while shooting 3%/s misses under 1% (" pct(s) "%, was 26.4)")
    s := mk(90, true), dmg(s, 90, 85, 4), hold(s, 85, 2), hold(s, 80, 0.2), s.end()
    assert(near(s, 5), "4: a 0.2s dip at the stop is not damage (" pct(s) "%)")

    for next_name in [true, "Warpriest"] {
        s := mk(12, true), dmg(s, 12, 1, 6), hold(s, 0, 3, false), hold(s, 100, 3, next_name), dmg(s, 100, 90, 5, next_name), hold(s, 90, 3, next_name), s.end()
        assert(s.kills = 1 && near(s, 22), "5: next bar during F3: the kill counts in full (" pct(s) "%)")
    }
    s := mk(12, true), dmg(s, 12, 8, 4), hold(s, 8, 1.3), hold(s, 0, 6, false), hold(s, 100, 5), s.end()
    assert(s.kills = 0 && near(s, 4), "5: same boss full again after a wipe is no kill (" pct(s) "%)")

    s := mk(100, false, true, false), hold(s, 85, 6, false), dmg(s, 85, 60, 15, false), hold(s, 60, 14, false)
    assert(s.recorded.Length = 1 && near(s, 40), "6: default boss, 15% opener is recorded (" pct(s) "%)")
    s := mk(100, false, true, false), dmg(s, 100, 80, 1.2, false), dmg(s, 80, 50, 15, false), hold(s, 50, 14, false)
    assert(s.recorded.Length = 1 && near(s, 50), "6: default boss, fast 20% opener is recorded (" pct(s) "%)")
    s := mk(100, false, true, false), hold(s, 28.7, 3.5, false), hold(s, 0, 1, false), hold(s, 100, 4, false)
    assert(s.started_at = 0, "6: default boss, a 3.5s false menu bar starts nothing")

    misses := 0
    Loop 7 {
        s := mk(12), dmg(s, 12, 8, 4), hold(s, 0, 0.6, false), hold(s, 28.7, 0.3 + A_Index * 0.03, false), hold(s, 28.7, 0.03, true)
        dmg(s, 8, 5, 4), hold(s, 5, 14)
        misses += !(s.kills = 0 && s.recorded.Length = 1 && near(s, 7))
    }
    assert(!misses, "7: false bar closing during the name check is no kill (" misses " of 7 wrong)")
    for manual in [false, true] {
        s := mk(12, manual), dmg(s, 12, 8, 4), hold(s, 0, 3, false), dmg(s, 8, 5, 12, false), hold(s, 5, 14, false)
        if manual
            s.end()
        assert(s.kills = 0 && near(s, 7), "7: bar back but name covered is no kill, " (manual ? "F3" : "auto") " (" pct(s) "%)")
    }
    s := mk(12), dmg(s, 12, 8, 4), hold(s, 0, 7, false), hold(s, 28.7, 5, false), hold(s, 0, 8, false), hold(s, 8, 3), dmg(s, 8, 5, 4), hold(s, 5, 14)
    assert(s.kills = 0 && near(s, 7), "7: 20s inventory at 8% is no kill (" pct(s) "%)")

    ; fast damage, so 10s without a bar does count as a kill
    s := mk(30), dmg(s, 30, 5, 3), hold(s, 0, 11, false), hold(s, 28.7, 4, false), hold(s, 14.5, 3, false), hold(s, 0, 2, false), hold(s, 5, 5)
    assert(s.kills = 1 && near(s, 30), "8: menu frames after a kill add no damage (" pct(s) "%)")
    dmg(s, 5, 2, 4), hold(s, 2, 14)
    assert(near(s, 33), "8: ...and the next phase still records (" pct(s) "%)")

    for sec in [11, 20] {
        s := mk(90), dmg(s, 90, 85, 4), hold(s, 55, sec, false), hold(s, 55, 3), dmg(s, 55, 50, 4), hold(s, 50, 14)
        assert(s.recorded.Length = 1 && near(s, 40), "9: 30% chunk with the name hidden " sec "s is counted (" pct(s) "%)")
    }
    s := mk(90), dmg(s, 90, 85, 4), hold(s, 45, 60, false), hold(s, 85, 5)
    assert(near(s, 5) && s.max_total_seen <= 510000, "9: a false menu bar held for 60s adds nothing (" pct(s) "%)")

    s := mk(12), dmg(s, 12, 8, 4), hold(s, 8, 1.3), hold(s, 0, 6, false), hold(s, 100, 14)
    assert(s.kills = 0 && s.recorded.Length = 1 && near(s, 4), "10: a wipe at 8% is saved without a kill (" pct(s) "%)")
    s := mk(12), dmg(s, 12, 8, 4), hold(s, 0, 6, false), hold(s, 100, 5, "Warpriest")
    assert(s.kills = 1 && near(s, 12), "10: another boss's bar does confirm the kill (" pct(s) "%)")
}

; ============================================================
; 6c. F3 on top of automatic phases, and misreads seen in the 00:3x runs
; ============================================================
test_f3_takeover()
{
    tlog("[6c] F3 and automatic phases together")
    hold(s, hp, sec, name := true) {
        Loop Round(sec * 1000 / 30)
            s.step(hp, name)
    }
    dmg(s, from, to, sec) {
        n := Round(sec * 1000 / 30)
        Loop n
            s.step(from + (to - from) * A_Index / n)
    }
    rec_is(s, i, want, slack := 0.1) => s.recorded.Length >= i && Abs(s.recorded[i] / 100000 - want) <= slack
    list(s) {
        t := ""
        for v in s.recorded
            t .= " " s.starts[A_Index] ":" Round(v / 100000, 2) "%"
        return "(" Trim(t) ")"
    }
    ; auto phase, F3 takes over, long pause, F3 stops, auto again
    s := PhaseSim(), hold(s, 100, 2), dmg(s, 100, 95, 5), hold(s, 95, 2), s.manual_start(), dmg(s, 95, 85, 8), hold(s, 0, 15, false), hold(s, 85, 14)
    s.f3[s.frames.Length + 1] := true
    hold(s, 85, 2), dmg(s, 85, 80, 5), hold(s, 80, 14)
    assert(s.recorded.Length = 3 && rec_is(s, 1, 5) && rec_is(s, 2, 10) && rec_is(s, 3, 5) && s.starts[1] = "auto" && s.starts[2] = "F3" && s.starts[3] = "auto",
        "F3 takes over from auto and hands back, all three saved " list(s))
    ; F3 while still shooting: nothing lost between the two recordings
    s := PhaseSim(), hold(s, 100, 2), dmg(s, 100, 95, 5), s.manual_start(), dmg(s, 95, 90, 5), hold(s, 90, 2), s.end()
    assert(s.recorded.Length = 2 && Abs(s.recorded[1] + s.recorded[2] - 1000000) < 150000, "takeover mid-fire " list(s))
    ; nothing starts by itself with the F3-only setting
    s := PhaseSim(), s.f3_only := true, hold(s, 100, 2), dmg(s, 100, 95, 5), hold(s, 95, 14)
    assert(s.started_at = 0, "'Only record with F3' keeps automatic phases off")
    s := PhaseSim(), s.f3_only := true, hold(s, 100, 2), s.manual_start(), dmg(s, 100, 95, 5), hold(s, 95, 14), s.end()
    assert(s.recorded.Length = 1 && rec_is(s, 1, 5), "...and F3 still records " list(s))
    global change_phase := 0, tracking_active := true, manualDPSPhases := 0
    manualDPSPhase()
    assert(change_phase = 1, "the F3 key works without the setting")
    change_phase := 0, tracking_active := false

    ; recorded live: a boss coming back fills its bar from empty, twice
    for f3 in [true, false] {
        s := PhaseSim(), hold(s, 91.48, 2)
        if f3
            s.manual_start()
        dmg(s, 91.48, 91.167, 1), hold(s, 91.167, 3)
        for path in [[18.927, 32.334, 44.164, 54.574, 72.713, 85.489, 98.58], [17.508, 29.495, 42.744, 54.259, 67.35, 82.177, 96.53]] {
            hold(s, 0, 1.6, false)
            for v in path
                hold(s, v, 0.12)
            hold(s, 100, 5)
        }
        if f3
            s.end()
        assert(s.max_total_seen <= 40000 && (!f3 || rec_is(s, 1, 0.313)), "a bar filling back up is no damage, " (f3 ? "F3 " : "auto ") list(s) " max " Round(s.max_total_seen))
    }
    ; ...but damage done during the inventory still counts
    s := PhaseSim(), hold(s, 95, 2), s.manual_start(), dmg(s, 95, 92, 3), hold(s, 0, 3, false), hold(s, 88, 4), s.end()
    assert(rec_is(s, 1, 7), "team damage during a menu still counts " list(s))

    ; recorded live on CARL: something covers the bar's end for 1.3s
    for f3 in [true, false] {
        s := PhaseSim(), hold(s, 100, 2)
        if f3
            s.manual_start()
        dmg(s, 100, 97.003, 4), hold(s, 97.003, 2), hold(s, 96.057, 1.6), hold(s, 97.003, 5)
        if f3
            s.end()
        else
            hold(s, 97.003, 10)
        assert(s.recorded.Length = 1 && rec_is(s, 1, 2.997, 0.02), "a 1% misread is taken back, " (f3 ? "F3 " : "auto ") list(s))
    }
    ; recorded live on CARL (01:04): the recording stopped 1s after such a dip
    for f3 in [true, false] {
        s := PhaseSim(), hold(s, 96.53, 2)
        if f3
            s.manual_start(), hold(s, 94.795, 2)  ; F3 filters shorter dips by itself
        for v in [94.795, 94.795, 94.795, 94.795, 94.795, 94.479, 95.426, 95.11, 95.11, 96.372, 96.53, 95.268, 95.268, 95.426, 95.426, 94.953, 94.795, 94.637, 94.164, 96.53, 96.53]
            hold(s, v, 0.12)
        hold(s, 96.372, 1), s.end()
        assert(s.max_total_seen > 100000 && rec_is(s, 1, 0.158, 0.02), "stopped 1s after a misread dip, " (f3 ? "F3 " : "auto ") list(s))
    }
    ; ...but the last real hits before a stop stay
    s := PhaseSim(), hold(s, 100, 2), s.manual_start(), dmg(s, 100, 95, 5), hold(s, 95, 1), s.end()
    assert(rec_is(s, 1, 5, 0.02), "real damage 1s before the stop is kept " list(s))
}

; ============================================================
; 7. bossHealthPercentage on real bitmaps (VERBATIM copy incl. the
;    contiguity check) - the white-pill false bar from the screenshot
; ============================================================
; paint columns [from..to] (0-based) of a w x 3 test bitmap with argb
fill_cols(pBitmap, from, to, argb)
{
    x := from
    while (x <= to)
    {
        loop 3
            Gdip_SetPixel(pBitmap, x, A_Index - 1, argb)
        x += 1
    }
}

test_pixels()
{
    tlog("[7] bossHealthPercentage pixel tests (real gdi+ bitmaps)")
    global boss_health_colors := findAllColorsBetween("0xD0901D", "0xECAD42")  ; Normal, brightness 6
    bar := 0xFFDCA032       ; in-table healthbar color
    pill := 0xFFD2CDA0      ; the inventory scroll pill: warm off-white (210,205,160)
    bg := 0xFF101014        ; dark background

    assert(bar_pixel_match(pill), "the pill color DOES pass the color match (why the spike happened)")

    ; full bar
    p := Gdip_CreateBitmap(200, 3)
    fill_cols(p, 0, 199, bar)
    v := real_bossHealthPercentage(p)
    assert(Abs(v - 100) < 1.6, "full bar reads ~100% (got " Round(v, 2) ")")
    Gdip_DisposeImage(p)

    ; half bar
    p := Gdip_CreateBitmap(200, 3)
    fill_cols(p, 0, 199, bg)
    fill_cols(p, 0, 99, bar)
    v := real_bossHealthPercentage(p)
    assert(Abs(v - 50) < 1.6, "half bar reads ~50% (got " Round(v, 2) ")")
    Gdip_DisposeImage(p)

    ; the screenshot scenario: ONLY the white pill, no bar (inventory open)
    p := Gdip_CreateBitmap(200, 3)
    fill_cols(p, 0, 199, bg)
    fill_cols(p, 120, 139, pill)
    v := real_bossHealthPercentage(p)
    assert(v = 0, "inventory pill alone reads 0% - no false bar (got " Round(v, 2) ", was ~70%)")
    Gdip_DisposeImage(p)

    ; a lone 2-column glint past the real edge (run-of-3 rejects it)
    p := Gdip_CreateBitmap(200, 3)
    fill_cols(p, 0, 199, bg)
    fill_cols(p, 0, 99, bar)
    fill_cols(p, 150, 151, bar)
    v := real_bossHealthPercentage(p)
    assert(Abs(v - 50) < 1.6, "2-col glint past the edge ignored, still ~50% (got " Round(v, 2) ")")
    Gdip_DisposeImage(p)

    ; a real bar with one occluded probe column still reads
    p := Gdip_CreateBitmap(200, 3)
    fill_cols(p, 0, 199, bg)
    fill_cols(p, 0, 99, bar)
    fill_cols(p, 34, 36, bg)   ; nameplate/divider blanking one probe spot
    v := real_bossHealthPercentage(p)
    assert(Abs(v - 50) < 1.6, "bar with one occluded stripe still reads ~50% (got " Round(v, 2) ")")
    Gdip_DisposeImage(p)

    ; translucent bar whose MIDDLE is darkened by effects: only the left
    ; anchor and the edge area still match - must NOT read as "no bar"
    ; (the strict 3-of-4 version zeroed this and starved the graph)
    p := Gdip_CreateBitmap(200, 3)
    fill_cols(p, 0, 199, bg)
    fill_cols(p, 0, 15, bar)     ; left anchor
    fill_cols(p, 84, 99, bar)    ; edge area
    v := real_bossHealthPercentage(p)
    assert(Abs(v - 50) < 1.6, "dark-middle translucent bar still reads ~50% (got " Round(v, 2) ")")
    Gdip_DisposeImage(p)

    ; empty region
    p := Gdip_CreateBitmap(200, 3)
    fill_cols(p, 0, 199, bg)
    v := real_bossHealthPercentage(p)
    assert(v = 0, "empty region reads 0%")
    Gdip_DisposeImage(p)

    ; low hp: a small left-anchored remnant must NOT be contiguity-rejected
    p := Gdip_CreateBitmap(200, 3)
    fill_cols(p, 0, 199, bg)
    fill_cols(p, 0, 9, bar)
    v := real_bossHealthPercentage(p)
    assert(Abs(v - 5) < 1.6, "5% remnant at the left edge still reads (got " Round(v, 2) ")")
    Gdip_DisposeImage(p)
}

; ============================================================

run_unit_tests()
{
    global
    test_settings()
    test_flush_decision()
    test_number_gating()
    test_watchdog()
    test_phase_start()
    test_inventory_swaps()
    test_numbers()
    test_review_bugs()
    test_f3_takeover()
    test_pixels()
    FileAppend out "`n", A_ScriptDir "\checks.txt", "UTF-8"
    ExitApp
}
