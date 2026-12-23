# 1.1.11 store changes (proposed 2026-12-22, text sent to App Store 1.1.11 on 2026-12-22; Play text not sent)

Goes with the new icon. Builds on `store/aso-2026-12.md` (branch `grow/web-app-door-and-rate-link`), adding rank data.

## What the ranks showed (US, Apple's public search API, top ~90 apps per term)

- 25 of the searches checked are fully covered by words already in our name, subtitle or keyword field. Emojio appears in one: "emoji music maker" (#2), the exact phrase in its name.
- Of 138 top-ten apps with under 50 ratings, 109 have the distinctive search word in their name. At our size, name and subtitle earn ranks; the keyword field alone hasn't.
- Weakest fields that fit the app (median ratings of the top ten): draw music 0, music doodle 0, animal piano 4, doodle music 4, chiptune 8, step sequencer 13, paint music 44.
- Out of reach: music maker, beat maker, song maker, easy music maker (tops of 100,000+ ratings).
- Play: #1 for "emoji music" and "emoji music maker", #5 for "emoji song maker". Leave the title alone.

## Copy

| Field | Now | Proposed |
|---|---|---|
| App Store name | Emojio: Emoji Music Maker | no change |
| App Store subtitle (26/30) | Easy Song & Beat Composer | Paint a Song in 10 Seconds |
| App Store keywords (96/100) | sticker,toy,doodle,melody,piano,drum,rhythm,loop,beginner,tune,instrument,sequencer,midi,family,game | draw,doodle,easy,beat,composer,kids,melody,piano,drum,step,sequencer,loop,toy,family,game,animal |
| Play title | Emoji Music Maker – Emojio | no change |
| Play short description (74/80) | Make music with emoji: a song & beat maker for kids, families and beginners | Paint a song with emoji in 10 seconds. Easy music maker, no music reading. |

The subtitle is shared with the Mac app. "10 seconds" is true: Random, then Play. English only; other languages follow if it works.

## Judging it

Recheck 28 days after release with bp-tools `aso/app_store_ranks.py store/1.1.11/aso-terms.json`. Success is a top-50 place for any of paint music, draw music, doodle music or animal piano, with "emoji music maker" still in the top 3.
