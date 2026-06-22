# Rewards

Kids earn tokens by brushing. Tokens are spent in the Rewards Shop to buy badges and practical items like the Streak Keeper.

## Token Earning

- +1 token per completed brush session
- +1 bonus token when completing the daily goal (2nd brush of the day)
- +1 bonus token for maintaining a streak on daily goal completion (streak ≥ 2)

**Range**: 1–3 tokens per session.

### Token Ledger

Token transactions are stored in a `tokenLedgerEntries` table rather than as a balance column on the profile. Each row records a credit (+) or debit (−) with its reason. The current balance is always derived as `SUM(amount)` for a given profile.

This append-only design makes future iCloud sync straightforward: rows from two devices merge cleanly by UUID primary key with no column-level conflicts on the profile row.

**Overdraft note**: If a user redeems a reward on two devices while offline, both debit rows are structurally valid. After sync the merged balance may be negative. The displayed balance is clamped to zero (`max(0, sum)`); the ledger itself is left as-is to preserve the full audit trail.

## Rewards Shop

Accessible from the profile detail screen. Shows available rewards with cost, description, and a Redeem button (disabled when ineligible or insufficient tokens).

## Streak Keeper

**Cost**: 25 tokens

**Purpose**: Inserts a synthetic brushing event for yesterday so the kid doesn't lose their streak after missing a day.

**Eligible when**:
- Yesterday has zero brush events
- The profile had an active streak through the day before yesterday (i.e., a streak was alive and yesterday broke it)

**Effect**: Inserts a `BrushingEvent` timestamped yesterday at noon, marked `isStreakKeeper: true`. Deducts 25 tokens. The streak is restored.

**History display**: Streak Keeper events appear in brushing history with a shield SF Symbol and the label "Streak Keeper" instead of a photo thumbnail.

## Badges

**Cost**: 15 tokens each

Badges are collectible items displayed as a grid on the profile detail screen. Each badge has a name, SF Symbol icon, and background color. A profile accumulates badges over time — the collection grows permanently and is never lost.

Badges are purchased from a rotating selection in the Rewards Shop (3 available at a time, refreshed weekly). The kid doesn't know which badge they'll get until after purchase — it's a surprise reveal.

**Visual treatment**: Circular background using the profile's tint color, white SF Symbol centered inside, subtle shine overlay.

### Badge Catalog

| Name | SF Symbol | Background |
|---|---|---|
| Sparkle Star | `star.fill` | Profile tint |
| Brush Boss | `crown.fill` | Profile tint |
| Cavity Crusher | `bolt.fill` | Profile tint |
| Bubble Champ | `bubble.fill` | Profile tint |
| Night Owl | `moon.stars.fill` | Profile tint |
| Early Bird | `sunrise.fill` | Profile tint |
| Streak Legend | `flame.fill` | Profile tint |
| Tooth Titan | `shield.fill` | Profile tint |
| Rocket Brusher | `rocket.fill` | Profile tint |
| Glitter Grin | `sparkles` | Profile tint |
| Rainbow Smile | `rainbow` | Profile tint |
| Super Brusher | `hand.thumbsup.fill` | Profile tint |

The rotating shop selection and weekly refresh cadence are seeded from the profile ID so siblings see different selections.

## Future Rewards (not in scope for v1)

- Avatar frames
- Name titles ("Sparkle Star", "Brush Boss")
- Profile color unlocks
- Alternate brushing music
- Premium reveal effect unlocks
