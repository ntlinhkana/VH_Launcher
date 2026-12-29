# Rehearsal Notes — `LauncherHero` & `WorkbenchPreview` (Checkpoint #1)

## Gold Starting Point & Adaptation
- **Gold example copied:** `examples/dark-hero` (layered dark surface steps, one lit semantic status color, in-place badge width/icon morph, top+left inset with deliberate right/bottom bleed).
- **What changed for GekkaHima Launcher:**
  - Restyled all surfaces, borders, typography, and accents to match `design.md`, `tokens.css`, `src/styles.css`, and `native/themes/fluent_dark.lua` (`#202020`, `#2b2b2b`, `#0067c0`, `#60cdff`, `#57ab5a`, `Segoe UI Variable` + `Yu Gothic UI`, `Cascadia Code`).
  - Replaced deployment story with GekkaHima Vietnamese/Japanese VN patching flow (`Dreamin' Her — 僕は、彼女の夢を見る。` + `白昼夢の青写真 — Cyanotype Daydream`, progress `18% -> 100%`, badge `Đang cài` -> `Đã cài`, `Chạy game` unlock).
  - Added full interactive 1280×820 `WorkbenchPreview` covering Home Grid, Game Detail (`idle`, `installing`, `installed`, `error/rollback`, `offline`), Settings (`portable-update`, `installed-latest`), and `Win11 Mica Alt` vs `Win10 Solid` backdrop fallback.

## Captured & Verified
- **Environment:** Headless Microsoft Edge (`msedge.exe`) via `playwright-core`, served by Vite on `http://127.0.0.1:5179`.
- **Wide hero loop (`?capture=launcher-hero`, 760×440, 9 frames @ 800ms, `--gate`):** `rehearsal passed` (0 never-intentional lines).
- **Compact hero loop (`?capture=launcher-hero`, width 390 -> 358×340, 9 frames @ 800ms, `--gate`):** `rehearsal passed` (0 findings).
- **Reduced-motion poster (`--still --reduced`):** `no-issues-detected` (shows settled installed state `100%`, `Đã cài`, `Chạy game`).
- **Workbench layout (`/` `.wb-window` at 1320px via `layout.mjs`):** `no-issues-detected`.
- **Typecheck & CSS clash:** `tsc --noEmit` passed; `class-clash.mjs src/scenes` passed (0 overlapping namespaces).

## Not Checked Yet (Deferred to M4/M5/M6)
- Real interactive cursor walkthrough (`Act` pointer moves/clicks) — scheduled for Milestone 5 (`stageshow` Checkpoint #2).
- Real Direct2D/DirectWrite HiDPI (100%–200%) grayscale antialiasing and real Windows 11 DWM Mica Alt compositing — scheduled for Milestone 4 live `.exe` inspection.
- Headless capture reported minor rAF sampling gaps (>27ms) under Windows headless Edge; manual frame inspection of all 9 frames in `hero-wide.png` and `hero-390.png` confirmed smooth drop reveal, badge crossfade, and clean loop reset.
