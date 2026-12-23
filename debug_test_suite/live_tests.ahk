; live tests. NOT standalone: test_protoDDT.ahk pastes this into a copy of the
; real protoDDT.ahk. each step runs in a short timer thread, so the tracker
; keeps running between them

fake_ocr() => cur[2] ? current_boss : ""
t_error(e, *) {
    FileAppend "FAIL  unhandled error: " e.Message " line " e.Line "`n", A_ScriptDir "\checks.txt"
    ExitApp
}
t_check(ok, msg) => FileAppend((ok ? "PASS  " : "FAIL  ") msg "`n", A_ScriptDir "\checks.txt")
t_find(boss, pattern) {
    found := []
    Loop Files A_ScriptDir "\Tracking\" pattern, "R"
        if InStr(A_LoopFilePath, "\" boss "_Normal_")
            found.Push(A_LoopFileFullPath)
    return found
}
t_count(boss, pattern) => t_find(boss, pattern).Length
t_pick(name) {
    ShowSettingsGUI()
    settingsGui["BossName"].Text := name
    ButtonOK()
}
t_next() {
    global
    static i := 0
    static carl := "C.A.R.L., Dummy of Practice", carl_dir := "C.A.R.L. Dummy of Practice"
    i += 1
    wait := 300
    switch i {
        case 1:
            t_check(!enableCsvLogger, "a setting saved as false is still off after launch")
            t_pick(carl)
        case 2: manualDPSPhase()
        case 3: cur := [95, true], wait := 2200
        case 4: ShowSettingsGUI()
        case 5:
            t_check(tracking_active && dps_phase_active && total_damage > 0, "opening F6 keeps the recording running")
            settingsGui.Hide()
            manualDPSPhase()
        case 6:
            t_check(!dps_phase_active && t_count(carl_dir, "*_data.csv") = 1, "F3 saves the recording")
            manualDPSPhase()
        case 7: cur := [90, true], wait := 2200
        case 8:
            locks := [FileOpen(t_find(carl_dir, "phases.csv")[1], "r-wd"), FileOpen(A_ScriptDir "\Tracking\best_records.csv", "r-wd")]
            t_check(locks.Length = 2, "both csv files locked like excel does")
            manualDPSPhase()
        case 9:
            t_check(t_count(carl_dir, "phases_*.csv") = 1 && t_count(carl_dir, "*_data.csv") = 2, "locked phases.csv: row and data saved under another name")
            for f in locks
                f.Close()
            cur := [89, true], wait := 2200
        case 10:
            t_check(tracking_active && !dps_phase_active && Abs(last_boss_hp_percent - 89) < 0.01, "tracker still alive after the failed write")
            manualDPSPhase()
        case 11: cur := [84, true], wait := 2200
        case 12: t_pick("Warpriest")
        case 13:
            t_check(current_boss = "Warpriest" && tracking_active, "F6 OK retargets the running tracker")
            t_check(t_count(carl_dir, "*_data.csv") = 3 && t_count("Warpriest", "*_data.csv") = 0, "boss switch saves under the old boss")
            row := ""
            Loop Read t_find(carl_dir, "phases.csv")[1]
                row := A_LoopReadLine
            f := StrSplit(row, ",")
            t_check(f[4] = 3 && f[6] = 75000, "switched-away phase keeps its number and damage (#" f[4] ", " f[6] ")")
            manualDPSPhase()
        case 14: cur := [80, true], wait := 2200
        case 15: stop_loop := 1
        case 16:
            t_check(!tracking_active && !dps_phase_active, "stopping ends the only tracker, none left underneath")
            t_check(t_count("Warpriest", "*_data.csv") = 1, "stopping the tracker mid-phase saves the recording")
            measuring := 1
            t_pick("Warpriest")
        case 17:
            t_check(!tracking_active, "a pick made while Measure runs has to wait")
            measuring := 0, wait := 900
        case 18: t_check(tracking_active && current_boss = "Warpriest" && boss_pinned, "11: ...and starts tracking once Measure is done")
        case 19: manualDPSPhase()
        case 20: cur := [75, true], wait := 2200
        case 21:
            currently_shown := 0
            manualDPSPhase()
        case 22:
            t_check(!dps_phase_active && t_count("Warpriest", "*_data.csv") = 2, "F3 stops and saves without game focus")
            currently_shown := 1
            manualDPSPhase()
        case 23: cur := [70, true], wait := 2200
        case 24:
            t_check(dps_phase_active, "driver finished, closing mid-phase")
            ExitApp
    }
    SetTimer(t_next, -wait)
}
