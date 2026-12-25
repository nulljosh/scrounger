# Scrounger roadmap

> Priority tier 1 (2026-10-17): live blocker, work first. Order: live blockers, ship pushes, active features, portfolio, exploratory. See ~/Documents/Code/LOOP-HANDOFF.md.

Classifieds browser over Craigslist's undocumented JSON API.
Plan: `~/.claude/plans/magical-noodling-candy.md`.

## Open
- [ ] OfferUp reviews complain about off-platform scam redirects and bans with
      no recourse. Scrounger (browser, no payments) sidesteps that class of
      complaint entirely — worth a line in store copy once listed.
      photo grid has no watch story and no visionOS-specific affordance.

## Notes
- Live at scrounger.jaybulb.com. Serve and share that, never the pages.dev URL.
- `sapi` ignores User-Agent completely, so native needs no disguise and no server.
- `cc` is ignored upstream; any page size but 360 is rejected.
- Posting bodies are stranger-authored HTML. Both decoders strip them to plain
  text; nothing may ever render them as markup.
- Craigslist does **not** block Cloudflare egress, verified against the live
  deployed Worker.
- Nothing ships under Craigslist's name. They hold the mark and have sued
  third-party clients before.

## TUI pilot (2026-09-05)
- `curbside-tui` SwiftPM target (SwiftTUI). `swift build && ./.build/debug/curbside-tui "bike" vancouver` reuses CraigslistAPI.swift as-is, same client the native apps use. Needs a real TTY.

## Ingested 2026-10-05

## Ingested 2026-10-16
  - 2026-10-21 check: iOS 1.0.0 is PREPARE_FOR_SUBMISSION with submission a5b53544 UNRESOLVED_ISSUES (rejected 2026-10-05 under 4.3 spam + 4.2.6; the nine-question reply went out 2026-10-05 18:00, no resubmit). Blocked on Joshua: `asc web auth login` (2FA) so `asc web review show --app 6809031662` can read whether Apple answered.   - 2026-10-26 recheck: `asc web review show` still fails, Apple sign-in returns 503/throttled and asc will not retry before 12:20Z; still needs Joshua to run `asc web auth login` once the throttle clears.
  Never resubmit unchanged; if Apple holds the line, it needs real new iOS-only features first.

## Ingested 2026-10-17

## Ingested 2026-10-25

## /mobbin gap matrix (2026-10-28)
Compared against OfferUp, Facebook Marketplace, Craigslist, Mercari, Kijiji, Poshmark, Gumtree and Vinted (App Store sheets).
Skipped: chat, payments, seller profiles, shipping (Scrounger is a browser, not a market).

| Gap | Who has it | Size | Status |
|---|---|---|---|
| House UI: capsule controls, rounded photo cards, light and dark | all | S | done 2026-10-28 (web) |
| Hide repeat reposts in results | OfferUp, Marketplace | S | done 2026-10-28 (web), 2026-12-24 (iOS, macOS code, not yet run on a device) |
| Category chips under search instead of a select | OfferUp, Marketplace, Vinted | S | done 2026-10-28 (web, iOS, macOS; KMP has no category UI yet) |
| Share a listing (native share sheet) | all | S | done 2026-10-28 (web, iOS, macOS) |
| Recently viewed row | Mercari, Petco, Marketplace | S | done 2026-10-28 (web, iOS, macOS) |
| Saved searches with "new since last look" counts (up to 5, checked on load) | OfferUp, Mercari, Kijiji | M | done 2026-10-28 (web, iOS, macOS) |
| Map view of results (static OSM tiles on web, MapKit on iOS and macOS; pins open the listing) | Marketplace, Kijiji | M | done 2026-10-28 (web, iOS, macOS) |
| Price drop badge on saved items (plus "No longer listed" when a post is taken down) | Mercari, Poshmark | M | done 2026-10-28 (web, iOS, macOS) |
| One-word store name (Scrounge was taken, now Scrounger everywhere) | - | S | done 2026-10-28 |

