# TradingAgents-CN 前后端一键启动脚本（Windows）
# 按 README.md「启动步骤」实现：
#   1. 准备 Python 虚拟环境 env 并安装 requirements.txt
#   2. 检查 .env（不存在则从 .env.example 复制）
#   3. 检查 MongoDB / Redis 是否在监听
#   4. 新窗口启动后端：uvicorn app.main:app（默认 8000 端口）
#   5. 新窗口启动前端：npm install（首次）+ npm run dev（默认 http://localhost:3000）
#
# 用法（在项目根目录或任意位置）：
#   powershell -ExecutionPolicy Bypass -File scripts\start_all.ps1
#   参数：
#     -BackendPort 8000      后端端口
#     -SkipInstall           跳过 pip install / npm install
#     -BackendOnly           只启动后端
#     -FrontendOnly          只启动前端

param(
    [int]$BackendPort = 8000,
    [switch]$SkipInstall,
    [switch]$BackendOnly,
    [switch]$FrontendOnly
)

$ErrorActionPreference = "Stop"

$Root = Split-Path -Parent $PSScriptRoot
$Frontend = Join-Path $Root "frontend"
$EnvDir = Join-Path $Root "env"
$PythonExe = Join-Path $EnvDir "Scripts\python.exe"

function Write-Step($msg) { Write-Host "`n==> $msg" -ForegroundColor Cyan }
function Write-Ok($msg)   { Write-Host "    [OK] $msg" -ForegroundColor Green }
function Write-Warn($msg) { Write-Host "    [!]  $msg" -ForegroundColor Yellow }
function Write-Err($msg)  { Write-Host "    [X]  $msg" -ForegroundColor Red }

function Test-Port([string]$HostName, [int]$Port) {
    try {
        $client = New-Object System.Net.Sockets.TcpClient
        $task = $client.ConnectAsync($HostName, $Port)
        $ok = $task.Wait(1500) -and $client.Connected
        $client.Close()
        return $ok
    } catch {
        return $false
    }
}

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  TradingAgents-CN 前后端启动" -ForegroundColor Cyan
Write-Host "  项目目录: $Root" -ForegroundColor Gray
Write-Host "========================================" -ForegroundColor Cyan

$startBackend = -not $FrontendOnly
$startFrontend = -not $BackendOnly

# ---------- 后端环境 ----------
if ($startBackend) {
    Write-Step "检查 Python 虚拟环境 (env)"
    if (-not (Test-Path $PythonExe)) {
        $sysPython = Get-Command python -ErrorAction SilentlyContinue
        if (-not $sysPython) {
            Write-Err "未找到 python，请先安装 Python 3.11 并加入 PATH"
            exit 1
        }
        Write-Warn "env 不存在，正在创建虚拟环境..."
        & python -m venv $EnvDir
        if ($LASTEXITCODE -ne 0) { Write-Err "创建虚拟环境失败"; exit 1 }
        $SkipInstallBackend = $false
    } else {
        Write-Ok "找到 $PythonExe"
        $SkipInstallBackend = $SkipInstall
    }

    $pyVer = & $PythonExe --version 2>&1
    Write-Ok "Python 版本: $pyVer"
    if ($pyVer -notmatch "3\.11") { Write-Warn "README 要求 Python 3.11，当前版本可能不兼容" }

    if (-not $SkipInstallBackend) {
        Write-Step "安装后端依赖 (pip install -r requirements.txt)"
        & $PythonExe -m pip install -r (Join-Path $Root "requirements.txt")
        if ($LASTEXITCODE -ne 0) { Write-Err "依赖安装失败"; exit 1 }
        Write-Ok "后端依赖已安装"
    }

    Write-Step "检查 .env 配置"
    $envFile = Join-Path $Root ".env"
    if (-not (Test-Path $envFile)) {
        Copy-Item (Join-Path $Root ".env.example") $envFile
        Write-Warn "已从 .env.example 复制生成 .env"
        Write-Warn "请先填写 MongoDB / Redis / JWT_SECRET 等必填项，然后重新运行本脚本"
        exit 1
    }
    Write-Ok ".env 已存在"

    Write-Step "检查 MongoDB / Redis（本地默认端口）"
    if (Test-Port "127.0.0.1" 27017) { Write-Ok "MongoDB 27017 可连接" }
    else { Write-Warn "MongoDB 27017 无法连接，请确认已启动（若 .env 配置了其他地址可忽略）" }
    if (Test-Port "127.0.0.1" 6379) { Write-Ok "Redis 6379 可连接" }
    else { Write-Warn "Redis 6379 无法连接，请确认已启动（若 .env 配置了其他地址可忽略）" }

    if (Test-Port "127.0.0.1" $BackendPort) {
        Write-Warn "端口 $BackendPort 已被占用，后端可能已在运行或启动失败"
    }
}

# ---------- 前端环境 ----------
if ($startFrontend) {
    Write-Step "检查 Node.js"
    $node = Get-Command node -ErrorAction SilentlyContinue
    if (-not $node) {
        Write-Err "未找到 node，请先安装 Node.js 18+"
        exit 1
    }
    Write-Ok "Node 版本: $(& node --version)"

    $nodeModules = Join-Path $Frontend "node_modules"
    if (-not (Test-Path $nodeModules) -or -not $SkipInstall) {
        if (Test-Path $nodeModules) {
            Write-Step "更新前端依赖 (npm install)"
        } else {
            Write-Step "首次安装前端依赖 (npm install)"
        }
        Push-Location $Frontend
        try {
            & npm install
            if ($LASTEXITCODE -ne 0) { Write-Err "npm install 失败"; exit 1 }
        } finally {
            Pop-Location
        }
        Write-Ok "前端依赖已安装"
    }
}

# ---------- 启动 ----------
if ($startBackend) {
    Write-Step "启动后端 (新窗口)"
    $backendCmd = @"
`$Host.UI.RawUI.WindowTitle = 'TradingAgents-CN Backend :$BackendPort'
`$env:PYTHONIOENCODING = 'utf-8'
`$env:PYTHONUTF8 = '1'
`$env:PYTHONUNBUFFERED = '1'
Set-Location -LiteralPath '$Root'
& '$PythonExe' -m uvicorn app.main:app --port $BackendPort
"@
    Start-Process powershell -ArgumentList "-NoExit", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", $backendCmd | Out-Null
    Write-Ok "后端: http://localhost:$BackendPort"
}

if ($startFrontend) {
    Write-Step "启动前端 (新窗口)"
    $frontendCmd = @"
`$Host.UI.RawUI.WindowTitle = 'TradingAgents-CN Frontend'
Set-Location -LiteralPath '$Frontend'
npm run dev
"@
    Start-Process powershell -ArgumentList "-NoExit", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", $frontendCmd | Out-Null
    Write-Ok "前端: http://localhost:3000"
}

Write-Host "`n启动完成。关闭对应窗口即可停止服务。" -ForegroundColor Green
Write-Host "首次登录账号 admin，密码为 .env 中的 ADMIN_DEFAULT_PASSWORD" -ForegroundColor Gray
