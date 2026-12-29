<#
.SYNOPSIS
Rovin (YourRadar) Windows 正式安装、升级、打包与备份恢复脚本。

.DESCRIPTION
- 从干净源码目录、本地归档包（.tar.gz/.zip）或固定 GitHub 仓库官方 Release 安装与升级。
- 严格隔离应用目录（默认 %LOCALAPPDATA%\Rovin\app）与数据目录（默认 %USERPROFILE%\.yourradar）。
- 升级前自动执行 SQLite 一致性备份，失败自动回滚；不自动执行未验证的外部下载脚本。
#>
[CmdletBinding()]
param(
    [ValidateSet("install", "upgrade", "check", "package", "backup", "restore", "rollback")]
    [string]$Action = "install",
    [ValidateSet("desktop", "server")]
    [string]$Mode = "desktop",
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA "Rovin\app"),
    [string]$DataDir = $(if ($env:YOURRADAR_HOME) { $env:YOURRADAR_HOME } else { Join-Path $env:USERPROFILE ".yourradar" }),
    [string]$BackupDir = (Join-Path $env:LOCALAPPDATA "Rovin\backups"),
    [string]$CacheDir = (Join-Path $env:LOCALAPPDATA "Rovin\cache"),
    [string]$Source = "",
    [string]$Archive = "",
    [string]$Version = "",
    [string]$Repo = "artist123487654/Rovin",
    [string]$Sha256 = "",
    [string]$Output = "",
    [string]$BackupFile = "",
    [string]$Python = "",
    [int]$Port = 8787,
    [switch]$SkipBuild,
    [switch]$NoBackup,
    [switch]$KeepPrevious,
    [switch]$NoKeepPrevious,
    [switch]$AllowPrerelease,
    [switch]$Force,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $ScriptDir
$DeployPy = Join-Path $ScriptDir "rovin_deploy.py"

function Test-ValidPython {
    param([string]$ExePath)
    if (-not $ExePath) { return $false }
    try {
        & $ExePath -c "import sys, sqlite3; assert sys.version_info >= (3, 11); sqlite3.connect(':memory:').execute('CREATE VIRTUAL TABLE _t USING fts5(x)')" 2>$null | Out-Null
        return ($LASTEXITCODE -eq 0)
    } catch {
        return $false
    }
}

function Resolve-RovinPython {
    param([string]$Preferred)
    $candidates = @()
    if ($Preferred) { $candidates += $Preferred }
    if ($env:YOURRADAR_PYTHON) { $candidates += $env:YOURRADAR_PYTHON }

    $pyCmd = Get-Command python -ErrorAction SilentlyContinue
    if ($pyCmd -and $pyCmd.Source -notlike "*\WindowsApps\*") {
        $candidates += $pyCmd.Source
    }
    foreach ($ver in @("Python313", "Python312", "Python311")) {
        $candidates += (Join-Path $env:LOCALAPPDATA "Programs\Python\$ver\python.exe")
        $candidates += "C:\$ver\python.exe"
    }
    $candidates += (Join-Path $env:USERPROFILE ".cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe")

    foreach ($cand in $candidates) {
        if ($cand -and (Test-Path $cand) -and (Test-ValidPython $cand)) {
            return (Resolve-Path $cand).Path
        }
    }
    throw "未找到带 SQLite FTS5 的 Python 3.11+。请先从 python.org 安装官方安装包，或通过 -Python / YOURRADAR_PYTHON 指定路径。"
}

function Test-HostPortInUse {
    param([string]$PythonExe, [int]$CheckPort)
    & $PythonExe -c "import socket, sys; s=socket.socket(); s.settimeout(0.3); rc=s.connect_ex(('127.0.0.1', int(sys.argv[1]))); s.close(); sys.exit(0 if rc==0 else 1)" $CheckPort 2>$null
    return ($LASTEXITCODE -eq 0)
}

