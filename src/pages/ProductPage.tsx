import { useState } from 'react'
import './ProductPage.css'

type Screen = 'projects' | 'setup' | 'template' | 'editor' | 'clip' | 'export'

const TEMPLATES = [
  { id: 'classic', name: 'Classic', colors: ['#1a3a2a', '#c8a96e', '#f5f0e8'] },
  { id: 'modern', name: 'Modern', colors: ['#1e293b', '#3b82f6', '#f8fafc'] },
  { id: 'broadcast', name: 'Broadcast', colors: ['#111827', '#ef4444', '#ffffff'] },
  { id: 'links', name: 'Links', colors: ['#2d5a3f', '#a3e635', '#f0fdf4'] },
]

const HOLES = Array.from({ length: 18 }, (_, i) => ({
  number: i + 1,
  par: [4, 3, 5, 4, 4, 3, 4, 5, 4, 4, 3, 5, 4, 4, 3, 4, 5, 4][i],
  yards: [385, 175, 520, 410, 360, 195, 440, 545, 390, 405, 165, 510, 380, 425, 200, 395, 530, 415][i],
  hasClip: [true, true, false, true, false, false, true, false, false, false, false, false, false, false, false, false, false, false][i],
}))

export function ProductPage() {
  const [screen, setScreen] = useState<Screen>('projects')
  const [activeHole, setActiveHole] = useState(0)

  return (
    <div className="product-page">
      <div className="container">
        <div className="product-header">
          <div className="section-label">Product concept</div>
          <h1 className="section-title">What Cam Caddie will look like.</h1>
          <p className="section-subtitle">
            This is a mocked walkthrough of the future app. Click through the screens
            to see the product vision — from projects to export.
          </p>
        </div>

        {/* Screen nav */}
        <div className="screen-nav">
          {([
            ['projects', 'Projects'],
            ['setup', 'Round Setup'],
            ['template', 'Templates'],
            ['editor', 'Round Editor'],
            ['clip', 'Clip Editor'],
            ['export', 'Export'],
          ] as [Screen, string][]).map(([id, label]) => (
            <button
              key={id}
              className={`screen-nav-btn ${screen === id ? 'active' : ''}`}
              onClick={() => setScreen(id)}
            >
              {label}
            </button>
          ))}
        </div>

        {/* Screen content */}
        <div className="screen-frame">
          <div className="screen-titlebar">
            <div className="screen-dots">
              <span /><span /><span />
            </div>
            <span className="screen-titlebar-text">Cam Caddie</span>
          </div>

          {screen === 'projects' && (
            <div className="screen-content">
              <div className="mock-sidebar">
                <div className="mock-sidebar-logo">C</div>
                <div className="mock-sidebar-item active">Projects</div>
                <div className="mock-sidebar-item">Templates</div>
                <div className="mock-sidebar-item">Settings</div>
              </div>
              <div className="mock-main">
                <div className="mock-topbar">
                  <h2>Your Projects</h2>
                  <button className="btn btn-primary btn-sm" onClick={() => setScreen('setup')}>
                    + New Round
                  </button>
                </div>
                <div className="mock-projects-grid">
                  <div className="mock-project-card" onClick={() => setScreen('editor')}>
                    <div className="mock-project-thumb">
                      <div className="mock-project-thumb-inner">
                        <span>7 / 18 holes</span>
                      </div>
                    </div>
                    <div className="mock-project-info">
                      <h3>St Andrews Old Course</h3>
                      <p>Simon vs James &middot; Match Play</p>
                      <span className="mock-project-date">2 Apr 2026</span>
                    </div>
                  </div>
                  <div className="mock-project-card">
                    <div className="mock-project-thumb">
                      <div className="mock-project-thumb-inner exported">
                        <span>Exported</span>
                      </div>
                    </div>
                    <div className="mock-project-info">
                      <h3>Pebble Beach</h3>
                      <p>Weekend Fourball &middot; Stroke Play</p>
                      <span className="mock-project-date">28 Mar 2026</span>
                    </div>
                  </div>
                  <div className="mock-project-card mock-project-new" onClick={() => setScreen('setup')}>
                    <div className="mock-project-plus">+</div>
                    <p>New Round</p>
                  </div>
                </div>
              </div>
            </div>
          )}

          {screen === 'setup' && (
            <div className="screen-content">
              <div className="mock-sidebar">
                <div className="mock-sidebar-logo">C</div>
                <div className="mock-sidebar-item">Projects</div>
              </div>
              <div className="mock-main mock-form-area">
                <div className="mock-topbar">
                  <h2>New Round</h2>
                </div>
                <div className="mock-form">
                  <div className="mock-field">
                    <label>Course Name</label>
                    <div className="mock-input">St Andrews Old Course</div>
                  </div>
                  <div className="mock-field-row">
                    <div className="mock-field">
                      <label>Holes</label>
                      <div className="mock-select">18</div>
                    </div>
                    <div className="mock-field">
                      <label>Format</label>
                      <div className="mock-select">Match Play</div>
                    </div>
                  </div>
                  <div className="mock-field">
                    <label>Players</label>
                    <div className="mock-input">Simon</div>
                    <div className="mock-input" style={{ marginTop: 8 }}>James</div>
                    <button className="mock-add-player">+ Add player</button>
                  </div>
                  <div className="mock-form-actions">
                    <button className="btn btn-secondary" onClick={() => setScreen('projects')}>Cancel</button>
                    <button className="btn btn-primary" onClick={() => setScreen('template')}>Choose Template</button>
                  </div>
                </div>
              </div>
            </div>
          )}

          {screen === 'template' && (
            <div className="screen-content">
              <div className="mock-sidebar">
                <div className="mock-sidebar-logo">C</div>
                <div className="mock-sidebar-item">Projects</div>
              </div>
              <div className="mock-main">
                <div className="mock-topbar">
                  <h2>Choose a Template</h2>
                  <p style={{ color: 'var(--cc-text-light)', fontSize: 14 }}>This sets the visual style for all your overlays.</p>
                </div>
                <div className="mock-template-grid">
                  {TEMPLATES.map(t => (
                    <div key={t.id} className="mock-template-card" onClick={() => setScreen('editor')}>
                      <div className="mock-template-preview">
                        <div className="mock-template-swatch" style={{ background: t.colors[0] }}>
                          <div className="mock-template-accent" style={{ background: t.colors[1] }} />
                        </div>
                        <div className="mock-template-overlay" style={{
                          background: t.colors[0],
                          color: t.colors[2],
                          borderLeft: `3px solid ${t.colors[1]}`
                        }}>
                          <div style={{ fontSize: 9, letterSpacing: 1, color: t.colors[1] }}>HOLE 1 &middot; PAR 4</div>
                          <div style={{ fontSize: 12, marginTop: 4 }}>Simon <span style={{ color: t.colors[1] }}>-2</span></div>
                        </div>
                      </div>
                      <h3>{t.name}</h3>
                    </div>
                  ))}
                </div>
              </div>
            </div>
          )}

          {screen === 'editor' && (
            <div className="screen-content">
              <div className="mock-sidebar">
                <div className="mock-sidebar-logo">C</div>
                <div className="mock-sidebar-item active">Editor</div>
                <div className="mock-sidebar-item">Settings</div>
              </div>
              <div className="mock-main mock-editor">
                <div className="mock-topbar">
                  <h2>St Andrews Old Course</h2>
                  <button className="btn btn-primary btn-sm" onClick={() => setScreen('export')}>Export</button>
                </div>

                {/* Hole navigation */}
                <div className="mock-hole-nav">
                  {HOLES.map((hole, i) => (
                    <button
                      key={i}
                      className={`mock-hole-btn ${i === activeHole ? 'active' : ''} ${hole.hasClip ? 'has-clip' : ''}`}
                      onClick={() => setActiveHole(i)}
                    >
                      {hole.number}
                    </button>
                  ))}
                </div>

                <div className="mock-editor-body">
                  {/* Hole detail */}
                  <div className="mock-editor-detail">
                    <div className="mock-hole-header">
                      <h3>Hole {HOLES[activeHole].number}</h3>
                      <div className="mock-hole-meta">
                        Par {HOLES[activeHole].par} &middot; {HOLES[activeHole].yards} yds
                      </div>
                    </div>

                    {/* Clip area */}
                    <div className="mock-clips-area">
                      <h4>Clips</h4>
                      {HOLES[activeHole].hasClip ? (
                        <div className="mock-clip-item" onClick={() => setScreen('clip')}>
                          <div className="mock-clip-thumb" />
                          <div className="mock-clip-info">
                            <span>Tee shot</span>
                            <span className="mock-clip-dur">0:12</span>
                          </div>
                        </div>
                      ) : (
                        <div className="mock-clip-empty">
                          <span>+</span>
                          <p>Add clip</p>
                        </div>
                      )}
                    </div>

                    {/* Score entry */}
                    <div className="mock-scores">
                      <h4>Scores</h4>
                      <div className="mock-score-row">
                        <span>Simon</span>
                        <div className="mock-score-input">4</div>
                      </div>
                      <div className="mock-score-row">
                        <span>James</span>
                        <div className="mock-score-input">5</div>
                      </div>
                    </div>
                  </div>

                  {/* Preview */}
                  <div className="mock-preview-area">
                    <div className="mock-preview-video">
                      <div className="mock-preview-gradient" />
                      {HOLES[activeHole].hasClip && (
                        <>
                          <div className="mock-preview-overlay">
                            <div style={{ fontSize: 10, letterSpacing: 1, color: '#c8a96e' }}>
                              HOLE {HOLES[activeHole].number} &middot; PAR {HOLES[activeHole].par} &middot; {HOLES[activeHole].yards} YDS
                            </div>
                            <div style={{ fontSize: 13, marginTop: 6 }}>
                              Simon <span style={{ color: '#c8a96e' }}>-2</span>
                            </div>
                            <div style={{ fontSize: 13, marginTop: 2 }}>
                              James <span style={{ color: '#c8a96e' }}>+1</span>
                            </div>
                          </div>
                          <div className="mock-preview-play">&#9654;</div>
                        </>
                      )}
                      {!HOLES[activeHole].hasClip && (
                        <div className="mock-preview-empty">No clip added yet</div>
                      )}
                    </div>
                    <div className="mock-preview-controls">
                      <span>Overlays: Scorecard, Hole Card</span>
                      <span>Tracer: None</span>
                    </div>
                  </div>
                </div>
              </div>
            </div>
          )}

          {screen === 'clip' && (
            <div className="screen-content">
              <div className="mock-sidebar">
                <div className="mock-sidebar-logo">C</div>
                <div className="mock-sidebar-item">Editor</div>
              </div>
              <div className="mock-main">
                <div className="mock-topbar">
                  <button className="btn btn-secondary btn-sm" onClick={() => setScreen('editor')}>&larr; Back to round</button>
                  <h2>Clip Editor — Hole 1, Tee Shot</h2>
                </div>
                <div className="mock-clip-editor">
                  <div className="mock-clip-video">
                    <div className="mock-preview-gradient" />
                    <div className="mock-preview-overlay">
                      <div style={{ fontSize: 10, letterSpacing: 1, color: '#c8a96e' }}>HOLE 1 &middot; PAR 4 &middot; 385 YDS</div>
                      <div style={{ fontSize: 13, marginTop: 6 }}>Simon <span style={{ color: '#c8a96e' }}>-2</span></div>
                    </div>
                    <div className="mock-preview-play">&#9654;</div>
                    {/* Tracer */}
                    <svg className="mock-clip-tracer" viewBox="0 0 600 300">
                      <path d="M 100 250 Q 300 30 500 200" fill="none" stroke="rgba(255,255,255,0.8)" strokeWidth="2.5" strokeDasharray="5 3" />
                      <circle cx="100" cy="250" r="6" fill="white" stroke="rgba(200,169,110,0.8)" strokeWidth="2" />
                      <circle cx="500" cy="200" r="6" fill="white" stroke="rgba(200,169,110,0.8)" strokeWidth="2" />
                    </svg>
                  </div>
                  <div className="mock-clip-timeline">
                    <div className="mock-timeline-bar">
                      <div className="mock-timeline-fill" />
                      <div className="mock-timeline-handle" />
                    </div>
                    <div className="mock-timeline-labels">
                      <span>0:00</span>
                      <span>0:12</span>
                    </div>
                  </div>
                  <div className="mock-clip-controls">
                    <div className="mock-control-group">
                      <h4>Overlays</h4>
                      <label className="mock-toggle"><span className="mock-toggle-dot on" /> Scorecard</label>
                      <label className="mock-toggle"><span className="mock-toggle-dot on" /> Hole Card</label>
                      <label className="mock-toggle"><span className="mock-toggle-dot" /> Player Name</label>
                    </div>
                    <div className="mock-control-group">
                      <h4>Tracer</h4>
                      <p className="mock-control-hint">Click impact + landing points on video</p>
                      <label className="mock-toggle"><span className="mock-toggle-dot on" /> Show tracer</label>
                    </div>
                  </div>
                </div>
              </div>
            </div>
          )}

          {screen === 'export' && (
            <div className="screen-content">
              <div className="mock-sidebar">
                <div className="mock-sidebar-logo">C</div>
                <div className="mock-sidebar-item">Editor</div>
              </div>
              <div className="mock-main mock-form-area">
                <div className="mock-topbar">
                  <button className="btn btn-secondary btn-sm" onClick={() => setScreen('editor')}>&larr; Back</button>
                  <h2>Export</h2>
                </div>
                <div className="mock-export">
                  <div className="mock-export-summary">
                    <h3>St Andrews Old Course</h3>
                    <p>Simon vs James &middot; Match Play &middot; 7 holes edited</p>
                  </div>
                  <div className="mock-export-options">
                    <div className="mock-field">
                      <label>Quality</label>
                      <div className="mock-select">1080p (Recommended)</div>
                    </div>
                    <div className="mock-field">
                      <label>Aspect Ratio</label>
                      <div className="mock-field-row" style={{ gap: 8 }}>
                        <div className="mock-ratio-btn active">16:9 YouTube</div>
                        <div className="mock-ratio-btn">9:16 Shorts</div>
                      </div>
                    </div>
                    <div className="mock-field">
                      <label>Template</label>
                      <div className="mock-select">Classic</div>
                    </div>
                  </div>
                  <div className="mock-export-preview">
                    <div className="mock-preview-video" style={{ aspectRatio: '16/9' }}>
                      <div className="mock-preview-gradient" />
                      <div className="mock-preview-overlay">
                        <div style={{ fontSize: 10, letterSpacing: 1, color: '#c8a96e' }}>HOLE 1 &middot; PAR 4 &middot; 385 YDS</div>
                        <div style={{ fontSize: 13, marginTop: 6 }}>Simon <span style={{ color: '#c8a96e' }}>-2</span></div>
                        <div style={{ fontSize: 13, marginTop: 2 }}>James <span style={{ color: '#c8a96e' }}>+1</span></div>
                      </div>
                    </div>
                  </div>
                  <button className="btn btn-primary btn-lg">Export Video</button>
                  <p className="mock-export-note">Renders on-device. Your footage never leaves your phone.</p>
                </div>
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  )
}
