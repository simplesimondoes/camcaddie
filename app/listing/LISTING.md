# Sonna Tracer: App Store listing

Character limits are App Store Connect's. Counts are checked by `python3 count.py` in this folder.

## Name (30)

Sonna Tracer

## Subtitle (30)

Golf shot tracer and scores

## Promotional text (170)

Good shots deserve an audience. Trace a single shot, a whole hole or your full round, and score in Sonna Golf to put every score on the video for you.

## Keywords (100)

ball flight,swing,video,reels,shorts,tiktok,youtube,scorecard,vlog,highlights,yardage,round,editor

## Description (4000)

Good shots deserve an audience.

Capture it. Trace it. Show your mates.

Sonna Tracer draws the ball's flight onto your golf clips and writes the hole, the club and the score on top. Film a single shot for a Reel, play a hole for a Short, or keep every hole for one video of the round for YouTube.

ONE SHOT, ONE HOLE OR THE WHOLE ROUND
- A single shot: trace it, add the club and the distance, share it.
- A hole: add each shot in order, say what it took, and get one video with the result on the end.
- A round: every hole you finish is kept, and they join into one video that closes on the full scorecard.

SCORES FILL THEMSELVES IN WITH SONNA GOLF
Score your round in Sonna Golf and link it. There is nothing to type:
- The course and the name of the round
- The hole, its par and its length
- Your score against par and how many holes you have played
- The score of everyone in your group on the video
- What each hole took, for the result card
- The full scorecard to close the round video
Not scoring with Sonna Golf? Type the details in yourself. It works on its own too.

HIGHLIGHTS AND CLIPS
- Star your best shots as you go, and post them as one short highlights video.
- Add clips that are not shots: the walk up, the celebration, the banter.
- Trim each hole of the round video, drag them into order, and add the range or the 19th.

FOR SOCIAL OR LONG FORM
Film upright for Reels, Shorts and TikTok, or wide for YouTube. The line, the scores and the cards fit themselves to the shape of the clip.

BROADCAST TOUCHES
- The shot length counts up as the ball flies.
- Zoom in on the landing spot in a circle as the ball comes down.
- A shot card with the shot number, club and distance.
- Up to four players, each with their own line colour and score.
- Colour looks for the whole video: Natural, Vivid, Golden hour, Black and white.

THE LINE, YOUR WAY
The app listens for the strike and follows the ball. When the ball cannot be followed, draw the line yourself: mark the strike and the landing, then set the height, the curve and the time in the air. Turn the line off for putts and chips, or for any shot you like.

NO LAUNCH MONITOR
Film from behind the player with the phone kept still, or pick clips you already have in Photos or Files. Everything is made on your phone. If you link a Sonna Golf round, the scores are fetched and nothing else is sent anywhere.

FREE, WITH TRACER PRO FOR MORE
Tracing shots and sharing hole videos is free, with the Sonna Tracer logo. You can make and watch a round video for free too. To save or share it, take Tracer Pro or a Round Pass:
- Tracer Pro: every round video, all colour looks, and the logo off. Monthly, or yearly with 7 days free.
- Round Pass: unlock one round video. One payment, no subscription.
Subscriptions renew automatically unless cancelled at least 24 hours before the end of the period. Manage or cancel them in Settings.
Terms: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Privacy: https://sonnatracer.com/privacy

## Screenshots (6.9 inch, 1320 x 2868)

In `screenshots/` (and `screenshots-6.3/` at 1206 x 2622), in this order. Since 1.2 in the Sonna Tracer
look (`brand/brand-guidelines.md`): deep blue and ice slides in turn, a dotted label, the second line in
the accent, Inter Tight throughout, Apple's iPhone frame, 9:41.

| # | Label | Headline | Shows |
|---|---|---|---|
| 1 | Golf shot tracer | Good shots deserve *an audience.* | Traced drive with banner and card |
| 2 | Shot · Hole · Round | One shot, one hole *or the whole round.* | The hole list |
| 3 | With Sonna Golf scoring | Your scores, *already on screen.* | Home with a linked Sonna Golf round |
| 4 | Social or long form | Upright for Reels. *Wide for YouTube.* | A wide video and an upright one |
| 5 | Like on TV | Yards count up. *Landings zoom in.* | Counting yardage and the landing circle |
| 6 | Draw it yourself | Lost the ball? *Draw the line.* | Draw step 3 |
| 7 | Round complete | Finish on *the full scorecard.* | The round scorecard over a shot from the round (the putt on 17) |
| 8 | Highlights | Star your best. *Post the reel.* | Highlights with three starred shots |
| 9 | Your round, your cut | Cut the round *your way.* | The round video editor: a trimmed range clip, hole 17, drinks at the 19th |

