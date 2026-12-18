# 镜牢连点器 · 两个键（v3：面板可控 + 状态文件）
# 用法：游戏窗口放前台 → 运行本脚本 → 按 M 开/关，按 O 也暂停
# 只在你指定的窗口处于前台时才会发键，切出去自动暂停。
# 保险：跑够 $MaxRounds 轮自动停。

param(
    [int]$Seconds = 0,      # 0 = 一直跑；测试时给个秒数
    [switch]$DryRun         # 只打印不按键
)

# ============ 改这里 ============
$SelectKey   = "P"   # 「选择」那个键
$AttackKey   = "ENTER"   # 「攻击」那个键
$GapSelect   = 400       # 按完「选择」后等多久（毫秒）
$GapAttack   = 600       # 按完「攻击」后等多久
$WindowMatch = "Limbus"  # 窗口标题里包含这段文字才算前台
$ToggleKey   = "M"       # 开关（字母键，笔记本上不会被 Fn 吃掉）
$QuitKey     = "O"       # 暂停
$MaxRounds   = 0        # 保险：跑够这么多轮自动停，0 = 不限
$StopFlag    = Join-Path $PSScriptRoot "limbus_stop.flag"   # 出现这个文件就暂停
$CmdFile     = Join-Path $PSScriptRoot "limbus_cmd.txt"     # 面板下发的 start / pause / quit
$StatusFile  = Join-Path $PSScriptRoot "limbus_status.txt"   # RUN / PAUSE / EXIT
# ===============================

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class Win {
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int vKey);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    public static void Tap(byte vk, int hold) {
        keybd_event(vk, 0, 0, UIntPtr.Zero);
        System.Threading.Thread.Sleep(hold);
        keybd_event(vk, 0, 2, UIntPtr.Zero);
    }
    public static string ForegroundTitle() {
        var sb = new StringBuilder(256);
        GetWindowText(GetForegroundWindow(), sb, 256);
        return sb.ToString();
    }
}
'@

$VK = @{
    "SPACE"=0x20; "ENTER"=0x0D; "TAB"=0x09; "ESC"=0x1B; "SHIFT"=0x10; "CTRL"=0x11
    "1"=0x31; "2"=0x32; "3"=0x33; "4"=0x34; "5"=0x35
    "A"=0x41; "S"=0x53; "D"=0x44; "W"=0x57; "Q"=0x51; "E"=0x45; "F"=0x46; "R"=0x52; "Z"=0x5A; "X"=0x58; "C"=0x43
    "P"=0x50; "O"=0x4F; "M"=0x4D; "N"=0x4E; "B"=0x42; "V"=0x56; "G"=0x47; "H"=0x48; "J"=0x4A; "K"=0x4B; "L"=0x4C
}

function Get-VK($name) {
    $n = $name.ToUpper()
    if ($VK.ContainsKey($n)) { return [byte]$VK[$n] }
    throw "不认识的键：$name"
}

function Write-Status([string]$state) {
    try {
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($StatusFile, $state, $utf8)
    } catch { }
}

$vkSelect = Get-VK $SelectKey
$vkAttack = Get-VK $AttackKey
$vkToggle = Get-VK $ToggleKey
$vkQuit   = Get-VK $QuitKey

Write-Host ""
Write-Host (" 镜牢连点器       {0} 开/关   {1} 也暂停" -f $ToggleKey, $QuitKey) -ForegroundColor Cyan
Write-Host (" 选择键 {0}    攻击键 {1}    上限 {2} 轮    窗口需包含「{3}」" -f $SelectKey, $AttackKey, $MaxRounds, $WindowMatch) -ForegroundColor DarkGray
if ($DryRun) { Write-Host " 干跑模式：只打印，不按键" -ForegroundColor Yellow }
Write-Host ""

$running = $false
if (Test-Path $StopFlag) { Remove-Item $StopFlag -Force }
if (Test-Path $CmdFile) { Remove-Item $CmdFile -Force }
Write-Status "PAUSE"
$tWas = $false
$qWas = $false
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$rounds = 0
$idleTicks = 0

while ($true) {
    if ($Seconds -gt 0 -and $sw.Elapsed.TotalSeconds -ge $Seconds) { break }

    # 外部信号：VICTORY 哨兵落下的停止标记
    if (Test-Path $StopFlag) {
        Remove-Item $StopFlag -Force
        if ($running) { Write-Host "  [停] 看到 VICTORY，自动暂停（按 M 继续）" -ForegroundColor Magenta }
        $running = $false
        Write-Status "PAUSE"
    }

    # 面板下发的命令
    if (Test-Path $CmdFile) {
        $cmd = ""
        try { $cmd = ((Get-Content $CmdFile -TotalCount 1 -ErrorAction SilentlyContinue) -join " ").Trim().ToLower() } catch { }
        Remove-Item $CmdFile -Force -ErrorAction SilentlyContinue
        if ($cmd -eq "start") {
            if (-not $running) { $running = $true; Write-Status "RUN" }
        } elseif ($cmd -eq "pause") {
            if ($running) { $running = $false; Write-Status "PAUSE" }
        } elseif ($cmd -eq "quit") {
            break
        }
    }

    # 热键
    if ([Win]::GetAsyncKeyState($vkToggle) -ne 0) {
        if (-not $tWas) {
            $running = -not $running
            $tWas = $true
            Write-Status ($(if ($running) { "RUN" } else { "PAUSE" }))
            if ($running) { Write-Host ("  [开] 第 {0} 轮起" -f ($rounds + 1)) -ForegroundColor Green }
            else          { Write-Host "  [停] 已暂停" -ForegroundColor Yellow }
        }
    } else { $tWas = $false }

    if ([Win]::GetAsyncKeyState($vkQuit) -ne 0) {
        if (-not $qWas) { $qWas = $true; $running = $false; Write-Status "PAUSE"; Write-Host "  [停] 已暂停（按 M 继续，程序不会关）" -ForegroundColor Yellow }
    } else { $qWas = $false }

    if (-not $running) { Start-Sleep -Milliseconds 40; continue }

    # 前台守卫
    $title = [Win]::ForegroundTitle()
    if ($title -notlike "*$WindowMatch*") {
        $idleTicks++
        if ($idleTicks -eq 1) { Write-Host ("  窗口不在前台，暂停发键（当前：{0}）" -f $title) -ForegroundColor DarkYellow }
        Start-Sleep -Milliseconds 300
        continue
    }
    if ($idleTicks -gt 0) { $idleTicks = 0; Write-Host "  回到游戏，继续" -ForegroundColor DarkGray }

    # 轮数保险
    if ($MaxRounds -gt 0 -and $rounds -ge $MaxRounds) {
        Write-Host ("  跑够 {0} 轮，自动停" -f $MaxRounds) -ForegroundColor Yellow
        $running = $false
        Write-Status "PAUSE"
        $rounds = 0
        continue
    }

    $rounds++
    if ($DryRun) {
        Write-Host ("  #{0} 按 {1} → 等 {2}ms → 按 {3} → 等 {4}ms" -f $rounds, $SelectKey, $GapSelect, $AttackKey, $GapAttack)
        Start-Sleep -Milliseconds 200
    } else {
        [Win]::Tap($vkSelect, 60)
        Start-Sleep -Milliseconds $GapSelect
        [Win]::Tap($vkAttack, 60)
        Start-Sleep -Milliseconds $GapAttack
    }
}

Write-Status "EXIT"
Write-Host (" 结束，共 {0} 轮" -f $rounds) -ForegroundColor Cyan
