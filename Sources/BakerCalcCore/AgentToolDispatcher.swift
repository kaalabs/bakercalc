import Foundation

/// Dispatches Gemini function calls to BakerCalc's Flour DB, Recipes DB, Workspace,
/// Persistent Memory, deterministic BakerMathSolver, and Native Web Crawler.
public struct AgentToolDispatcher: Sendable {
    public let gateway: any AgentWorkspaceGateway
    public let memoryStore: AgentMemoryStore
    public let webCrawler: WebCrawlerService
    public let enableWebAccess: Bool
    public let enableMemory: Bool

    public init(
        gateway: any AgentWorkspaceGateway,
        memoryStore: AgentMemoryStore = .default,
        webCrawler: WebCrawlerService = WebCrawlerService(),
        enableWebAccess: Bool = true,
        enableMemory: Bool = true
    ) {
        self.gateway = gateway
        self.memoryStore = memoryStore
        self.webCrawler = webCrawler
        self.enableWebAccess = enableWebAccess
        self.enableMemory = enableMemory
    }

    /// Executes a single validated tool call (excluding `request_plan_approval`, which is handled by `AgenticChatRunner`).
    public func execute(
        call: AgentFunctionCall,
        turnGroupID: String
    ) async -> AgentFunctionResult {
        do {
            switch call.name {
            // MARK: Flour Database (Consolidated + Legacy Aliases)
            case AgentToolCatalog.Name.listFlours:
                return await handleListFlours(call)
            case AgentToolCatalog.Name.searchFlours:
                if call.arguments["id"]?.trimmedStringValue != nil {
                    return await handleGetFlour(call)
                }
                return await handleSearchFlours(call)
            case AgentToolCatalog.Name.getFlour:
                return await handleGetFlour(call)
            case AgentToolCatalog.Name.upsertFlour:
                if let dupFrom = call.arguments["duplicate_from_id"]?.trimmedStringValue {
                    var mappedArgs = call.arguments
                    mappedArgs["id"] = .string(dupFrom)
                    if let n = call.arguments["name"]?.trimmedStringValue { mappedArgs["new_name"] = .string(n) }
                    return try await handleDuplicateFlour(AgentFunctionCall(id: call.id, name: call.name, arguments: mappedArgs), turnGroupID: turnGroupID)
                }
                if call.arguments["id"]?.trimmedStringValue != nil {
                    return try await handleUpdateFlour(call, turnGroupID: turnGroupID)
                }
                return try await handleCreateFlour(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.createFlour:
                return try await handleCreateFlour(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.updateFlour:
                return try await handleUpdateFlour(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.duplicateFlour:
                return try await handleDuplicateFlour(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.deleteFlour:
                return try await handleDeleteFlour(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.maintainFlourDatabase:
                let action = call.arguments["action"]?.trimmedStringValue?.lowercased() ?? "find_duplicates"
                switch action {
                case "merge_duplicate":
                    return try await handleMergeDuplicateFlours(call, turnGroupID: turnGroupID)
                case "restore_builtins":
                    return try await handleRestoreBuiltInFlours(call, turnGroupID: turnGroupID)
                default:
                    return await handleFindDuplicateFlours(call)
                }
            case AgentToolCatalog.Name.findDuplicateFlours:
                return await handleFindDuplicateFlours(call)
            case AgentToolCatalog.Name.mergeDuplicateFlours:
                return try await handleMergeDuplicateFlours(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.restoreBuiltInFlours:
                return try await handleRestoreBuiltInFlours(call, turnGroupID: turnGroupID)

            // MARK: Recipes Database & Live Workspace (Consolidated + Legacy Aliases)
            case AgentToolCatalog.Name.listRecipes:
                if call.arguments["id"]?.trimmedStringValue != nil {
                    return await handleGetRecipe(call)
                }
                return await handleListRecipes(call)
            case AgentToolCatalog.Name.listBakeLogs:
                return await handleListBakeLogs(call)
            case AgentToolCatalog.Name.getRecipe:
                return await handleGetRecipe(call)
            case AgentToolCatalog.Name.upsertRecipe:
                if let dupFrom = call.arguments["duplicate_from_id"]?.trimmedStringValue {
                    var mappedArgs = call.arguments
                    mappedArgs["id"] = .string(dupFrom)
                    if let n = call.arguments["name"]?.trimmedStringValue { mappedArgs["new_name"] = .string(n) }
                    return try await handleDuplicateRecipe(AgentFunctionCall(id: call.id, name: call.name, arguments: mappedArgs), turnGroupID: turnGroupID)
                }
                if call.arguments["id"]?.trimmedStringValue != nil {
                    return try await handleUpdateRecipe(call, turnGroupID: turnGroupID)
                }
                return try await handleCreateRecipe(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.createRecipe:
                return try await handleCreateRecipe(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.updateRecipe:
                return try await handleUpdateRecipe(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.duplicateRecipe:
                return try await handleDuplicateRecipe(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.deleteRecipe:
                return try await handleDeleteRecipe(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.workspaceRecipe:
                let action = call.arguments["action"]?.trimmedStringValue?.lowercased() ?? "get"
                switch action {
                case "update":
                    return try await handleUpdateActiveRecipe(call, turnGroupID: turnGroupID)
                case "load_saved":
                    var mappedArgs = call.arguments
                    if let sid = call.arguments["saved_recipe_id"]?.trimmedStringValue {
                        mappedArgs["id"] = .string(sid)
                    }
                    return try await handleLoadRecipeIntoWorkspace(AgentFunctionCall(id: call.id, name: call.name, arguments: mappedArgs), turnGroupID: turnGroupID)
                case "update_kitchen_profile":
                    return try await handleUpdateKitchenProfile(call, turnGroupID: turnGroupID)
                default:
                    return await handleGetActiveRecipe(call)
                }
            case AgentToolCatalog.Name.getActiveRecipe:
                return await handleGetActiveRecipe(call)
            case AgentToolCatalog.Name.loadRecipeIntoWorkspace:
                return try await handleLoadRecipeIntoWorkspace(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.updateActiveRecipe:
                return try await handleUpdateActiveRecipe(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.updateKitchenProfile:
                return try await handleUpdateKitchenProfile(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.calculateBakerMath:
                return handleCalculateBakerMath(call)

            // MARK: Persistent Memory (Consolidated + Legacy Aliases)
            case AgentToolCatalog.Name.recallMemories:
                guard enableMemory else { return errorResult(call, "Persistent Memory is disabled in AI Settings.") }
                if call.arguments["overview_only"]?.boolValue == true {
                    return await handleListMemoryOverview(call)
                }
                return await handleSearchMemories(call)
            case AgentToolCatalog.Name.searchMemories:
                guard enableMemory else { return errorResult(call, "Persistent Memory is disabled in AI Settings.") }
                return await handleSearchMemories(call)
            case AgentToolCatalog.Name.listMemoryOverview:
                guard enableMemory else { return errorResult(call, "Persistent Memory is disabled in AI Settings.") }
                return await handleListMemoryOverview(call)
            case AgentToolCatalog.Name.storeMemory:
                guard enableMemory else { return errorResult(call, "Persistent Memory is disabled in AI Settings.") }
                if call.arguments["id"]?.trimmedStringValue != nil {
                    return try await handleUpdateMemory(call, turnGroupID: turnGroupID)
                }
                return try await handleSaveMemory(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.saveMemory:
                guard enableMemory else { return errorResult(call, "Persistent Memory is disabled in AI Settings.") }
                return try await handleSaveMemory(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.updateMemory:
                guard enableMemory else { return errorResult(call, "Persistent Memory is disabled in AI Settings.") }
                return try await handleUpdateMemory(call, turnGroupID: turnGroupID)
            case AgentToolCatalog.Name.deleteMemory:
                guard enableMemory else { return errorResult(call, "Persistent Memory is disabled in AI Settings.") }
                return try await handleDeleteMemory(call, turnGroupID: turnGroupID)

            // MARK: Native Web Crawler
            case AgentToolCatalog.Name.fetchWebpage:
                guard enableWebAccess else { return errorResult(call, "Internet access is currently turned off.") }
                return try await handleFetchWebpage(call)
            case AgentToolCatalog.Name.crawlWebsite:
                guard enableWebAccess else { return errorResult(call, "Internet access is currently turned off.") }
                return try await handleCrawlWebsite(call)

            default:
                return errorResult(call, "Unknown tool: \(call.name)")
            }
        } catch is CancellationError {
            return errorResult(call, "Cancelled by user.")
        } catch {
            return errorResult(call, error.localizedDescription)
        }
    }

    // MARK: - Flour Database Handlers

    private func handleListFlours(_ call: AgentFunctionCall) async -> AgentFunctionResult {
        let all = await gateway.allFlours()
        let brand = call.arguments["brand"]?.trimmedStringValue
        let country = call.arguments["country"]?.trimmedStringValue
        let classification = call.arguments["classification"]?.trimmedStringValue
        let grain = call.arguments["grain_type"]?.trimmedStringValue
        let milling = call.arguments["milling_method"]?.trimmedStringValue
        let namesOnly = call.arguments["names_only"]?.boolValue ?? true
        let sortBy = call.arguments["sort_by"]?.trimmedStringValue?.lowercased() ?? "brand"
        let offset = max(0, call.arguments["offset"]?.intValue ?? 0)
        let limit = max(1, min(2_000, call.arguments["limit"]?.intValue ?? 2_000))

        var filtered = all.filter { f in
            if let brand, !Self.textMatchesFreeTokens(f.brand, query: brand) { return false }
            if let country, !Self.matchesCountry(f.country, target: country) { return false }
            if let classification, !Self.matchesFlourClassification(f, target: classification) { return false }
            if let grain, !Self.matchesGrainType(f.grainType, target: grain) { return false }
            if let milling, !Self.matchesMillingMethod(f.millingMethod, target: milling) { return false }
            return true
        }

        switch sortBy {
        case "name":
            filtered.sort { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        case "country":
            filtered.sort {
                let c = $0.country.localizedCaseInsensitiveCompare($1.country)
                if c != .orderedSame { return c == .orderedAscending }
                return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        default:
            filtered.sort {
                let b = $0.brand.localizedCaseInsensitiveCompare($1.brand)
                if b != .orderedSame { return b == .orderedAscending }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        }

        let start = min(offset, filtered.count)
        let end = min(start + limit, filtered.count)
        let sliced = Array(filtered[start..<end])
        let hasMore = end < filtered.count

        var payload: [String: Any] = [
            "total_database_flours": all.count,
            "matched_count": filtered.count,
            "offset": start,
            "returned_count": sliced.count,
            "has_more": hasMore
        ]
        if hasMore {
            payload["next_offset"] = end
        }
        if namesOnly {
            payload["flours"] = sliced.map { f -> [String: Any] in
                var row: [String: Any] = [
                    "id": f.id,
                    "brand": f.brand,
                    "name": f.fullLabel,
                    "country": f.country
                ]
                if !f.classification.isEmpty {
                    row["classification"] = f.classification
                }
                return row
            }
        } else {
            payload["flours"] = sliced.map(Self.encodeFlourCompact)
        }

        return okResult(call, json: payload, summary: "Listed \(sliced.count) of \(filtered.count) flour\(filtered.count == 1 ? "" : "s")")
    }

    private func handleSearchFlours(_ call: AgentFunctionCall) async -> AgentFunctionResult {
        let all = await gateway.allFlours()
        let rawQuery = call.arguments["query"]?.trimmedStringValue
        let explicitClassification = call.arguments["classification"]?.trimmedStringValue
        let brand = call.arguments["brand"]?.trimmedStringValue
        let country = call.arguments["country"]?.trimmedStringValue
        let grain = call.arguments["grain_type"]?.trimmedStringValue
        let milling = call.arguments["milling_method"]?.trimmedStringValue
        let isOrganic = call.arguments["is_organic"]?.boolValue
        let minProt = call.arguments["min_protein"]?.doubleValue
        let maxProt = call.arguments["max_protein"]?.doubleValue
        let minW = call.arguments["min_w"]?.intValue
        let maxW = call.arguments["max_w"]?.intValue

        let parsedQuery = rawQuery.map(Self.parseFlourSearchQuery)
        let hasClassificationQuery = parsedQuery.map { !$0.classificationCodes.isEmpty } ?? false
        let includeNotes = call.arguments["include_notes"]?.boolValue ?? !hasClassificationQuery
        let offset = max(0, call.arguments["offset"]?.intValue ?? 0)
        let limit = max(1, min(500, call.arguments["limit"]?.intValue ?? 50))

        var primaryMatches: [(flour: FlourProfile, matchedIn: [String])] = []
        var notesOnlyMatches: [(flour: FlourProfile, noteExcerpt: String)] = []

        for f in all {
            if let brand, !Self.textMatchesFreeTokens(f.brand, query: brand) { continue }
            if let country, !Self.matchesCountry(f.country, target: country) { continue }
            if let explicitClassification, !Self.matchesFlourClassification(f, target: explicitClassification) { continue }
            if let grain, !Self.matchesGrainType(f.grainType, target: grain) { continue }
            if let milling, !Self.matchesMillingMethod(f.millingMethod, target: milling) { continue }
            if let isOrganic, f.isOrganic != isOrganic { continue }
            if let minProt, (f.proteinPercent ?? -1) < minProt { continue }
            if let maxProt, (f.proteinPercent ?? 999) > maxProt { continue }
            if let minW, (f.wValue ?? -1) < minW { continue }
            if let maxW, (f.wValue ?? 9999) > maxW { continue }

            guard let parsedQuery, (!parsedQuery.classificationCodes.isEmpty || !parsedQuery.remainingTokens.isEmpty) else {
                var whereMatched: [String] = []
                if explicitClassification != nil { whereMatched.append("classification") }
                if brand != nil { whereMatched.append("brand") }
                if country != nil { whereMatched.append("country") }
                if grain != nil { whereMatched.append("grain_type") }
                if milling != nil { whereMatched.append("milling_method") }
                primaryMatches.append((f, whereMatched))
                continue
            }

            if let matchedFields = Self.matchFlourPrimaryFields(f, query: parsedQuery) {
                primaryMatches.append((f, matchedFields))
            } else if includeNotes, Self.matchFlourIncludingNotes(f, query: parsedQuery) {
                let excerpt = Self.extractRelevantExcerpt(from: f.notes.isEmpty ? f.recommendedUses : f.notes, tokens: parsedQuery.allMatchTokens)
                notesOnlyMatches.append((f, excerpt))
            }
        }

        let start = min(offset, primaryMatches.count)
        let end = min(start + limit, primaryMatches.count)
        let sliced = Array(primaryMatches[start..<end])
        let hasMore = end < primaryMatches.count

        var payload: [String: Any] = [
            "total_database_flours": all.count,
            "matched_count": primaryMatches.count,
            "offset": start,
            "returned_count": sliced.count,
            "has_more": hasMore,
            "flours": sliced.map { entry -> [String: Any] in
                var obj = Self.encodeFlourCompact(entry.flour)
                if !entry.matchedIn.isEmpty {
                    obj["matched_in"] = entry.matchedIn
                }
                return obj
            }
        ]
        if hasMore {
            payload["next_offset"] = end
        }
        if !notesOnlyMatches.isEmpty {
            payload["mentioned_in_notes_only_count"] = notesOnlyMatches.count
            payload["mentioned_in_notes_only"] = notesOnlyMatches.prefix(10).map { entry -> [String: Any] in
                var obj = Self.encodeFlourCompact(entry.flour)
                obj["note_excerpt"] = entry.noteExcerpt
                return obj
            }
        }
        return okResult(call, json: payload, summary: "Found \(primaryMatches.count) flour\(primaryMatches.count == 1 ? "" : "s") (showing \(sliced.count))")
    }

    // MARK: - Normalized Structured Search & Classification Matching

    struct ParsedFlourQuery {
        let classificationCodes: [String]
        let remainingTokens: [String]
        var allMatchTokens: [String] { classificationCodes + remainingTokens }
    }

    /// Diacritic- and case-insensitive folding with common European ligature normalization
    /// (`Mühle` -> `muhle`, `Weißmehl` -> `weissmehl`, `Complète` -> `complete`, `Blé` -> `ble`, `Brød` -> `brod`).
    static func foldSearchText(_ raw: String) -> String {
        raw
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "ß", with: "ss")
            .replacingOccurrences(of: "ø", with: "o")
            .replacingOccurrences(of: "œ", with: "oe")
            .replacingOccurrences(of: "æ", with: "ae")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Splits a query into folded alphanumeric tokens.
    static func tokenizeSearchQuery(_ raw: String) -> [String] {
        foldSearchText(raw)
            .split(whereSeparator: { !($0.isLetter || $0.isNumber) })
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    /// Extracts embedded European flour classification codes (e.g., `T110`, `Type 1050`, `Tipo 00`, `W700`)
    /// from either standalone or multi-word queries (`"french t110"`, `"organic type 65"`), leaving remaining keywords separate.
    static func parseFlourSearchQuery(_ raw: String) -> ParsedFlourQuery {
        let tokens = tokenizeSearchQuery(raw)
        var codes: [String] = []
        var remaining: [String] = []
        var idx = 0

        let prefixWords: Set<String> = ["t", "typ", "type", "tipo", "w"]
        while idx < tokens.count {
            let tok = tokens[idx]
            if prefixWords.contains(tok), idx + 1 < tokens.count {
                let candidate = "\(tok) \(tokens[idx + 1])"
                if isFlourClassificationQuery(candidate) {
                    codes.append(candidate)
                    idx += 2
                    continue
                }
            }
            if isFlourClassificationQuery(tok) {
                codes.append(tok)
                idx += 1
                continue
            }
            remaining.append(tok)
            idx += 1
        }
        return ParsedFlourQuery(classificationCodes: codes, remainingTokens: remaining)
    }

    /// Word-boundary aware token match on folded text:
    /// - Numeric / alphanumeric-with-digits tokens require both start and non-digit end boundaries (`55` != `550`, `0` != `00`).
    /// - Short 1-2 char alphabetic tokens require full word boundaries (`nl` != `only`).
    /// - Longer alphabetic tokens (3+ chars) allow start-of-word prefix matches so Dutch/German compounds
    ///   (`tarwe` -> `Tarwemeel`, `spelt` -> `Speltbloem`, `pizza` -> `Pizzamehl`) work while rejecting mid-word noise (`red` != `prepared`).
    static func textMatchesToken(_ text: String, foldedToken: String) -> Bool {
        let foldedText = foldSearchText(text)
        guard !foldedText.isEmpty, !foldedToken.isEmpty else { return false }
        let escaped = NSRegularExpression.escapedPattern(for: foldedToken)
        let hasDigit = foldedToken.contains(where: \.isNumber)
        let pattern: String
        if hasDigit {
            pattern = "(?:^|[^a-z0-9])\(escaped)(?:$|[^0-9])"
        } else if foldedToken.count <= 2 {
            pattern = "(?:^|[^a-z0-9])\(escaped)(?:$|[^a-z0-9])"
        } else {
            pattern = "(?:^|[^a-z0-9])\(escaped)"
        }
        return foldedText.range(of: pattern, options: .regularExpression) != nil
    }

    /// True if every token in `query` matches `text` using folded word-boundary rules.
    static func textMatchesFreeTokens(_ text: String, query: String) -> Bool {
        let tokens = tokenizeSearchQuery(query)
        guard !tokens.isEmpty else { return true }
        return tokens.allSatisfy { textMatchesToken(text, foldedToken: $0) }
    }

    /// Evaluates a parsed flour query strictly against structured identity fields (never `notes` or `recommendedUses`),
    /// returning the list of fields that contributed to the match, or `nil` if not all query parts matched.
    private static func matchFlourPrimaryFields(_ f: FlourProfile, query: ParsedFlourQuery) -> [String]? {
        var fields: [String] = []
        func record(_ name: String) {
            if !fields.contains(name) { fields.append(name) }
        }

        // 1. All classification codes must strictly match classification or name.
        for code in query.classificationCodes {
            let inClass = textMatchesFlourClassification(f.classification, target: code)
            let inName = textMatchesFlourClassification(f.name, target: code)
            guard inClass || inName else { return nil }
            if inClass { record("classification") }
            if inName { record("name") }
        }

        // 2. All remaining tokens must each match at least one structured identity field (with country/grain/milling normalization).
        for tok in query.remainingTokens {
            var matched = false
            if textMatchesToken(f.brand, foldedToken: tok) { record("brand"); matched = true }
            if textMatchesToken(f.name, foldedToken: tok) { record("name"); matched = true }
            if textMatchesToken(f.classification, foldedToken: tok) { record("classification"); matched = true }
            if matchesCountry(f.country, target: tok) { record("country"); matched = true }
            if matchesGrainType(f.grainType, target: tok) || textMatchesToken(f.grainType.rawValue, foldedToken: tok) {
                record("grain_type"); matched = true
            }
            if matchesMillingMethod(f.millingMethod, target: tok) || textMatchesToken(f.millingMethod.rawValue, foldedToken: tok) {
                record("milling_method"); matched = true
            }
            if (tok == "organic" || tok == "bio" || tok == "biologisch" || tok == "biologique") && f.isOrganic {
                record("is_organic"); matched = true
            }
            if !matched { return nil }
        }

        return fields
    }

    /// Fallback check including `recommendedUses` and `notes` (used only to populate `mentioned_in_notes_only`).
    private static func matchFlourIncludingNotes(_ f: FlourProfile, query: ParsedFlourQuery) -> Bool {
        let prose = "\(f.recommendedUses) \(f.notes)"
        for code in query.classificationCodes {
            let ok = matchesFlourClassification(f, target: code) || textMatchesFlourClassification(prose, target: code)
            if !ok { return false }
        }
        for tok in query.remainingTokens {
            let inPrimary = textMatchesToken("\(f.brand) \(f.name) \(f.classification)", foldedToken: tok)
                || matchesCountry(f.country, target: tok)
                || matchesGrainType(f.grainType, target: tok)
                || matchesMillingMethod(f.millingMethod, target: tok)
            if !inPrimary && !textMatchesToken(prose, foldedToken: tok) {
                return false
            }
        }
        return true
    }

    private static func extractRelevantExcerpt(from text: String, tokens: [String], maxChars: Int = 160) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxChars else { return trimmed }
        let folded = foldSearchText(trimmed)
        for tok in tokens {
            if let range = folded.range(of: foldSearchText(tok)) {
                let offset = folded.distance(from: folded.startIndex, to: range.lowerBound)
                let startOffset = max(0, offset - 45)
                let startIdx = trimmed.index(trimmed.startIndex, offsetBy: min(startOffset, trimmed.count))
                let endIdx = trimmed.index(startIdx, offsetBy: min(maxChars, trimmed.distance(from: startIdx, to: trimmed.endIndex)))
                let prefix = startOffset > 0 ? "…" : ""
                let suffix = endIdx < trimmed.endIndex ? "…" : ""
                return "\(prefix)\(trimmed[startIdx..<endIdx])\(suffix)"
            }
        }
        return String(trimmed.prefix(maxChars)) + "…"
    }

    // MARK: - Canonical Country, Grain, & Milling Normalization

    private static let countryAliasGroups: [[String]] = [
        ["france", "french", "fr", "francais", "francaise"],
        ["germany", "german", "de", "deutschland", "deutsch", "duits", "duitse"],
        ["netherlands", "the netherlands", "nederland", "dutch", "holland", "nl", "nederlands", "nederlandse"],
        ["italy", "italian", "it", "italia", "italiano", "italiana"],
        ["belgium", "belgian", "be", "belgie", "belgique"],
        ["switzerland", "swiss", "ch", "schweiz", "suisse"],
        ["austria", "austrian", "at", "osterreich"],
        ["united kingdom", "uk", "gb", "britain", "british", "england", "english", "scotland", "scottish", "wales", "welsh"],
        ["united states", "usa", "us", "america", "american"],
        ["canada", "canadian", "ca"],
        ["spain", "spanish", "es", "espana"],
        ["portugal", "portuguese", "pt"],
        ["poland", "polish", "pl", "polska"],
        ["denmark", "danish", "dk", "danmark"],
        ["sweden", "swedish", "se", "sverige"],
        ["norway", "norwegian", "no", "norge"],
        ["japan", "japanese", "jp"],
        ["australia", "australian", "au"]
    ]

    private static let countryAliasLookup: [String: String] = {
        var map: [String: String] = [:]
        for group in countryAliasGroups {
            guard let canonical = group.first else { continue }
            for alias in group {
                map[alias] = canonical
            }
        }
        return map
    }()

    static func canonicalCountry(_ raw: String) -> String? {
        let folded = foldSearchText(raw)
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: "-", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        return countryAliasLookup[folded]
    }

    /// Matches countries across names, demonyms, ISO codes, and native names (`"French"` <-> `"France"`, `"Dutch"`/`"NL"` <-> `"Netherlands"`).
    static func matchesCountry(_ flourCountry: String, target: String) -> Bool {
        if let c1 = canonicalCountry(flourCountry), let c2 = canonicalCountry(target) {
            return c1 == c2
        }
        return textMatchesFreeTokens(flourCountry, query: target)
    }

    private static func compactAlphaNumeric(_ raw: String) -> String {
        foldSearchText(raw).filter { $0.isLetter || $0.isNumber }
    }

    /// Exact alias resolution for `FlourGrainType` so `"wheat"` does NOT bleed into `"Whole Wheat"` or `"Heritage Wheat"`,
    /// while `"wholewheat"`, `"wholemeal"`, `"volkoren"` cleanly resolve to `.wholeWheat`.
    static func resolveGrainType(_ raw: String?) -> FlourGrainType? {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if let exact = FlourGrainType(rawValue: raw) { return exact }
        let key = compactAlphaNumeric(raw)
        switch key {
        case "wheat", "whitewheat", "breadwheat", "commonwheat", "tarwe", "weizen", "ble", "grano":
            return .wheat
        case "wholewheat", "wholemeal", "wholegrainwheat", "volkoren", "vollkorn", "integrale", "complet", "complete", "graham":
            return .wholeWheat
        case "spelt", "dinkel", "epeautre", "farrogrande":
            return .spelt
        case "rye", "rogge", "roggen", "seigle", "segale":
            return .rye
        case "heritagewheat", "heritage", "ancientwheat", "khorasan", "kamut", "redfife", "turkeyred":
            return .heritageWheat
        case "durum", "semolina", "semola", "durumsemolina", "hartweizen", "bledur":
            return .durum
        case "emmer", "farro", "farromedio":
            return .emmer
        case "einkorn", "petitepeautre", "engrain", "farropiccolo":
            return .einkorn
        case "multigrain", "mixedgrain", "meergranen", "mehrkorn":
            return .multigrain
        case "other":
            return .other
        default:
            return nil
        }
    }

    static func matchesGrainType(_ flourGrain: FlourGrainType, target: String) -> Bool {
        if let resolved = resolveGrainType(target) {
            return flourGrain == resolved
        }
        return textMatchesFreeTokens(flourGrain.rawValue, query: target)
    }

    static func resolveMillingMethod(_ raw: String?) -> FlourMillingMethod? {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if let exact = FlourMillingMethod(rawValue: raw) { return exact }
        let key = compactAlphaNumeric(raw)
        if key.contains("mixed") || (key.contains("stone") && key.contains("roller")) { return .mixed }
        if key.contains("stone") || key.contains("meule") || key.contains("steen") || key.contains("stein") { return .stoneMilled }
        if key.contains("roller") || key.contains("cylindre") || key.contains("walzen") { return .rollerMilled }
        if key == "unspecified" || key == "unknown" { return .unspecified }
        return nil
    }

    static func matchesMillingMethod(_ flourMilling: FlourMillingMethod, target: String) -> Bool {
        if let resolved = resolveMillingMethod(target) {
            return flourMilling == resolved
        }
        return textMatchesFreeTokens(flourMilling.rawValue, query: target)
    }

    /// Recognizes queries that are specifically a European flour classification code
    /// (e.g. `T110`, `Type 110`, `T 65`, `Type 1050`, `Typ 550`, `Tipo 00`, `Tipo 1`, `W700`).
    static func isFlourClassificationQuery(_ raw: String) -> Bool {
        let trimmed = foldSearchText(raw)
        guard !trimmed.isEmpty, trimmed.count <= 24 else { return false }
        let pattern = #"^(?:t|typ|type|tipo|w)[\s\-]?(?:00|0|1|2|\d{2,4})$"#
        return trimmed.range(of: pattern, options: .regularExpression) != nil
    }

    /// True if `flour`'s official `classification` or `name` (NEVER `notes` or `recommendedUses`) matches `target`.
    static func matchesFlourClassification(_ flour: FlourProfile, target: String) -> Bool {
        textMatchesFlourClassification(flour.classification, target: target)
            || textMatchesFlourClassification(flour.name, target: target)
    }

    /// Word-boundary normalized classification matching within the same national notation family:
    /// - `T110` / `T 110` / `T-110` / `Type 110` / `Typ 110` match each other (and NEVER `Type 1100` or `Type 1050`).
    /// - `Tipo 00` / `Type 00` match `00` with word boundaries (and NEVER `Tipo 0`).
    /// - `W700` / `W 700` / `Type 700` match each other with word boundaries.
    static func textMatchesFlourClassification(_ text: String, target: String) -> Bool {
        let cleanText = foldSearchText(text)
        let cleanTarget = foldSearchText(target)
        guard !cleanText.isEmpty, !cleanTarget.isEmpty else { return false }

        if let parsed = parseClassificationCode(cleanTarget) {
            let escapedNum = NSRegularExpression.escapedPattern(for: parsed.number)
            let prefixPattern: String
            switch parsed.family {
            case .tipo:
                prefixPattern = #"(?:tipo|type)"#
            case .austrianW:
                prefixPattern = #"(?:w|type|typ)"#
            case .frenchOrGermanType:
                // Note: French T45-T170 & German Type 405-1800 use distinct number ranges (2-3 digits <= 170 vs >= 405),
                // so allowing t|typ|type with word boundaries matches T110 <-> Type 110 <-> T 110 safely without cross-matching!
                prefixPattern = #"(?:t|typ|type|w)"#
            }
            let regexPattern = "(?:^|[^a-z0-9])\(prefixPattern)[\\s\\-]?\(escapedNum)(?:$|[^0-9])"
            return cleanText.range(of: regexPattern, options: .regularExpression) != nil
        }

        // Non-code classification string (e.g. "Ruchmehl", "Integrale", "Wholemeal")
        return textMatchesFreeTokens(cleanText, query: cleanTarget)
    }

    private enum ClassificationFamily {
        case tipo
        case austrianW
        case frenchOrGermanType
    }

    private static func parseClassificationCode(_ lower: String) -> (family: ClassificationFamily, number: String)? {
        guard let regex = try? NSRegularExpression(pattern: #"^(t|typ|type|tipo|w)[\s\-]?(00|0|1|2|\d{2,4})$"#) else {
            return nil
        }
        let ns = lower as NSString
        guard let match = regex.firstMatch(in: lower, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 3 else {
            return nil
        }
        let prefix = ns.substring(with: match.range(at: 1))
        let number = ns.substring(with: match.range(at: 2))
        if prefix == "tipo" || number == "00" || number == "0" || number == "1" || number == "2" {
            return (.tipo, number)
        }
        if prefix == "w" {
            return (.austrianW, number)
        }
        return (.frenchOrGermanType, number)
    }

    private func handleGetFlour(_ call: AgentFunctionCall) async -> AgentFunctionResult {
        guard let id = call.arguments["id"]?.trimmedStringValue else {
            return errorResult(call, "Missing required argument: id")
        }
        let all = await gateway.allFlours()
        guard let flour = all.first(where: { $0.id == id }) else {
            return errorResult(call, "Flour with id '\(id)' not found.")
        }
        return okResult(call, json: Self.encodeFlourFull(flour), summary: "Read \(flour.fullLabel)")
    }

    private func handleCreateFlour(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        guard let brand = call.arguments["brand"]?.trimmedStringValue,
              let name = call.arguments["name"]?.trimmedStringValue,
              let country = call.arguments["country"]?.trimmedStringValue else {
            return errorResult(call, "brand, name, and country are required to create a flour.")
        }

        let allowDuplicate = call.arguments["allow_duplicate"]?.boolValue ?? false
        let grain = Self.parseGrainType(call.arguments["grain_type"]?.trimmedStringValue) ?? .wheat
        let milling = Self.parseMillingMethod(call.arguments["milling_method"]?.trimmedStringValue) ?? .rollerMilled

        let candidate = FlourProfile(
            id: UUID().uuidString,
            brand: brand,
            name: name,
            country: country,
            classification: call.arguments["classification"]?.trimmedStringValue ?? "",
            grainType: grain,
            millingMethod: milling,
            proteinPercent: call.arguments["protein_percent"]?.doubleValue,
            ashPercent: call.arguments["ash_percent"]?.doubleValue,
            wValue: call.arguments["w_value"]?.intValue,
            plRatio: call.arguments["pl_ratio"]?.doubleValue,
            waterAbsorptionPercent: call.arguments["water_absorption_percent"]?.doubleValue,
            fallingNumberSeconds: call.arguments["falling_number_seconds"]?.intValue,
            extractionRatePercent: call.arguments["extraction_rate_percent"]?.doubleValue,
            isOrganic: call.arguments["is_organic"]?.boolValue ?? false,
            recommendedUses: call.arguments["recommended_uses"]?.trimmedStringValue ?? "",
            notes: call.arguments["notes"]?.trimmedStringValue ?? "",
            sourceURL: call.arguments["source_url"]?.trimmedStringValue,
            isBuiltIn: false,
            updatedAt: Date()
        )

        if !allowDuplicate {
            let existing = await gateway.allFlours()
            if let dup = existing.first(where: {
                FlourWebSearchPromptBuilder.areLikelySameFlour(
                    brandA: candidate.brand, nameA: candidate.name, grainA: candidate.grainType, organicA: candidate.isOrganic,
                    brandB: $0.brand, nameB: $0.name, grainB: $0.grainType, organicB: $0.isOrganic,
                    classificationA: candidate.classification, classificationB: $0.classification,
                    sourceURLA: candidate.sourceURL, sourceURLB: $0.sourceURL,
                    proteinA: candidate.proteinPercent, proteinB: $0.proteinPercent,
                    ashA: candidate.ashPercent, ashB: $0.ashPercent,
                    wValueA: candidate.wValue, wValueB: $0.wValue,
                    millingA: candidate.millingMethod, millingB: $0.millingMethod
                )
            }) {
                let payload: [String: Any] = [
                    "status": "duplicate_detected",
                    "message": "A matching flour already exists. Use update_flour on existing_flour.id or call create_flour with allow_duplicate=true.",
                    "existing_flour": Self.encodeFlourCompact(dup)
                ]
                return okResult(call, json: payload, summary: "Skipped duplicate: \(dup.fullLabel)")
            }
        }

        let outcome = try await gateway.createFlour(candidate, turnGroupID: turnGroupID)
        let payload: [String: Any] = [
            "status": "created",
            "flour": Self.encodeFlourFull(outcome.value)
        ]
        return okResult(call, json: payload, summary: outcome.summary, undoToken: outcome.undoToken)
    }

    private func handleUpdateFlour(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        guard let id = call.arguments["id"]?.trimmedStringValue else {
            return errorResult(call, "Missing required argument: id")
        }
        var patch = AgentFlourPatch()
        patch.brand = call.arguments["brand"]?.trimmedStringValue
        patch.name = call.arguments["name"]?.trimmedStringValue
        patch.country = call.arguments["country"]?.trimmedStringValue
        patch.classification = call.arguments["classification"]?.stringValue
        patch.grainType = Self.parseGrainType(call.arguments["grain_type"]?.trimmedStringValue)
        patch.millingMethod = Self.parseMillingMethod(call.arguments["milling_method"]?.trimmedStringValue)
        patch.proteinPercent = call.arguments["protein_percent"]?.doubleValue
        patch.ashPercent = call.arguments["ash_percent"]?.doubleValue
        patch.wValue = call.arguments["w_value"]?.intValue
        patch.plRatio = call.arguments["pl_ratio"]?.doubleValue
        patch.waterAbsorptionPercent = call.arguments["water_absorption_percent"]?.doubleValue
        patch.fallingNumberSeconds = call.arguments["falling_number_seconds"]?.intValue
        patch.extractionRatePercent = call.arguments["extraction_rate_percent"]?.doubleValue
        patch.isOrganic = call.arguments["is_organic"]?.boolValue
        patch.recommendedUses = call.arguments["recommended_uses"]?.stringValue
        patch.notes = call.arguments["notes"]?.stringValue
        patch.sourceURL = call.arguments["source_url"]?.trimmedStringValue

        let outcome = try await gateway.updateFlour(id: id, patch: patch, turnGroupID: turnGroupID)
        return okResult(
            call,
            json: ["status": "updated", "flour": Self.encodeFlourFull(outcome.value)],
            summary: outcome.summary,
            undoToken: outcome.undoToken
        )
    }

    private func handleDuplicateFlour(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        guard let id = call.arguments["id"]?.trimmedStringValue else {
            return errorResult(call, "Missing required argument: id")
        }
        let outcome = try await gateway.duplicateFlour(id: id, newName: call.arguments["new_name"]?.trimmedStringValue, turnGroupID: turnGroupID)
        return okResult(
            call,
            json: ["status": "duplicated", "flour": Self.encodeFlourFull(outcome.value)],
            summary: outcome.summary,
            undoToken: outcome.undoToken
        )
    }

    private func handleDeleteFlour(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        guard let id = call.arguments["id"]?.trimmedStringValue else {
            return errorResult(call, "Missing required argument: id")
        }
        let outcome = try await gateway.deleteFlour(id: id, turnGroupID: turnGroupID)
        return okResult(
            call,
            json: ["status": "deleted", "deleted_name": outcome.value, "id": id],
            summary: outcome.summary,
            undoToken: outcome.undoToken
        )
    }

    private func handleFindDuplicateFlours(_ call: AgentFunctionCall) async -> AgentFunctionResult {
        let flours = await gateway.allFlours()
        let pairs = FlourWebSearchPromptBuilder.findDuplicateFlours(in: flours)
        let encoded: [[String: Any]] = pairs.map { pair in
            [
                "keep": Self.encodeFlourCompact(pair.keep),
                "duplicate": Self.encodeFlourCompact(pair.duplicate)
            ]
        }
        return okResult(
            call,
            json: ["duplicate_pairs_count": pairs.count, "pairs": encoded],
            summary: pairs.isEmpty ? "No duplicate flours found" : "Found \(pairs.count) duplicate pair\(pairs.count == 1 ? "" : "s")"
        )
    }

    private func handleMergeDuplicateFlours(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        guard let keepID = call.arguments["keep_id"]?.trimmedStringValue,
              let removeID = call.arguments["remove_id"]?.trimmedStringValue else {
            return errorResult(call, "keep_id and remove_id are required.")
        }
        let outcome = try await gateway.mergeDuplicateFlours(keepID: keepID, removeID: removeID, turnGroupID: turnGroupID)
        return okResult(
            call,
            json: ["status": "merged", "kept_flour": outcome.value, "keep_id": keepID, "removed_id": removeID],
            summary: outcome.summary,
            undoToken: outcome.undoToken
        )
    }

    private func handleRestoreBuiltInFlours(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        let overwrite = call.arguments["overwrite_modified"]?.boolValue ?? false
        let outcome = try await gateway.restoreBuiltInFlours(overwriteModified: overwrite, turnGroupID: turnGroupID)
        return okResult(
            call,
            json: ["status": "restored", "total_flours_now": outcome.value],
            summary: outcome.summary,
            undoToken: outcome.undoToken
        )
    }

    // MARK: - Recipes Database & Active Workspace Handlers

    private func handleListRecipes(_ call: AgentFunctionCall) async -> AgentFunctionResult {
        let all = await gateway.allRecipes()
        let styleFilter = call.arguments["bread_style"]?.trimmedStringValue.flatMap { BreadStyleID.parse($0) }
        let rawQuery = call.arguments["query"]?.trimmedStringValue
        let parsedQuery = rawQuery.map(Self.parseFlourSearchQuery)
        let hasClassificationQuery = parsedQuery.map { !$0.classificationCodes.isEmpty } ?? false
        let includeNotes = call.arguments["include_notes"]?.boolValue ?? !hasClassificationQuery
        let namesOnly = call.arguments["names_only"]?.boolValue ?? false
        let offset = max(0, call.arguments["offset"]?.intValue ?? 0)
        let limit = max(1, min(250, call.arguments["limit"]?.intValue ?? 50))

        var primaryMatches: [(recipe: RecipePreset, matchedIn: [String])] = []
        var notesOnlyMatches: [(recipe: RecipePreset, noteExcerpt: String)] = []

        for recipe in all {
            if let styleFilter, recipe.input.breadStyle != styleFilter { continue }
            guard let parsedQuery, (!parsedQuery.classificationCodes.isEmpty || !parsedQuery.remainingTokens.isEmpty) else {
                primaryMatches.append((recipe, []))
                continue
            }

            if let matchedFields = Self.matchRecipePrimaryFields(recipe, query: parsedQuery) {
                primaryMatches.append((recipe, matchedFields))
            } else if includeNotes, Self.matchRecipeIncludingNotes(recipe, query: parsedQuery) {
                let proseSource = !recipe.notes.isEmpty
                    ? recipe.notes
                    : [recipe.metadataDefaults.flavorProfile, recipe.metadataDefaults.targetCrumb, recipe.metadataDefaults.targetCrust, recipe.metadataDefaults.scheduleConstraints]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · ")
                let excerpt = Self.extractRelevantExcerpt(from: proseSource, tokens: parsedQuery.allMatchTokens)
                notesOnlyMatches.append((recipe, excerpt))
            }
        }

        let start = min(offset, primaryMatches.count)
        let end = min(start + limit, primaryMatches.count)
        let sliced = Array(primaryMatches[start..<end])
        let hasMore = end < primaryMatches.count

        var payload: [String: Any] = [
            "total_saved_recipes": all.count,
            "matched_count": primaryMatches.count,
            "offset": start,
            "returned_count": sliced.count,
            "has_more": hasMore,
            "recipes": sliced.map { entry -> [String: Any] in
                var obj: [String: Any] = namesOnly
                    ? ["id": entry.recipe.id, "name": entry.recipe.name, "bread_style": entry.recipe.input.breadStyle.rawValue, "subtitle": entry.recipe.subtitle]
                    : Self.encodeRecipeCompact(entry.recipe)
                if !entry.matchedIn.isEmpty {
                    obj["matched_in"] = entry.matchedIn
                }
                return obj
            }
        ]
        if hasMore {
            payload["next_offset"] = end
        }
        if !notesOnlyMatches.isEmpty {
            payload["mentioned_in_notes_only_count"] = notesOnlyMatches.count
            payload["mentioned_in_notes_only"] = notesOnlyMatches.prefix(10).map { entry -> [String: Any] in
                var obj = Self.encodeRecipeCompact(entry.recipe)
                obj["note_excerpt"] = entry.noteExcerpt
                return obj
            }
        }
        return okResult(call, json: payload, summary: "Listed \(sliced.count) of \(primaryMatches.count) saved recipe\(primaryMatches.count == 1 ? "" : "s")")
    }

    private static func matchRecipePrimaryFields(_ recipe: RecipePreset, query: ParsedFlourQuery) -> [String]? {
        var fields: [String] = []
        func record(_ name: String) {
            if !fields.contains(name) { fields.append(name) }
        }

        let blendSummary = recipe.metadataDefaults.effectiveFlourDescription
        let blendSnapshots = recipe.metadataDefaults.flourBlend.map(\.snapshot)

        for code in query.classificationCodes {
            let inName = textMatchesFlourClassification(recipe.name, target: code)
            let inSub = textMatchesFlourClassification(recipe.subtitle, target: code)
            let inBlend = textMatchesFlourClassification(blendSummary, target: code)
                || blendSnapshots.contains { matchesFlourClassification($0, target: code) }
            guard inName || inSub || inBlend else { return nil }
            if inName { record("name") }
            if inSub { record("subtitle") }
            if inBlend { record("flour_blend") }
        }

        for tok in query.remainingTokens {
            var matched = false
            if textMatchesToken(recipe.name, foldedToken: tok) { record("name"); matched = true }
            if textMatchesToken(recipe.subtitle, foldedToken: tok) { record("subtitle"); matched = true }
            if textMatchesToken(blendSummary, foldedToken: tok)
                || blendSnapshots.contains(where: { snap in
                    textMatchesToken(snap.brand, foldedToken: tok)
                        || textMatchesToken(snap.name, foldedToken: tok)
                        || textMatchesToken(snap.classification, foldedToken: tok)
                        || matchesCountry(snap.country, target: tok)
                        || matchesGrainType(snap.grainType, target: tok)
                }) {
                record("flour_blend")
                matched = true
            }
            if !matched { return nil }
        }

        return fields
    }

    private static func matchRecipeIncludingNotes(_ recipe: RecipePreset, query: ParsedFlourQuery) -> Bool {
        let blendSummary = recipe.metadataDefaults.effectiveFlourDescription
        let blendSnapshots = recipe.metadataDefaults.flourBlend.map(\.snapshot)
        let prose = [
            recipe.notes,
            recipe.metadataDefaults.flavorProfile,
            recipe.metadataDefaults.targetCrumb,
            recipe.metadataDefaults.targetCrust,
            recipe.metadataDefaults.scheduleConstraints
        ].joined(separator: " ")

        for code in query.classificationCodes {
            let ok = textMatchesFlourClassification("\(recipe.name) \(recipe.subtitle) \(blendSummary) \(prose)", target: code)
                || blendSnapshots.contains { matchesFlourClassification($0, target: code) }
            if !ok { return false }
        }
        for tok in query.remainingTokens {
            let inPrimary = textMatchesToken("\(recipe.name) \(recipe.subtitle) \(blendSummary)", foldedToken: tok)
                || blendSnapshots.contains { snap in
                    textMatchesToken("\(snap.brand) \(snap.name) \(snap.classification)", foldedToken: tok)
                        || matchesCountry(snap.country, target: tok)
                        || matchesGrainType(snap.grainType, target: tok)
                }
            if !inPrimary && !textMatchesToken(prose, foldedToken: tok) {
                return false
            }
        }
        return true
    }

    private func handleGetRecipe(_ call: AgentFunctionCall) async -> AgentFunctionResult {
        guard let id = call.arguments["id"]?.trimmedStringValue else {
            return errorResult(call, "Missing required argument: id")
        }
        let all = await gateway.allRecipes()
        guard let recipe = all.first(where: { $0.id == id }) else {
            return errorResult(call, "Saved recipe with id '\(id)' not found.")
        }
        return okResult(call, json: Self.encodeRecipeFull(recipe), summary: "Read \"\(recipe.name)\"")
    }

    private func handleListBakeLogs(_ call: AgentFunctionCall) async -> AgentFunctionResult {
        let all = await gateway.allBakeLogs()
        let iso = ISO8601DateFormatter()

        if let exactID = call.arguments["id"]?.trimmedStringValue {
            guard let log = all.first(where: { $0.id == exactID }) else {
                return errorResult(call, "Bake log with id '\(exactID)' not found.")
            }
            var full: [String: Any] = [
                "id": log.id,
                "recipe_id": log.recipeID,
                "recipe_name": log.recipeSnapshot.recipeName,
                "bread_style": log.recipeSnapshot.breadStyle.rawValue,
                "bread_style_name": log.recipeSnapshot.breadStyle.displayName,
                "bake_number": log.bakeNumber,
                "display_title": log.displayTitle,
                "baked_at": iso.string(from: log.bakedAt),
                "as_baked_formula": log.recipeSnapshot.subtitle,
                "temperatures": [
                    "ambient_c": log.temperatures.ambientTempC,
                    "flour_c": log.temperatures.flourTempC,
                    "water_c": log.temperatures.waterTempC,
                    "final_dough_fdt_c": log.temperatures.finalDoughTempC,
                    "cold_retard_c": log.temperatures.coldRetardTempC,
                    "style_metric": log.temperatures.styleMetricValue
                ],
                "stages": log.stages.map { stage -> [String: Any] in
                    var s: [String: Any] = ["phase": stage.phase]
                    if let pDur = stage.plannedDuration { s["planned_duration"] = pDur }
                    if !stage.actualTimeOrDuration.isEmpty { s["actual_time_or_duration"] = stage.actualTimeOrDuration }
                    if !stage.tempOrRise.isEmpty { s["temp_or_rise"] = stage.tempOrRise }
                    if !stage.notes.isEmpty { s["notes"] = stage.notes }
                    return s
                },
                "evaluation": [
                    "overall_rating": log.evaluation.overallRating as Any,
                    "summary": log.evaluation.conciseTagSummary,
                    "style_facets": log.evaluation.styleFacets,
                    "what_worked_well": log.evaluation.whatWorkedWell,
                    "what_to_improve": log.evaluation.whatToImprove
                ],
                "photo_count": log.photos.count
            ]
            if let commit = log.coaching?.commitOutcome {
                full["coaching_outcome"] = [
                    "action": commit.badgeLabel,
                    "adjustments": commit.summaryLines
                ]
            }
            return okResult(call, json: full, summary: "Read \(log.displayTitle) (\(log.recipeSnapshot.recipeName))")
        }

        let recipeIDFilter = call.arguments["recipe_id"]?.trimmedStringValue
        let styleFilter = call.arguments["bread_style"]?.trimmedStringValue.flatMap { BreadStyleID.parse($0) }
        let query = call.arguments["query"]?.trimmedStringValue
        let limit = max(1, min(100, call.arguments["limit"]?.intValue ?? 20))

        let filtered = all.filter { log in
            if let recipeIDFilter, log.recipeID != recipeIDFilter { return false }
            if let styleFilter, log.recipeSnapshot.breadStyle != styleFilter { return false }
            if let query {
                let haystack = [
                    log.recipeSnapshot.recipeName,
                    log.title,
                    log.displayTitle,
                    log.evaluation.conciseTagSummary,
                    log.evaluation.whatWorkedWell,
                    log.evaluation.whatToImprove,
                    log.stages.map(\.notes).joined(separator: " ")
                ].joined(separator: " ")
                if !Self.textMatchesFreeTokens(haystack, query: query) { return false }
            }
            return true
        }

        let sliced = Array(filtered.prefix(limit))
        let rows: [[String: Any]] = sliced.map { log in
            var row: [String: Any] = [
                "id": log.id,
                "recipe_id": log.recipeID,
                "recipe_name": log.recipeSnapshot.recipeName,
                "bread_style": log.recipeSnapshot.breadStyle.rawValue,
                "bake_number": log.bakeNumber,
                "display_title": log.displayTitle,
                "baked_at": iso.string(from: log.bakedAt),
                "as_baked_formula": log.recipeSnapshot.subtitle,
                "is_coached": log.isCoached,
                "photo_count": log.photos.count
            ]
            if !log.temperatures.finalDoughTempC.isEmpty {
                row["fdt_c"] = log.temperatures.finalDoughTempC
            }
            if !log.evaluation.conciseTagSummary.isEmpty {
                row["evaluation_summary"] = log.evaluation.conciseTagSummary
            }
            if !log.evaluation.whatToImprove.isEmpty {
                row["what_to_improve"] = log.evaluation.whatToImprove
            }
            if let commit = log.coaching?.commitOutcome {
                row["agreed_next_bake_plan"] = commit.summaryLines
            }
            return row
        }

        let payload: [String: Any] = [
            "total_bake_logs": all.count,
            "matched_count": filtered.count,
            "returned_count": rows.count,
            "bake_logs": rows
        ]
        return okResult(call, json: payload, summary: "Listed \(rows.count) bake log\(rows.count == 1 ? "" : "s")")
    }

    private func handleCreateRecipe(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        let patch = Self.decodeRecipePatch(from: call.arguments)
        guard let name = patch.name, !name.isEmpty else {
            return errorResult(call, "Missing required argument: name")
        }
        let load = call.arguments["load_into_workspace"]?.boolValue ?? false
        let outcome = try await gateway.createRecipe(patch: patch, loadIntoWorkspace: load, turnGroupID: turnGroupID)
        return okResult(
            call,
            json: ["status": "created", "loaded_into_workspace": load, "recipe": Self.encodeRecipeFull(outcome.value)],
            summary: outcome.summary,
            undoToken: outcome.undoToken
        )
    }

    private func handleUpdateRecipe(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        guard let id = call.arguments["id"]?.trimmedStringValue else {
            return errorResult(call, "Missing required argument: id")
        }
        let patch = Self.decodeRecipePatch(from: call.arguments)
        let outcome = try await gateway.updateRecipe(id: id, patch: patch, turnGroupID: turnGroupID)
        return okResult(
            call,
            json: ["status": "updated", "recipe": Self.encodeRecipeFull(outcome.value)],
            summary: outcome.summary,
            undoToken: outcome.undoToken
        )
    }

    private func handleDuplicateRecipe(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        guard let id = call.arguments["id"]?.trimmedStringValue else {
            return errorResult(call, "Missing required argument: id")
        }
        let outcome = try await gateway.duplicateRecipe(id: id, newName: call.arguments["new_name"]?.trimmedStringValue, turnGroupID: turnGroupID)
        return okResult(
            call,
            json: ["status": "duplicated", "recipe": Self.encodeRecipeFull(outcome.value)],
            summary: outcome.summary,
            undoToken: outcome.undoToken
        )
    }

    private func handleDeleteRecipe(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        guard let id = call.arguments["id"]?.trimmedStringValue else {
            return errorResult(call, "Missing required argument: id")
        }
        let outcome = try await gateway.deleteRecipe(id: id, turnGroupID: turnGroupID)
        return okResult(
            call,
            json: ["status": "deleted", "deleted_name": outcome.value, "id": id],
            summary: outcome.summary,
            undoToken: outcome.undoToken
        )
    }

    private func handleGetActiveRecipe(_ call: AgentFunctionCall) async -> AgentFunctionResult {
        let ws = await gateway.activeWorkspace()
        return okResult(call, json: Self.encodeWorkspace(ws), summary: "Inspected active workspace \"\(ws.recipeName)\"")
    }

    private func handleLoadRecipeIntoWorkspace(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        guard let id = call.arguments["id"]?.trimmedStringValue else {
            return errorResult(call, "Missing required argument: id")
        }
        let outcome = try await gateway.loadRecipeIntoWorkspace(id: id, turnGroupID: turnGroupID)
        return okResult(
            call,
            json: ["status": "loaded", "recipe": Self.encodeRecipeFull(outcome.value)],
            summary: outcome.summary,
            undoToken: outcome.undoToken
        )
    }

    private func handleUpdateActiveRecipe(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        let patch = Self.decodeRecipePatch(from: call.arguments)
        let outcome = try await gateway.updateActiveWorkspace(patch: patch, turnGroupID: turnGroupID)
        return okResult(
            call,
            json: ["status": "updated_workspace", "workspace": Self.encodeWorkspace(outcome.value)],
            summary: outcome.summary,
            undoToken: outcome.undoToken
        )
    }

    private func handleUpdateKitchenProfile(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        let outcome = try await gateway.updateKitchenProfile(
            ambientTempC: call.arguments["ambient_temp_c"]?.trimmedStringValue,
            coldRetardTempC: call.arguments["cold_retard_temp_c"]?.trimmedStringValue,
            proofingVessel: call.arguments["proofing_vessel"]?.trimmedStringValue,
            bakingSetup: call.arguments["baking_setup"]?.trimmedStringValue,
            turnGroupID: turnGroupID
        )
        let p = outcome.value
        return okResult(
            call,
            json: [
                "status": "updated_kitchen_profile",
                "ambient_temp_c": p.ambientTempC,
                "cold_retard_temp_c": p.coldRetardTempC,
                "proofing_vessel": p.proofingVessel,
                "baking_setup": p.bakingSetup
            ],
            summary: outcome.summary,
            undoToken: outcome.undoToken
        )
    }

    private func handleCalculateBakerMath(_ call: AgentFunctionCall) -> AgentFunctionResult {
        let patch = Self.decodeRecipePatch(from: call.arguments)
        var input = RecipeInput()
        AgentPatchApplier.applyInputPatch(patch, to: &input)
        let solved = BakerMathSolver.solve(input)
        let summary: String
        if let tf = solved.totalFlour?.value, let h = solved.trueHydrationPercent?.value {
            summary = "Solved: \(Int(tf.rounded()))g flour · \(String(format: "%.1f%%", h)) hydr"
        } else {
            summary = "Solver status: \(Self.solveStatusString(solved.status))"
        }
        return okResult(call, json: Self.encodeSolved(solved), summary: summary)
    }

    // MARK: - Persistent Memory Handlers

    private func handleSearchMemories(_ call: AgentFunctionCall) async -> AgentFunctionResult {
        let all = await gateway.allMemories()
        let query = call.arguments["query"]?.trimmedStringValue
        let category = call.arguments["category"]?.trimmedStringValue.map { AgentMemoryCategory.parse($0) }
        let tags = call.arguments["tags"]?.arrayValue?.compactMap(\.trimmedStringValue) ?? []
        let rid = call.arguments["linked_recipe_id"]?.trimmedStringValue
        let fid = call.arguments["linked_flour_id"]?.trimmedStringValue
        let includeSuperseded = call.arguments["include_superseded"]?.boolValue ?? false
        let offset = max(0, call.arguments["offset"]?.intValue ?? 0)
        let limit = max(1, min(100, call.arguments["limit"]?.intValue ?? 15))

        let allMatches = memoryStore.search(
            query: query,
            category: category,
            tags: tags,
            linkedRecipeID: rid,
            linkedFlourID: fid,
            includeSuperseded: includeSuperseded,
            limit: max(offset + limit, 100),
            in: all
        )

        let start = min(offset, allMatches.count)
        let end = min(start + limit, allMatches.count)
        let sliced = Array(allMatches[start..<end])
        let hasMore = end < allMatches.count

        if !sliced.isEmpty {
            await gateway.recordMemoryAccess(ids: sliced.map(\.item.id))
        }

        var payload: [String: Any] = [
            "total_active_memories": all.filter { !$0.isSuperseded }.count,
            "matched_count": allMatches.count,
            "offset": start,
            "returned_count": sliced.count,
            "has_more": hasMore,
            "memories": sliced.map { Self.encodeMemory($0.item, score: $0.score) }
        ]
        if hasMore {
            payload["next_offset"] = end
        }
        return okResult(call, json: payload, summary: "Recalled \(sliced.count) memor\(sliced.count == 1 ? "y" : "ies")")
    }

    private func handleListMemoryOverview(_ call: AgentFunctionCall) async -> AgentFunctionResult {
        let all = await gateway.allMemories()
        let ov = memoryStore.overview(from: all)
        var countsDict: [String: Int] = [:]
        for (cat, count) in ov.countsByCategory {
            countsDict[cat.rawValue] = count
        }
        let iso = ISO8601DateFormatter()
        let payload: [String: Any] = [
            "active_count": ov.activeCount,
            "superseded_count": ov.supersededCount,
            "pinned_count": ov.pinnedCount,
            "counts_by_category": countsDict,
            "recent": ov.recentTitles.map { [
                "id": $0.id,
                "category": $0.category.rawValue,
                "title": $0.title,
                "updated_at": iso.string(from: $0.updatedAt)
            ] }
        ]
        return okResult(call, json: payload, summary: "\(ov.activeCount) active memories")
    }

    private func handleSaveMemory(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        guard let title = call.arguments["title"]?.trimmedStringValue,
              let content = call.arguments["content"]?.trimmedStringValue else {
            return errorResult(call, "title and content are required for save_memory.")
        }
        let category = AgentMemoryCategory.parse(call.arguments["category"]?.trimmedStringValue)
        let tags = call.arguments["tags"]?.arrayValue?.compactMap(\.trimmedStringValue) ?? []
        let recipeIDs = call.arguments["linked_recipe_ids"]?.arrayValue?.compactMap(\.trimmedStringValue) ?? []
        let flourIDs = call.arguments["linked_flour_ids"]?.arrayValue?.compactMap(\.trimmedStringValue) ?? []
        let importance = call.arguments["importance"]?.intValue ?? 3
        let confidence = call.arguments["confidence"]?.doubleValue ?? 0.85
        let source = AgentMemorySource.parse(call.arguments["source"]?.trimmedStringValue)
        let isPinned = call.arguments["is_pinned"]?.boolValue ?? (importance >= 5)

        let existing = await gateway.allMemories()
        let potentialDups = memoryStore.findPotentialDuplicates(title: title, content: content, in: existing)

        let item = AgentMemoryItem(
            category: category,
            title: title,
            content: content,
            tags: tags,
            linkedRecipeIDs: recipeIDs,
            linkedFlourIDs: flourIDs,
            importance: importance,
            confidence: confidence,
            isPinned: isPinned,
            source: source
        )
        let outcome = try await gateway.saveMemory(item, turnGroupID: turnGroupID)
        let event = AgentMemoryEvent(
            memoryID: outcome.value.id,
            kind: .saved,
            title: outcome.value.title,
            categoryLabel: outcome.value.category.displayName,
            undoToken: outcome.undoToken
        )

        var payload: [String: Any] = [
            "status": "saved",
            "memory": Self.encodeMemory(outcome.value, score: nil)
        ]
        if !potentialDups.isEmpty {
            payload["similar_existing_memories"] = potentialDups.prefix(3).map { ["id": $0.id, "title": $0.title] }
        }
        return okResult(call, json: payload, summary: outcome.summary, undoToken: outcome.undoToken, memoryEvent: event)
    }

    private func handleUpdateMemory(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        guard let id = call.arguments["id"]?.trimmedStringValue else {
            return errorResult(call, "Missing required argument: id")
        }
        let outcome = try await gateway.updateMemory(
            id: id,
            title: call.arguments["title"]?.trimmedStringValue,
            content: call.arguments["content"]?.trimmedStringValue,
            category: call.arguments["category"]?.trimmedStringValue.map { AgentMemoryCategory.parse($0) },
            tags: call.arguments["tags"]?.arrayValue?.compactMap(\.trimmedStringValue),
            linkedRecipeIDs: call.arguments["linked_recipe_ids"]?.arrayValue?.compactMap(\.trimmedStringValue),
            linkedFlourIDs: call.arguments["linked_flour_ids"]?.arrayValue?.compactMap(\.trimmedStringValue),
            importance: call.arguments["importance"]?.intValue,
            confidence: call.arguments["confidence"]?.doubleValue,
            isPinned: call.arguments["is_pinned"]?.boolValue,
            supersedeOldID: call.arguments["supersede_old_id"]?.trimmedStringValue,
            turnGroupID: turnGroupID
        )
        let event = AgentMemoryEvent(
            memoryID: outcome.value.id,
            kind: .updated,
            title: outcome.value.title,
            categoryLabel: outcome.value.category.displayName,
            undoToken: outcome.undoToken
        )
        return okResult(
            call,
            json: ["status": "updated", "memory": Self.encodeMemory(outcome.value, score: nil)],
            summary: outcome.summary,
            undoToken: outcome.undoToken,
            memoryEvent: event
        )
    }

    private func handleDeleteMemory(_ call: AgentFunctionCall, turnGroupID: String) async throws -> AgentFunctionResult {
        guard let id = call.arguments["id"]?.trimmedStringValue else {
            return errorResult(call, "Missing required argument: id")
        }
        let outcome = try await gateway.deleteMemory(id: id, turnGroupID: turnGroupID)
        let event = AgentMemoryEvent(
            memoryID: id,
            kind: .deleted,
            title: outcome.value,
            categoryLabel: "Memory",
            undoToken: outcome.undoToken
        )
        return okResult(
            call,
            json: ["status": "deleted", "deleted_title": outcome.value, "id": id],
            summary: outcome.summary,
            undoToken: outcome.undoToken,
            memoryEvent: event
        )
    }

    // MARK: - Native Web Crawler Handlers

    private func handleFetchWebpage(_ call: AgentFunctionCall) async throws -> AgentFunctionResult {
        guard let url = call.arguments["url"]?.trimmedStringValue else {
            return errorResult(call, "Missing required argument: url")
        }
        let includeLinks = call.arguments["include_links"]?.boolValue ?? true
        let maxChars = call.arguments["max_chars"]?.intValue ?? 12_000
        let page = try await webCrawler.fetchWebpage(url: url, includeLinks: includeLinks, maxChars: maxChars)

        var payload: [String: Any] = [
            "url": page.finalURL,
            "status_code": page.statusCode,
            "content_type": page.contentType,
            "title": page.title,
            "truncated": page.truncated,
            "text": page.extractedText
        ]
        if let desc = page.metaDescription { payload["meta_description"] = desc }
        if !page.structuredDataJSON.isEmpty { payload["structured_json_ld"] = page.structuredDataJSON }
        if includeLinks && !page.links.isEmpty {
            payload["links"] = page.links.prefix(40).map { ["text": $0.text, "url": $0.url] }
        }
        let cite = WebCitation(title: page.title, url: page.finalURL)
        return okResult(call, json: payload, summary: "Fetched \(page.title)", citations: [cite])
    }

    private func handleCrawlWebsite(_ call: AgentFunctionCall) async throws -> AgentFunctionResult {
        guard let startURL = call.arguments["start_url"]?.trimmedStringValue else {
            return errorResult(call, "Missing required argument: start_url")
        }
        let urlContains = call.arguments["url_contains"]?.trimmedStringValue
        let maxPages = call.arguments["max_pages"]?.intValue ?? 5
        let maxDepth = call.arguments["max_depth"]?.intValue ?? 1
        let sameDomainOnly = call.arguments["same_domain_only"]?.boolValue ?? true

        let crawl = try await webCrawler.crawlWebsite(
            startURL: startURL,
            urlContains: urlContains,
            maxPages: maxPages,
            maxDepth: maxDepth,
            sameDomainOnly: sameDomainOnly
        )

        let payload: [String: Any] = [
            "start_url": crawl.startURL,
            "crawled_pages_count": crawl.pages.count,
            "skipped_urls": crawl.skippedURLs,
            "errors": crawl.errors,
            "pages": crawl.pages.map { page -> [String: Any] in
                var p: [String: Any] = [
                    "url": page.finalURL,
                    "title": page.title,
                    "text": page.extractedText
                ]
                if !page.structuredDataJSON.isEmpty {
                    p["structured_json_ld"] = page.structuredDataJSON
                }
                return p
            }
        ]
        let citations = crawl.pages.map { WebCitation(title: $0.title, url: $0.finalURL) }
        return okResult(
            call,
            json: payload,
            summary: "Crawled \(crawl.pages.count) page\(crawl.pages.count == 1 ? "" : "s")",
            citations: citations
        )
    }

    // MARK: - Argument Decoding & Encoding Helpers

    public static func decodeRecipePatch(from args: [String: JSONValue]) -> AgentRecipePatch {
        var patch = AgentRecipePatch()
        patch.name = args["name"]?.trimmedStringValue
        patch.subtitle = args["subtitle"]?.trimmedStringValue
        if let rawStyle = args["bread_style"]?.trimmedStringValue {
            patch.breadStyle = BreadStyleID.parse(rawStyle)
        }
        if let rawPref = args["preferment_type"]?.trimmedStringValue {
            patch.prefermentType = PrefermentType.parse(rawPref)
        }
        if let rawBasis = args["input_basis"]?.trimmedStringValue?.lowercased() {
            if rawBasis.contains("net") { patch.inputBasis = .netMix }
            else if rawBasis.contains("total") { patch.inputBasis = .totalFormula }
        }
        patch.flourGrams = args["flour_grams"]?.doubleValue
        patch.waterGrams = args["water_grams"]?.doubleValue
        patch.waterPercent = args["water_percent"]?.doubleValue
        patch.levainGrams = args["levain_grams"]?.doubleValue
        patch.levainPercent = args["levain_percent"]?.doubleValue
        patch.levainHydration = args["levain_hydration"]?.doubleValue
        patch.yeastGrams = args["yeast_grams"]?.doubleValue
        patch.yeastPercent = args["yeast_percent"]?.doubleValue
        if let rawYeast = args["yeast_type"]?.trimmedStringValue {
            patch.yeastType = RecipeFormulaChange.parseYeastType(rawYeast)
        }
        patch.saltGrams = args["salt_grams"]?.doubleValue
        patch.saltPercent = args["salt_percent"]?.doubleValue
        patch.fatGrams = args["fat_grams"]?.doubleValue
        patch.fatPercent = args["fat_percent"]?.doubleValue
        if let rawFat = args["fat_kind"]?.trimmedStringValue {
            patch.fatKind = FatKind.parse(rawFat)
        }
        patch.sweetenerGrams = args["sweetener_grams"]?.doubleValue
        patch.sweetenerPercent = args["sweetener_percent"]?.doubleValue
        if let rawSweet = args["sweetener_kind"]?.trimmedStringValue {
            patch.sweetenerKind = SweetenerKind.parse(rawSweet)
        }
        patch.eggGrams = args["egg_grams"]?.doubleValue
        patch.eggPercent = args["egg_percent"]?.doubleValue
        if let rawEgg = args["egg_kind"]?.trimmedStringValue {
            patch.eggKind = EggKind.parse(rawEgg)
        }
        patch.dairyGrams = args["dairy_grams"]?.doubleValue
        patch.dairyPercent = args["dairy_percent"]?.doubleValue
        if let rawDairy = args["dairy_kind"]?.trimmedStringValue {
            patch.dairyKind = DairyKind.parse(rawDairy)
        }
        patch.targetDoughWeight = args["target_dough_weight"]?.doubleValue
        patch.loafCount = args["loaf_count"]?.intValue

        if let blendArr = args["flour_blend"]?.arrayValue {
            var specs: [(flourID: String, percentage: Double)] = []
            for item in blendArr {
                if let obj = item.objectValue,
                   let fid = obj["flour_id"]?.trimmedStringValue,
                   let pct = obj["percentage"]?.doubleValue, pct > 0 {
                    specs.append((flourID: fid, percentage: pct))
                }
            }
            patch.flourBlendSpecs = specs
        }

        patch.flourDescription = args["flour_description"]?.stringValue
        patch.waterTemperatureC = args["water_temperature_c"]?.trimmedStringValue
        patch.levainState = args["levain_state"]?.stringValue
        patch.targetCrumb = args["target_crumb"]?.stringValue
        patch.targetCrust = args["target_crust"]?.stringValue
        patch.flavorProfile = args["flavor_profile"]?.stringValue
        patch.scheduleConstraints = args["schedule_constraints"]?.stringValue
        patch.notes = args["notes"]?.stringValue

        if let rawSteps = args["process_steps"]?.arrayValue {
            let steps: [BakingProcessStep] = rawSteps.compactMap { item in
                guard let obj = item.objectValue,
                      let phase = obj["phase"]?.trimmedStringValue,
                      let instr = obj["instruction"]?.trimmedStringValue else { return nil }
                return BakingProcessStep(phase: phase, instruction: instr)
            }
            if !steps.isEmpty {
                let modeRaw = args["process_mode"]?.trimmedStringValue?.lowercased() ?? "update_phases"
                let mode: ProcessChangeMode = {
                    switch modeRaw {
                    case "replace_steps", "replace": return .replaceSteps
                    case "append_note", "append": return .appendNote
                    default: return .updatePhases
                    }
                }()
                patch.processChange = RecipeProcessChange(mode: mode, steps: steps)
            }
        }
        return patch
    }

    private static func parseGrainType(_ raw: String?) -> FlourGrainType? {
        resolveGrainType(raw)
    }

    private static func parseMillingMethod(_ raw: String?) -> FlourMillingMethod? {
        resolveMillingMethod(raw)
    }

    private static func encodeFlourCompact(_ f: FlourProfile) -> [String: Any] {
        var obj: [String: Any] = [
            "id": f.id,
            "brand": f.brand,
            "name": f.name,
            "country": f.country,
            "classification": f.classification,
            "grain_type": f.grainType.rawValue,
            "is_organic": f.isOrganic,
            "is_built_in": f.isBuiltIn
        ]
        if let v = f.proteinPercent { obj["protein_percent"] = v }
        if let v = f.ashPercent { obj["ash_percent"] = v }
        if let v = f.wValue { obj["w_value"] = v }
        if let v = f.plRatio { obj["pl_ratio"] = v }
        if let v = f.waterAbsorptionPercent { obj["water_absorption_percent"] = v }
        return obj
    }

    private static func encodeFlourFull(_ f: FlourProfile) -> [String: Any] {
        var obj = encodeFlourCompact(f)
        obj["milling_method"] = f.millingMethod.rawValue
        obj["strength_tier"] = f.strengthTier
        if let v = f.fallingNumberSeconds { obj["falling_number_seconds"] = v }
        if let v = f.extractionRatePercent { obj["extraction_rate_percent"] = v }
        if !f.recommendedUses.isEmpty { obj["recommended_uses"] = f.recommendedUses }
        if !f.notes.isEmpty { obj["notes"] = f.notes }
        if let url = f.sourceURL { obj["source_url"] = url }
        return obj
    }

    private static func encodeRecipeCompact(_ r: RecipePreset) -> [String: Any] {
        let solved = BakerMathSolver.solve(r.input)
        var obj: [String: Any] = [
            "id": r.id,
            "name": r.name,
            "bread_style": r.input.breadStyle.rawValue,
            "bread_style_name": r.input.breadStyle.displayName,
            "preferment_type": r.input.prefermentType.rawValue,
            "subtitle": r.subtitle,
            "flour_blend": r.metadataDefaults.effectiveFlourDescription
        ]
        if let loaves = r.loafCount { obj["loaf_count"] = loaves }
        if let tf = solved.totalFlour?.value { obj["total_flour_g"] = round1(tf) }
        if let h = solved.trueHydrationPercent?.value { obj["hydration_percent"] = round1(h) }
        if let eff = solved.effectiveLiquidHydrationPercent { obj["effective_liquid_hydration_percent"] = round1(eff) }
        if let l = solved.levainPercent?.value { obj["levain_percent"] = round1(l) }
        if let y = solved.yeastPercent?.value { obj["yeast_percent"] = round2(y) }
        if let s = solved.saltPercent?.value { obj["salt_percent"] = round2(s) }
        if let f = solved.fatPercent?.value, f > 0.0001 { obj["fat_percent"] = round1(f) }
        if let sw = solved.sweetenerPercent?.value, sw > 0.0001 { obj["sweetener_percent"] = round1(sw) }
        if let e = solved.eggPercent?.value, e > 0.0001 { obj["egg_percent"] = round1(e) }
        if let d = solved.dairyPercent?.value, d > 0.0001 { obj["dairy_percent"] = round1(d) }
        return obj
    }

    private static func encodeRecipeFull(_ r: RecipePreset) -> [String: Any] {
        let solved = BakerMathSolver.solve(r.input)
        var obj = encodeRecipeCompact(r)
        obj["notes"] = r.notes
        obj["input_basis"] = r.input.inputBasis.rawValue
        obj["yeast_type"] = r.input.yeastType.rawValue
        obj["levain_hydration"] = r.input.levainHydration
        obj["solved"] = encodeSolved(solved)
        obj["flour_components"] = r.metadataDefaults.flourBlend.map { [
            "flour_id": $0.flourID,
            "name": $0.snapshot.fullLabel,
            "percentage": $0.percentage
        ] }
        obj["metadata"] = [
            "flour_description": r.metadataDefaults.flourDescription,
            "water_temperature_c": r.metadataDefaults.waterTemperatureC,
            "levain_state": r.metadataDefaults.levainState,
            "target_crumb": r.metadataDefaults.targetCrumb,
            "target_crust": r.metadataDefaults.targetCrust,
            "flavor_profile": r.metadataDefaults.flavorProfile,
            "schedule_constraints": r.metadataDefaults.scheduleConstraints
        ]
        return obj
    }

    private static func encodeWorkspace(_ ws: ActiveWorkspaceState) -> [String: Any] {
        var obj: [String: Any] = [
            "recipe_name": ws.recipeName,
            "bread_style": ws.input.breadStyle.rawValue,
            "bread_style_name": ws.input.breadStyle.displayName,
            "preferment_type": ws.input.prefermentType.rawValue,
            "baker_notes": ws.bakerNotes,
            "input_basis": ws.input.inputBasis.rawValue,
            "yeast_type": ws.input.yeastType.rawValue,
            "levain_hydration": ws.input.levainHydration,
            "solved": encodeSolved(ws.solved),
            "flour_components": ws.bakingContext.flourBlend.map { [
                "flour_id": $0.flourID,
                "name": $0.snapshot.fullLabel,
                "percentage": $0.percentage,
                "specs": $0.snapshot.compactSpecSummary
            ] },
            "metadata": [
                "flour_description": ws.bakingContext.flourDescription,
                "water_temperature_c": ws.bakingContext.waterTemperatureC,
                "levain_state": ws.bakingContext.levainState,
                "ambient_temp_c": ws.bakingContext.ambientTempC,
                "cold_retard_temp_c": ws.bakingContext.coldRetardTempC,
                "proofing_vessel": ws.bakingContext.proofingVessel,
                "baking_setup": ws.bakingContext.bakingSetup,
                "target_crumb": ws.bakingContext.targetCrumb,
                "target_crust": ws.bakingContext.targetCrust,
                "flavor_profile": ws.bakingContext.flavorProfile,
                "schedule_constraints": ws.bakingContext.scheduleConstraints
            ]
        ]
        if let activeID = ws.activeRecipeID { obj["active_saved_recipe_id"] = activeID }
        if let loaves = ws.loafCount { obj["loaf_count"] = loaves }
        return obj
    }

    private static func encodeSolved(_ s: SolvedRecipe) -> [String: Any] {
        var obj: [String: Any] = [
            "status": solveStatusString(s.status),
            "bread_style": s.breadStyle.rawValue,
            "preferment_type": s.prefermentType.rawValue,
            "yeast_type": s.yeastType.rawValue,
            "levain_hydration": s.levainHydration
        ]
        if let v = s.totalFlour?.value { obj["total_flour_g"] = round1(v) }
        if let v = s.totalWater?.value { obj["total_water_g"] = round1(v) }
        if let v = s.trueHydrationPercent?.value { obj["true_hydration_percent"] = round1(v) }
        if let v = s.effectiveLiquidHydrationPercent { obj["effective_liquid_hydration_percent"] = round1(v) }
        if let v = s.netFlour?.value { obj["net_flour_g"] = round1(v) }
        if let v = s.netWater?.value { obj["net_water_g"] = round1(v) }
        if let v = s.mixHydrationPercent { obj["mix_hydration_percent"] = round1(v) }
        if let v = s.levainGrams?.value { obj["levain_g"] = round1(v) }
        if let v = s.levainPercent?.value { obj["levain_percent"] = round1(v) }
        if let v = s.prefermentedFlourPercent { obj["pff_percent"] = round1(v) }
        if let v = s.yeastGrams?.value { obj["yeast_g"] = round2(v) }
        if let v = s.yeastPercent?.value { obj["yeast_percent"] = round2(v) }
        if let v = s.saltGrams?.value { obj["salt_g"] = round1(v) }
        if let v = s.saltPercent?.value { obj["salt_percent"] = round2(v) }
        if let v = s.fatGrams?.value, v > 0.0001 {
            obj["fat_g"] = round1(v)
            obj["fat_kind"] = s.fatKind.rawValue
        }
        if let v = s.fatPercent?.value, v > 0.0001 { obj["fat_percent"] = round1(v) }
        if let v = s.sweetenerGrams?.value, v > 0.0001 {
            obj["sweetener_g"] = round1(v)
            obj["sweetener_kind"] = s.sweetenerKind.rawValue
        }
        if let v = s.sweetenerPercent?.value, v > 0.0001 { obj["sweetener_percent"] = round1(v) }
        if let v = s.eggGrams?.value, v > 0.0001 {
            obj["egg_g"] = round1(v)
            obj["egg_kind"] = s.eggKind.rawValue
        }
        if let v = s.eggPercent?.value, v > 0.0001 { obj["egg_percent"] = round1(v) }
        if let v = s.dairyGrams?.value, v > 0.0001 {
            obj["dairy_g"] = round1(v)
            obj["dairy_kind"] = s.dairyKind.rawValue
        }
        if let v = s.dairyPercent?.value, v > 0.0001 { obj["dairy_percent"] = round1(v) }
        if let scald = s.scaldBreakdown {
            obj["scald_or_soaker"] = [
                "kind": scald.kind.rawValue,
                "dry_g": round1(scald.dryGrams),
                "liquid_g": round1(scald.liquidGrams),
                "total_g": round1(scald.totalGrams)
            ]
        }
        if let v = s.totalDoughWeight?.value { obj["total_dough_weight_g"] = round1(v) }
        if !s.issues.isEmpty {
            obj["issues"] = s.issues.map { ["severity": "\($0.severity)", "title": $0.title, "detail": $0.detail] }
        }
        return obj
    }

    private static func encodeMemory(_ m: AgentMemoryItem, score: Double?) -> [String: Any] {
        let iso = ISO8601DateFormatter()
        var obj: [String: Any] = [
            "id": m.id,
            "category": m.category.rawValue,
            "title": m.title,
            "content": m.content,
            "tags": m.tags,
            "linked_recipe_ids": m.linkedRecipeIDs,
            "linked_flour_ids": m.linkedFlourIDs,
            "importance": m.importance,
            "confidence": m.confidence,
            "is_pinned": m.isPinned,
            "source": m.source.rawValue,
            "updated_at": iso.string(from: m.updatedAt)
        ]
        if let sid = m.supersededByID { obj["superseded_by_id"] = sid }
        if let score { obj["relevance_score"] = round2(score) }
        return obj
    }

    private static func solveStatusString(_ status: SolveStatus) -> String {
        switch status {
        case .solved: return "solved"
        case .needsWeightAnchor: return "needs_weight_anchor"
        case .incomplete: return "incomplete"
        case .invalid: return "invalid"
        }
    }

    private static func round1(_ v: Double) -> Double { (v * 10).rounded() / 10 }
    private static func round2(_ v: Double) -> Double { (v * 100).rounded() / 100 }

    private func okResult(
        _ call: AgentFunctionCall,
        json: [String: Any],
        summary: String,
        undoToken: String? = nil,
        citations: [WebCitation] = [],
        memoryEvent: AgentMemoryEvent? = nil
    ) -> AgentFunctionResult {
        let text: String
        if let data = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            text = str
        } else {
            text = "{\"status\":\"ok\"}"
        }
        return AgentFunctionResult(
            callId: call.id,
            name: call.name,
            isError: false,
            resultText: text,
            summary: summary,
            undoToken: undoToken,
            citations: citations,
            memoryEvent: memoryEvent
        )
    }

    private func errorResult(_ call: AgentFunctionCall, _ message: String) -> AgentFunctionResult {
        let payload: [String: Any] = ["error": message]
        let text = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{\"error\":\"\(message)\"}"
        return AgentFunctionResult(
            callId: call.id,
            name: call.name,
            isError: true,
            resultText: text,
            summary: "Error: \(message)"
        )
    }
}
