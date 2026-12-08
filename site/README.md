# sonnatracer.com

One static page whose only job is waitlist sign-ups. No build step: deploy this folder as it is
(Vercel project with `site` as the root directory).

## Waitlist

The form (`assets/waitlist.js`, shared by every page) posts to Sonna Golf's `join-waitlist` edge
function. The source is `sonna-tracer` from the home page and `sonna-tracer-guide-…` from a guide, so
sign-ups land in `launch_waitlist` beside the main site's and send the usual notice to the support
inbox. Nothing in Sonna Golf had to change for it. Count them with:

```sql
select source, count(*) from launch_waitlist where source like 'sonna-tracer%' group by source;
```

The function has no double opt-in yet (see the TODO at the top of it). The page promises one email
at launch and nothing else; keep to that until double opt-in exists.

## Pictures and the hero clip

Every traced frame and app screen on the page is real output, with made-up names and scores. Only the two scene photographs are generated.

| File | Made from |
|---|---|
| `assets/hero.mp4`, `hero-poster.webp`, `shot-card.webp`, `end-card.webp` | `make/hero.json` |
| `assets/group.webp` | `make/group.json` |
| `assets/scorecard.webp` | `make/card.json` |
| `assets/app-*.webp` | `app/screenshots/40`, `46` and `56` (`app-start` from `13` is no longer on the page) |
| `assets/og.jpg` | `make/og.swift` |
| `assets/film-setup.webp`, `closing-fairway.webp` | AI-generated scene photographs (step one and the closing sign-up). Neither shows the app or a traced shot. |

To redo the hero with a new clip, from `tracer/`:

```bash
./.build/release/camtrace trace <clip> --json out/site/clip.json
./.build/release/camtrace film ../site/make/hero.json --out /tmp/hero-full.mp4   # after pointing hero.json at the clip
swift ../site/make/encode.swift /tmp/hero-full.mp4 ../site/assets/hero.mp4 720 1280 1800000
swift ../site/make/frame.swift /tmp/hero-full.mp4 6.0 /tmp/poster.jpg && cwebp -q 80 /tmp/poster.jpg -o ../site/assets/hero-poster.webp
```

Keep the hero under about 3 MB: it plays on its own, muted, on mobile data.

## Guides

`guides/<slug>/index.html`, styled by `assets/guide.css`. Each answers one question people search
for and ends in the waitlist form. To add one: copy a guide folder, change the title, description,
canonical, the Article data in the head and the form's `data-source`, then add it to `sitemap.xml`
and to the Guides list under the questions on the home page.

## Search

The title, the description and the questions are written around what people type ("golf shot
tracer app", "how to add a tracer to a golf video", "best angle to film"). After changing a
question or an answer, run `python3 make/structured-data.py`: it rewrites the structured data in
the page head from the page itself.

"Shot Tracer" is another company's registered name. Use the phrase only in lower case, as the
ordinary description of what the app does, and never name them or compare against them.

## Before it goes live

- Add the site to Google Search Console and submit `sitemap.xml`.
- Point sonnatracer.com at the deployment and check `https://sonnatracer.com/assets/og.jpg` loads.
- The privacy and Impressum links go to sonnagolf.com. Check the privacy policy names this waitlist.
- Swap the button for an App Store badge once the app is out. The `#join` section and the dock are the only two places.
