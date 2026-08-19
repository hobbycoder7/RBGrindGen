import Foundation

/// Phase 2 milestone check: values written to the store in one launch are
/// readable in a fresh launch (real UserDefaults round-trip), and the landed
/// list written through the JS bridge drives progression state correctly.
///
/// Drive with the RBG_STORETEST env var: "write" → "read" (verify) → "reset".
enum StoreSelfTest {
    @MainActor
    static func runIfRequested() {
        guard let mode = ProcessInfo.processInfo.environment["RBG_STORETEST"] else { return }
        let store = AppStore.shared

        switch mode {
        case "write":
            store.resetAll()
            store.filters.sliders.switch = 77
            store.filters.spins.inMax = 360
            store.filters.hideLanded = false
            store.progAction("markLanded", id: "makio")
            print("RBG-STORETEST: wrote switch=77 inMax=360 hideLanded=false landedCount=\(store.landed.count)")

        case "read":
            var failures: [String] = []
            if store.filters.sliders.switch != 77 { failures.append("switch=\(store.filters.sliders.switch) expected 77") }
            if store.filters.spins.inMax != 360 { failures.append("inMax=\(store.filters.spins.inMax) expected 360") }
            if store.filters.hideLanded != false { failures.append("hideLanded=\(store.filters.hideLanded) expected false") }
            if store.filters.sliders.topside != 5 { failures.append("topside=\(store.filters.sliders.topside) expected default 5") }
            if store.landed.count != 1 || store.landed.first?.display != "Makio" {
                failures.append("landed=\(store.landed.map(\.display)) expected [Makio]")
            }

            let statePayload = "{\"landed\":\(store.landedJSON),\"progSkip\":\(store.progSkipJSON)}"
            if let stateJSON = GrindEngine.shared.callJSON("nativeProgState", statePayload),
               let obj = (try? JSONSerialization.jsonObject(with: Data(stateJSON.utf8))) as? [String: Any],
               let states = obj["states"] as? [String: String] {
                if states["makio"] != "landed" { failures.append("prog makio=\(states["makio"] ?? "nil") expected landed") }
                if states["fishbrain"] != "available" { failures.append("prog fishbrain=\(states["fishbrain"] ?? "nil") expected available") }
                if states["soul"] != "available" { failures.append("prog soul=\(states["soul"] ?? "nil") expected available") }
                if states["acid"] != "locked" { failures.append("prog acid=\(states["acid"] ?? "nil") expected locked") }
            } else {
                failures.append("nativeProgState failed")
            }

            if failures.isEmpty {
                print("RBG-STORETEST: READ PASS — persisted filters + landed list survived relaunch and drive prog state")
            } else {
                print("RBG-STORETEST: READ FAIL — \(failures.joined(separator: "; "))")
            }

        case "reset":
            store.resetAll()
            print("RBG-STORETEST: reset done landedCount=\(store.landed.count) switch=\(store.filters.sliders.switch)")

        case "intenttest":
            // Phase 6: the exact dialog path the Siri intent runs, in-process.
            store.resetAll()
            let d1 = GrindIntentLogic.generateDialog()
            print("RBG-INTENTTEST: defaults → spoken=\"\(d1.text)\"")
            let noTryPrefix = !d1.text.hasPrefix("Try ")
            let noFeetLeak = !d1.text.contains("Trail:")
            print("RBG-INTENTTEST: spoken text has no \"Try \" prefix → \(noTryPrefix ? "PASS" : "FAIL")")
            print("RBG-INTENTTEST: spoken text has no Trail/Lead → \(noFeetLeak ? "PASS" : "FAIL")")

            store.filters.sliders.switch = 100
            let d2 = GrindIntentLogic.generateDialog()
            let switchOK = d2.text.hasPrefix("Switch")
            print("RBG-INTENTTEST: switch=100 → spoken=\"\(d2.text)\" \(switchOK ? "PASS (settings-aware)" : "FAIL")")

            // repeat should echo the last successful generate(), not roll a new one
            let r1 = GrindIntentLogic.repeatDialog()
            let repeatMatches = r1.text == d2.text
            print("RBG-INTENTTEST: repeat → spoken=\"\(r1.text)\" \(repeatMatches ? "PASS (echoes last grind)" : "FAIL")")

            store.filters.tricks = store.filters.tricks.mapValues { _ in false }
            let d3 = GrindIntentLogic.generateDialog()
            print("RBG-INTENTTEST: all tricks off → \"\(d3.text)\" \(d3.text.contains("No tricks are enabled") ? "PASS" : "FAIL")")
            // An empty-pool result now mirrors onto currentResult too — same
            // as the in-app Generator screen, which shows the "No Tricks
            // Enabled" message rather than leaving the old trick on screen.
            // So Repeat correctly has nothing real to echo here (matches
            // what's actually showing, not stale pre-disable history) —
            // this is the desync fix, not a regression.
            let r2 = GrindIntentLogic.repeatDialog()
            print("RBG-INTENTTEST: repeat after disabled-tricks has nothing to echo → \"\(r2.text)\" \(r2.text.contains("haven't asked") ? "PASS (matches on-screen empty state)" : "FAIL")")

            store.resetAll()
            let r3 = GrindIntentLogic.repeatDialog()
            print("RBG-INTENTTEST: repeat after reset → \"\(r3.text)\" \(r3.text.contains("haven't asked") ? "PASS (fresh-install fallback)" : "FAIL")")

            // "Switch Up Grind" forces a chain even while the app is in Single
            // mode, and must NOT persist that override into the app's own toggle.
            store.resetAll()
            store.filters.switchUp = 0
            let su1 = GrindIntentLogic.switchUpDialog()
            let looksLikeChain = su1.text.contains(" to ")
            print("RBG-INTENTTEST: switch-up while app is Single → \"\(su1.text)\" \(looksLikeChain ? "PASS (chain shape)" : "FAIL")")
            print("RBG-INTENTTEST: app's switchUp toggle untouched → \(store.filters.switchUp == 0 ? "PASS" : "FAIL (was \(store.filters.switchUp))")")

            // bypasses drill mode too — Practice Mode alone would otherwise
            // short-circuit nativeGenerate into an (empty) drill-pool replay
            store.filters.practice = true
            let su2 = GrindIntentLogic.switchUpDialog()
            let bypassedDrill = su2.text.contains(" to ")
            print("RBG-INTENTTEST: switch-up while Practice Mode is on → \"\(su2.text)\" \(bypassedDrill ? "PASS (bypasses drill)" : "FAIL")")
            print("RBG-INTENTTEST: app's Practice Mode toggle untouched → \(store.filters.practice == true ? "PASS" : "FAIL")")

            // repeat should now echo the switch-up, not the earlier single grind
            let r4 = GrindIntentLogic.repeatDialog()
            print("RBG-INTENTTEST: repeat after switch-up → \"\(r4.text)\" \(r4.text == su2.text ? "PASS (echoes switch-up)" : "FAIL")")

            // "Grind Landed": marks the last-spoken trick landed, then speaks
            // a fresh one in the SAME mode (single→single, switch-up→switch-up).
            // Confirmation names the trick that was just landed: "Makio
            // Landed! Next up, Soul" — capture the pre-mark spoken name (gen1)
            // to build the exact expected prefix.
            store.resetAll()
            let gen1 = GrindIntentLogic.generateDialog()
            let sigA = store.currentResult?.sig
            let landed1 = GrindIntentLogic.landedDialog()
            print("RBG-INTENTTEST: grind landed (single) → spoken=\"\(landed1.text)\"")
            let singleMarked = store.landed.count == 1 && store.landed.first?.sig == sigA
            print("RBG-INTENTTEST: previous single marked landed → \(singleMarked ? "PASS" : "FAIL")")
            let sigB = store.currentResult?.sig
            print("RBG-INTENTTEST: a new trick was generated and cached → \(sigB != nil && sigB != sigA ? "PASS" : "FAIL")")
            print("RBG-INTENTTEST: app's switchUp toggle untouched by single landed-flow → \(store.filters.switchUp == 0 ? "PASS" : "FAIL")")
            let landedLeadIn = "\(gen1.text) Landed! Next up, "
            print("RBG-INTENTTEST: landed dialog names the trick + lead-in → \"\(landed1.text)\" \(landed1.text.hasPrefix(landedLeadIn) ? "PASS" : "FAIL")")
            let repeatAfterLanded = GrindIntentLogic.repeatDialog()
            let repeatHasNoLeadIn = !repeatAfterLanded.text.contains("Landed!") && landed1.text == landedLeadIn + repeatAfterLanded.text
            print("RBG-INTENTTEST: repeat after landed drops name + lead-in → \"\(repeatAfterLanded.text)\" \(repeatHasNoLeadIn ? "PASS" : "FAIL")")

            let su0 = GrindIntentLogic.switchUpDialog()
            let sigC = store.currentResult?.sig
            let landed2 = GrindIntentLogic.landedDialog()
            print("RBG-INTENTTEST: grind landed (switch-up) → spoken=\"\(landed2.text)\"")
            let chainMarked = store.landed.contains { $0.sig == sigC && $0.isChain == true }
            print("RBG-INTENTTEST: previous switch-up marked landed as a chain → \(chainMarked ? "PASS" : "FAIL")")
            let chainLeadIn = "\(su0.text) Landed! Next up, "
            let nextIsAlsoChain = landed2.text.hasPrefix(chainLeadIn) && landed2.text.contains(" to ")
            print("RBG-INTENTTEST: next grind names the switch-up + is also a switch-up → \(nextIsAlsoChain ? "PASS" : "FAIL")")
            print("RBG-INTENTTEST: total landed count now 2 → \(store.landed.count == 2 ? "PASS" : "FAIL (\(store.landed.count))")")

            // toggle-safety: firing "landed" twice in a row (e.g. a stray Siri
            // repeat) must never un-mark — each call always advances first
            let sigD = store.currentResult?.sig
            _ = GrindIntentLogic.landedDialog()
            let stillLanded = sigD.map { s in store.landed.contains { $0.sig == s } } ?? false
            print("RBG-INTENTTEST: repeated landed calls never un-mark (toggle-safe) → \(stillLanded ? "PASS" : "FAIL")")

            store.resetAll()
            let freshLanded = GrindIntentLogic.landedDialog()
            print("RBG-INTENTTEST: grind landed with no prior grind → \"\(freshLanded.text)\" \(freshLanded.text.contains("haven't asked") ? "PASS (fresh-install fallback)" : "FAIL")")

            // landedSuggestsNext toggle: defaults on, and off stops the chain
            print("RBG-INTENTTEST: landedSuggestsNext defaults true → \(store.landedSuggestsNext ? "PASS" : "FAIL")")
            store.landedSuggestsNext = false
            let genOff = GrindIntentLogic.generateDialog()
            let sigE = store.currentResult?.sig
            let landedOff = GrindIntentLogic.landedDialog()
            print("RBG-INTENTTEST: landed with suggest-next OFF → \"\(landedOff.text)\" \(landedOff.text == "\(genOff.text) Landed!" ? "PASS" : "FAIL")")
            let markedOff = store.landed.contains { $0.sig == sigE }
            print("RBG-INTENTTEST: still marks landed when OFF → \(markedOff ? "PASS" : "FAIL")")
            let cacheUntouchedOff = store.currentResult?.sig == sigE
            print("RBG-INTENTTEST: cache untouched when OFF (no next trick rolled) → \(cacheUntouchedOff ? "PASS" : "FAIL")")

            // "Skip Grind": marks too hard, then advances (settings-aware,
            // same shape as Landed). A skipped SWITCH-UP records nothing
            // (matches the web app's Too-Hard button, which disables itself
            // on a chain) but still advances to a fresh chain.
            store.resetAll()
            let genSkip1 = GrindIntentLogic.generateDialog()
            let skigSigA = store.currentResult?.sig
            let skip1 = GrindIntentLogic.skipDialog()
            print("RBG-INTENTTEST: skip grind (single) → spoken=\"\(skip1.text)\"")
            let skipMarked = store.skipped.contains { $0.sig == skigSigA } && !store.landed.contains { $0.sig == skigSigA }
            print("RBG-INTENTTEST: previous single marked skipped → \(skipMarked ? "PASS" : "FAIL")")
            let skipLeadIn = "\(genSkip1.text) Skipped! Next up, "
            print("RBG-INTENTTEST: skip dialog names the trick + lead-in → \(skip1.text.hasPrefix(skipLeadIn) ? "PASS" : "FAIL")")

            let suSkip = GrindIntentLogic.switchUpDialog()
            let chainSigForSkip = store.currentResult?.sig
            let skip2 = GrindIntentLogic.skipDialog()
            print("RBG-INTENTTEST: skip grind (switch-up) → spoken=\"\(skip2.text)\"")
            let chainNotSkipped = !store.skipped.contains { $0.sig == chainSigForSkip }
            print("RBG-INTENTTEST: switch-up skip records nothing (chains aren't enumerable) → \(chainNotSkipped ? "PASS" : "FAIL")")
            let chainSkipLeadIn = "\(suSkip.text) Skipped! Next up, "
            print("RBG-INTENTTEST: names the switch-up + still advances to a new one → \(skip2.text.hasPrefix(chainSkipLeadIn) && skip2.text.contains(" to ") ? "PASS" : "FAIL")")

            let skipSigRepeat = store.currentResult?.sig
            _ = GrindIntentLogic.skipDialog()
            let skipStillOnce = store.skipped.filter { $0.sig == skipSigRepeat }.count <= 1
            print("RBG-INTENTTEST: repeated skip never double-adds (toggle-safe) → \(skipStillOnce ? "PASS" : "FAIL")")

            store.resetAll()
            let freshSkip = GrindIntentLogic.skipDialog()
            print("RBG-INTENTTEST: skip with no prior grind → \"\(freshSkip.text)\" \(freshSkip.text.contains("haven't asked") ? "PASS (fresh-install fallback)" : "FAIL")")

            store.landedSuggestsNext = false
            let genSkipOff = GrindIntentLogic.generateDialog()
            let skipOff = GrindIntentLogic.skipDialog()
            print("RBG-INTENTTEST: skip with suggest-next OFF → \"\(skipOff.text)\" \(skipOff.text == "\(genSkipOff.text) Skipped!" ? "PASS" : "FAIL")")

            // "Save Grind": marks working-on, then advances. Unlike Skip,
            // switch-ups DO get recorded (Working On has no chain exclusion).
            store.resetAll()
            let genSave1 = GrindIntentLogic.generateDialog()
            let saveSigA = store.currentResult?.sig
            let save1 = GrindIntentLogic.saveDialog()
            print("RBG-INTENTTEST: save grind (single) → spoken=\"\(save1.text)\"")
            let saveMarked = store.working.contains { $0.sig == saveSigA } && !store.landed.contains { $0.sig == saveSigA }
            print("RBG-INTENTTEST: previous single marked working-on → \(saveMarked ? "PASS" : "FAIL")")
            let saveLeadIn = "\(genSave1.text) Saved! Next up, "
            print("RBG-INTENTTEST: save dialog names the trick + lead-in → \(save1.text.hasPrefix(saveLeadIn) ? "PASS" : "FAIL")")

            let suSave = GrindIntentLogic.switchUpDialog()
            let chainSigForSave = store.currentResult?.sig
            let save2 = GrindIntentLogic.saveDialog()
            let chainSaved = store.working.contains { $0.sig == chainSigForSave && $0.isChain == true }
            print("RBG-INTENTTEST: switch-up save records as a chain → \(chainSaved ? "PASS" : "FAIL")")
            let chainSaveLeadIn = "\(suSave.text) Saved! Next up, "
            print("RBG-INTENTTEST: names the switch-up + still advances to a new one → \(save2.text.hasPrefix(chainSaveLeadIn) && save2.text.contains(" to ") ? "PASS" : "FAIL")")

            let saveSigRepeat = store.currentResult?.sig
            _ = GrindIntentLogic.saveDialog()
            let saveStillWorking = saveSigRepeat.map { s in store.working.contains { $0.sig == s } } ?? false
            print("RBG-INTENTTEST: repeated save stays marked (toggle-safe) → \(saveStillWorking ? "PASS" : "FAIL")")

            store.resetAll()
            let freshSave = GrindIntentLogic.saveDialog()
            print("RBG-INTENTTEST: save with no prior grind → \"\(freshSave.text)\" \(freshSave.text.contains("haven't asked") ? "PASS (fresh-install fallback)" : "FAIL")")

            store.landedSuggestsNext = false
            let genSaveOff = GrindIntentLogic.generateDialog()
            let saveOff = GrindIntentLogic.saveDialog()
            print("RBG-INTENTTEST: save with suggest-next OFF → \"\(saveOff.text)\" \(saveOff.text == "\(genSaveOff.text) Saved!" ? "PASS" : "FAIL")")

            store.resetAll()

            // currentResult now IS the Generator screen's on-screen state,
            // shared with Siri — every tap or voice command writes the same
            // property, so Repeat/Landed/Skip/Save always act on whatever's
            // actually showing, and Siri's own writes update a live,
            // already-open Generator screen the same way a tap would
            // (both go through the same @Observable property).
            let genShared = GrindIntentLogic.generateDialog()
            let mirroredName = store.currentResult?.short.map { GrindIntentLogic.spokenForm($0.main) }
            print("RBG-INTENTTEST: Siri generate mirrors into currentResult → \(mirroredName == genShared.text ? "PASS" : "FAIL")")
            let sharedSig = store.currentResult?.sig
            let repeatSeesShared = GrindIntentLogic.repeatDialog().text == genShared.text
            print("RBG-INTENTTEST: repeat reads the same currentResult a tap would've set → \(repeatSeesShared ? "PASS" : "FAIL")")
            _ = GrindIntentLogic.landedDialog()
            let landedSharedMarked = store.landed.contains { $0.sig == sharedSig }
            print("RBG-INTENTTEST: landed marks whatever was actually on screen → \(landedSharedMarked ? "PASS" : "FAIL")")
            print("RBG-INTENTTEST: previousResult stashed the marked trick (undo works after Siri too) → \(store.previousResult?.sig == sharedSig ? "PASS" : "FAIL")")

            store.resetAll()

            // Staleness regression (the originally reported bug: "opened the
            // app, said Grind Landed, never said Grind first" landed a
            // leftover trick from days ago). In the current design, staleness
            // is checked ONLY at rehydration time (AppStore.loadCurrentResult,
            // called from init() and here directly) — once something is live
            // in currentResult there's no further expiry, by design (the
            // screen shouldn't blank out while you're still looking at it).
            _ = GrindIntentLogic.generateDialog()
            let freshLoad = AppStore.loadCurrentResult(from: .standard)
            let expiredLoad = AppStore.loadCurrentResult(from: .standard, maxAge: 0)
            print("RBG-INTENTTEST: a just-persisted result rehydrates → \(freshLoad != nil ? "PASS" : "FAIL")")
            print("RBG-INTENTTEST: maxAge:0 rejects it (staleness check works) → \(expiredLoad == nil ? "PASS" : "FAIL")")

            store.resetAll()

            // End-to-end bug repro: a trick persisted 2h ago (past the real
            // 30-min default, no override) must not rehydrate — proving the
            // actual init() path a fresh launch (or a Siri command running in
            // a fresh process because the app wasn't open) takes is safe.
            _ = GrindIntentLogic.generateDialog()
            let rawResult = store.currentResult!.raw
            let staleJSON = "{\"raw\":\(AppStore.jsonString(rawResult)),\"at\":\(Date().timeIntervalSince1970 - 7200)}"
            UserDefaults.standard.set(staleJSON, forKey: "rbrg_current_result")
            let reproLoad = AppStore.loadCurrentResult(from: .standard)
            print("RBG-INTENTTEST: bug repro — 2h-stale persisted result does not rehydrate → \(reproLoad == nil ? "PASS" : "FAIL")")

            store.resetAll()

            // Siri-only abbreviation expansion: BS→Backside, AO→Alley-oop
            let sp1 = GrindIntentLogic.spokenForm("Fakie 270 Inspin BS Royale")
            print("RBG-INTENTTEST: spokenForm BS → \"\(sp1)\" \(sp1 == "Fakie 270 Inspin Backside Royale" ? "PASS" : "FAIL")")
            let sp2 = GrindIntentLogic.spokenForm("Switch AO Soul fakie out")
            print("RBG-INTENTTEST: spokenForm AO → \"\(sp2)\" \(sp2 == "Switch Alley-oop Soul fakie out" ? "PASS" : "FAIL")")
            let sp3 = GrindIntentLogic.spokenForm("Backside forward out")
            print("RBG-INTENTTEST: spokenForm leaves spelled words alone → \(sp3 == "Backside forward out" ? "PASS" : "FAIL")")

            // Siri must not hand back the trick it just spoke. Two tricks, every
            // spin and modifier zeroed ⇒ exactly two possible grinds, so with the
            // on-screen signature passed through, generating twice has to
            // alternate. (Before, Siri passed no signature at all and could
            // repeat itself indefinitely on a small pool.)
            store.resetAll()
            store.zeroSliders()
            store.filters.tricks = store.filters.tricks.mapValues { _ in false }
            store.filters.tricks["soul"] = true
            store.filters.tricks["makio"] = true
            // Ten rounds, not one: on a two-trick pool a broken build still
            // alternates half the time by luck, so a single round would pass
            // ~50% of the time with the signature not passed at all.
            _ = GrindIntentLogic.generateDialog()
            var previousSig = store.currentResult?.sig
            var repeats = 0
            for _ in 0..<10 {
                _ = GrindIntentLogic.generateDialog()
                let sig = store.currentResult?.sig
                if sig == nil || sig == previousSig { repeats += 1 }
                previousSig = sig
            }
            print("RBG-INTENTTEST: back-to-back Siri generates never repeat (10 rounds) → \(repeats == 0 ? "PASS" : "FAIL") repeats=\(repeats)")
            store.resetAll()

            // exit wording through the full store→engine→Siri path:
            // soul-only pool, forced 0° in / 180° out ⇒ deterministic "Soul fakie out"
            store.resetAll()
            store.filters.tricks = store.filters.tricks.mapValues { _ in false }
            store.filters.tricks["soul"] = true
            store.filters.spins.inMin = 0
            store.filters.spins.inMax = 0
            store.filters.spins.outMin = 180
            store.filters.spins.outMax = 180
            store.filters.spins.fakieIn = 0
            store.filters.spins.truespin = false
            store.filters.spins.rewindOut = 0
            store.filters.sliders = .init(switch: 0, topside: 0, negative: 0, christ: 0, antichrist: 0, rough: 0, tough: 0)
            store.filters.hideLanded = false
            let w1 = GrindIntentLogic.generateDialog()
            print("RBG-INTENTTEST: exit wording → \"\(w1.text)\" \(w1.text == "Soul fakie out" ? "PASS (stance-out)" : "FAIL")")

            // help text names all six action commands, most important first
            // (matches the Siri page card order: generate, switch-up,
            // landed, skip, save, repeat)
            let help = GrindIntentLogic.helpText
            let namesAll = ["Say Grind to", "Grind Switch Up", "Grind Landed", "Grind Skip", "Grind Save", "Repeat Grind"].allSatisfy { help.contains($0) }
            let order = [help.range(of: "Say Grind to"), help.range(of: "Grind Switch Up"), help.range(of: "Grind Landed"),
                         help.range(of: "Grind Skip"), help.range(of: "Grind Save"), help.range(of: "Repeat Grind")].compactMap { $0?.lowerBound }
            let ordered = order.count == 6 && zip(order, order.dropFirst()).allSatisfy { $0 < $1 }
            print("RBG-INTENTTEST: help names all six commands in priority order → \(namesAll && ordered ? "PASS" : "FAIL")")

            store.resetAll()

        case "devtest":
            // Dev-section buttons: clearLanded and zeroSliders, through the
            // exact store methods the UI calls, with persistence verified via
            // a fresh UserDefaults read.
            store.resetAll()
            store.progAction("markLanded", id: "makio")
            store.progAction("markLanded", id: "soul")
            store.toggleWorkingOn(store.generate()!, detailed: false)
            print("RBG-DEVTEST: seeded landed=\(store.landed.count) working=\(store.working.count)")
            store.clearLanded()
            let persistedLanded = UserDefaults.standard.string(forKey: "rbrg_landed") ?? "?"
            let clearOK = store.landed.isEmpty && persistedLanded == "[]" && store.working.count == 1
            print("RBG-DEVTEST: clear landed → landed=\(store.landed.count) persisted=\(persistedLanded) workingKept=\(store.working.count) \(clearOK ? "PASS" : "FAIL")")

            store.zeroSliders()
            let s = store.filters.sliders
            let sp = store.filters.spins
            let allZero = [s.switch, s.topside, s.negative, s.christ, s.antichrist, s.rough, s.tough].allSatisfy { $0 == 0 }
            let spinsZero = [sp.inMin, sp.inMax, sp.outMin, sp.outMax, sp.fakieIn, sp.rewindOut, sp.suMin, sp.suMax].allSatisfy { $0 == 0 } && sp.truespin == false
            // session/display toggles must survive (defaults: hideLanded on, specialFirst on)
            let untouched = store.filters.hideLanded && store.filters.specialFirst && !store.filters.practice && !store.filters.workOnly
            let persistedFilters = UserDefaults.standard.string(forKey: "rbrg_filters") ?? ""
            let persistedZero = persistedFilters.contains("\"switch\":0") && persistedFilters.contains("\"truespin\":false")
            print("RBG-DEVTEST: zero out → sliders=\(allZero) spins+truespin=\(spinsZero) togglesUntouched=\(untouched) persisted=\(persistedZero) \(allZero && spinsZero && untouched && persistedZero ? "PASS" : "FAIL")")
            let zr = store.generate()
            print("RBG-DEVTEST: still generates after zero out → \"\(zr?.short?.main ?? "nil")\" \(zr?.status == "ok" ? "PASS" : "FAIL")")

            // Malformed-payload guard: the engine must refuse to answer garbage
            // with empty lists, and the store must refuse to persist an
            // all-empty replacement while it's holding real history. One bad
            // round trip used to be enough to wipe everything.
            store.resetAll()
            store.progAction("markLanded", id: "makio")
            store.progAction("markLanded", id: "soul")
            let heldBefore = store.landed.count
            let engineRefused = GrindEngine.shared.callJSON("nativeProgAction", "{broken")?.contains("bad-payload") == true
            let storeRefused = store.applyListsResult("{\"landed\":[],\"working\":[],\"skipped\":[],\"progSkip\":[]}") == false
            let survived = store.landed.count == heldBefore
            print("RBG-DEVTEST: wipe guard → engineRefused=\(engineRefused) storeRefused=\(storeRefused) landedKept=\(store.landed.count)/\(heldBefore) \(engineRefused && storeRefused && survived ? "PASS" : "FAIL")")
            // …but unmarking the LAST remaining entry must still work.
            store.progAction("unmark", id: "makio")
            let lastOneOK = store.progAction("unmark", id: "soul") && store.landed.isEmpty
            print("RBG-DEVTEST: unmarking the last landed tile still empties the list → \(lastOneOK ? "PASS" : "FAIL")")
            store.resetAll()

        case "seed":
            // richer fixture for eyeballing the Landed screen: a few landed
            // tiles, one working-on trick, one too-hard trick — all through
            // the same JS paths the UI uses.
            store.resetAll()
            store.progAction("markLanded", id: "makio")
            store.progAction("markLanded", id: "frontside")
            store.progAction("markSpin", id: "makio", spinKey: "zero")
            if let r = store.generate() {
                store.toggleWorkingOn(r, detailed: false)
                if let r2 = store.generate(currentSig: r.sig) {
                    store.skipTrick(r2, detailed: false)
                }
            }
            print("RBG-STORETEST: seeded landed=\(store.landed.count) working=\(store.working.count) skipped=\(store.skipped.count)")

        case "gentest":
            // Phase 3 milestone: generation honors the store's slider values.
            // Writes through the same store property the UI slider binds to.
            store.resetAll()
            var sample: [String] = []
            for _ in 0..<10 {
                if let r = store.generate(), let main = r.short?.main { sample.append(main) }
            }
            print("RBG-GENTEST: defaults sample: \(sample.prefix(4).joined(separator: " | "))")

            store.filters.sliders.switch = 100
            var allSwitch = true
            var count = 0
            for _ in 0..<60 {
                guard let r = store.generate(), let main = r.short?.main else { continue }
                count += 1
                if !main.hasPrefix("Switch") { allSwitch = false; print("RBG-GENTEST: non-Switch result: \(main)") }
            }
            print("RBG-GENTEST: switch=100 over \(count) generates → \(allSwitch ? "ALL Switch — PASS" : "FAIL")")

            store.filters.sliders.switch = 0
            var noneSwitch = true
            for _ in 0..<60 {
                guard let r = store.generate(), let main = r.short?.main else { continue }
                if main.hasPrefix("Switch") { noneSwitch = false }
            }
            print("RBG-GENTEST: switch=0 over 60 generates → \(noneSwitch ? "ZERO Switch — PASS" : "FAIL")")
            store.resetAll()

        case "siriseed":
            // Half of the Generator-shows-Siri's-trick test: seed a Siri
            // result and STOP (no reset) — a separate launch with no test
            // hook then checks whether AppStore.init() picked it up into
            // currentResult, proving this survives a real process boundary
            // rather than just an in-process check.
            store.resetAll()
            let seeded = GrindIntentLogic.generateDialog()
            print("RBG-SIRISEED: spoken=\"\(seeded.text)\"")

        case "repeatcheck":
            // Reads whatever's ACTUALLY persisted from a prior real launch —
            // deliberately no resetAll() before or after. Used to prove the
            // desync fix: tap Generate in the real GeneratorView UI (via
            // RBG_AUTOGEN in a separate launch), then confirm here, in a
            // fresh process, that Siri's Repeat echoes the exact same trick.
            print("RBG-REPEATCHECK: \(GrindIntentLogic.repeatDialog().text)")

        default:
            break
        }
    }
}
