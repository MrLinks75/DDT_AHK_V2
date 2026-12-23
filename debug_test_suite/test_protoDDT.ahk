#Requires AutoHotkey v2.0
#SingleInstance Force
; ============================================================
; protoDDT tests. builds two sandboxes in %TEMP% around the REAL protoDDT.ahk
; (nothing is copied by hand, so the tests can't drift from the script):
;  - unit_tests.ahk: thousands of fake frames on a virtual clock
;  - live_tests.ahk: real time, real files, a fake health bar
; takes ~1 min; results go to results.txt next to this script.
; ============================================================
root := RegExReplace(A_ScriptDir, "\\[^\\]+$")
pass := 0, fail := 0, out := ""

swap(from, to) {
    global src
    src := StrReplace(src, from, to, , &n)
    if (n != 1)
        throw Error("protoDDT.ahk changed, test hook found " n "x: " from)
}

run_box(name, start) {
    global src, out, box := A_Temp "\ddt_test_" name
    try DirDelete box, true
    DirCreate box
    for f in ["Gdip_All.ahk", "OCR.ahk", "Boss_full_name+HP.txt"]
        FileCopy root "\" f, box "\" f
    ; no hotkeys, so the sandbox can't steal keys from a running protoDDT
    FileAppend "
(
Quick Menu Hotkey =
Settings GUI Hotkey =
Start And Stop DPS Phase =
Detect Boss Hotkey =
Graph Curves Hotkey =
Graph Edit Hotkey =
Encounter Context Hotkey =
CSV Log Hotkey =
Copy Phase Summary Hotkey =
Close Script Hotkey =
Reload Script Hotkey =
Auto Detect Boss = false
Manually Start and Stop DPS Phases = true
Enable Measurement CSV Logger = false
1920x1080 = true
Phase End After Frozen Seconds = 8
Max Instant Drop Percent = 8
)", box "\settings.txt"
    FileAppend "`nShow DPS Graph = " (name = "unit" ? "false" : "true") "`nSave Phase History = " (name = "unit" ? "false" : "true"), box "\settings.txt"
    src := StrReplace(FileRead(root "\protoDDT.ahk", "UTF-8"), "`r`n", "`n")
    ; code appended below never runs at startup, so its globals start here
    swap("#SingleInstance Force`n", "#SingleInstance Force`n#Warn All, Off`nglobal sim_now := 100000, cur := [100, true], active_sim := `"`", pass_n := 0, fail_n := 0, out := `"`"`n")
    swap("`nbossHealthPercentage(pBitmap, has_final := 0)`n", "`nbossHealthPercentage(*) => cur[1]`nreal_bossHealthPercentage(pBitmap, has_final := 0)`n")
    swap("`nocr_detect_name()`n{", "`nocr_detect_name() => fake_ocr()`nreal_ocr_detect_name()`n{")
    swap("`ncheck_destiny_open()`n{", "`ncheck_destiny_open() => 0`nreal_check_destiny_open()`n{")
    swap("`n^Esc::ExitApp", "`n")
    swap("`nOnExit(save_on_exit)`n", "`nOnExit(save_on_exit)`nOnError(t_error)`n" start "`n")
    if (name = "unit") {
        i := InStr(src, "`ncalculateDPS(bossName)`n"), j := InStr(src, "`ncalculate_kill_time()", , i)
        loop_code := StrReplace(SubStr(src, i, j - i), "Sleep 30", "sim_frame()")
        src := SubStr(src, 1, i - 1) loop_code SubStr(src, j)
        src := StrReplace(src, "A_TickCount", "sim_tick()")
        ; windows limits real screenshots to the display rate, and nobody looks at these
        swap("pBitmap := Gdip_BitmapFromScreen(healthbar_location)`n            raw_hp", "pBitmap := 0`n            raw_hp")
        swap("b3 := Round(best_burst(3)", "sim_record()`nb3 := Round(best_burst(3)")
        swap("    save_problem := `"`"`n    if (dps", "    sim_dump(dump_graph)`n    save_problem := `"`"`n    if (dps")
    }
    src .= "`n" FileRead(A_ScriptDir "\" name "_tests.ahk", "UTF-8")
    if (name = "unit")
        src .= "`nt_error(e, *) {`nFileAppend `"FAIL  unhandled error: `" e.Message `" line `" e.Line `" `" e.Extra, A_ScriptDir `"\checks.txt`"`nExitApp`n}`n"
    FileAppend src, box "\ddt.ahk", "UTF-8"
    RunWait '"' A_AhkPath '" /ErrorStdOut "' box "\ddt.ahk" '"'
    out .= "==== " name " tests`n" (FileExist(box "\checks.txt") ? FileRead(box "\checks.txt", "UTF-8") : "FAIL  sandbox did not start`n")
}

run_box("unit", "SetTimer(run_unit_tests, -200)")
if !InStr(out, "[7]")
    out .= "FAIL  unit tests did not reach the end`n"
run_box("live", "SetTimer(t_next, -300)")
; written by save_on_exit after the driver was gone, so it's checked here
n := 0
Loop Files box "\Tracking\*_data.csv", "R"
    n += InStr(A_LoopFilePath, "\Warpriest_Normal_") ? 1 : 0
out .= (n = 3 ? "PASS" : "FAIL") "  closing mid-phase saved the recording (Warpriest data files: " n " of 3)`n"
if !InStr(out, "driver finished")
    out .= "FAIL  live driver did not reach the end`n"
Loop Parse out, "`n", "`r"
    RegExMatch(A_LoopField, "^\s*PASS") ? pass++ : RegExMatch(A_LoopField, "^\s*FAIL") ? fail++ : 0
out .= "`n" (fail ? fail " FAILED / " pass " passed" : "ALL " pass " TESTS PASSED") "`n"
FileOpen(A_ScriptDir "\results.txt", "w", "UTF-8").Write(out)
ExitApp(fail ? 1 : 0)
