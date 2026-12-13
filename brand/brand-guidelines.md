# Sonna Tracer brand guidelines

How Sonna Tracer looks and sounds, in the app (`app/`), the video overlay (`tracer/Sources/CamTraceKit`) and
the site (`site/`, sonnatracer.com). If this document and the code disagree, fix one of them in the same change.

Status: agreed 13 Dec 2026. Mark B ("the traced ring"), the blue palette, and the light and dark lock-ups.

## 1. Where Tracer sits

Sonna Tracer is one of the Sonna family of golf products. Every Sonna product shares the rings geometry, Inter
Tight, the layout language and the voice, and owns its own palette and its own signal on the rings.

| Product | Line | Palette and signal |
|---|---|---|
| Sonna | Everything for your game. | Master brand, sonna.golf |
| Sonna Scoring (today's Sonna Golf) | Golf is better together. | Forest and lime, a red dot |
| Sonna Fitness | Fitness for golfers with better things to do. | Charcoal and orange, a progress arc |
| **Sonna Tracer** | **Good shots deserve an audience.** | **Deep and electric blue, a traced ring** |
| Sonna Travel | | Lime plane |
| Sonna+ | Everything for your golf. | Membership, not yet on sale |

The shared principles here follow Sonna Fitness's guidelines (the Banked repository, `docs/brand-guidelines.md`).
Tracer links to its siblings only once they are public, and depends on none of them. Sonna Core (shared accounts
and memberships) and Sonna HQ are future projects and are not part of Tracer today.

## 2. Names and lines

| Use | Text |
|---|---|
| Product name | **Sonna Tracer**. Two words, title case, in running text. |
| Paid tier | **Tracer Pro**. One-off unlock: **Round Pass**. |
| Primary headline | **Good shots deserve an audience.** |
| Strapline | **Capture it. Trace it. Show your mates.** |
| Positioning | Sonna Tracer makes it easy for everyday golfers to make impressive, shareable golf videos. It is not sold as a professional editing tool. |

"SHOT TRACER" in capitals is another company's trade mark. Use "shot tracer" only in lower case, as a
description ("a golf shot tracer app"), never as a name.

## 3. Logo

**The mark** is the Sonna rings, exactly as Sonna Golf draws them in a 100 unit box: rings of radius 42 and 32,
5 units wide, at 25% and 55% opacity, and a solid disc of radius 20. Tracer's signal replaces Golf's red dot: the
**outer ring traced as a ball flight** in electric blue, from 150° (low on the left) over the top to 315° (the
family's signal spot, top right). It tapers from 1.6 units at the strike to 6.4 at the ball, and ends in a ball of
radius 7. In the app icon, the flight carries a soft glow (the tracer look); everywhere else it is flat.

**The lock-up** is the mark, then SONNA TRACER in Inter Tight ExtraBold, with TRACER in the accent. SONNA is
Sonna Golf's own outlined path data (`brand/source/sonna-wordmark.svg`), never retyped. TRACER is outlined from
the same font at the same size and 0.04 em tracking. The proportions copy Sonna Golf's lock-ups: horizontal
320 px high with a 240 px mark; stacked with a 300 px mark over the words.

| Ground | Rings and SONNA | Flight and TRACER | Files |
|---|---|---|---|
| Light (white, ice) | deep `#142D49` | accent text `#1F6FB8` | `*-ink.svg` |
| Dark (deep, photos) | ice `#F0F6FF` | electric `#60B9FF` | `*-paper.svg` |

Usage:
- Never edit the exported pictures by hand. Change `brand/make-brand.swift` and run it again (section 9).
- Clear space: at least the mark's inner disc (20% of the mark) on every side.
- Minimum size: the mark at 16 px; the lock-up at 14 px cap height.
- Don't recolour the rings per screen, put the mark in a box of another colour, stretch, outline, shadow or rotate
  it, or set the name beside it in another font. The one shadow allowed is the soft drop under the logo in
  exported videos, where it sits on moving pictures.

## 4. Colour

### 4.1 Brand colours

| Name | Hex | Role |
|---|---|---|
| Deep blue | `#142D49` | Primary. Text on light, the dark ground, the icon ground. |
| Electric blue | `#60B9FF` | Accent. The flight, the one filled action per screen, accents on dark. |
| Ice white | `#F0F6FF` | The light soft ground; text on deep. |
| Slate blue | `#6484A5` | Supporting. Borders, disabled things, large type. **Not body text** (3.6:1). |

### 4.2 Working tokens

App: `app/Tracer/Theme.swift` (`Sonna.*`). Site: `site/assets/brand.css`. Overlay: the constants at the top of
`CamTraceKit/Overlay.swift`. Contrast is WCAG 2 ratio against the ground named.

| Token | Light | Dark | Role | Contrast |
|---|---|---|---|---|
| `paper` | `#FFFFFF` | `#142D49` | Page ground | |
| `paperSoft` | `#F0F6FF` | `#1D3D60` | Raised flat surfaces, rows, chips | |
| `line` | `#DCE6F2` | `#2C4E73` | Hairlines | |
| `ink` | `#142D49` | `#F0F6FF` | Text | 14.0 on white, 12.9 on ice; 12.9 on deep, 10.2 on raised |
| `inkSoft` | `#2B4566` | `#D3E0EE` | Body text, softer | 9.0 on ice; 10.4 on deep |
| `inkMute` | `#536F8E` | `#9AB0C7` | Secondary text | 4.8 on ice, 5.2 on white; 6.3 on deep, 5.0 on raised |
| `signal` | `#60B9FF` | `#60B9FF` | The one filled action, with `signalInk` on it | 6.6 |
| `signalInk` | `#142D49` | | Text on the signal fill | |
| `signalText` | `#1F6FB8` | `#60B9FF` | Blue text, links, thin blue lines on light | 4.8 on ice, 5.2 on white; 6.6 on deep |
| `slate` | `#6484A5` | `#6484A5` | Borders and disabled only | 3.6 |

Electric blue on white or ice is 2.0:1: never use it for text or thin lines on light grounds. Use `signalText`.

### 4.3 What the palette never touches

- **Trace line colours.** The lines drawn over a shot stay lime, pink, sky blue and amber, one per player
  (`tracerColours` in `Overlay.swift`). They are the user's content, not the brand.
- **Semantic colours.** Errors, destructive actions, warnings and success keep the system red, orange and green.
  The accent never stands in for them.
- **Photos and video.** Footage is never tinted.

### 4.4 Appearance

The app is light (`UIUserInterfaceStyle` Light). Surfaces that are dark on purpose (the Home hero, full-screen
playback, the launch screen) use the dark values. A full system dark mode is not built.

## 5. Typography

- **Inter Tight** everywhere: the app's text, the overlay drawn into videos, the site. In the app it comes from the
  fonts bundled with CamTraceKit (Medium, SemiBold, Bold, ExtraBold), registered at launch by
  `registerBrandFonts()` and used through `Font.sonna(size, weight)`. Regular is not bundled, so regular text is
  set in Medium. The site self-hosts the same files.
- Never a font CDN (no Google Fonts).
- Headlines: Bold or ExtraBold, tight tracking. Labels: SemiBold, upper case, open tracking.
- App text sizes are fixed, as they were before the restyle; following the phone's text size (Dynamic Type) is
  separate work.

## 6. Tone of voice

Sonna's shared personality: confident but understated, friendly and conversational, slightly cheeky British humour,
short and clear, passionate about golf without taking ourselves too seriously. No corporate jargon, no exaggerated
claims, no exclamation marks in banter.

**Use humour selectively.** These stay plain and unambiguous, with no jokes: instructions, accessibility labels,
permission prompts, processing and export errors, purchase terms, privacy and legal text.

Lines that fit Tracer, for the right moments:

| Moment | Line |
|---|---|
| Sharing a shot | "Go on. Show the group chat." |
| A good shot saved | "That one's worth keeping." |
| A clean strike | "Looked good off the club." |
| The finished video | "Almost professional." |
| Videos | "Your shot. Your highlight reel." |
| An empty Videos list | "Some shots deserve a replay." |
| Posting | "Well, that's going on Instagram." |

In the app today: the empty Videos list opens with "Some shots deserve a replay.", and saving a single shot offers
"to save to Photos or show the group chat." Everything else was already in voice and was kept.

## 7. Messaging hierarchy

1. Headline: *Good shots deserve an audience.*
2. Strapline: *Capture it. Trace it. Show your mates.*
3. How: film from behind, pick the clip, the ball's flight is drawn and the hole, club and score are written on.
4. With Sonna Golf: link the round and the scores fill themselves in.
5. Price: free with the logo on the video; Tracer Pro or a Round Pass for more. Never "unlimited", never ratings or
   counts we cannot show.

## 8. Accessibility

- Every text and token pairing in section 4.2 is at least 4.5:1, except slate, which is for borders and large type
  only. Indicators such as a selected outline use `signalText` on light grounds (3:1 or better).
- Accessibility labels describe what is there in plain words, with no jokes.
- The app's controls keep their 44 point minimum and their system behaviours (VoiceOver, Reduce Motion, the
  autoplay setting for the Home clip).

## 9. Assets and how they are made

Everything is drawn by one script from the geometry above:

```bash
swift brand/make-brand.swift            # every production asset
swift brand/make-brand.swift concepts   # the review sheet of the two proposed marks, for the record
```

| Output | Where |
|---|---|
| Marks, light and dark (SVG, 512 px PNG) | `brand/assets/sonna-tracer-mark-{ink,paper}.*` |
| Horizontal and stacked lock-ups, light and dark (SVG, @2x PNG) | `brand/assets/sonna-tracer-lockup-*` |
| App icon (SVG, 1024 px PNG with no alpha, for the App Store) | `brand/assets/sonna-tracer-icon*`, `app/Tracer/Assets.xcassets/AppIcon.appiconset` |
| Social profile pictures, 400 and 1080, dark and light | `brand/assets/social/` |
| Launch screen mark and colour | `app/Tracer/Assets.xcassets/LaunchMark.imageset`, `LaunchBackground.colorset` |
| App accent colour | `app/Tracer/Assets.xcassets/AccentColor.colorset` |
| Favicons (SVG, ICO, 32), touch and header icons, site lock-ups | `site/assets/`, `site/assets/brand/` |

Drawn by code elsewhere, from the same geometry and colours:
- The logo in exported videos and the overlay graphics: `CamTraceKit/TracerMark.swift`, `Overlay.swift`.
- The site's share image: `site/make/og.swift`.
- The Home clip in the app (`app/Tracer/hero.mp4`): rendered by `camtrace film site/make/hero.json` from the
  original clip, then `site/make/encode.swift` at 720 by 1280, 1.9 Mbit/s.

Review sheets and before-and-after exports go to `brand/out/`, which is not committed (the exports are of real clips).
App Store screenshots use licensed device frames and are kept out of git (`app/listing/`).
