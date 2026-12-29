import { useState } from 'react'
import {
  HISTORY_STATUS_LABELS,
  MOCK_GAMES,
  MOCK_HISTORY,
  RELEASE_LABELS,
  type PreviewGame,
  type ReleaseState,
} from '../data/mockGames'
import { CoverArt } from './CoverArt'
import {
  ArrowLeftFluentIcon,
  BrandCrescentIcon,
  DesktopFluentIcon,
  ExternalLinkFluentIcon,
  FolderOpenIcon,
  GamepadIcon,
  InfoFluentIcon,
  LibraryIcon,
  PlayOutlineIcon,
  RefreshFluentIcon,
  SettingsFluentIcon,
  ShieldAlertIcon,
  SteamOutlineIcon,
  TagFluentIcon,
  WifiOffIcon,
} from './FluentIcons'
import './workbench.css'

type ViewMode = 'home' | 'game' | 'settings'
type DetailScenario = 'idle' | 'installing' | 'installed' | 'error' | 'offline'
type BackdropMode = 'mica-alt' | 'win10'
type SettingsScenario = 'portable-update' | 'installed-latest'

function badgeClass(state: ReleaseState): string {
  if (state === 'Release') return 'wb-badge wb-badge--release'
  if (state === 'Beta') return 'wb-badge wb-badge--beta'
  return 'wb-badge wb-badge--soon'
}

