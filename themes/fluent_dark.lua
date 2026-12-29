-- GekkaHima Launcher — Canonical WinUI 3 Fluent Dark Theme
-- Grounded in design.md and tokens.css

return {
  name = "WinUI 3 Fluent Dark",
  schema_version = 1,

  colors = {
    paper = 0xFF202020,          -- #202020 Windows 11 Dark Mica base
    paper_2 = 0xFF2B2B2B,        -- #2b2b2b WinUI Card surface
    paper_3 = 0xFF323232,        -- #323232 WinUI Card hover / subcard
    paper_subtle = 0xFF242424,
    surface_translucent = 0xD1181818, -- rgba(24,24,24,0.82)
    titlebar_bg = 0xA61C1C1C,         -- rgba(28,28,28,0.65)
    nav_bg = 0x8C141414,              -- rgba(20,20,20,0.55)
    card_bg = 0x0AFFFFFF,             -- rgba(255,255,255,0.04)
    card_hover_bg = 0x13FFFFFF,       -- rgba(255,255,255,0.075)
    subcard_bg = 0x06FFFFFF,          -- rgba(255,255,255,0.025)

    ink = 0xFFFFFFFF,            -- #ffffff Primary text
    ink_2 = 0xC7FFFFFF,          -- rgba(255,255,255,0.78) Secondary text
    ink_3 = 0x8AFFFFFF,          -- rgba(255,255,255,0.54) Tertiary / disabled

    rule = 0x12FFFFFF,           -- subtle 1px hairline border
    rule_light = 0x24FFFFFF,     -- top card highlight elevation

    accent = 0xFF0067C0,         -- #0067c0 Windows 11 Primary Accent Blue
    accent_hover = 0xFF1875D1,   -- #1875d1 Accent Hover
    accent_active = 0xFF005FB8,  -- #005fb8 Accent Active
    accent_light = 0xFF60CDFF,   -- #60cdff Dark mode indicator / focus ring
    focus = 0xFF60CDFF,

    success_fg = 0xFF57AB5A,
    success_bg = 0x262EA043,
    beta_fg = 0xFFD2A8FF,
    beta_bg = 0x26A371F7,
    warning_fg = 0xFFE3B341,
    warning_bg = 0x26D29922,
    danger = 0xFFC42B1C,         -- #c42b1c Close hover / error
  },

  fonts = {
    display = "Segoe UI Variable Display",
    body = "Segoe UI Variable Text",
    fallback = "Segoe UI",
    cjk_fallback = "Yu Gothic UI",
    mono = "Cascadia Code",
  },

  spacing = {
    xxxs = 4,
    xxs = 8,
    xs = 12,
    sm = 16,
    md = 24,
    lg = 32,
    xl = 40,
  },

  radii = {
    control = 4,
    button = 6,
    card = 8,
    pill = 9999,
  },

  layout = {
    window_width = 1280,
    window_height = 820,
    window_min_width = 1100,
    window_min_height = 700,
    titlebar_height = 40,
    caption_btn_width = 46,
    nav_width = 240,
    infobar_height = 34,
  },

  motion = {
    dur_fast_ms = 120,
    dur_normal_ms = 200,
    ease_out_x1 = 0.16,
    ease_out_y1 = 1.0,
    ease_out_x2 = 0.30,
    ease_out_y2 = 1.0,
  },
}
