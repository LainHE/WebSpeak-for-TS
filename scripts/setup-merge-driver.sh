#!/usr/bin/env bash
# setup-merge-driver.sh —— 启用 .gitattributes 中的 merge=ours 客制化保护驱动
#
# merge=ours 不是 git 内置驱动，必须在每个克隆中执行
#   git config merge.ours.driver true
# 才会生效，否则客制化文件在合并上游时依然会冲突。
#
# 用法:
#   bash scripts/setup-merge-driver.sh            # 写入配置并校验
#   bash scripts/setup-merge-driver.sh --check    # 只校验，不写入
#   bash scripts/setup-merge-driver.sh --sync     # 配置后同步上游（只读 fetch，不推送上游）

set -euo pipefail

UPSTREAM_REMOTE="upstream"
UPSTREAM_URL="https://github.com/EchoSixHIYA/WebSpeak-client-for-TeamSpeak.git"
UPSTREAM_BRANCH="master"

CHECK_ONLY=0
SYNC=0
for arg in "$@"; do
  case "$arg" in
    --check) CHECK_ONLY=1 ;;
    --sync)  SYNC=1 ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    *) echo "未知参数: $arg" >&2; exit 64 ;;
  esac
done

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || true)"
if [ -z "$ROOT" ]; then
  echo "[FAIL] 当前目录不是 git 仓库" >&2
  exit 1
fi
cd "$ROOT"
echo "==> 仓库根目录: $ROOT"

echo "==> 校验 .gitattributes 保护规则"
ATTRS="$ROOT/.gitattributes"
if [ ! -f "$ATTRS" ]; then
  echo "[FAIL] .gitattributes 不存在，客制化文件将失去保护" >&2
  exit 2
fi

MISSING=0
while IFS= read -r rule; do
  [ -z "$rule" ] && continue
  if grep -Eq "^[[:space:]]*$(printf '%s' "$rule" | sed 's/[.[\*^$/]/\\&/g')[[:space:]]*$" "$ATTRS"; then
    echo "  [OK]   $rule"
  else
    echo "  [FAIL] 缺少规则: $rule"
    MISSING=$((MISSING + 1))
  fi
done <<'RULES'
.github/workflows/docker-publish.yml merge=ours
.github/workflows/sync-upstream.yml merge=ours
web/src/components/web-client/WebClientHeader.vue merge=ours
.gitattributes merge=union
RULES

echo "==> 检查 merge.ours.driver"
if DRIVER="$(git config --local --get merge.ours.driver 2>/dev/null)"; then
  echo "  [OK]   已配置 merge.ours.driver = $DRIVER"
else
  echo "  [WARN] 尚未配置 merge.ours.driver（merge=ours 当前不生效）"
fi

if [ "$CHECK_ONLY" -eq 0 ]; then
  echo "==> 写入本地配置"
  git config --local merge.ours.driver true
  echo "  [OK]   merge.ours.driver = $(git config --local --get merge.ours.driver)"
else
  echo "==> 检查模式，不写入配置"
fi

if [ "$MISSING" -gt 0 ]; then
  echo "[FAIL] 有 $MISSING 条保护规则缺失，客制化可能被上游覆盖" >&2
  exit 2
fi
echo "==> 客制化保护就绪"

if [ "$SYNC" -eq 1 ]; then
  echo "==> 同步上游（只读 fetch，不推送上游）"
  if ! git remote | grep -qx "$UPSTREAM_REMOTE"; then
    git remote add "$UPSTREAM_REMOTE" "$UPSTREAM_URL"
    echo "  [OK]   已添加远端 $UPSTREAM_REMOTE"
  fi
  git fetch "$UPSTREAM_REMOTE" "$UPSTREAM_BRANCH"
  echo "  本地独有 / 上游独有: $(git rev-list --left-right --count "HEAD...$UPSTREAM_REMOTE/$UPSTREAM_BRANCH")"
  git merge "$UPSTREAM_REMOTE/$UPSTREAM_BRANCH" --no-edit -m "Merge upstream/$UPSTREAM_BRANCH into master"
  echo "  [OK]   同步完成，请检查后自行推送 origin"
fi
