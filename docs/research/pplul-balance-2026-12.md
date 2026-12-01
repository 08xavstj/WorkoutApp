# Push / pull / legs / upper / lower: is every muscle trained evenly? (1 December 2026)

Asked by the owner, who also felt arms were short on push, pull and upper days and asked for forearm work.

## Method

The planner was run for one week of push, pull, legs, upper (version A) and lower in a full commercial gym, with no history, at 45, 60 and 75 minutes. Sets are counted per muscle the way the app's weekly targets count them: a lift's main muscle 1, each helper 0.5 (`MuscleCoverage.muscles(for:)`). The yardstick is about 10 or more weekly sets per muscle for growth, with returns still rising past 20 (Schoenfeld, Ogborn & Krieger, J Sports Sci 2017; Pelland et al., Sports Med 2026), and each muscle at least twice a week (ACSM position stand 2026).

## What the week gave before (balanced style)

| Muscle | 45 min | 60 min | 75 min |
|---|---|---|---|
| Shoulders (front, side and rear together) | 17.5 | 22 | 26.5 |
| Biceps | 13 | 19 | 22 |
| Triceps | **10** | 17 | 21 |
| Quads | 11 | 17 | 20 |
| Hamstrings | 12 | 15 | 18 |
| Upper back | 12 | 14 | 18 |
| Lats | 10.5 | 12 | 14 |
| Chest | 11 | 12 | 14 |
| Glutes (helper only until 75 min) | 7 | 9.5 | 15 |
| Calves | 6 | 7 | 7 |
| Abs | 6 | 6 | 8 |
| Forearms | **0** | **2** | **2** |

Findings:

1. **Arms at 45 minutes.** One triceps lift on push day, one curl on pull day, and the upper day had a curl one week and a triceps extension the next, never both. Triceps were the least-trained upper-body muscle.
2. **Forearms had no lift of their own**: 0-2 sets, all as a helper in hammer curls.
3. **Every other big muscle reached about 10 sets or more at every length**, twice a week. Chest and lats are the lowest of them (12 at 60 minutes); the shoulder figure is three heads added together (side delts get 7-8 direct sets, rear delts 3-4).
4. **Calves and abs sit at 6-8 sets**, twice a week. Under the 10-set mark; left as they are (the abs finisher adds to abs, and a longer legs day adds calves), and said here rather than hidden.

## What changed

- **One more arm lift on push, pull and upper days over 30 minutes** (`WorkoutFocus.armLiftBonus`): a 45-minute push day keeps its second triceps lift, pull its hammer curl, and upper has both a curl and a triceps extension every week.
- **A forearm lift** (`MovementSlot.forearms`: dumbbell reverse curl, dumbbell wrist curl, cable versions) on pull and upper days from 60 minutes. No barbell version: an empty bar is too heavy for most people to reverse curl. No trial compares forearm exercises, so the choice is the app's.
- **The room comes from supersets, not from the big lifts.** In these sessions the small lifts pair up before any set is cut (`fit`, `pairSmallFirst`): paired sets of muscles that don't overlap keep the growth in about 40% less time (Iversen et al., Sports Med 2021). Without this, the 45-minute week lost a set from the bench, rows and pulldowns and chest and lats fell to 9-10.

## After (balanced style)

| Muscle | 45 min | 60 min | 75 min |
|---|---|---|---|
| Biceps | 17 | 18 | 22 |
| Triceps | **14.5** | 18 | 21 |
| Forearms | 1.5 | **7.5** | **9.5** |
| Chest | 10 | 12 | 14 |
| Lats | 10.5 | 12 | 14 |

The other muscles are within a set of the table above. Tests: `ArmWorkTests`.
