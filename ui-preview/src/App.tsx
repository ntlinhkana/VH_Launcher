import { useState } from 'react'
import { WorkbenchPreview } from './components/WorkbenchPreview'
import LauncherHero from './scenes/LauncherHero'
import './components/workbench.css'

export default function App() {
  const params = new URLSearchParams(window.location.search)
  const capture = params.get('capture')

  if (capture === 'launcher-hero') {
    return (
      <div style={{ padding: 24, display: 'flex', justifyContent: 'center', background: '#14171d', minHeight: '100vh' }}>
        <LauncherHero />
      </div>
    )
  }

  const [tab, setTab] = useState<'workbench' | 'hero'>('workbench')

  return (
    <div className="wb-shell">
      <div className="wb-inspector">
        <div className="wb-inspector-group">
          <span className="wb-inspector-label">Checkpoint #1 Preview</span>
          <button
            type="button"
            className="wb-pill-btn"
            data-active={tab === 'workbench'}
            onClick={() => setTab('workbench')}
          >
            Interactive Workbench (Full 1280×820 Spec)
          </button>
          <button
            type="button"
            className="wb-pill-btn"
            data-active={tab === 'hero'}
            onClick={() => setTab('hero')}
          >
            Stageshow Rehearsed Hero Demo
          </button>
        </div>
        <span style={{ fontSize: 12, color: 'rgba(255,255,255,0.56)' }}>
          Design tokens synced with design.md · tokens.css · fluent_dark.lua
        </span>
      </div>

      {tab === 'workbench' ? (
        <WorkbenchPreview />
      ) : (
        <div className="wb-stage-wrap">
          <LauncherHero />
        </div>
      )}
    </div>
  )
}
