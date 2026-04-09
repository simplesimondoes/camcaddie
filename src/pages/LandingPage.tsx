import { useState } from 'react'
import './LandingPage.css'

export function LandingPage() {
  const [email, setEmail] = useState('')
  const [submitted, setSubmitted] = useState(false)

  const handleWaitlist = (e: React.FormEvent) => {
    e.preventDefault()
    if (email) setSubmitted(true)
  }

  return (
    <div className="landing">
      {/* ===== Hero ===== */}
      <section className="hero section">
        <div className="container hero-content">
          <div className="hero-badge">From the makers of Chip Putt Putt</div>
          <h1 className="hero-title">
            Golf video,<br />made simple.
          </h1>
          <p className="hero-subtitle">
            Turn raw golf footage into polished, broadcast-style content in minutes.
            Scorecards, tracers, hole graphics — without the editing grind.
          </p>
          <div className="hero-actions">
            <a href="#waitlist" className="btn btn-primary">Join the waitlist</a>
            <a href="#how-it-works" className="btn btn-secondary">See how it works</a>
          </div>
          <div className="hero-visual">
            <div className="hero-mockup">
              <div className="mockup-video">
                <div className="mockup-gradient" />

                {/* Hole info badge — top left */}
                <div className="mockup-hole-badge">
                  <span className="mockup-hole-num">7</span>
                  <div className="mockup-hole-info">
                    <span className="mockup-hole-par">PAR 4</span>
                    <span className="mockup-hole-yds">385 YDS</span>
                  </div>
                </div>

                {/* Mini leaderboard — top right */}
                <div className="mockup-leaderboard">
                  <div className="mockup-lb-header">LEADERBOARD</div>
                  <div className="mockup-lb-row">
                    <span className="mockup-lb-pos">1</span>
                    <span className="mockup-lb-name">SIMON</span>
                    <span className="mockup-lb-arrow up">&#9650;</span>
                    <span className="mockup-lb-score under">-2</span>
                  </div>
                  <div className="mockup-lb-row">
                    <span className="mockup-lb-pos">2</span>
                    <span className="mockup-lb-name">JAMES</span>
                    <span className="mockup-lb-arrow" />
                    <span className="mockup-lb-score even">E</span>
                  </div>
                  <div className="mockup-lb-row">
                    <span className="mockup-lb-pos">3</span>
                    <span className="mockup-lb-name">DAVE</span>
                    <span className="mockup-lb-arrow down">&#9660;</span>
                    <span className="mockup-lb-score over">+3</span>
                  </div>
                </div>

                {/* Lower third player bar */}
                <div className="mockup-player-bar">
                  <span className="mockup-pb-pos">1</span>
                  <span className="mockup-pb-name">SIMON</span>
                  <div className="mockup-pb-rounds">
                    <span className="mockup-pb-round active">1</span>
                    <span className="mockup-pb-round active">2</span>
                    <span className="mockup-pb-round">3</span>
                    <span className="mockup-pb-round">4</span>
                  </div>
                  <span className="mockup-pb-score">-2</span>
                </div>

                {/* Animated tracer */}
                <svg className="mockup-tracer" viewBox="0 0 600 300" preserveAspectRatio="none">
                  {/* Outer glow */}
                  <path
                    d="M 80 260 Q 300 20 520 220"
                    fill="none"
                    stroke="rgba(200,255,0,0.12)"
                    strokeWidth="12"
                    strokeLinecap="round"
                    strokeDasharray="600"
                    strokeDashoffset="600"
                  >
                    <animate attributeName="stroke-dashoffset" from="600" to="0" dur="1.5s" begin="0.5s" fill="freeze" />
                  </path>
                  {/* Mid glow */}
                  <path
                    d="M 80 260 Q 300 20 520 220"
                    fill="none"
                    stroke="rgba(200,255,0,0.3)"
                    strokeWidth="5"
                    strokeLinecap="round"
                    strokeDasharray="600"
                    strokeDashoffset="600"
                  >
                    <animate attributeName="stroke-dashoffset" from="600" to="0" dur="1.5s" begin="0.5s" fill="freeze" />
                  </path>
                  {/* Core line */}
                  <path
                    d="M 80 260 Q 300 20 520 220"
                    fill="none"
                    stroke="rgba(255,255,255,0.95)"
                    strokeWidth="2.5"
                    strokeLinecap="round"
                    strokeDasharray="600"
                    strokeDashoffset="600"
                  >
                    <animate attributeName="stroke-dashoffset" from="600" to="0" dur="1.5s" begin="0.5s" fill="freeze" />
                  </path>
                  {/* Ball */}
                  <circle r="5" fill="white" opacity="0">
                    <animateMotion path="M 80 260 Q 300 20 520 220" dur="1.5s" begin="0.5s" fill="freeze" />
                    <animate attributeName="opacity" from="0" to="1" dur="0.1s" begin="0.5s" fill="freeze" />
                  </circle>
                  {/* Impact dot */}
                  <circle cx="80" cy="260" r="5" fill="#c8ff00" opacity="0">
                    <animate attributeName="opacity" from="0" to="1" dur="0.1s" begin="0.5s" fill="freeze" />
                  </circle>
                  {/* Landing dot */}
                  <circle cx="520" cy="220" r="5" fill="#c8ff00" opacity="0">
                    <animate attributeName="opacity" from="0" to="1" dur="0.1s" begin="2s" fill="freeze" />
                  </circle>
                </svg>
              </div>
            </div>
          </div>
        </div>
      </section>

      {/* ===== Problem ===== */}
      <section className="problem section">
        <div className="container">
          <div className="section-label">The problem</div>
          <h2 className="section-title">Generic editors don't understand golf.</h2>
          <p className="section-subtitle">
            Every scorecard overlay, every hole info card, every player label — built from scratch,
            every single video. A 15-minute round edit becomes a 4-hour grind in Premiere.
          </p>
        </div>
      </section>

      {/* ===== Value Proposition ===== */}
      <section className="value section">
        <div className="container">
          <div className="section-label">The solution</div>
          <h2 className="section-title">The only video tool that speaks golf.</h2>
          <p className="section-subtitle">
            Set up your round once. Cam Caddie gives you broadcast-quality overlays, tracers, and
            scorecards across every hole — without rebuilding anything.
          </p>
          <div className="value-grid">
            <div className="value-card">
              <div className="value-card-icon">
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" width="28" height="28">
                  <rect x="2" y="3" width="20" height="14" rx="2" />
                  <path d="m8 21 4-4 4 4" />
                </svg>
              </div>
              <h3>Scorecard overlays</h3>
              <p>Running scores that update per hole. Set them once, they follow your round automatically.</p>
            </div>
            <div className="value-card">
              <div className="value-card-icon">
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" width="28" height="28">
                  <circle cx="12" cy="12" r="10" />
                  <path d="M12 6v6l4 2" />
                </svg>
              </div>
              <h3>Hole info cards</h3>
              <p>Hole number, par, yardage — auto-generated graphics that make every hole look produced.</p>
            </div>
            <div className="value-card">
              <div className="value-card-icon">
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" width="28" height="28">
                  <path d="M22 2 2 22" />
                  <path d="M2 2c5.5 0 8 2.5 10 5s4.5 5 10 5" />
                </svg>
              </div>
              <h3>Shot tracers</h3>
              <p>Tap impact and landing. Get a smooth, broadcast-style tracer arc in seconds — no AI black box required.</p>
            </div>
            <div className="value-card">
              <div className="value-card-icon">
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" width="28" height="28">
                  <path d="M14.5 4h-5L7 7H4a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V9a2 2 0 0 0-2-2h-3l-2.5-3Z" />
                  <circle cx="12" cy="13" r="3" />
                </svg>
              </div>
              <h3>Creator-ready export</h3>
              <p>Export straight to YouTube or vertical for Reels. No extra encoding step, no separate tools.</p>
            </div>
            <div className="value-card">
              <div className="value-card-icon">
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" width="28" height="28">
                  <path d="M4 22h16a2 2 0 0 0 2-2V4a2 2 0 0 0-2-2H8a2 2 0 0 0-2 2v16a2 2 0 0 1-2 2Zm0 0a2 2 0 0 1-2-2v-9c0-1.1.9-2 2-2h2" />
                  <path d="M18 14h-8" /><path d="M15 18h-5" /><path d="M10 6h8v4h-8V6Z" />
                </svg>
              </div>
              <h3>Broadcast templates</h3>
              <p>Pick a visual style and every overlay matches. Your weekend fourball looks like it had a production crew.</p>
            </div>
            <div className="value-card">
              <div className="value-card-icon">
                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" width="28" height="28">
                  <path d="M13 2 3 14h9l-1 8 10-12h-9l1-8z" />
                </svg>
              </div>
              <h3>Minutes, not hours</h3>
              <p>A hole-by-hole workflow designed for golf. No timeline, no complexity. Just fast, polished output.</p>
            </div>
          </div>
        </div>
      </section>

      {/* ===== Overlay Showcase ===== */}
      <section className="showcase section">
        <div className="container">
          <div className="section-label">Broadcast graphics</div>
          <h2 className="section-title">Your footage. Our overlays.</h2>
          <p className="section-subtitle">
            Every graphic is designed to feel like a real broadcast — polished, professional, and built for creators.
          </p>

          {/* Full-frame demo */}
          <div className="showcase-frame">
            <div className="showcase-video">
              <div className="showcase-video-bg" />

              {/* Hole badge */}
              <div className="sc-hole-badge">
                <span className="sc-hole-num">12</span>
                <div className="sc-hole-info">
                  <span className="sc-hole-par">PAR 3</span>
                  <span className="sc-hole-yds">185 YDS</span>
                </div>
              </div>

              {/* Leaderboard */}
              <div className="sc-leaderboard">
                <div className="sc-lb-header">LEADERBOARD</div>
                <div className="sc-lb-row">
                  <span className="sc-lb-pos">1</span>
                  <span className="sc-lb-name">SIMON</span>
                  <span className="sc-lb-mv up">&#9650;</span>
                  <span className="sc-lb-score under">-3</span>
                </div>
                <div className="sc-lb-row">
                  <span className="sc-lb-pos">2</span>
                  <span className="sc-lb-name">JAMES</span>
                  <span className="sc-lb-mv" />
                  <span className="sc-lb-score under">-1</span>
                </div>
                <div className="sc-lb-row">
                  <span className="sc-lb-pos">3</span>
                  <span className="sc-lb-name">DAVE</span>
                  <span className="sc-lb-mv down">&#9660;</span>
                  <span className="sc-lb-score over">+2</span>
                </div>
                <div className="sc-lb-row">
                  <span className="sc-lb-pos">4</span>
                  <span className="sc-lb-name">MIKE</span>
                  <span className="sc-lb-mv up">&#9650;</span>
                  <span className="sc-lb-score over">+4</span>
                </div>
              </div>

              {/* Player bar */}
              <div className="sc-player-bar">
                <span className="sc-pb-pos">1</span>
                <span className="sc-pb-name">SIMON</span>
                <div className="sc-pb-rounds">
                  <span className="sc-pb-round active">1</span>
                  <span className="sc-pb-round active">2</span>
                  <span className="sc-pb-round active">3</span>
                  <span className="sc-pb-round">4</span>
                </div>
                <span className="sc-pb-score under">-3</span>
              </div>

              {/* Tracer */}
              <svg className="showcase-tracer" viewBox="0 0 800 450" preserveAspectRatio="none">
                <path d="M 120 380 Q 400 40 680 320" fill="none" stroke="rgba(200,255,0,0.1)" strokeWidth="16" strokeLinecap="round" strokeDasharray="900" strokeDashoffset="900">
                  <animate attributeName="stroke-dashoffset" from="900" to="0" dur="2s" begin="1s" fill="freeze" />
                </path>
                <path d="M 120 380 Q 400 40 680 320" fill="none" stroke="rgba(200,255,0,0.3)" strokeWidth="5" strokeLinecap="round" strokeDasharray="900" strokeDashoffset="900">
                  <animate attributeName="stroke-dashoffset" from="900" to="0" dur="2s" begin="1s" fill="freeze" />
                </path>
                <path d="M 120 380 Q 400 40 680 320" fill="none" stroke="rgba(255,255,255,0.9)" strokeWidth="2.5" strokeLinecap="round" strokeDasharray="900" strokeDashoffset="900">
                  <animate attributeName="stroke-dashoffset" from="900" to="0" dur="2s" begin="1s" fill="freeze" />
                </path>
                <circle r="6" fill="white" opacity="0">
                  <animateMotion path="M 120 380 Q 400 40 680 320" dur="2s" begin="1s" fill="freeze" />
                  <animate attributeName="opacity" from="0" to="1" dur="0.05s" begin="1s" fill="freeze" />
                </circle>
                <circle cx="120" cy="380" r="6" fill="#c8ff00" opacity="0">
                  <animate attributeName="opacity" from="0" to="1" dur="0.1s" begin="1s" fill="freeze" />
                </circle>
                <circle cx="680" cy="320" r="6" fill="#c8ff00" opacity="0">
                  <animate attributeName="opacity" from="0" to="1" dur="0.1s" begin="3s" fill="freeze" />
                </circle>
              </svg>

              {/* Distance label on tracer apex */}
              <div className="sc-tracer-label">
                <span className="sc-tracer-dist">165</span>
                <span className="sc-tracer-unit">YDS</span>
              </div>
            </div>
          </div>

          {/* Individual overlay examples */}
          <div className="showcase-grid">
            {/* Leaderboard example */}
            <div className="showcase-card">
              <h3>Leaderboard</h3>
              <p>Live standings that update as you enter scores. Colour-coded and ranked automatically.</p>
              <div className="showcase-example">
                <div className="sc-leaderboard sc-lg">
                  <div className="sc-lb-header">LEADERBOARD</div>
                  <div className="sc-lb-row">
                    <span className="sc-lb-pos">1</span>
                    <span className="sc-lb-name">SIMON</span>
                    <span className="sc-lb-mv up">&#9650;</span>
                    <span className="sc-lb-score under">-3</span>
                  </div>
                  <div className="sc-lb-row">
                    <span className="sc-lb-pos">2</span>
                    <span className="sc-lb-name">JAMES</span>
                    <span className="sc-lb-mv" />
                    <span className="sc-lb-score under">-1</span>
                  </div>
                  <div className="sc-lb-row">
                    <span className="sc-lb-pos">3</span>
                    <span className="sc-lb-name">DAVE</span>
                    <span className="sc-lb-mv down">&#9660;</span>
                    <span className="sc-lb-score over">+2</span>
                  </div>
                  <div className="sc-lb-row">
                    <span className="sc-lb-pos">4</span>
                    <span className="sc-lb-name">MIKE</span>
                    <span className="sc-lb-mv up">&#9650;</span>
                    <span className="sc-lb-score over">+4</span>
                  </div>
                  <div className="sc-lb-row">
                    <span className="sc-lb-pos">5</span>
                    <span className="sc-lb-name">TOMMY</span>
                    <span className="sc-lb-mv" />
                    <span className="sc-lb-score even">E</span>
                  </div>
                </div>
              </div>
            </div>

            {/* Player bar example */}
            <div className="showcase-card">
              <h3>Player bar</h3>
              <p>Lower-third with position, name, round progress, and live score. One tap to add.</p>
              <div className="showcase-example">
                <div className="sc-player-bar sc-lg">
                  <span className="sc-pb-pos">1</span>
                  <span className="sc-pb-name">SIMON</span>
                  <div className="sc-pb-rounds">
                    <span className="sc-pb-round active">1</span>
                    <span className="sc-pb-round active">2</span>
                    <span className="sc-pb-round active">3</span>
                    <span className="sc-pb-round">4</span>
                  </div>
                  <span className="sc-pb-score under">-3</span>
                </div>
                <div className="sc-player-bar sc-lg" style={{ marginTop: 8 }}>
                  <span className="sc-pb-pos">2</span>
                  <span className="sc-pb-name">JAMES</span>
                  <div className="sc-pb-rounds">
                    <span className="sc-pb-round active">1</span>
                    <span className="sc-pb-round active">2</span>
                    <span className="sc-pb-round active">3</span>
                    <span className="sc-pb-round">4</span>
                  </div>
                  <span className="sc-pb-score under">-1</span>
                </div>
              </div>
            </div>

            {/* Hole info example */}
            <div className="showcase-card">
              <h3>Hole info</h3>
              <p>Hole number, par, and yardage — auto-generated for every hole in your round.</p>
              <div className="showcase-example showcase-example-holes">
                <div className="sc-hole-badge sc-lg">
                  <span className="sc-hole-num">1</span>
                  <div className="sc-hole-info">
                    <span className="sc-hole-par">PAR 4</span>
                    <span className="sc-hole-yds">385 YDS</span>
                  </div>
                </div>
                <div className="sc-hole-badge sc-lg">
                  <span className="sc-hole-num">7</span>
                  <div className="sc-hole-info">
                    <span className="sc-hole-par">PAR 5</span>
                    <span className="sc-hole-yds">545 YDS</span>
                  </div>
                </div>
                <div className="sc-hole-badge sc-lg">
                  <span className="sc-hole-num">12</span>
                  <div className="sc-hole-info">
                    <span className="sc-hole-par">PAR 3</span>
                    <span className="sc-hole-yds">185 YDS</span>
                  </div>
                </div>
                <div className="sc-hole-badge sc-lg">
                  <span className="sc-hole-num">18</span>
                  <div className="sc-hole-info">
                    <span className="sc-hole-par">PAR 4</span>
                    <span className="sc-hole-yds">420 YDS</span>
                  </div>
                </div>
              </div>
            </div>

            {/* Scorecard example */}
            <div className="showcase-card showcase-card-wide">
              <h3>Full scorecard</h3>
              <p>Traditional scoring with birdie circles, bogey squares, and eagle double-circles. The current hole highlights automatically.</p>
              <div className="showcase-example">
                <div className="sc-scorecard">
                  {/* Player header */}
                  <div className="sc-card-player-header">
                    <div className="sc-card-player-name">SIMON</div>
                    <div className="sc-card-player-stats">
                      <div className="sc-card-stat">
                        <span className="sc-card-stat-label">Position</span>
                        <span className="sc-card-stat-value">1</span>
                      </div>
                      <div className="sc-card-stat">
                        <span className="sc-card-stat-label">Total</span>
                        <span className="sc-card-stat-value sc-card-stat-under">-3</span>
                      </div>
                      <div className="sc-card-stat">
                        <span className="sc-card-stat-label">Thru</span>
                        <span className="sc-card-stat-value">13</span>
                      </div>
                    </div>
                  </div>
                  {/* Front 9 */}
                  <div className="sc-card-table">
                    <div className="sc-card-row sc-card-row-header">
                      <span className="sc-card-cell sc-card-label">Hole</span>
                      {[1,2,3,4,5,6,7,8,9].map(h => (
                        <span key={h} className={`sc-card-cell ${h === 5 ? 'sc-card-current' : ''}`}>{h}</span>
                      ))}
                      <span className="sc-card-cell sc-card-total">OUT</span>
                    </div>
                    <div className="sc-card-row sc-card-row-par">
                      <span className="sc-card-cell sc-card-label">Par</span>
                      {[4,5,4,3,4,3,4,5,4].map((p, i) => (
                        <span key={i} className={`sc-card-cell ${i === 4 ? 'sc-card-current' : ''}`}>{p}</span>
                      ))}
                      <span className="sc-card-cell sc-card-total">36</span>
                    </div>
                    <div className="sc-card-row">
                      <span className="sc-card-cell sc-card-label sc-card-round-label">R1</span>
                      {[
                        { s: 4, v: 'par' },
                        { s: 4, v: 'birdie' },
                        { s: 4, v: 'par' },
                        { s: 3, v: 'par' },
                        { s: 3, v: 'birdie' },
                        { s: 3, v: 'par' },
                        { s: 3, v: 'birdie' },
                        { s: 5, v: 'par' },
                        { s: 4, v: 'par' },
                      ].map((h, i) => (
                        <span key={i} className={`sc-card-cell sc-card-${h.v} ${i === 4 ? 'sc-card-current' : ''}`}>{h.s}</span>
                      ))}
                      <span className="sc-card-cell sc-card-total">33</span>
                    </div>
                    <div className="sc-card-row">
                      <span className="sc-card-cell sc-card-label sc-card-round-label">R2</span>
                      {[
                        { s: 5, v: 'bogey' },
                        { s: 5, v: 'par' },
                        { s: 4, v: 'par' },
                        { s: 3, v: 'par' },
                        { s: 4, v: 'par' },
                        { s: 2, v: 'eagle' },
                        { s: 4, v: 'par' },
                        { s: 6, v: 'bogey' },
                        { s: 5, v: 'dbogey' },
                      ].map((h, i) => (
                        <span key={i} className={`sc-card-cell sc-card-${h.v} ${i === 4 ? 'sc-card-current' : ''}`}>{h.s}</span>
                      ))}
                      <span className="sc-card-cell sc-card-total">38</span>
                    </div>
                  </div>
                  {/* Back 9 */}
                  <div className="sc-card-table" style={{ marginTop: 2 }}>
                    <div className="sc-card-row sc-card-row-header">
                      <span className="sc-card-cell sc-card-label">Hole</span>
                      {[10,11,12,13,14,15,16,17,18].map(h => (
                        <span key={h} className="sc-card-cell">{h}</span>
                      ))}
                      <span className="sc-card-cell sc-card-total">IN</span>
                    </div>
                    <div className="sc-card-row sc-card-row-par">
                      <span className="sc-card-cell sc-card-label">Par</span>
                      {[4,4,3,5,4,5,3,4,4].map((p, i) => (
                        <span key={i} className="sc-card-cell">{p}</span>
                      ))}
                      <span className="sc-card-cell sc-card-total">36</span>
                    </div>
                    <div className="sc-card-row">
                      <span className="sc-card-cell sc-card-label sc-card-round-label">R1</span>
                      {[
                        { s: 4, v: 'par' },
                        { s: 4, v: 'par' },
                        { s: 3, v: 'par' },
                        { s: 4, v: 'birdie' },
                        { s: 5, v: 'bogey' },
                        { s: 5, v: 'par' },
                        { s: 3, v: 'par' },
                        { s: 4, v: 'par' },
                        { s: 4, v: 'par' },
                      ].map((h, i) => (
                        <span key={i} className={`sc-card-cell sc-card-${h.v}`}>{h.s}</span>
                      ))}
                      <span className="sc-card-cell sc-card-total">36</span>
                    </div>
                    <div className="sc-card-row">
                      <span className="sc-card-cell sc-card-label sc-card-round-label">R2</span>
                      {[
                        { s: 4, v: 'par' },
                        { s: 3, v: 'birdie' },
                        { s: 3, v: 'par' },
                        { s: 5, v: 'par' },
                        { s: 4, v: 'par' },
                        { s: 4, v: 'birdie' },
                        { s: 3, v: 'par' },
                        { s: 4, v: 'par' },
                        { s: 4, v: 'par' },
                      ].map((h, i) => (
                        <span key={i} className={`sc-card-cell sc-card-${h.v}`}>{h.s}</span>
                      ))}
                      <span className="sc-card-cell sc-card-total">34</span>
                    </div>
                  </div>
                  {/* Round totals */}
                  <div className="sc-card-totals">
                    <div className="sc-card-totals-row">
                      <span className="sc-card-totals-label">R1</span>
                      <span className="sc-card-totals-score">69</span>
                      <span className="sc-card-totals-par sc-card-stat-under">-3</span>
                    </div>
                    <div className="sc-card-totals-row">
                      <span className="sc-card-totals-label">R2</span>
                      <span className="sc-card-totals-score">72</span>
                      <span className="sc-card-totals-par">E</span>
                    </div>
                  </div>
                </div>
              </div>
            </div>

            {/* Leaderboard example */}
            <div className="showcase-card showcase-card-wide">
              <h3>Leaderboard</h3>
              <p>Clean, traditional leaderboard with position, total, round score, and thru — readable at a glance on any device.</p>
              <div className="showcase-example">
                <div className="sc-leaderboard-full">
                  <div className="sc-lbf-header">
                    <span className="sc-lbf-cell sc-lbf-pos">POS</span>
                    <span className="sc-lbf-cell sc-lbf-player">PLAYER</span>
                    <span className="sc-lbf-cell sc-lbf-num">TOT</span>
                    <span className="sc-lbf-cell sc-lbf-num">THRU</span>
                    <span className="sc-lbf-cell sc-lbf-num">TDY</span>
                  </div>
                  {[
                    { pos: '1', name: 'SIMON', tot: '-3', thru: '13', tdy: '-2', totClass: 'under', tdyClass: 'under' },
                    { pos: '2', name: 'JAMES', tot: '-1', thru: 'F', tdy: '-1', totClass: 'under', tdyClass: 'under' },
                    { pos: '3', name: 'DAVE', tot: 'E', thru: 'F', tdy: '+1', totClass: '', tdyClass: 'over' },
                    { pos: '4', name: 'MIKE', tot: '+1', thru: '15', tdy: '+3', totClass: 'over', tdyClass: 'over' },
                    { pos: 'T5', name: 'TOMMY', tot: '+2', thru: 'F', tdy: 'E', totClass: 'over', tdyClass: '' },
                    { pos: 'T5', name: 'ALEX', tot: '+2', thru: 'F', tdy: '+2', totClass: 'over', tdyClass: 'over' },
                  ].map((row, i) => (
                    <div key={i} className={`sc-lbf-row ${i === 0 ? 'sc-lbf-row-leader' : ''}`}>
                      <span className="sc-lbf-cell sc-lbf-pos">{row.pos}</span>
                      <span className="sc-lbf-cell sc-lbf-player">{row.name}</span>
                      <span className={`sc-lbf-cell sc-lbf-num sc-lbf-${row.totClass}`}>{row.tot}</span>
                      <span className="sc-lbf-cell sc-lbf-num">{row.thru}</span>
                      <span className={`sc-lbf-cell sc-lbf-num sc-lbf-${row.tdyClass}`}>{row.tdy}</span>
                    </div>
                  ))}
                </div>
              </div>
            </div>
          </div>
        </div>
      </section>

      {/* ===== How It Works ===== */}
      <section className="how section" id="how-it-works">
        <div className="container">
          <div className="section-label">How it works</div>
          <h2 className="section-title">Four steps. Finished video.</h2>
          <div className="how-steps">
            <div className="how-step">
              <div className="how-step-number">1</div>
              <h3>Set up your round</h3>
              <p>Enter the course, players, and format. Cam Caddie builds the structure for you.</p>
            </div>
            <div className="how-step">
              <div className="how-step-number">2</div>
              <h3>Import your clips</h3>
              <p>Drop clips into each hole. Trim to the good stuff. The app organises by hole, not by timeline.</p>
            </div>
            <div className="how-step">
              <div className="how-step-number">3</div>
              <h3>Add overlays &amp; tracers</h3>
              <p>Scorecards, hole cards, player names, and shot tracers — all template-matched, all one-tap.</p>
            </div>
            <div className="how-step">
              <div className="how-step-number">4</div>
              <h3>Export &amp; publish</h3>
              <p>Export a polished video ready for YouTube, Reels, or Shorts. Done.</p>
            </div>
          </div>
        </div>
      </section>

      {/* ===== Who It's For ===== */}
      <section className="audience section">
        <div className="container">
          <div className="section-label">Who it's for</div>
          <h2 className="section-title">Built for golf creators who edit their own footage.</h2>
          <div className="audience-grid">
            <div className="audience-card">
              <h3>YouTube golf channels</h3>
              <p>You film matchplay, course vlogs, and challenge videos. You want each one to look professional without spending all evening in Premiere.</p>
            </div>
            <div className="audience-card">
              <h3>Social golf creators</h3>
              <p>You post clips to Instagram, TikTok, and Shorts. You want quick edits with tracers and scorecards that look clean on mobile.</p>
            </div>
            <div className="audience-card">
              <h3>Golf societies &amp; groups</h3>
              <p>You film your monthly medal or annual trip. You want to share a polished recap without hiring an editor.</p>
            </div>
          </div>
        </div>
      </section>

      {/* ===== Caddie Family ===== */}
      <section className="family section">
        <div className="container">
          <div className="section-label">The Caddie family</div>
          <h2 className="section-title">Part of the Chip Putt Putt ecosystem.</h2>
          <p className="section-subtitle">
            Cam Caddie joins a growing family of golf tools — each one built to help at a different moment in your round.
          </p>
          <div className="family-grid">
            <div className="family-card">
              <div className="family-card-badge">During the round</div>
              <h3>Rules Caddie</h3>
              <p>Know the rules. Play with confidence.</p>
            </div>
            <div className="family-card">
              <div className="family-card-badge">During the round</div>
              <h3>Caddie Live</h3>
              <p>Score, track, and compete in real-time.</p>
            </div>
            <div className="family-card family-card-highlight">
              <div className="family-card-badge">After the round</div>
              <h3>Cam Caddie</h3>
              <p>Turn the round into content worth sharing.</p>
            </div>
          </div>
        </div>
      </section>

      {/* ===== Waitlist ===== */}
      <section className="waitlist section" id="waitlist">
        <div className="container">
          <div className="waitlist-card">
            <div className="section-label">Early access</div>
            <h2 className="section-title">Get early access to Cam Caddie.</h2>
            <p className="section-subtitle">
              We're building something new. Join the waitlist and be the first to try it.
            </p>
            {submitted ? (
              <div className="waitlist-success">
                <span>&#10003;</span> You're on the list. We'll be in touch.
              </div>
            ) : (
              <form className="waitlist-form" onSubmit={handleWaitlist}>
                <input
                  type="email"
                  placeholder="your@email.com"
                  value={email}
                  onChange={e => setEmail(e.target.value)}
                  required
                  className="waitlist-input"
                />
                <button type="submit" className="btn btn-primary">Join waitlist</button>
              </form>
            )}
            <p className="waitlist-note">No spam. Just early access updates.</p>
          </div>
        </div>
      </section>

      {/* ===== FAQ ===== */}
      <section className="faq section">
        <div className="container">
          <div className="section-label">FAQ</div>
          <h2 className="section-title">Questions &amp; answers</h2>
          <div className="faq-list">
            <div className="faq-item">
              <h3>Is this a full video editor?</h3>
              <p>No. Cam Caddie is purpose-built for golf content. It handles overlays, tracers, and golf-specific workflows — not general-purpose timeline editing. Think of it as the golf layer on top of your footage.</p>
            </div>
            <div className="faq-item">
              <h3>Does the shot tracer work automatically?</h3>
              <p>The first version uses a semi-automatic approach: you tap the ball at impact and at landing, and Cam Caddie draws a smooth, broadcast-style arc. It's fast, reliable, and looks great. Full automatic tracking is on the roadmap.</p>
            </div>
            <div className="faq-item">
              <h3>What devices will it support?</h3>
              <p>We're starting with iOS (iPhone and iPad). Most golf creators shoot and want to edit on Apple devices. Other platforms will follow.</p>
            </div>
            <div className="faq-item">
              <h3>Does it need internet to work?</h3>
              <p>All video processing happens on your device. No cloud uploads, no waiting, no per-export costs. Your footage stays on your phone.</p>
            </div>
            <div className="faq-item">
              <h3>How is this different from existing shot tracer apps?</h3>
              <p>Tracer apps do one thing — draw a line on a ball. Cam Caddie is a complete golf content workflow: round setup, hole-by-hole editing, scorecards, overlays, templates, and export. The tracer is one feature, not the whole product.</p>
            </div>
            <div className="faq-item">
              <h3>What's the relationship to Chip Putt Putt?</h3>
              <p>Cam Caddie is part of the Chip Putt Putt family of golf products, alongside Rules Caddie and Caddie Live. Same brand, same team, same commitment to making golf tools that are actually useful.</p>
            </div>
          </div>
        </div>
      </section>

      {/* ===== Footer ===== */}
      <footer className="footer">
        <div className="container footer-inner">
          <div className="footer-brand">
            <div className="nav-logo">
              <span className="nav-logo-icon">C</span>
              <span className="nav-logo-text">Cam Caddie</span>
            </div>
            <p className="footer-tagline">Golf video, made simple.</p>
          </div>
          <div className="footer-links">
            <div className="footer-col">
              <h4>Product</h4>
              <a href="#how-it-works">How it works</a>
              <a href="#waitlist">Join waitlist</a>
            </div>
            <div className="footer-col">
              <h4>Caddie family</h4>
              <span>Rules Caddie</span>
              <span>Caddie Live</span>
              <span>Cam Caddie</span>
            </div>
          </div>
          <div className="footer-bottom">
            <p>&copy; {new Date().getFullYear()} Chip Putt Putt. All rights reserved.</p>
          </div>
        </div>
      </footer>
    </div>
  )
}
