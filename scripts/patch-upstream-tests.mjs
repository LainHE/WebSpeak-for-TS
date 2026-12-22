#!/usr/bin/env node
/**
 * 上游同步后的测试兼容补丁（LainHE/WebSpeak-for-TS fork 客制化）
 *
 * 背景：
 *   本 fork 通过 .gitattributes（merge=ours）保留少量客制化，例如
 *   web/src/components/web-client/WebClientHeader.vue 移除了 QQ 群按钮、
 *   Bilibili 入口与管理台按钮。
 *   上游的浏览器测试 fixture 会断言这些原生入口必须存在（例如
 *   web/test/fixtures/skin-stage.html 要求首页头部有 .bilibili-button），
 *   于是每次同步上游后 verify 必然失败：
 *     home-wide 1440px: Error: Bilibili icon or accessible link missing
 *   fixture 属于上游文件，不能整体冻结（merge=ours 会让后续上游断言
 *   更新全部丢失），因此在合并之后用本脚本做幂等的定点改写，
 *   把「必须存在」放宽为「存在则校验」。
 *
 * 用法：
 *   node scripts/patch-upstream-tests.mjs          # 应用补丁（可重复执行）
 *   node scripts/patch-upstream-tests.mjs --check  # 只检查，未打补丁时退出码 1
 *
 * 约定：
 *   - 幂等：已经处于 fork 兼容状态时不做任何修改
 *   - 保守：找不到上游原文时只告警，不失败（上游可能已改写/删除断言，
 *     真正的回归交给 CI 暴露，避免把同步流程卡死在补丁脚本上）
 */

import { readFileSync, writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const CHECK_ONLY = process.argv.includes("--check");

/**
 * 每条补丁：
 *   label    说明，用于日志
 *   file     相对仓库根的路径
 *   upstream 上游原文片段（必须与上游逐字一致，不含行首缩进）
 *   fork     改写后的片段
 *   marker   fork 版本的特征串，用于幂等判断
 */
const PATCHES = [
  {
    label: "首页头部 Bilibili 入口（上游要求必须存在，fork 客制化已移除）",
    file: "web/test/fixtures/skin-stage.html",
    upstream:
      'expect(visible(bili)&&visible(bili.querySelector(".bilibili-glyph svg rect"))&&bili.getAttribute("aria-label"),"Bilibili icon or accessible link missing");',
    fork:
      '/* LainHE fork 客制化：首页头部已移除 Bilibili 入口，仅在入口存在时校验图标与可访问性 */ expect(!bili||(visible(bili)&&visible(bili.querySelector(".bilibili-glyph svg rect"))&&bili.getAttribute("aria-label")),"Bilibili icon or accessible link missing");',
    marker: "!bili||(visible(bili)",
  },
];

let patched = 0;
let skipped = 0;
let missing = 0;

for (const patch of PATCHES) {
  const target = resolve(ROOT, patch.file);
  let content;
  try {
    content = readFileSync(target, "utf8");
  } catch (error) {
    console.error(`[error] 无法读取 ${patch.file}: ${error.message}`);
    missing += 1;
    continue;
  }

  if (content.includes(patch.marker)) {
    console.log(`[skip] ${patch.file} — 已处于 fork 兼容状态：${patch.label}`);
    skipped += 1;
    continue;
  }

  if (!content.includes(patch.upstream)) {
    console.warn(
      `[warn] ${patch.file} — 未找到上游原文，可能已被上游改写或删除，请人工确认：${patch.label}`,
    );
    missing += 1;
    continue;
  }

  if (CHECK_ONLY) {
    console.log(`[todo] ${patch.file} — 需要打补丁：${patch.label}`);
    patched += 1;
    continue;
  }

  writeFileSync(target, content.split(patch.upstream).join(patch.fork), "utf8");
  console.log(`[patched] ${patch.file} — ${patch.label}`);
  patched += 1;
}

console.log(
  `补丁结果：patched=${patched} skipped=${skipped} unresolved=${missing}`,
);

if (CHECK_ONLY && patched > 0) {
  process.exitCode = 1;
}