export function WorkbenchPreview() {
  const [viewMode, setViewMode] = useState<ViewMode>('home')
  const [selectedId, setSelectedId] = useState<string>(MOCK_GAMES[0].id)
  const [scenario, setScenario] = useState<DetailScenario>('installed')
  const [backdrop, setBackdrop] = useState<BackdropMode>('mica-alt')
  const [settingsMode, setSettingsMode] = useState<SettingsScenario>('portable-update')
  const [exePath, setExePath] = useState<string>(
    'D:\\Visual Novels\\夢を見る\\DreaminHer - Bản gốc\\DreaminHer.exe',
  )

  const selectedGame: PreviewGame = MOCK_GAMES.find((g) => g.id === selectedId) ?? MOCK_GAMES[0]
  const gameHistory = MOCK_HISTORY.filter((h) => h.gameId === selectedGame.id)

  const infoMessage = (() => {
    if (viewMode === 'settings') {
      return settingsMode === 'portable-update'
        ? 'Có bản portable mới v0.2.0 (cập nhật đồng bộ gekkahima_launcher.exe + gekkahima_core.dll).'
        : 'Bạn đang dùng phiên bản mới nhất (v0.1.6).'
    }
    if (viewMode === 'game') {
      if (scenario === 'installing') return 'Đang tải và áp dụng bản Việt hóa (64% · 12.8 MB / 20.0 MB)...'
      if (scenario === 'error') return 'Tệp game đang bị khóa (DreaminHer.exe). Đã hoàn tác an toàn 100% tệp gốc.'
      if (scenario === 'offline') return 'Không có kết nối máy chủ. Bạn vẫn có thể chạy game hoặc gỡ cài đặt ngoại tuyến.'
      if (scenario === 'installed') return `Đã cài đặt bản Việt hóa ${selectedGame.vietnameseVersion} · Sẵn sàng khởi động.`
    }
    return 'Mọi thứ đã sẵn sàng · Native Direct2D + DirectWrite + Lua 5.5.1 + FPC 3.2.4'
  })()

  return (
    <>
      <div className="wb-inspector">
        <div className="wb-inspector-group">
          <span className="wb-inspector-label">Màn hình</span>
          <button type="button" className="wb-pill-btn" data-active={viewMode === 'home'} onClick={() => setViewMode('home')}>
            Thư viện (Home)
          </button>
          <button type="button" className="wb-pill-btn" data-active={viewMode === 'game'} onClick={() => setViewMode('game')}>
            Chi tiết game
          </button>
          <button type="button" className="wb-pill-btn" data-active={viewMode === 'settings'} onClick={() => setViewMode('settings')}>
            Cài đặt
          </button>
        </div>

        {viewMode === 'game' && (
          <div className="wb-inspector-group">
            <span className="wb-inspector-label">Trạng thái</span>
            {(
              [
                ['idle', 'Sẵn sàng'],
                ['installing', 'Đang cài 64%'],
                ['installed', 'Đã cài đặt'],
                ['error', 'Lỗi & Rollback'],
                ['offline', 'Ngoại tuyến'],
              ] as const
            ).map(([key, label]) => (
              <button
                key={key}
                type="button"
                className="wb-pill-btn"
                data-active={scenario === key}
                onClick={() => setScenario(key)}
              >
                {label}
              </button>
            ))}
          </div>
        )}

        {viewMode === 'settings' && (
          <div className="wb-inspector-group">
            <span className="wb-inspector-label">Cập nhật</span>
            <button
              type="button"
              className="wb-pill-btn"
              data-active={settingsMode === 'portable-update'}
              onClick={() => setSettingsMode('portable-update')}
            >
              Portable (Có v0.2.0)
            </button>
            <button
              type="button"
              className="wb-pill-btn"
              data-active={settingsMode === 'installed-latest'}
              onClick={() => setSettingsMode('installed-latest')}
            >
              Cài đặt (Mới nhất)
            </button>
          </div>
        )}

        <div className="wb-inspector-group">
          <span className="wb-inspector-label">Nền OS</span>
          <button
            type="button"
            className="wb-pill-btn"
            data-active={backdrop === 'mica-alt'}
            onClick={() => setBackdrop('mica-alt')}
          >
            Win11 Mica Alt
          </button>
          <button
            type="button"
            className="wb-pill-btn"
            data-active={backdrop === 'win10'}
            onClick={() => setBackdrop('win10')}
          >
            Win10 Fallback
          </button>
        </div>
      </div>

      <div className="wb-desktop" data-backdrop={backdrop}>
        <div className="wb-window" data-backdrop={backdrop}>
          {/* Custom Frameless WinUI 3 Title Bar (40px) */}
          <header className="wb-titlebar">
            <div className="wb-titlebar-lead">
              <span className="wb-titlebar-brand-icon">
                <BrandCrescentIcon size={16} />
              </span>
              <span className="wb-titlebar-name">GekkaHima Launcher</span>
              <span className="wb-titlebar-mode">
                {backdrop === 'mica-alt' ? 'Win11 Mica Alt' : 'Win10 Solid'}
              </span>
            </div>

            <div className="wb-caption-controls">
              <button type="button" className="wb-caption-btn" aria-label="Thu nhỏ">
                <svg width="10" height="10" viewBox="0 0 10 10"><path d="M0,5 L10,5" stroke="currentColor" strokeWidth="1" /></svg>
              </button>
              <button type="button" className="wb-caption-btn" aria-label="Phóng to">
                <svg width="10" height="10" viewBox="0 0 10 10"><rect x="0.5" y="0.5" width="9" height="9" fill="none" stroke="currentColor" strokeWidth="1" /></svg>
              </button>
              <button type="button" className="wb-caption-btn wb-caption-btn--close" aria-label="Đóng">
                <svg width="10" height="10" viewBox="0 0 10 10"><path d="M0.5,0.5 L9.5,9.5 M9.5,0.5 L0.5,9.5" stroke="currentColor" strokeWidth="1" /></svg>
              </button>
            </div>
          </header>

          <div className="wb-body">
            {/* Left WinUI NavigationView Rail */}
            <aside className="wb-nav">
              <div className="wb-nav-group">
                <button
                  type="button"
                  className="wb-nav-item"
                  data-active={viewMode === 'home'}
                  onClick={() => setViewMode('home')}
                >
                  {viewMode === 'home' && <span className="wb-nav-pill" />}
                  <LibraryIcon size={16} />
                  <span className="wb-nav-text">Thư viện</span>
                </button>

                <button
                  type="button"
                  className="wb-nav-item"
                  data-active={viewMode === 'game'}
                  onClick={() => setViewMode('game')}
                >
                  {viewMode === 'game' && <span className="wb-nav-pill" />}
                  <GamepadIcon size={16} />
                  <span className="wb-nav-text">{selectedGame.title}</span>
                </button>
              </div>

              <div className="wb-nav-bottom">
                <button
                  type="button"
                  className="wb-nav-item"
                  data-active={viewMode === 'settings'}
                  onClick={() => setViewMode('settings')}
                >
                  {viewMode === 'settings' && <span className="wb-nav-pill" />}
                  <SettingsFluentIcon size={16} />
                  <span className="wb-nav-text">Cài đặt</span>
                </button>
              </div>
            </aside>

            {/* Scrollable Main Content */}
            <main className="wb-main">
              <div className="wb-scroll">
                <div className="wb-container">
                  {viewMode === 'home' && (
                    <>
                      <div>
                        <h1 className="wb-title">Thư viện game</h1>
                        <p className="wb-subtitle">
                          {MOCK_GAMES.length} visual novel sẵn sàng cài đặt bản Việt hóa · Hỗ trợ tiếng Việt &amp; 日本語 đầy đủ
                        </p>
                      </div>

                      <div className="wb-grid">
                        {MOCK_GAMES.map((game) => (
                          <button
                            key={game.id}
                            type="button"
                            className="wb-game-card"
                            onClick={() => {
                              setSelectedId(game.id)
                              setViewMode('game')
                            }}
                          >
                            <div className="wb-cover-wrap">
                              <CoverArt game={game} className="wb-cover-svg" />
                              <div className="wb-cover-scrim" />
                              <span className={`wb-cover-badge ${badgeClass(game.releaseState)}`}>
                                {RELEASE_LABELS[game.releaseState]}
                              </span>
                            </div>
                            <div className="wb-card-body">
                              <div>
                                <p className="wb-kicker">Chương {game.chapter}</p>
                                <div className="wb-card-title">{game.title}</div>
                              </div>
                              <p className="wb-card-desc">{game.description}</p>
                            </div>
                          </button>
                        ))}
                      </div>
                    </>
                  )}

                  {viewMode === 'game' && (
                    <>
                      <div>
                        <button type="button" className="wb-btn wb-btn--ghost" onClick={() => setViewMode('home')}>
                          <ArrowLeftFluentIcon size={14} />
                          <span>Quay lại thư viện</span>
                        </button>
                      </div>

                      {scenario === 'offline' && (
                        <div className="wb-alert wb-alert--warn">
                          <WifiOffIcon size={16} style={{ flexShrink: 0, marginTop: 2 }} />
                          <div>
                            <strong>Chế độ ngoại tuyến:</strong> Không thể kết nối máy chủ API. Dữ liệu danh mục được dùng từ bộ nhớ đệm gần nhất — bạn vẫn có thể khởi động game hoặc gỡ bản Việt hóa an toàn từ bản sao lưu cục bộ.
                          </div>
                        </div>
                      )}

                      {scenario === 'error' && (
                        <div className="wb-alert wb-alert--danger">
                          <ShieldAlertIcon size={16} style={{ flexShrink: 0, marginTop: 2 }} />
                          <div>
                            <strong>Cài đặt bị gián đoạn — Đã tự động hoàn tác (Rollback):</strong> Tệp <code>game/scripts.rpa</code> đang được tiến trình khác khóa. Toàn bộ tệp đã ghi trước đó đã được khôi phục nguyên trạng từ bản sao lưu.
                          </div>
                        </div>
                      )}

                      {/* Overview Card */}
                      <section className="wb-card">
                        <div className="wb-overview">
                          <div className="wb-overview-cover">
                            <CoverArt game={selectedGame} className="wb-cover-svg" />
                          </div>
                          <div className="wb-overview-info">
                            <div>
                              <div style={{ display: 'flex', alignItems: 'flex-start', justifyContent: 'space-between', gap: 12 }}>
                                <h1 className="wb-title" style={{ fontSize: 22 }}>{selectedGame.title}</h1>
                                <span className={badgeClass(selectedGame.releaseState)}>
                                  {RELEASE_LABELS[selectedGame.releaseState]}
                                </span>
                              </div>
                              <p className="wb-kicker" style={{ marginTop: 6 }}>
                                Heroine Route · {selectedGame.jpSubtitle}
                              </p>
                              <p style={{ margin: '8px 0 0', fontSize: 12.5, lineHeight: 1.6, color: 'rgba(255,255,255,0.74)' }}>
                                {selectedGame.description}
                              </p>
                            </div>

                            <div className="wb-subcard wb-meta-grid">
                              <div>
                                <span className="wb-meta-label">Bản dịch: </span>
                                <span className="wb-meta-val">{selectedGame.vietnameseVersion}</span>
                              </div>
                              <div>
                                <span className="wb-meta-label">Engine: </span>
                                <span className="wb-meta-val">{selectedGame.engineProfile}</span>
                              </div>
                              <div style={{ gridColumn: '1 / -1' }}>
                                <span className="wb-meta-label">Thực hiện: </span>
                                <span className="wb-meta-val">{selectedGame.credits}</span>
                              </div>
                              <div style={{ gridColumn: '1 / -1' }}>
                                <span className="wb-meta-label">Ghi chú: </span>
                                <span style={{ color: 'rgba(255,255,255,0.82)' }}>{selectedGame.note}</span>
                              </div>
                            </div>
                          </div>
                        </div>
                      </section>

                      {/* Patch Install / Uninstall Card */}
                      <section className="wb-card" style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
                        <div>
                          <div style={{ fontSize: 15, fontWeight: 600 }}>Cài đặt bản Việt hóa</div>
                          <div style={{ fontSize: 12, color: 'rgba(255,255,255,0.62)', marginTop: 2 }}>
                            Chọn tệp thực thi (.exe) của game. Launcher tự xác minh SHA-256, sao lưu tệp gốc và hỗ trợ hủy/hoàn tác an toàn.
                          </div>
                        </div>

                        <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 10 }}>
                          <button
                            type="button"
                            className="wb-btn wb-btn--secondary"
                            onClick={() =>
                              setExePath('D:\\Games\\夢を見る\\DreaminHer - Việt Hóa\\DreaminHer.exe')
                            }
                          >
                            <FolderOpenIcon size={14} />
                            <span>Chọn tệp .exe</span>
                          </button>
                          <div className="wb-path-box" title={exePath}>
                            {exePath}
                          </div>
                        </div>

                        <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 10 }}>
                          <button
                            type="button"
                            className="wb-btn wb-btn--primary"
                            disabled={
                              scenario === 'installing' ||
                              scenario === 'offline' ||
                              selectedGame.releaseState === 'Coming Soon'
                            }
                            onClick={() => setScenario('installing')}
                          >
                            {scenario === 'installing' ? 'Đang cài đặt...' : 'Cài bản Việt hóa ngay'}
                          </button>

                          {scenario === 'installing' && (
                            <button
                              type="button"
                              className="wb-btn wb-btn--danger"
                              onClick={() => setScenario('idle')}
                            >
                              Hủy cài đặt
                            </button>
                          )}

                          {(scenario === 'installed' || scenario === 'offline') && (
                            <button
                              type="button"
                              className="wb-btn wb-btn--secondary"
                              onClick={() => setScenario('idle')}
                            >
                              Gỡ cài đặt (Khôi phục gốc)
                            </button>
                          )}

                          <span style={{ fontSize: 12, color: 'rgba(255,255,255,0.52)' }}>
                            Tình trạng:{' '}
                            {scenario === 'installing'
                              ? 'Đang xử lý (9/14 tệp)...'
                              : scenario === 'installed'
                                ? 'Đã cài đặt'
                                : scenario === 'error'
                                  ? 'Đã hoàn tác'
                                  : 'Sẵn sàng'}
                          </span>
                        </div>

                        {scenario === 'installing' && (
                          <div className="wb-subcard" style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                            <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 12 }}>
                              <span style={{ color: 'rgba(255,255,255,0.88)', fontWeight: 500 }}>
                                Đang giải nén &amp; áp dụng bản dịch (9 / 14 tệp)
                              </span>
                              <span style={{ fontFamily: 'var(--gh-font-mono)', fontWeight: 600, color: '#60cdff' }}>
                                64%
                              </span>
                            </div>
                            <div className="wb-progress-track">
                              <div className="wb-progress-fill" style={{ width: '64%' }} />
                            </div>
                            <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 11, color: 'rgba(255,255,255,0.58)' }}>
                              <span>Tệp hiện tại: game/tl/vietnamese/chapter03.rpyc</span>
                              <span>12.8 MB / 20.0 MB · SHA-256 OK</span>
                            </div>
                          </div>
                        )}
                      </section>

                      {/* Launch Game Card */}
                      {(scenario === 'installed' || scenario === 'offline') && (
                        <section className="wb-card" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
                          <div>
                            <div style={{ fontSize: 15, fontWeight: 600 }}>Khởi động game</div>
                            <div style={{ fontSize: 12, color: 'rgba(255,255,255,0.62)', marginTop: 2 }}>
                              Bản dịch đã sẵn sàng. Khởi chạy trực tiếp tệp .exe đã chọn hoặc mở qua Steam.
                            </div>
                          </div>
                          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 10 }}>
                            <button type="button" className="wb-btn wb-btn--primary">
                              <PlayOutlineIcon size={14} />
                              <span>Chạy game</span>
                            </button>
                            {selectedGame.steamId && (
                              <button type="button" className="wb-btn wb-btn--secondary">
                                <SteamOutlineIcon size={15} />
                                <span>Mở qua Steam</span>
                              </button>
                            )}
                          </div>
                          <div style={{ fontFamily: 'var(--gh-font-mono)', fontSize: 11, color: 'rgba(255,255,255,0.5)' }}>
                            Thư mục game: D:\Visual Novels\夢を見る\DreaminHer - Bản gốc
                          </div>
                        </section>
                      )}

                      {/* Versions & History */}
                      <section className="wb-card" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
                        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                          <div style={{ fontSize: 15, fontWeight: 600 }}>Danh sách phiên bản</div>
                          <span style={{ fontSize: 12, color: 'rgba(255,255,255,0.58)' }}>
                            {selectedGame.versions.length} phiên bản
                          </span>
                        </div>
                        {selectedGame.versions.length === 0 ? (
                          <div style={{ fontSize: 12, color: 'rgba(255,255,255,0.58)' }}>Chưa có phiên bản phát hành.</div>
                        ) : (
                          selectedGame.versions.map((v) => (
                            <div key={v.version} className="wb-subcard">
                              <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 12 }}>
                                <span style={{ fontWeight: 600 }}>Bản {v.version}</span>
                                <span style={{ color: 'rgba(255,255,255,0.5)' }}>{v.publishedAt}</span>
                              </div>
                              <div style={{ marginTop: 6, fontSize: 12, lineHeight: 1.55, color: 'rgba(255,255,255,0.75)', whiteSpace: 'pre-line' }}>
                                {v.changelog}
                              </div>
                            </div>
                          ))
                        )}
                      </section>

                      <section className="wb-card" style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
                        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                          <div style={{ fontSize: 15, fontWeight: 600 }}>Lịch sử thao tác</div>
                          <span style={{ fontSize: 12, color: 'rgba(255,255,255,0.58)' }}>
                            {gameHistory.length} mục
                          </span>
                        </div>
                        {gameHistory.length === 0 ? (
                          <div style={{ fontSize: 12, color: 'rgba(255,255,255,0.58)' }}>Chưa có lịch sử cài đặt.</div>
                        ) : (
                          gameHistory.map((item) => (
                            <div key={item.id} className="wb-subcard">
                              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                                <span style={{ fontSize: 12, fontWeight: 600 }}>Bản {item.installedVersion}</span>
                                <span
                                  className={`wb-badge ${
                                    item.status === 'success'
                                      ? 'wb-badge--release'
                                      : item.status === 'restored'
                                        ? 'wb-badge--beta'
                                        : 'wb-badge--danger'
                                  }`}
                                >
                                  {HISTORY_STATUS_LABELS[item.status]}
                                </span>
                              </div>
                              <div style={{ marginTop: 4, fontSize: 11, color: 'rgba(255,255,255,0.5)' }}>{item.installedAt}</div>
                              <div style={{ marginTop: 4, fontSize: 12, color: 'rgba(255,255,255,0.82)' }}>{item.message}</div>
                            </div>
                          ))
                        )}
                      </section>
                    </>
                  )}

                  {viewMode === 'settings' && (
                    <>
                      <div>
                        <h1 className="wb-title">Cài đặt</h1>
                        <p className="wb-subtitle">Quản lý cập nhật, chế độ vận hành và giao diện Lua của launcher</p>
                      </div>

                      <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
                        <p className="wb-kicker">Thông tin ứng dụng</p>
                        <div className="wb-settings-list">
                          <div className="wb-settings-row">
                            <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
                              <div className="wb-icon-badge"><TagFluentIcon size={18} /></div>
                              <div>
                                <div style={{ fontSize: 13.5, fontWeight: 500 }}>Phiên bản launcher</div>
                                <div style={{ fontSize: 12, color: 'rgba(255,255,255,0.6)' }}>Native x64 · Zig + Direct2D + Lua 5.5.1 + FPC 3.2.4</div>
                              </div>
                            </div>
                            <span className="wb-badge wb-badge--neutral">v0.1.6</span>
                          </div>

                          <div className="wb-settings-row">
                            <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
                              <div className="wb-icon-badge"><DesktopFluentIcon size={18} /></div>
                              <div>
                                <div style={{ fontSize: 13.5, fontWeight: 500 }}>Chế độ hoạt động</div>
                                <div style={{ fontSize: 12, color: 'rgba(255,255,255,0.6)' }}>Hình thức khởi chạy và cập nhật của launcher</div>
                              </div>
                            </div>
                            <span className="wb-badge wb-badge--neutral">
                              {settingsMode === 'portable-update' ? 'Bản Portable' : 'Bản Cài đặt'}
                            </span>
                          </div>
                        </div>
                      </div>

                      <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
                        <p className="wb-kicker">Cập nhật launcher</p>
                        <div className="wb-settings-list">
                          <div className="wb-settings-row">
                            <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
                              <div className="wb-icon-badge"><RefreshFluentIcon size={18} /></div>
                              <div>
                                <div style={{ fontSize: 13.5, fontWeight: 500 }}>
                                  {settingsMode === 'portable-update' ? 'Có bản portable mới v0.2.0' : 'Kiểm tra phiên bản mới'}
                                </div>
                                <div style={{ fontSize: 12, color: 'rgba(255,255,255,0.6)' }}>
                                  {settingsMode === 'portable-update'
                                    ? 'Tải gói portable (.zip), xác minh SHA-256 và hoán đổi đồng bộ cả .exe lẫn gekkahima_core.dll.'
                                    : 'Xác minh chữ ký phát hành và tự động cập nhật bản ổn định mới nhất.'}
                                </div>
                              </div>
                            </div>
                            <button type="button" className="wb-btn wb-btn--primary">
                              {settingsMode === 'portable-update' ? 'Cập nhật ngay' : 'Kiểm tra cập nhật'}
                            </button>
                          </div>

                          <div className="wb-settings-row">
                            <div style={{ display: 'flex', alignItems: 'center', gap: 14 }}>
                              <div className="wb-icon-badge"><ExternalLinkFluentIcon size={18} /></div>
                              <div>
                                <div style={{ fontSize: 13.5, fontWeight: 500 }}>Tải thủ công từ GitHub</div>
                                <div style={{ fontSize: 12, color: 'rgba(255,255,255,0.6)' }}>
                                  Mở trang Releases chính thức để tải gói cài đặt trực tiếp
                                </div>
                              </div>
                            </div>
                            <button type="button" className="wb-btn wb-btn--secondary">
                              Mở trang Releases
                            </button>
                          </div>
                        </div>
                      </div>
                    </>
                  )}
                </div>
              </div>

              {/* Bottom WinUI InfoBar */}
              <footer className="wb-infobar">
                <InfoFluentIcon size={14} style={{ color: '#60cdff', flexShrink: 0 }} />
                <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                  {infoMessage}
                </span>
              </footer>
            </main>
          </div>
        </div>
      </div>
    </>
  )
}