## Ingested 2026-10-30

## Ingested 2026-11-06
- [ ] Scrounger: needs better UI/UX. QA apps (macOS was approved). Name, brand kit and landing are already done.

## UI/UX QA pass (2026-11-06, no code shipped)

Measured on the live web app (headless Chrome, 1280 and 390 wide, light and dark). No horizontal scroll, and no console errors on load, search, detail or empty results. Open gaps, all small:

| Gap | Where it hurts | Size | Status |
|---|---|---|---|
| Phone header is 437px before the first card (72px tagline, controls wrap into 5 rows). Put the secondary buttons in one scrolling row and hide the tagline under 600px | web phone | S | done, 1.1.0 |
| Detail on phone is a centred dialog with a ~150px lead photo. Make it a bottom sheet with a full-width lead photo | web phone | S | done, 1.1.0 |
| Grid goes blank while searching ("Searching..." text only). Show plain grey placeholder cards until results land, clear them on error | web, iOS, macOS, KMP | S | done, 1.1.0 |
| Empty result says only "No results." Add the next step (broaden the words or try another city). Same string in iOS, macOS and KMP | web, iOS, macOS, KMP | S | done, 1.1.0 |
| Desktop sticky header is 253px tall with the tagline. Collapse to one row once the page scrolls | web desktop | S | done, 1.1.0 |

1.1.0 (2026-12-18) closed all five: phone header 437px to 301px, the desktop header 253px to 73px once scrolled, the detail a bottom sheet on phones, grey placeholder rows on every platform while a search runs, and "No results. Try fewer or broader words, or another city." everywhere. Compared the same day with the App Store screens of OfferUp, Facebook Marketplace, craigslist, Kijiji, Mercari, Depop and VarageSale: their search screens lead with the query and a row of filter chips, which Scrounger now matches on a phone. The service worker cache (web/sw.js, scrounger-v4) must be bumped with any app.js or app.css change.

### iPhone and Mac code review (2026-12-22, read only, not run on a device)

- Mac: picking a second listing kept the first one's photos and text. Report or Block could close the window. Both fixed in code.
- iPhone: going back from a listing searched again, and leaving mid-search could show an error. A search from Siri or Shortcuts could cancel itself. Filter boxes had no names. All fixed in code.
- Both: a failed search now offers "Try again", and a listing with no price says "No price".
- Both (2026-12-24): an open listing can be saved or removed with a star, and a running search no longer covers the Saved list. iPhone: the filters sheet has a Close button. In code, not yet run on a device.
- Both (2026-12-24): a failed "Best deals" search now says what to do, not that data could not be read. In code, not yet run on a device.
- [ ] Still to do: build both apps and walk through search, filters, detail, report, block, saved and map on a real iPhone and Mac.

## Stashed 2026-11-07
- [ ] Next App Store version: the Mac 1.0.0 support and marketing URLs still point at curbfind.heyitsmejosh.com (heyitsmejosh.com lapsed, the link is dead; App Review can reject on it). Set both to https://scrounger.jaybulb.com in the new version's localizations. Live versions cannot be edited.

## Ingested 2026-11-08

## Ingested 2026-11-13

## Ingested 2026-11-16
- [ ] (Note "Curbfind", the old name) Why is Apple rejecting the iOS counterpart? Also the name sucks, fix it.
- [x] (Note "Scrounge") Icon needs to match the website. It is blue now, like the site: a white price tag with a yellow one behind it. The apps pick it up in their next version.

## Ingested 2026-11-29
- [ ] Needs thorough testing: posts loading, relevant/real/accurate/organized
- [ ] Still needs a better name (was Curbfind)

## Ingested 2026-12-17
- [ ] (Note "Scrounger and sighting") App names only, no detail. Question: what was wanted?
- [ ] (Note "Muse") Once Muse can be directed with Claude, post some things on Facebook Marketplace, then there and on Scrounger. Details in the labs roadmap.
