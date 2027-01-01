#!/usr/bin/env node
// 把作者拍的石头卡照片做成游戏贴图。
//
//   node tools/card-textures.mjs                      默认读桌面上的「石头卡成品」
//   node tools/card-textures.mjs --src <目录>          换照片来源
//   node tools/card-textures.mjs --plan-only           只算映射、不裁图（改映射时用）
//   node tools/card-textures.mjs --sheet               顺便拼一张缩略图墙（目检用）
//
// 流程：
//   1. 读 data/_transcribe 的转录结果（k-*.json / token-*.json），得到「照片文件名 → 卡名」；
//   2. 用卡名去引擎卡库查卡号（缺的、对不上的都列出来，不硬塞）；
//   3. 交给 tools/card-textures.py（Pillow）裁掉透明边、缩到 400 宽、存成带透明的 WebP；
//   4. 写 godot/data/card-images.json（界面靠它找图）。
//
// 为什么这么绕：照片是作者本机上的原图（600MB 级、不进仓库），仓库里只留压好的贴图 + 这份映射。

import { homedir } from "node:os";
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync, statSync } from "node:fs";
import { fileURLToPath, pathToFileURL } from "node:url";
import { dirname, join, resolve } from "node:path";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const args = process.argv.slice(2);
const argOf = (k, d) => {
	const i = args.indexOf(k);
	return i >= 0 && i + 1 < args.length ? args[i + 1] : d;
};
const SRC = resolve(argOf("--src", join(homedir(), "Desktop", "石头卡成品")));
const PLAN_ONLY = args.includes("--plan-only");
const SHEET = args.includes("--sheet");
const OUT_DIR = join(ROOT, "godot/assets/cards");
const MAP_PATH = join(ROOT, "godot/data/card-images.json");
const PLAN_PATH = join(ROOT, ".tmp/card-textures-plan.json");
const PY = process.env.KP_PYTHON || "python";

// ── 1. 转录结果：照片文件名 → 卡名 ─────────────────────────────────────────
const TR_DIR = join(ROOT, "data/_transcribe");
const tsOf = (s) => (String(s).match(/(IMG_\d{8}_\d{6})/) || [])[1] || null;

const transcribed = [];   // {file, name, src, group}
for (const f of readdirSync(TR_DIR)) {
	const m = f.match(/^(k-.+|token-.+)\.json$/);
	if (!m) continue;
	const group = f.startsWith("token") ? "令牌" : "k";
	for (const e of JSON.parse(readFileSync(join(TR_DIR, f), "utf8"))) {
		transcribed.push({ file: String(e.file), name: String(e.name), src: f, group });
	}
}

// ── 2. 照片：按文件名里的时间戳配对（同一张卡可能拍了两次，_1 后缀） ────────
const photos = [];
for (const group of ["k", "令牌"]) {
	const dir = join(SRC, group);
	if (!existsSync(dir)) {
		console.error(`找不到目录 ${dir}`);
		process.exit(1);
	}
	for (const f of readdirSync(dir).sort()) {
		if (!/\.(png|jpg|jpeg|webp)$/i.test(f)) continue;
		const ts = tsOf(f);
		if (!ts) continue;
		photos.push({ group, file: f, path: join(dir, f), ts, bytes: statSync(join(dir, f)).size });
	}
}
const byTs = new Map();
for (const p of photos) {
	if (!byTs.has(p.ts)) byTs.set(p.ts, []);
	byTs.get(p.ts).push(p);
}
const usedCount = new Map();   // 同一时间戳有多个文件时，按出现顺序分配

// ── 3. 卡名 → 卡号 ────────────────────────────────────────────────────────
const imp = (rel) => import(pathToFileURL(join(ROOT, rel)).href);
const b2 = (await imp("engine/cards/user-cards.js")).USER_CARDS;
const b3 = (await imp("engine/cards/user-cards-b3.js")).USER_CARDS_B3;
const lib = [...b2, ...b3];
const byName = new Map();
for (const c of lib) if (!byName.has(c.name)) byName.set(c.name, c);

const plan = [];        // {id, name, photo, group}
const unmatchedName = [];  // 有转录但引擎里没有这张卡
const noPhoto = [];        // 有转录但配不到照片文件
for (const t of transcribed) {
	const ts = tsOf(t.file);
	const list = byTs.get(ts) || [];
	const idx = usedCount.get(ts) || 0;
	const p = list[idx];
	if (!p) {
		noPhoto.push(`${t.group}/${t.file}（${t.name}）`);
		continue;
	}
	usedCount.set(ts, idx + 1);
	const card = byName.get(t.name);
	if (!card) {
		unmatchedName.push(`${t.name}（${p.file}）`);
		continue;
	}
	plan.push({ id: card.id, name: card.name, photo: p.path, photoFile: `${p.group}/${p.file}`, group: p.group });
}

