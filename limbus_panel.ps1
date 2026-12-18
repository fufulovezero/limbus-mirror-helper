# 边狱镜牢辅助 · 面板
# 启动连点器 + VICTORY 监视器，并提供开始/暂停/退出按钮
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$root = $PSScriptRoot
$macroPath = Join-Path $root 'limbus_macro.ps1'
$watchPath = Join-Path $root 'victory_watch.py'
$statusPath = Join-Path $root 'limbus_status.txt'
$cmdPath = Join-Path $root 'limbus_cmd.txt'
$stopPath = Join-Path $root 'limbus_stop.flag'

# 防止重复打开
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\LimbusHelperPanel', [ref]$createdNew)
if (-not $createdNew) {
    [System.Windows.Forms.MessageBox]::Show('已经在运行了，看看任务栏。', '边狱镜牢辅助') | Out-Null
    exit
}
$script:mutex = $mutex

$script:macroProc = $null
$script:watchProc = $null
$script:watchErr = ''

function Find-Python {
    $cmd = Get-Command python -ErrorAction SilentlyContinue
    if ($cmd) { return @{ Exe = $cmd.Source; Pre = '' } }
    $py = Get-Command py -ErrorAction SilentlyContinue
    if ($py) { return @{ Exe = $py.Source; Pre = '-3' } }
    return $null
}

function Stop-Child($p) {
    if ($null -ne $p) {
        try { if (-not $p.HasExited) { $p.Kill() } } catch { }
    }
}

