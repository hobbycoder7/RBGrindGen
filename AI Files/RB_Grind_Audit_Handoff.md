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

## Open — needs Jim's ruling first

These are two controls in Settings that currently do nothing. Both are
**product decisions, not bug reports**: implement, or remove the control.
Don't pick one unilaterally.

### 1. "Special Names First"

**Evidence.** Across 4000 generated tricks, flipping the flag changed the
displayed name **zero** times. Every generator-valid trick takes the
`v3Valid` branch in `computeDisplay`, where `main = buildTech()`
unconditionally; the flag only reaches `sub`, and the iOS UI renders only
`display.main`. The `else if (special && !usedNeg)` branch that honours it
(`main=buildSpecial()`) is unreachable for anything the generator produces.

**The question for Jim:** is one naming order now the intended one — i.e. did
V3 naming absorb the special-name-first idea and make the toggle vestigial —
or should the toggle still visibly reorder the name (e.g. "Soyale" vs "AO
Royale" as the headline)? Ask in those terms; the answer is a naming ruling,
which is his call, and the tree/vocabulary rules apply.

- **If implement:** the V3 branch needs a second naming order and `main`
  selected from the flag, in the canonical `.jsx`. Non-trivial — V3 already
  resolved aliases, so "special first" has to be re-derived rather than just
  swapped with `sub`.
- **If remove:** drop the row at `RBGrind/UI/FilterSheetView.swift:133` and
  decide whether `specialFirst` stays in `Filters` (it's persisted under the
  web app's `rbrg_filters`, and the web app still reads it — leaving the field
  and dropping only the iOS control is the lower-risk move).

### 2. Switch-Up "Rewind"

**Evidence.** `generateChain` computes `rewind` and stores it in
`transitions[0].rewind`. Nothing reads it — naming and `chainLanding` both
read `last.exit.rewind` (grind 2's own exit, driven by the separate Rewind Out
slider). `transitions` appears in the file only where it's written and in
comments. So the slider changes nothing in the name, the landing, or the
signature.

**The question for Jim:** does a rewind on the *transition between* the two
grinds mean something distinct from a rewind on the exit — and if so, how is
it named and how does it affect which way you land? That's vocabulary and
curriculum, so it's his to define before any code is written.

- **If implement:** define the wording and the landing math, then consume
  `transitions[i].rewind` in `computeChainDisplay` and `chainLanding`. Note it
  will change chain **signatures**, so already-landed chains would re-key —
  worth flagging to Jim before doing it.
- **If remove:** drop the slider row at `FilterSheetView.swift:157` and stop
  computing `rewind` in `generateChain`. Same note as above about keeping the
  `suRewind` field in `Filters` for the web app.

---

## Open — small, no ruling needed

### 3. `nativeProgAction` malformed-payload guard

`__parse` turns malformed JSON into `{}`, and `nativeProgAction` is the **only**
list mutator with a permissive `(P.lists && P.lists.landed) || []` guard — so
it answers a garbage payload with a *successful-looking* `{"landed":[],
"working":[],"skipped":[],"progSkip":[]}`, which `AppStore.applyListsResult`
then persists over the real lists. The other four mutators read `P.lists.landed`
bare, throw, and safely return nil.

Reproduce: `nativeProgAction('{broken')`.

Not currently reachable — every write goes out through `JSONSerialization`, so
the app can't author malformed JSON itself; it needs UserDefaults to be corrupt
already. Worth fixing anyway because it's cheap and the failure is total:

- make `nativeProgAction` reject a payload with no `lists` (return the input
  unchanged, or an explicit `{error}`) instead of treating missing as empty;
- have `AppStore.applyListsResult` refuse a result that claims to replace all
  four lists with empties when the current lists aren't empty.

### 4. Siri generation doesn't avoid repeating the current trick

`AppStore.generate(currentSig:extraSkipSig:)` takes a sig to avoid, and the
Generator screen passes one. `GrindIntentLogic.generateDialog()` /
`switchUpDialog()` call `store.generate()` / `store.generateSwitchUp()` bare,
so with a restricted pool Siri can hand back the trick it just spoke. Pass
`AppStore.shared.currentResult?.sig` through both paths; the engine's existing
one-item fallback already covers a pool of size 1.

---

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
