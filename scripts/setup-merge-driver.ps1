#Requires -Version 5.1
<#
.SYNOPSIS
    为本仓库启用 .gitattributes 中声明的 merge=ours 自定义合并驱动。

.DESCRIPTION
    .gitattributes 里的 `merge=ours` 不是 git 内置驱动，必须在每个克隆中
    执行 `git config merge.ours.driver true` 才会生效；否则相关文件在合并
    上游时依然会产生冲突。

    本仓库用它保护以下 LainHE 命名空间客制化：
      - .github/workflows/docker-publish.yml
          IMAGE_NAME = ghcr.io/lainhe/webspeak
      - web/src/components/web-client/WebClientHeader.vue
          GitHub/changelog 链接指向 LainHE 仓库，移除 QQ / Bilibili / 管理台按钮

.PARAMETER Check
    只做检查，不写入配置。适合在 CI 或合并前快速自检。

.PARAMETER Sync
    配置完成后继续执行一次上游同步（fetch upstream + merge upstream/master）。
    只读取上游，不会向上游推送任何内容。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts/setup-merge-driver.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts/setup-merge-driver.ps1 -Check

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts/setup-merge-driver.ps1 -Sync
#>
[CmdletBinding()]
param(
    [switch]$Check,
    [switch]$Sync
)

$ErrorActionPreference = 'Stop'

$UPSTREAM_REMOTE = 'upstream'
$UPSTREAM_URL    = 'https://github.com/EchoSixHIYA/WebSpeak-client-for-TeamSpeak.git'
$UPSTREAM_BRANCH = 'master'

$requiredRules = @(
    '.github/workflows/docker-publish.yml merge=ours',
    '.github/workflows/sync-upstream.yml merge=ours',
    'web/src/components/web-client/WebClientHeader.vue merge=ours',
    '.gitattributes merge=union'
)

function Write-Step($text) { Write-Host "`n==> $text" -ForegroundColor Cyan }
function Write-Ok($text)   { Write-Host "  [OK]   $text" -ForegroundColor Green }
function Write-Warn2($text){ Write-Host "  [WARN] $text" -ForegroundColor Yellow }
function Write-Err($text)  { Write-Host "  [FAIL] $text" -ForegroundColor Red }

# ---------- 0. 定位仓库根 ----------
$root = (git rev-parse --show-toplevel 2>$null)
if (-not $root) {
    Write-Err '当前目录不是 git 仓库，无法继续。'
    exit 1
}
Set-Location $root
Write-Step "仓库根目录: $root"

# ---------- 1. 校验 .gitattributes ----------
Write-Step '校验 .gitattributes 客制化保护规则'
$attrsPath = Join-Path $root '.gitattributes'
if (-not (Test-Path $attrsPath)) {
    Write-Err '.gitattributes 不存在，客制化文件将失去保护。'
    exit 2
}

$missing = @()
foreach ($rule in $requiredRules) {
    $pattern = '(?m)^\s*' + [regex]::Escape($rule) + '\s*$'
    $hit = Select-String -Path $attrsPath -Pattern $pattern -Quiet
    if ($hit) { Write-Ok $rule } else { Write-Err "缺少规则: $rule"; $missing += $rule }
}

# ---------- 2. 检查驱动配置 ----------
Write-Step '检查 merge.ours.driver 配置'
$driver = (git config --local --get merge.ours.driver 2>$null)
if ($driver) {
    Write-Ok "已配置 merge.ours.driver = $driver"
} else {
    Write-Warn2 '尚未配置 merge.ours.driver（merge=ours 当前不生效）'
}

# ---------- 3. 写入配置 ----------
if (-not $Check) {
    Write-Step '写入本地配置'
    git config --local merge.ours.driver true
    $after = (git config --local --get merge.ours.driver 2>$null)
    if ($after) { Write-Ok "merge.ours.driver = $after" } else { Write-Err '写入失败'; exit 3 }
} else {
    Write-Step '检查模式（-Check），不写入任何配置'
}

# ---------- 4. 汇总 ----------
Write-Step '结果'
if ($missing.Count -gt 0) {
    Write-Err "有 $($missing.Count) 条保护规则缺失，客制化可能被上游覆盖，请先修复 .gitattributes。"
    exit 2
}
if ($driver -or (-not $Check)) {
    Write-Ok '客制化保护就绪：合并上游时受保护的客制化文件保留本地版本。'
}

# ---------- 5. 可选：同步上游 ----------
if ($Sync) {
    Write-Step '同步上游（只读 fetch，不推送上游）'
    $remotes = git remote
    if ($remotes -notcontains $UPSTREAM_REMOTE) {
        git remote add $UPSTREAM_REMOTE $UPSTREAM_URL
        Write-Ok "已添加远端 $UPSTREAM_REMOTE"
    }
    git fetch $UPSTREAM_REMOTE $UPSTREAM_BRANCH
    $counts = git rev-list --left-right --count "HEAD...$UPSTREAM_REMOTE/$UPSTREAM_BRANCH"
    Write-Host "  本地独有 / 上游独有 提交数: $counts"
    git merge "$UPSTREAM_REMOTE/$UPSTREAM_BRANCH" --no-edit -m "Merge upstream/$UPSTREAM_BRANCH into master"
    Write-Ok '同步完成，请检查后自行推送 origin。'
}

exit 0