// 同一张卡拍了多张 → 留文件最大的那张（清晰度高），其余记下来
const byId = new Map();
for (const e of plan) {
	const old = byId.get(e.id);
	if (!old) {
		byId.set(e.id, e);
		continue;
	}
	const keep = statSync(e.photo).size > statSync(old.photo).size ? e : old;
	const drop = keep === e ? old : e;
	byId.set(e.id, { ...keep, alsoPhoto: [...(keep.alsoPhoto || []), drop.photoFile] });
}
const finalPlan = [...byId.values()].sort((a, b) => a.id.localeCompare(b.id, "en"));

const dupTs = [...byTs].filter(([, l]) => l.length > 1).map(([ts, l]) => `${ts}: ${l.map((p) => p.file).join(" / ")}`);
const usedTs = new Set(finalPlan.map((e) => `${e.id}|${e.photoFile}`));
const unusedPhotos = photos.filter((p) => !transcribed.some((t) => tsOf(t.file) === p.ts));

console.log(`[贴图] 转录条目 ${transcribed.length}，照片 ${photos.length}（k + 令牌）`);
console.log(`[贴图] 对得上卡号的 ${finalPlan.length} 张`);
if (unmatchedName.length) console.log(`[贴图] 引擎里没有这些卡，跳过 ${unmatchedName.length} 张：\n  ` + unmatchedName.join("\n  "));
if (noPhoto.length) console.log(`[贴图] 配不到照片，跳过 ${noPhoto.length} 张：\n  ` + noPhoto.join("\n  "));
const multi = finalPlan.filter((e) => e.alsoPhoto);
if (multi.length) console.log(`[贴图] 一张卡多张照片（取文件大的）：\n  ` + multi.map((e) => `${e.id} ${e.name} ← ${e.photoFile}（另有 ${e.alsoPhoto.join("、")}）`).join("\n  "));
if (dupTs.length) console.log(`[贴图] 同一时间戳的照片：\n  ` + dupTs.join("\n  "));
const notTranscribed = unusedPhotos.length ? unusedPhotos.map((p) => `${p.group}/${p.file}`) : [];
if (notTranscribed.length) console.log(`[贴图] 还没转录、这版不做的照片 ${notTranscribed.length} 张：\n  ` + notTranscribed.join("\n  "));
const newDir = join(SRC, "new");
const powerDir = join(SRC, "阵营超能力");
for (const [d, label] of [[newDir, "new"], [powerDir, "阵营超能力"]]) {
	if (existsSync(d)) {
		const n = readdirSync(d).filter((f) => /\.(png|jpg|jpeg|webp)$/i.test(f)).length;
		console.log(`[贴图] ${label}/ ${n} 张：还没转录成卡，这版不做`);
	}
}

mkdirSync(join(ROOT, ".tmp"), { recursive: true });
mkdirSync(OUT_DIR, { recursive: true });
writeFileSync(PLAN_PATH, JSON.stringify({
	source: SRC,
	width: 400,
	items: finalPlan.map((e) => ({ id: e.id, name: e.name, src: e.photo, photoFile: e.photoFile })),
	skipped: { unmatchedName, noPhoto, notTranscribed },
}, null, 1), "utf8");

if (PLAN_ONLY) {
	console.log(`[贴图] 只算映射，写在 ${PLAN_PATH}`);
	process.exit(0);
}

// ── 4. 裁图 ───────────────────────────────────────────────────────────────
const pyArgs = [join(ROOT, "tools/card-textures.py"), PLAN_PATH, OUT_DIR];
if (SHEET) pyArgs.push("--sheet", join(ROOT, ".tmp/card-textures-sheet.png"));
const out = execFileSync(PY, pyArgs, { encoding: "utf8" });
process.stdout.write(out);

// ── 5. 映射表 ─────────────────────────────────────────────────────────────
const cards = {};
for (const e of finalPlan) cards[e.id] = `assets/cards/${e.id}.webp`;
const map = {
	version: 1,
	note: "石头卡照片贴图：卡号 → res:// 相对路径。由 tools/card-textures.mjs 生成，别手改。",
	source: "作者拍摄的石头卡成品（k / 令牌）",
	width: 400,
	count: finalPlan.length,
	cards,
	transcribe: Object.fromEntries(finalPlan.map((e) => [e.id, e.photoFile])),
};
writeFileSync(MAP_PATH, JSON.stringify(map, null, 1) + "\n", "utf8");
console.log(`[贴图] 映射写到 ${MAP_PATH}（${map.count} 张）`);