$PyExe = Resolve-RovinPython -Preferred $Python
$env:PYTHONUTF8 = "1"
$env:PYTHONDONTWRITEBYTECODE = "1"

if ($Action -in @("install", "upgrade", "restore", "rollback") -and -not $DryRun -and $Port -gt 0) {
    if (Test-HostPortInUse -PythonExe $PyExe -CheckPort $Port) {
        throw "检测到本机 127.0.0.1:$Port 仍有运行中的 Rovin 主机。请先关闭 Rovin 窗口和终端主机后再执行 $Action（隔离多实例可传 -Port 0 或自定义端口）。"
    }
}

$pyArgs = @("-X", "utf8", $DeployPy, $Action)

switch ($Action) {
    "check" {
        $pyArgs += @("--mode", $Mode, "--python", $PyExe)
        if ($SkipBuild) { $pyArgs += "--skip-build" }
    }
    "package" {
        $src = if ($Source) { $Source } else { $RepoRoot }
        if (-not $Output) { throw "package 操作需要指定 -Output <输出.tar.gz 或 .zip 路径>。" }
        $pyArgs += @("--source", $src, "--output", $Output)
        if ($Version) { $pyArgs += @("--version", $Version) }
    }
    "backup" {
        $out = if ($Output) { $Output } else { Join-Path $BackupDir ("rovin-manual-" + (Get-Date).ToUniversalTime().ToString("yyyyMMddTHHmmssZ") + ".tar.gz") }
        $pyArgs += @("--data-dir", $DataDir, "--output", $out)
    }
    "restore" {
        if (-not $BackupFile) { throw "restore 操作需要指定 -BackupFile <备份.tar.gz 路径>。" }
        $pyArgs += @("--backup", $BackupFile, "--data-dir", $DataDir)
        if ($Sha256) { $pyArgs += @("--sha256", $Sha256) }
        if ($Force) { $pyArgs += "--force" }
    }
    "rollback" {
        $pyArgs += @("--install-dir", $InstallDir, "--data-dir", $DataDir, "--python", $PyExe)
    }
    default {
        # install / upgrade
        if (-not $Source -and -not $Archive -and -not $Version) {
            if (Test-Path (Join-Path $RepoRoot "yourradar.py")) {
                $Source = $RepoRoot
            } else {
                throw "请指定 -Source、-Archive 或 -Version。"
            }
        }
        $pyArgs += @(
            "--mode", $Mode,
            "--install-dir", $InstallDir,
            "--data-dir", $DataDir,
            "--backup-dir", $BackupDir,
            "--cache-dir", $CacheDir,
            "--python", $PyExe
        )
        if ($Source) { $pyArgs += @("--source", $Source) }
        elseif ($Archive) { $pyArgs += @("--archive", $Archive) }
        else { $pyArgs += @("--version", $Version, "--repo", $Repo) }
        if ($Sha256) { $pyArgs += @("--sha256", $Sha256) }
        if ($SkipBuild) { $pyArgs += "--skip-build" }
        if ($NoBackup) { $pyArgs += "--no-backup" }
        if ($NoKeepPrevious) { $pyArgs += "--no-keep-previous" }
        elseif ($KeepPrevious) { $pyArgs += "--keep-previous" }
        if ($AllowPrerelease) { $pyArgs += "--allow-prerelease" }
        if ($DryRun) { $pyArgs += "--dry-run" }
    }
}

& $PyExe @pyArgs
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}

if (($Action -eq "install" -or $Action -eq "upgrade") -and -not $DryRun) {
    Write-Host ""
    Write-Host "[Rovin] 完成（$Action）。"
    Write-Host "  应用目录：$InstallDir"
    Write-Host "  数据目录：$DataDir（已保留）"
    if ($Mode -eq "desktop") {
        Write-Host "  启动方式：双击或运行 $(Join-Path $InstallDir 'start.cmd')"
    } else {
        Write-Host "  启动方式：`"$PyExe`" -X utf8 `"$(Join-Path $InstallDir 'yourradar.py')`" start"
    }
}
