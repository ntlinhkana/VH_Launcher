return {
  name = "Expressive Fluent 2 · Center Stage",
  schema_version = 2,

  colors = {
    paper = 0xFF17181D,
    paper_mica = 0xD417181D,
    paper_solid = 0xFF1B1C20,
    paper_2 = 0xFF23252D,
    paper_3 = 0xFF2D303A,
    titlebar_bg = 0x99101116,
    glass_btn = 0xC7161820,
    glass_btn_hover = 0xE0262934,
    disabled_btn = 0x16FFFFFF,
    disabled_border = 0x26FFFFFF,
    disabled_text = 0x9EFFFFFF,

    ink = 0xFFFFFFFF,
    ink_2 = 0xCCFFFFFF,
    ink_3 = 0x8CFFFFFF,
    ink_4 = 0x6EFFFFFF,

    rule = 0x14FFFFFF,
    rule_light = 0x38FFFFFF,
    window_border = 0x20FFFFFF,
    window_border_win10 = 0xFF34363D,

    accent = 0xFF1A6EE8,
    accent_hover = 0xFF2B7FFF,
    accent_light = 0xFF70CCFF,

    status_bg = 0xC70A0C10,
    status_border = 0x29FFFFFF,
    status_release = 0xFF4ADE80,
    status_beta = 0xFFE879F9,
    status_soon = 0xFFFBBF24,
    danger = 0xFFC42B1C,
    danger_bg = 0x38C42B1C,
    danger_border = 0x6EFF7266,
  },

  fonts = {
    display = "Segoe UI Variable Display",
    body = "Segoe UI Variable Text",
    mono = "Cascadia Code",
  },

  layout = {
    window_width = 1280,
    window_height = 800,
    window_min_width = 1100,
    window_min_height = 700,
    titlebar_height = 40,
    caption_btn_width = 46,
    poster_width = 640,
    poster_height = 360,
    poster_radius = 14,
    detail_hero_height = 420,
  },

  motion = {
    track_stiffness = 185.0,
    track_damping = 25.0,
    detail_stiffness = 205.0,
    detail_damping = 28.0,
    pivot_stiffness = 260.0,
    pivot_damping = 30.0,
    hover_stiffness = 240.0,
    hover_damping = 26.0,
  },
}
