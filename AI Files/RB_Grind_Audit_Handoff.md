# Handoff — post-audit follow-ups

Written 2026-08-19, at `eb78bc7`. An external read-only audit of the repo
(1 High, 10 Medium, 7 Low) was triaged against the actual engine; the two
findings that made the app disobey its own settings are fixed and pushed.
This file carries what's left.

---

## Already done — don't redo

`f7a255a` **Engine: enumerator drift + switch-up range**

1. `enumerateVariants` kept the "absent" case for probabilities the generator
   forces. Two separate bugs under one roof: the plain Fakie In / Rewind Out
   sliders never dropped `false` at 100%, and the six population-scaled
   sliders (Topside / Negative / Rough / Tough / Christ / Antichrist) compared
   the **raw** slider against 100 while `generateTrick` rolls the **scaled**
   one — so a 60% slider that normalizes to 100% was always-on when
   generating and still optional when enumerating. Hide Landed then "fell
   back" to a variant that can't be rolled instead of reporting the pool
   complete. Fixed by hoisting the fraction scaling to module scope
   (`modFracs` / `effPct`) so both readers share one definition, and routing
   every enumerated probability through `optsP`.
2. `generateChain` picked grind 2 from the whole pool and clipped the
   transition degree afterwards, falling back to 0/90 when the family pair had
   nothing legal in range. With Switch-Up Spin pinned to 180, **975 of 2000**
   chains came out at 90. Fixed by picking grind 2 only from a family that has
   a legal degree in range; when neither family is reachable, there's no chain
   and the caller reports an empty pool the way it already did.

`eb78bc7` CLAUDE.md's slice boundary refreshed — the extraction grew 38 lines,
so it's now `grind_engine.js` 1–1340 ≡ `rb-trick-gen-v4.jsx` 3–1342.

---

## Resolved by Jim — both controls removed

Ruling (2026-08-19): **remove both, they're leftovers.** Done — see the commit
below. Kept here so nobody re-adds them thinking they were an oversight.

### "Special Names First" — iOS toggle removed

It changed the displayed name zero times in 4000 generated tricks: every
generator-valid trick takes the `v3Valid` branch in `computeDisplay`, where
`main = buildTech()` unconditionally, and the flag only reached `sub`, which
the iOS UI never renders. The toggle and its now-empty "Display" section
header are gone from `FilterSheetView`.

`specialFirst` **stays** in `Filters` and in the filters object — it is NOT
dead there: the bridge passes it into `computeDisplay`, and the web app still
renders `sub`. Only the iOS control went away.

### Switch-Up "Rewind" — removed end to end

`generateChain` rolled it into `transitions[0].rewind` and nothing ever read
it; naming and `chainLanding` both read `last.exit.rewind`, which is the
separate Rewind Out slider. Genuinely dead, so it came out everywhere: the
iOS slider, the web app's slider, the roll in `generateChain`, the `rewind`
key on the transition, `suRewind` in both filter defaults, and the Swift
`Filters.Spins` field plus its two call sites.

Old saves that still carry `"suRewind":40` are harmless — `nativeMergeFilters`
spreads saved over defaults and Swift ignores unknown keys on decode.

## Done — the two small fixes

### 3. `nativeProgAction` malformed-payload guard — fixed

`__parse` turns malformed JSON into `{}`, and `nativeProgAction` was the only
list mutator with a permissive `(P.lists && P.lists.landed) || []` guard — so it
answered a garbage payload with a successful-looking
`{"landed":[],"working":[],"skipped":[],"progSkip":[]}` that `applyListsResult`
then persisted over the real lists. It now validates the payload and returns
`{"error":"bad-payload"}`, mutating nothing.

Swift got a second layer: `applyListsResult` returns a `Bool`, refuses any
result carrying an `error`, and refuses an all-empty replacement of all four
lists while holding **more than one** entry. The "more than one" matters —
every action moves at most a single entry, so going from 2+ to all-empty can't
be a real user action, while going from exactly 1 to empty legitimately is
(unmarking your last tile). `resetAll()` doesn't route through here.

Both directions are pinned in `RBG_STORETEST=devtest`.

### 4. Siri repeat-avoidance — fixed

`generateDialog`, `switchUpDialog`, and the post-mark roll in `advanceDialog`
now all pass the on-screen signature, matching what the Generator screen has
always done (`generateSwitchUp` gained a `currentSig` parameter to allow it).
Both engine branches — Hide Landed on and off — honour it.

Pinned in `RBG_STORETEST=intenttest` with a ten-round check on a two-trick
pool. Verified discriminating: reverting the fix makes it fail (repeats=6 of
10), which a single-round check would not have caught, since a two-trick pool
alternates half the time by luck.

## Audit findings deliberately closed — don't reopen

- **Skip on a switch-up records nothing.** Deliberate and documented at
  `GrindIntent.swift:158`; mirrors the web app, whose Too-Hard button disables
  itself on a chain. Only the Siri wording ("Skipped!") is arguable, and that's
  Jim's call, not a defect.
- **Web Export/Import hydration + import validation.** CLAUDE.md already
  declares that JS-only debug tooling, not a missing iOS feature.
- **Missing `PrivacyInfo.xcprivacy`.** Only bites on App Store submission;
  this is free personal signing.
- **Unbounded history performance.** The audit's ~6.94 MiB figure is *all
  17,528 variants landed*, not a plausible history. The `LazyVStack`/`List`
  swap in `LandedView` is still a cheap win if someone's in there anyway.
- **Release ships the `RBG_STORETEST` hooks.** True, and they're how every
  phase of this project gets verified. Gating them to Debug is fine if it ever
  bothers anyone; it isn't a live risk on a personally-signed build.

---

## How to work on the engine (the trap to avoid)

All trick logic is JS. **Edit `AI Files/rb-trick-gen-v4.jsx` first** — it's
canonical — verify there, then re-extract into `RBGrind/Engine/grind_engine.js`.
The boundary moves whenever the slice's line count changes, so re-find it
rather than trusting the numbers in CLAUDE.md:

```sh
ICON=$(grep -n "^// ══ ICONS" "AI Files/rb-trick-gen-v4.jsx" | cut -d: -f1)
END=$((ICON-1))                      # slice ends the line before the banner
sed -n "3,${END}p" "AI Files/rb-trick-gen-v4.jsx" > /tmp/slice.js
```

Test the slice standalone before it ever reaches Xcode (the `.jsx` itself
won't run under `jsc` — it has React JSX below the banner; node isn't
installed):

```sh
/System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc \
  /tmp/slice.js <harness.js>
```

Re-extract by concatenating the new slice with everything from the old
engine's first post-slice line onward, then diff to prove parity:

```sh
diff <(sed -n "1,${N}p" RBGrind/Engine/grind_engine.js) \
     <(sed -n "3,${END}p" "AI Files/rb-trick-gen-v4.jsx")
```

Then the app-level checks (`RBG_SELFTEST=1`, `RBG_STORETEST=gentest`,
`RBG_STORETEST=intenttest`) per CLAUDE.md. `timeout` doesn't exist on this Mac;
`perl -e 'alarm 40; exec @ARGV' xcrun simctl launch --console-pty …` works,
since a `--console-pty` launch never exits on its own.

**Worth building while in here:** a committed jsc harness plus an automated
slice-parity check. The audit's strongest structural point is that this repo
has no test target and no CI — the launch hooks print PASS/FAIL but can't fail
a process, so nothing mechanically catches generator/enumerator drift of
exactly the kind fixed in `f7a255a`.
