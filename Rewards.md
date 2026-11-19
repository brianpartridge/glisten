# Rewards

Kids earn tokens by brushing. Tokens are spent in the Rewards Shop to buy badges and practical items like the Streak Keeper.

**Implementation status**: token earning, the ledger, the Rewards Shop, and the Streak Keeper are implemented. Badges are a design only; no code exists for them yet.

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

Accessible by tapping the token balance on the profile detail screen. Presented as a sheet, no parental gate. Shows each `RewardItem` with its cost, description, and a per-item availability line. Tapping an available item shows a confirmation with the cost and remaining balance; ineligible items are disabled and explain why ("Need 12 more tokens…", "No streak to save right now.").

Catalog lives in `RewardItem` (GlistenCore). Shop logic lives in `RewardsShopViewModel`.

## Streak Keeper

**Cost**: 50 tokens

**Purpose**: Completes the most recent missed day so a lost streak reconnects to the present.

**Eligible when** (`StreakKeeperCalculations.opportunity`):
- Walking back from the start of the current run (today if complete, otherwise yesterday) finds exactly one incomplete day — the gap. If there is no current run, the gap is yesterday.
- The day before the gap is complete (there was a streak to save).
- Two or more consecutive missed days are not repairable with a single Streak Keeper.

**Effect**: Inserts 1 or 2 synthetic `BrushingEvent`s (`isStreakKeeper: true`) on the gap day at 8am / 8pm — whichever slots are needed to reach the daily goal, avoiding the slot nearest an existing brush. Deducts 50 tokens in a single ledger entry linked to the first synthetic event. Everything happens in one DB transaction with eligibility and balance re-checked inside it.

**Messaging**: The shop offers to "Save your N-day streak" where N is the length of the broken streak. On success the restored streak length (N + 1 + current run) is shown, and the profile screen re-runs its milestone celebration.

**History display**: Streak Keeper events appear in brushing history with a shield SF Symbol and the label "Streak Keeper" instead of a photo thumbnail. Deleting a synthetic event does not refund tokens.

## Badges (not implemented)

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
