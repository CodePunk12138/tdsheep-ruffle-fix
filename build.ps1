# 构建打过 AMF0 strict-array 补丁的 Ruffle
#
# 用法：在仓库根目录执行  .\build.ps1
# 前提：Rust（rustup）、Node.js 18+、Git 已安装

$ErrorActionPreference = "Stop"

$RepoUrl = "https://github.com/ruffle-rs/ruffle.git"
$Work = Join-Path $PSScriptRoot "ruffle-src"
$Patch = Join-Path $PSScriptRoot "patch\0001-amf0-strict-array.patch"

Write-Host "== 1/6 检查工具链 ==" -ForegroundColor Cyan
foreach ($c in "git", "node", "npm", "cargo", "rustc") {
    $cmd = Get-Command $c -ErrorAction SilentlyContinue
    if (-not $cmd) { throw "缺少 $c，请先安装" }
    Write-Host ("  {0,-6} {1}" -f $c, $cmd.Source)
}

Write-Host "== 2/6 拉取源码 ==" -ForegroundColor Cyan
if (-not (Test-Path $Work)) {
    git clone --depth 1 $RepoUrl $Work
} else {
    Write-Host "  已存在，跳过"
}

Push-Location $Work
try {
    Write-Host "== 3/6 应用补丁 ==" -ForegroundColor Cyan
    git checkout -- core/src/avm2/amf.rs 2>$null
    git apply --check $Patch
    git apply $Patch
    Write-Host "  已应用"

    Write-Host "== 4/6 安装 wasm 目标与 wasm-bindgen ==" -ForegroundColor Cyan
    rustup target add wasm32-unknown-unknown

    $ver = (Select-String -Path "Cargo.lock" -Pattern '^name = "wasm-bindgen"$' -Context 0,1 |
            Select-Object -First 1).Context.PostContext[0] -replace '^version = "|"$', ''
    Write-Host "  Cargo.lock 需要 wasm-bindgen $ver"
    cargo install wasm-bindgen-cli --version $ver

    Write-Host "== 5/6 安装前端依赖 ==" -ForegroundColor Cyan
    Push-Location web
    try {
        npm install
        Write-Host "== 6/6 构建 ==" -ForegroundColor Cyan
        npm run build
    } finally { Pop-Location }

    Write-Host ""
    Write-Host "完成，产物：" -ForegroundColor Green
    Write-Host "  $Work\web\packages\extension\dist\ruffle_extension.zip"
    Write-Host "  $Work\web\packages\selfhosted\dist"
} finally {
    Pop-Location
}