function Start-All {
    try {
        Stop-Child $script:macroProc
        Stop-Child $script:watchProc
        Remove-Item $statusPath, $cmdPath, $stopPath -Force -ErrorAction SilentlyContinue

        if (-not (Test-Path $macroPath)) {
            $script:lblNote.Text = '找不到 limbus_macro.ps1'
            return
        }

        $macroArgs = "-NoProfile -ExecutionPolicy Bypass -File `"$macroPath`""
        $script:macroProc = Start-Process -FilePath 'powershell.exe' -ArgumentList $macroArgs `
            -WorkingDirectory $root -WindowStyle Hidden -PassThru `
            -RedirectStandardOutput (Join-Path $root 'macro.log') `
            -RedirectStandardError (Join-Path $root 'macro.err.log')

        $script:watchErr = ''
        $pyInfo = Find-Python
        if ($pyInfo -and (Test-Path $watchPath)) {
            if ($pyInfo.Pre) {
                $watchArgs = "$($pyInfo.Pre) -u `"$watchPath`""
            } else {
                $watchArgs = "-u `"$watchPath`""
            }
            $script:watchProc = Start-Process -FilePath $pyInfo.Exe -ArgumentList $watchArgs `
                -WorkingDirectory $root -WindowStyle Hidden -PassThru `
                -RedirectStandardOutput (Join-Path $root 'watch.log') `
                -RedirectStandardError (Join-Path $root 'watch.err.log')
        } else {
            $script:watchErr = '找不到 Python，VICTORY 监视未启动'
        }
    } catch {
        $script:watchErr = "启动失败：$($_.Exception.Message)"
    }
}

$script:form = New-Object System.Windows.Forms.Form
$form.Text = '边狱镜牢辅助'
$form.ClientSize = New-Object System.Drawing.Size(430, 270)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)
$form.BackColor = [System.Drawing.Color]::White

$script:lblTitle = New-Object System.Windows.Forms.Label
$lblTitle.Text = '边狱镜牢辅助'
$lblTitle.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 15, [System.Drawing.FontStyle]::Bold)
$lblTitle.AutoSize = $true
$lblTitle.Location = New-Object System.Drawing.Point(20, 14)
$form.Controls.Add($lblTitle)

$script:lblMacro = New-Object System.Windows.Forms.Label
$lblMacro.Text = '连点器：启动中…'
$lblMacro.AutoSize = $true
$lblMacro.Location = New-Object System.Drawing.Point(20, 60)
$form.Controls.Add($lblMacro)

$script:lblWatch = New-Object System.Windows.Forms.Label
$lblWatch.Text = 'VICTORY 监视：启动中…'
$lblWatch.AutoSize = $true
$lblWatch.Location = New-Object System.Drawing.Point(20, 88)
$form.Controls.Add($lblWatch)

$script:lblNote = New-Object System.Windows.Forms.Label
$lblNote.Text = '选择 P · 攻击 ENTER　    M 开始/暂停 · O 暂停'
$lblNote.AutoSize = $true
$lblNote.ForeColor = [System.Drawing.Color]::DimGray
$lblNote.Location = New-Object System.Drawing.Point(20, 120)
$form.Controls.Add($lblNote)

$script:lblHelp = New-Object System.Windows.Forms.Label
$lblHelp.Text = "把游戏窗口切到前台后开始工作。`n看到 VICTORY 会自动暂停；按 M 继续。`n关闭这个窗口 = 停止一切。"
$lblHelp.Size = New-Object System.Drawing.Size(390, 66)
$lblHelp.Location = New-Object System.Drawing.Point(20, 148)
$lblHelp.ForeColor = [System.Drawing.Color]::DimGray
$form.Controls.Add($lblHelp)

$script:btnStart = New-Object System.Windows.Forms.Button
$btnStart.Text = '开始'
$btnStart.Location = New-Object System.Drawing.Point(20, 222)
$btnStart.Size = New-Object System.Drawing.Size(96, 32)
$form.Controls.Add($btnStart)

$script:btnPause = New-Object System.Windows.Forms.Button
$btnPause.Text = '暂停'
$btnPause.Location = New-Object System.Drawing.Point(126, 222)
$btnPause.Size = New-Object System.Drawing.Size(96, 32)
$form.Controls.Add($btnPause)

$script:btnExit = New-Object System.Windows.Forms.Button
$btnExit.Text = '退出并关闭'
$btnExit.Location = New-Object System.Drawing.Point(300, 222)
$btnExit.Size = New-Object System.Drawing.Size(110, 32)
$form.Controls.Add($btnExit)

$btnStart.Add_Click({
    try { Set-Content -Path $script:cmdPath -Value 'start' -Encoding ASCII -ErrorAction Stop } catch { }
})

$btnPause.Add_Click({
    try { Set-Content -Path $script:cmdPath -Value 'pause' -Encoding ASCII -ErrorAction Stop } catch { }
})

$btnExit.Add_Click({
    $script:form.Close()
})

$form.Add_FormClosing({
    Stop-Child $script:macroProc
    Stop-Child $script:watchProc
    Remove-Item $script:cmdPath, $script:stopPath -Force -ErrorAction SilentlyContinue
})

$script:timer = New-Object System.Windows.Forms.Timer
$script:timer.Interval = 500
$script:timer.Add_Tick({
    $macroAlive = $script:macroProc -and (-not $script:macroProc.HasExited)
    if (-not $macroAlive) {
        $script:lblMacro.Text = '连点器：已退出'
        $script:lblMacro.ForeColor = [System.Drawing.Color]::Firebrick
    } else {
        $st = ''
        try {
            if (Test-Path $script:statusPath) {
                $st = (Get-Content $script:statusPath -ErrorAction SilentlyContinue | Select-Object -First 1)
                if ($st) { $st = $st.Trim() }
            }
        } catch { }
        if ($st -eq 'RUN') {
            $script:lblMacro.Text = '连点器：运行中'
            $script:lblMacro.ForeColor = [System.Drawing.Color]::ForestGreen
        } elseif ($st -eq 'PAUSE') {
            $script:lblMacro.Text = '连点器：已暂停'
            $script:lblMacro.ForeColor = [System.Drawing.Color]::DarkOrange
        } else {
            $script:lblMacro.Text = '连点器：启动中…'
            $script:lblMacro.ForeColor = [System.Drawing.Color]::DimGray
        }
    }

    $watchAlive = $script:watchProc -and (-not $script:watchProc.HasExited)
    if ($script:watchErr) {
        $script:lblWatch.Text = "VICTORY 监视：$($script:watchErr)"
        $script:lblWatch.ForeColor = [System.Drawing.Color]::Firebrick
    } elseif ($watchAlive) {
        $script:lblWatch.Text = 'VICTORY 监视：运行中'
        $script:lblWatch.ForeColor = [System.Drawing.Color]::ForestGreen
    } else {
        $script:lblWatch.Text = 'VICTORY 监视：未运行'
        $script:lblWatch.ForeColor = [System.Drawing.Color]::Firebrick
    }
})

$form.Add_Shown({
    Start-All
    $script:timer.Start()
})

[System.Windows.Forms.Application]::Run($form)
$timer.Stop()
Stop-Child $script:macroProc
Stop-Child $script:watchProc
Remove-Item $cmdPath, $stopPath -Force -ErrorAction SilentlyContinue
$mutex.ReleaseMutex()
$mutex.Dispose()
