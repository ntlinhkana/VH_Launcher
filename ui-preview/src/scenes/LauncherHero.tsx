import { useLayoutEffect, useRef, useState } from 'react'
import { Badge, Bar, Collapse, Spinner, Stage, Window, type Act } from '../../kit'
import { FolderOpenIcon, GamepadIcon, LibraryIcon, PlayOutlineIcon, SettingsFluentIcon } from '../components/FluentIcons'
import './launcher-hero.css'

// GekkaHima Launcher — Stageshow Rehearsed Hero (Checkpoint #1)
// Structure adapted from gold `examples/dark-hero`, restyled with GekkaHima's
// WinUI 3 Fluent Dark tokens (design.md / tokens.css / fluent_dark.lua).

type S = { open: boolean; done: boolean; pct: number }

const initial: S = { open: false, done: false, pct: 0 }

async function script(a: Act<S>) {
  await a.wait(900)
  a.mark('install')
  a.put({ open: true, pct: 18 })
  for (const pct of [42, 68, 89]) {
    await a.wait(480)
    a.put({ pct })
  }
  await a.wait(320)
  a.mark('installed')
  a.put({ done: true, pct: 100 })
  await a.wait(2200)
  a.put({ open: false })
  await a.wait(700)
  await a.snap({ done: false, pct: 0 })
}

export default function LauncherHero() {
  return (
    <Stage<S>
      width={760}
      height={440}
      compact={{ below: 760, width: 358, height: 340 }}
      theme="dark"
      accent="#0067c0"
      initial={initial}
      poster={{ open: true, done: true, pct: 100 }}
      script={script}
      className="ghh"
    >
      {(s, _rect, layout) => (
        <Window
          url="gekkahima.launcher / dreaminher"
          className="ghh-win"
          sidebarWidth={168}
          sidebar={layout === 'compact' ? undefined : <NavRail />}
        >
          <div className="ghh-body">
            <header className="ghh-head">
              <div className="ghh-title">Dreamin&apos; Her — 僕は、彼女の夢を見る。</div>
              <span className="ghh-meta-tag">Bản 1.0.2 · Ren&apos;Py</span>
            </header>

            <div className="ghh-path-row">
              <span className="ghh-path-icon">
                <FolderOpenIcon size={14} />
              </span>
              <span className="ghh-path-text">D:\VN\DreaminHer\DreaminHer.exe</span>
            </div>

            <div className="ghh-list">
              <Collapse open={s.open} reveal="drop">
                <div className="ghh-row" data-lead>
                  <span className="ghh-lines">
                    <span className="ghh-msg">
                      Cài đặt bản Việt hóa 1.0.2
                      <span className="ghh-current" data-on={s.done || undefined}>
                        <PlayOutlineIcon size={12} />
                        Chạy game
                      </span>
                    </span>
                    <span className="ghh-sub" data-snap>
                      {s.done ? 'Đã sao lưu 14 tệp gốc · Sẵn sàng' : 'Đang sao lưu tệp gốc và giải nén...'}
                    </span>
                  </span>
                  <Badge
                    tone={s.done ? 'success' : 'neutral'}
                    className="ghh-badge"
                    icon={<Mark done={s.done} />}
                  >
                    <StatusWord done={s.done} />
                  </Badge>
                  <span className="ghh-pct" data-snap>{s.pct}%</span>
                </div>
              </Collapse>

              <div className="ghh-row">
                <span className="ghh-lines">
                  <span className="ghh-msg">白昼夢の青写真 — Cyanotype Daydream</span>
                  <span className="ghh-sub">Bản 1.1.0 · Đã xác minh SHA-256</span>
                </span>
                <Badge tone="neutral" className="ghh-badge ghh-badge--quiet" icon={<Mark done />}>
                  Ổn định
                </Badge>
                <span className="ghh-pct">1.1</span>
              </div>

              {[180, 150, 200].map((w, i) => (
                <div key={i} className="ghh-row ghh-row--filler">
                  <span className="ghh-lines ghh-lines--filler">
                    <Bar w={w} h={8} r={4} tone={2} />
                    <Bar w={110} h={7} r={3.5} tone={1} />
                  </span>
                  <Bar w={54} h={18} r={9} tone={1} />
                  <Bar w={28} h={7} r={3.5} tone={1} />
                </div>
              ))}
            </div>
          </div>
        </Window>
      )}
    </Stage>
  )
}

function Mark({ done }: { done: boolean }) {
  return (
    <span className="ghh-mark" data-done={done || undefined}>
      <Spinner size={8} />
      <i className="ghh-dot" />
    </span>
  )
}

function StatusWord({ done }: { done: boolean }) {
  const words = useRef<HTMLSpanElement[]>([])
  const [w, setW] = useState<number[]>([])
  useLayoutEffect(() => setW(words.current.map((e) => Math.ceil(e.getBoundingClientRect().width))), [])
  const on = done ? 1 : 0
  const shrink = w.length === 2 && w[on]! < w[1 - on]!
  return (
    <span className="ghh-label" data-shrink={shrink || undefined} style={w.length ? { width: w[on] } : undefined}>
      {['Đang cài', 'Đã cài'].map((t, i) => (
        <span
          key={t}
          ref={(e) => {
            if (e) words.current[i] = e
          }}
          className="ghh-word"
          data-on={i === on || undefined}
        >
          {t}
        </span>
      ))}
    </span>
  )
}

function NavRail() {
  return (
    <nav className="ghh-side">
      <span className="ghh-nav">
        <LibraryIcon size={14} />
        <Bar w={58} h={6} tone={2} />
      </span>
      <span className="ghh-nav" data-active>
        <GamepadIcon size={14} />
        <Bar w={78} h={6} tone={4} />
      </span>
      <span className="ghh-nav">
        <SettingsFluentIcon size={14} />
        <Bar w={52} h={6} tone={2} />
      </span>
    </nav>
  )
}