For 1.2 (12) slides 2 and 3 were recaptured from the tabbed app (Trace, Round, Videos) and slides 8 and 9
added. The build 9 set is kept in `old-1.2-build9/`. The demo round needs the app's own settings file
copied into its container (`simctl spawn defaults` writes the simulator's shared domain, not the app's).

Every frame and screen is real app output with made-up names and scores. For 1.2 the whole set was redone in blue: the engine frames re-rendered with the new overlay, the app screens captured from the restyled app (screenshots 263 to 265), the composer recoloured. Slides 1, 5 and 7 were redone for 1.0 with the Sonna Tracer logo: the drive by `camtrace film`, the scorecard by `camtrace scorecard --background` at the phone screen's shape. The video frames were
rendered by the engine at the phone screen's own shape (clips cropped first with `crop.swift` /
`cropv.swift`), so they fill the screen with the banner and cards laid out for it.

Apple's frame is not in this repo and must never be: Apple's licence lets it be used in these
images but not passed on. `compose.swift` reads it from `~/Developer/apple-design-resources/bezels`.

## App Review notes (4000)

Sonna Tracer draws a golf ball's flight onto a video and adds the hole, the club and the score. Everything runs on the device; no account is needed to use it.

TO TRY IT
1. Trace tab: tap From your photos or From Files and pick a golf clip filmed from behind the player. The app finds the strike by its sound and draws the ball's flight. If it picks the wrong moment, scrub to the strike and show it. You can also draw the line by hand from the shot menu.
2. Pick several clips at once to film a hole, or open it from the Round tab. Tap Finish the hole, enter the number of shots, and the hole video is made with the result card at the end. Share or save it.
3. Round tab: finished holes join into one round video that ends on the standings and the scorecard. Shots starred along the way make the highlights video. Everything made is kept in the Videos tab.

SIGN-IN (OPTIONAL)
Sign-in is only for Connect to Sonna Golf, our scoring app, which fills in the course, the hole and the scores. It opens Sonna Golf's sign-in page in Apple's secure web sheet, then lists the rounds of that account. The demo account above has a round with scores, so the hole and the scores appear on the video once a round is picked. Everything else works without signing in.

IN-APP PURCHASES
Free: tracing shots and sharing hole and single-shot videos, with the Sonna Tracer logo on the video. A round video can be made and watched for free; saving or sharing it needs Tracer Pro (monthly, or yearly with a 7 day free trial) or a Round Pass (one round video, consumable). Tracer Pro also takes the logo off and unlocks the colour looks. Restore purchases is on the paywall.

The app uses the camera and microphone to film shots, and the photo library to save finished videos. Clips are picked with the system photo picker.

## What's New (1.2)

A fresh look, and more ways to tell the story of your round.

- Three tabs, Trace, Round and Videos, so you are always one tap from home.
- Highlights: star your best shots as you play, then post them as one short video.
- Clips that are not shots: add the walk up, the celebration or the banter to a hole.
- Your round, your cut: trim each hole, drag them into order, and add the range or the 19th.
- Type the course in yourself, or fill it all from your Sonna Golf round.
- A new icon and a fresh blue look, as part of the Sonna family.

Good shots still deserve an audience. Go on. Show the group chat.

## What's New (build 0.1 (3))

The round video now ends on the standings and the full scorecard, over a shot from your round, your own photo or Sonna green. Tracer Pro and the Round Pass arrive: make and watch your round video for free, then unlock it to save and share. In TestFlight, purchases use Apple's sandbox and cost nothing.

## What's New (build 0.1 (2))

New shot menu: turn the line off, replace the clip, zoom on the landing. The shot length counts up with the ball. Draw the line with the time in the air and fine arrows. Colours fixed for HDR clips, plus four looks.
