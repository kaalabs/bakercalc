import Foundation

/// Turn-level tool scoping to keep active tool counts lean, fast, and aligned with Gemini best practices (<= 18 tools).
public enum AgentToolScope: Equatable, Sendable {
    /// Active recipe on screen is already injected verbatim; no tools needed (instant 1-turn response).
    case activeRecipeDirect
    /// Pure read-only local database/memory inventory queries (no web tools, no mutation schemas).
    case localDatabaseReadOnly
    /// Full agentic capabilities (databases CRUD, workspace, memory, solver, web search & crawling).
    case full
}

/// Canonical names, metadata, and Gemini Interactions API JSON Schemas for all agent tools.
/// Consolidated to 16 crisp custom tools (within Gemini's 10-20 tool sweet spot) while preserving 100% full rights.
public enum AgentToolCatalog {

    // MARK: - Tool Names

    public enum Name {
        // End-to-end plan confirmation
        public static let requestPlanApproval = "request_plan_approval"

        // Consolidated Flour Database Tools (5)
        public static let listFlours = "list_flours"
        public static let searchFlours = "search_flours"
        public static let upsertFlour = "upsert_flour"
        public static let deleteFlour = "delete_flour"
        public static let maintainFlourDatabase = "maintain_flour_database"

        // Consolidated Recipes Database, Baker's Logs & Live Workspace Tools (6)
        public static let listRecipes = "list_recipes"
        public static let listBakeLogs = "list_bake_logs"
        public static let upsertRecipe = "upsert_recipe"
        public static let deleteRecipe = "delete_recipe"
        public static let workspaceRecipe = "workspace_recipe"
        public static let calculateBakerMath = "calculate_baker_math"

        // Consolidated Persistent Agent Memory Tools (3)
        public static let recallMemories = "recall_memories"
        public static let storeMemory = "store_memory"
        public static let deleteMemory = "delete_memory"

        // Native Web Crawling Tools (2)
        public static let fetchWebpage = "fetch_webpage"
        public static let crawlWebsite = "crawl_website"

        // Legacy Tool Aliases (kept supported by AgentToolDispatcher for backward compatibility)
        public static let getFlour = "get_flour"
        public static let createFlour = "create_flour"
        public static let updateFlour = "update_flour"
        public static let duplicateFlour = "duplicate_flour"
        public static let findDuplicateFlours = "find_duplicate_flours"
        public static let mergeDuplicateFlours = "merge_duplicate_flours"
        public static let restoreBuiltInFlours = "restore_builtin_flours"
        public static let getRecipe = "get_recipe"
        public static let createRecipe = "create_recipe"
        public static let updateRecipe = "update_recipe"
        public static let duplicateRecipe = "duplicate_recipe"
        public static let getActiveRecipe = "get_active_recipe"
        public static let loadRecipeIntoWorkspace = "load_recipe_into_workspace"
        public static let updateActiveRecipe = "update_active_recipe"
        public static let updateKitchenProfile = "update_kitchen_profile"
        public static let searchMemories = "search_memories"
        public static let listMemoryOverview = "list_memory_overview"
        public static let saveMemory = "save_memory"
        public static let updateMemory = "update_memory"
    }

    // MARK: - Classification Helpers (Call-Aware)

    public static let unconditionallyPlanGatedTools: Set<String> = [
        Name.upsertFlour, Name.createFlour, Name.updateFlour, Name.duplicateFlour,
        Name.deleteFlour, Name.mergeDuplicateFlours, Name.restoreBuiltInFlours,
        Name.upsertRecipe, Name.createRecipe, Name.updateRecipe, Name.duplicateRecipe,
        Name.deleteRecipe, Name.loadRecipeIntoWorkspace, Name.updateActiveRecipe,
        Name.updateKitchenProfile, Name.deleteMemory
    ]

    public static func requiresPlanApproval(_ toolName: String) -> Bool {
        unconditionallyPlanGatedTools.contains(toolName)
            || toolName == Name.workspaceRecipe
            || toolName == Name.maintainFlourDatabase
    }

    /// Call-aware plan gating: read-only actions (`workspace_recipe(action: "get")`,
    /// `maintain_flour_database(action: "find_duplicates")`) execute autonomously without plan confirmation.
    public static func requiresPlanApproval(for call: AgentFunctionCall) -> Bool {
        if unconditionallyPlanGatedTools.contains(call.name) {
            return true
        }
        if call.name == Name.workspaceRecipe {
            let action = call.arguments["action"]?.trimmedStringValue?.lowercased() ?? "get"
            return action != "get"
        }
        if call.name == Name.maintainFlourDatabase {
            let action = call.arguments["action"]?.trimmedStringValue?.lowercased() ?? "find_duplicates"
            return action != "find_duplicates"
        }
        return false
    }

    public static func isMutating(for call: AgentFunctionCall) -> Bool {
        requiresPlanApproval(for: call)
            || call.name == Name.storeMemory
            || call.name == Name.saveMemory
            || call.name == Name.updateMemory
    }

    public static func isWorkspaceOrDatabaseMutation(for call: AgentFunctionCall) -> Bool {
        guard call.name != Name.deleteMemory else { return false }
        return requiresPlanApproval(for: call)
    }

    public static func group(for toolName: String) -> AgentToolCallTrace.Group {
        switch toolName {
        case Name.requestPlanApproval:
            return .plan
        case Name.listFlours, Name.searchFlours, Name.upsertFlour, Name.deleteFlour, Name.maintainFlourDatabase,
             Name.getFlour, Name.createFlour, Name.updateFlour, Name.duplicateFlour,
             Name.findDuplicateFlours, Name.mergeDuplicateFlours, Name.restoreBuiltInFlours:
            return .flourDB
        case Name.listRecipes, Name.listBakeLogs, Name.upsertRecipe, Name.deleteRecipe,
             Name.getRecipe, Name.createRecipe, Name.updateRecipe, Name.duplicateRecipe:
            return .recipeDB
        case Name.workspaceRecipe, Name.getActiveRecipe, Name.loadRecipeIntoWorkspace,
             Name.updateActiveRecipe, Name.updateKitchenProfile, Name.calculateBakerMath:
            return .workspace
        case Name.recallMemories, Name.storeMemory, Name.deleteMemory,
             Name.searchMemories, Name.listMemoryOverview, Name.saveMemory, Name.updateMemory:
            return .memory
        case Name.fetchWebpage, Name.crawlWebsite:
            return .web
        default:
            return .research
        }
    }

    public static func liveStatusTitle(for call: AgentFunctionCall) -> String {
        switch call.name {
        case Name.requestPlanApproval:
            return "Waiting for plan confirmation"
        case Name.listFlours:
            if let country = call.arguments["country"]?.trimmedStringValue { return "Listing flours from \(country)" }
            if let brand = call.arguments["brand"]?.trimmedStringValue { return "Listing \(brand) flours" }
            return "Listing all flours in Flour Database"
        case Name.searchFlours:
            if call.arguments["id"]?.trimmedStringValue != nil { return "Inspecting flour technical sheet" }
            if let q = call.arguments["query"]?.trimmedStringValue { return "Searching Flour DB: \"\(q)\"" }
            return "Searching Flour Database"
        case Name.getFlour:
            return "Inspecting flour technical sheet"
        case Name.upsertFlour, Name.createFlour, Name.updateFlour, Name.duplicateFlour:
            if call.arguments["duplicate_from_id"]?.trimmedStringValue != nil || call.name == Name.duplicateFlour {
                return "Duplicating flour in database"
            }
            if call.arguments["id"]?.trimmedStringValue != nil || call.name == Name.updateFlour {
                return "Updating flour in database"
            }
            let brand = call.arguments["brand"]?.trimmedStringValue ?? ""
            let name = call.arguments["name"]?.trimmedStringValue ?? "flour"
            return "Adding flour: \(brand.isEmpty ? name : "\(brand) \(name)")"
        case Name.deleteFlour:
            return "Deleting flour from database"
        case Name.maintainFlourDatabase:
            let action = call.arguments["action"]?.trimmedStringValue?.lowercased() ?? "find_duplicates"
            if action == "merge_duplicate" { return "Merging duplicate flours" }
            if action == "restore_builtins" { return "Restoring built-in European flours" }
            return "Scanning Flour DB for duplicates"
        case Name.findDuplicateFlours:
            return "Scanning Flour DB for duplicates"
        case Name.mergeDuplicateFlours:
            return "Merging duplicate flours"
        case Name.restoreBuiltInFlours:
            return "Restoring built-in European flours"
        case Name.listRecipes:
            if call.arguments["id"]?.trimmedStringValue != nil { return "Reading saved recipe" }
            return "Listing saved recipes"
        case Name.listBakeLogs:
            if call.arguments["id"]?.trimmedStringValue != nil { return "Reading bake log details" }
            return "Listing baker's logs"
        case Name.getRecipe:
            return "Reading saved recipe"
        case Name.upsertRecipe, Name.createRecipe, Name.updateRecipe, Name.duplicateRecipe:
            if call.arguments["duplicate_from_id"]?.trimmedStringValue != nil || call.name == Name.duplicateRecipe {
                return "Duplicating saved recipe"
            }
            if call.arguments["id"]?.trimmedStringValue != nil || call.name == Name.updateRecipe {
                return "Updating saved recipe"
            }
            let name = call.arguments["name"]?.trimmedStringValue ?? "new recipe"
            return "Saving recipe: \(name)"
        case Name.deleteRecipe:
            return "Deleting saved recipe"
        case Name.workspaceRecipe:
            let action = call.arguments["action"]?.trimmedStringValue?.lowercased() ?? "get"
            switch action {
            case "update": return "Updating active calculator formula"
            case "load_saved": return "Loading recipe into calculator"
            case "update_kitchen_profile": return "Updating saved kitchen defaults"
            default: return "Reading active calculator formula"
            }
        case Name.getActiveRecipe:
            return "Reading active calculator formula"
        case Name.loadRecipeIntoWorkspace:
            return "Loading recipe into calculator"
        case Name.updateActiveRecipe:
            return "Updating active calculator formula"
        case Name.updateKitchenProfile:
            return "Updating saved kitchen defaults"
        case Name.calculateBakerMath:
            return "Solving baker's math"
        case Name.recallMemories, Name.searchMemories:
            if call.arguments["overview_only"]?.boolValue == true { return "Reviewing memory overview" }
            if let q = call.arguments["query"]?.trimmedStringValue { return "Searching memory: \"\(q)\"" }
            return "Recalling persistent memories"
        case Name.listMemoryOverview:
            return "Reviewing memory overview"
        case Name.storeMemory, Name.saveMemory, Name.updateMemory:
            if call.arguments["id"]?.trimmedStringValue != nil || call.name == Name.updateMemory {
                return "Updating persistent memory"
            }
            let title = call.arguments["title"]?.trimmedStringValue ?? "learning"
            return "Saving memory: \(title)"
        case Name.deleteMemory:
            return "Deleting persistent memory"
        case Name.fetchWebpage:
            if let u = call.arguments["url"]?.trimmedStringValue, let host = URL(string: u)?.host {
                return "Reading webpage: \(host)"
            }
            return "Fetching webpage"
        case Name.crawlWebsite:
            if let u = call.arguments["start_url"]?.trimmedStringValue, let host = URL(string: u)?.host {
                return "Crawling site: \(host)"
            }
            return "Crawling website"
        default:
            return "Running \(call.name)"
        }
    }

    // MARK: - Combined Interactions API `tools` Payload (Scoped & Compact)

    /// Builds the `tools` array for Gemini Interactions API `v1`, scoped by turn intent to keep tool count lean (0..18).
    public static func buildInteractionsTools(
        enableWebAccess: Bool,
        enableMemory: Bool,
        scope: AgentToolScope = .full
    ) -> [[String: Any]] {
        switch scope {
        case .activeRecipeDirect:
            // Active recipe is injected verbatim inline; zero tools needed for instant 1-turn response.
            return []

        case .localDatabaseReadOnly:
            var readTools: [[String: Any]] = [
                listFloursDeclaration(),
                searchFloursDeclaration(),
                listRecipesDeclaration(),
                listBakeLogsDeclaration(),
                workspaceRecipeDeclaration()
            ]
            if enableMemory {
                readTools.append(recallMemoriesDeclaration())
            }
            return readTools

        case .full:
            var tools: [[String: Any]] = []
            if enableWebAccess {
                tools.append(["type": "google_search"])
                tools.append(["type": "url_context"])
            }
            tools.append(contentsOf: customFunctionDeclarations(enableWebAccess: enableWebAccess, enableMemory: enableMemory))
            return tools
        }
    }

    public static func customFunctionDeclarations(
        enableWebAccess: Bool,
        enableMemory: Bool
    ) -> [[String: Any]] {
        var decls: [[String: Any]] = [
            // 1. End-to-End Plan Approval Gate (1)
            fn(
                name: Name.requestPlanApproval,
                description: "Present your COMPLETE end-to-end mutation plan and pause ONCE for baker confirmation before executing ANY Flour DB, Recipe DB, Workspace, Kitchen Profile, or destructive Memory changes. Gather all info first, then submit every planned change in one plan.",
                properties: [
                    "title": prop("string", "Concise plan headline (3-8 words)."),
                    "summary": prop("string", "1-2 sentences explaining the overall goal and effect."),
                    "steps": [
                        "type": "array",
                        "description": "Ordered list of all mutating actions to run if approved.",
                        "items": [
                            "type": "object",
                            "properties": [
                                "category": ["type": "string", "enum": ["flour_database", "recipe_database", "workspace", "kitchen_profile", "memory"]],
                                "operation": ["type": "string", "enum": ["create", "update", "delete", "load", "merge", "restore"]],
                                "target": prop("string", "Name of the flour, recipe, workspace, or memory."),
                                "detail": prop("string", "Exact key changes (numbers, specs, blend %, or notes).")
                            ],
                            "required": ["category", "operation", "target", "detail"]
                        ]
                    ]
                ],
                required: ["title", "summary", "steps"]
            ),

            // 2. Flour Database Tools (5)
            listFloursDeclaration(),
            searchFloursDeclaration(),
            fn(
                name: Name.upsertFlour,
                description: "Create a new flour (omit id), update an existing flour (pass id), or duplicate a flour (pass duplicate_from_id) in the Flour Database.",
                properties: merging([
                    "id": prop("string", "Existing flour ID to update (omit to create a new flour)."),
                    "duplicate_from_id": prop("string", "Source flour ID to clone into a new custom flour.")
                ], flourFieldProperties(includeAllowDuplicate: true))
            ),
            fn(
                name: Name.deleteFlour,
                description: "Delete a flour from the Flour Database by ID.",
                properties: ["id": prop("string", "Flour ID to delete.")],
                required: ["id"]
            ),
            fn(
                name: Name.maintainFlourDatabase,
                description: "Flour Database maintenance: scan for semantic duplicates (read-only), merge a duplicate pair (remaps recipes), or restore built-in European catalog flours.",
                properties: [
                    "action": ["type": "string", "enum": ["find_duplicates", "merge_duplicate", "restore_builtins"]],
                    "keep_id": prop("string", "For merge_duplicate: flour ID to keep."),
                    "remove_id": prop("string", "For merge_duplicate: duplicate flour ID to remove."),
                    "overwrite_modified": prop("boolean", "For restore_builtins: reset modified built-ins (default false).")
                ],
                required: ["action"]
            ),

            // 3. Recipes Database, Baker's Logs & Workspace Tools (6)
            listRecipesDeclaration(),
            listBakeLogsDeclaration(),
            fn(
                name: Name.upsertRecipe,
                description: "Create a new saved recipe (omit id), update an existing saved recipe (pass id), or duplicate a saved recipe (pass duplicate_from_id). Resolves flour_blend IDs and validates math.",
                properties: merging([
                    "id": prop("string", "Existing saved recipe ID to update (omit to create new)."),
                    "duplicate_from_id": prop("string", "Source saved recipe ID to duplicate."),
                    "load_into_workspace": prop("boolean", "If true, also load into the live calculator.")
                ], recipeMutationProperties())
            ),
            fn(
                name: Name.deleteRecipe,
                description: "Delete a saved recipe from the Recipes Database by ID.",
                properties: ["id": prop("string", "Saved recipe ID to delete.")],
                required: ["id"]
            ),
            workspaceRecipeDeclaration(),
            fn(
                name: Name.calculateBakerMath,
                description: "Run BakerCalc's exact deterministic BakerMathSolver for total/net flour & water weights, true/effective/mix hydration %, preferment breakdown, PFF %, enrichments (fat/sugar/eggs/dairy), and yeast conversions.",
                properties: [
                    "bread_style": ["type": "string", "enum": BreadStyleID.allCases.map(\.rawValue)],
                    "preferment_type": ["type": "string", "enum": PrefermentType.allCases.map(\.rawValue)],
                    "input_basis": ["type": "string", "enum": ["total_formula", "net_mix"]],
                    "flour_grams": prop("number", "Total or net flour grams."),
                    "water_grams": prop("number", "Water grams."),
                    "water_percent": prop("number", "True hydration %."),
                    "levain_grams": prop("number", "Preferment/levain grams."),
                    "levain_percent": prop("number", "Preferment/levain % of total flour."),
                    "levain_hydration": prop("number", "Preferment/levain hydration % (default 100)."),
                    "yeast_grams": prop("number", "Commercial yeast grams."),
                    "yeast_percent": prop("number", "Commercial yeast %."),
                    "yeast_type": ["type": "string", "enum": ["instant_dry", "active_dry", "fresh"]],
                    "salt_grams": prop("number", "Salt grams."),
                    "salt_percent": prop("number", "Salt %."),
                    "fat_grams": prop("number", "Oil/butter/fat grams."),
                    "fat_percent": prop("number", "Oil/butter/fat % of total flour."),
                    "fat_kind": ["type": "string", "enum": FatKind.allCases.map(\.rawValue)],
                    "sweetener_grams": prop("number", "Sugar/honey/malt grams."),
                    "sweetener_percent": prop("number", "Sweetener % of total flour."),
                    "sweetener_kind": ["type": "string", "enum": SweetenerKind.allCases.map(\.rawValue)],
                    "egg_grams": prop("number", "Eggs/yolks grams."),
                    "egg_percent": prop("number", "Eggs/yolks % of total flour."),
                    "egg_kind": ["type": "string", "enum": EggKind.allCases.map(\.rawValue)],
                    "dairy_grams": prop("number", "Milk/yogurt/buttermilk grams."),
                    "dairy_percent": prop("number", "Dairy % of total flour."),
                    "dairy_kind": ["type": "string", "enum": DairyKind.allCases.map(\.rawValue)],
                    "target_dough_weight": prop("number", "Target total dough weight in grams.")
                ]
            )
        ]

        // 4. Persistent Memory Tools (3)
        if enableMemory {
            decls.append(contentsOf: [
                recallMemoriesDeclaration(),
                fn(
                    name: Name.storeMemory,
                    description: "Save a new persistent memory (omit id) or update/supersede an existing memory (pass id) for preferences, kitchen/oven quirks, bake outcomes, feedback, flour/recipe observations, or open-ended agent notes.",
                    properties: [
                        "id": prop("string", "Existing memory ID to update (omit to create a new memory)."),
                        "category": ["type": "string", "enum": ["baker_preference", "equipment_environment", "bake_feedback", "flour_observation", "recipe_learning", "agent_note"]],
                        "title": prop("string", "Short scannable headline (3-10 words)."),
                        "content": prop("string", "Actionable durable knowledge to remember across sessions."),
                        "tags": ["type": "array", "items": ["type": "string"]],
                        "linked_recipe_ids": ["type": "array", "items": ["type": "string"]],
                        "linked_flour_ids": ["type": "array", "items": ["type": "string"]],
                        "importance": prop("integer", "1 (low) to 5 (core fact/preference)."),
                        "confidence": prop("number", "0.0 to 1.0 certainty."),
                        "source": ["type": "string", "enum": ["explicit_feedback", "bake_outcome", "conversation_learning", "agent_initiative"]],
                        "is_pinned": prop("boolean", "Pin critical facts so they always appear in core session context."),
                        "supersede_old_id": prop("string", "Optional older memory ID to mark as superseded.")
                    ]
                ),
                fn(
                    name: Name.deleteMemory,
                    description: "Permanently delete a persistent memory by ID.",
                    properties: ["id": prop("string", "Memory ID to delete.")],
                    required: ["id"]
                )
            ])
        }

        // 5. Native Web Crawling Tools (2)
        if enableWebAccess {
            decls.append(contentsOf: [
                fn(
                    name: Name.fetchWebpage,
                    description: "Fetch and extract clean Markdown text, technical spec tables, JSON-LD Recipe/Product data, PDF spec-sheet text, and links from a specific public URL.",
                    properties: [
                        "url": prop("string", "Full public http:// or https:// URL."),
                        "include_links": prop("boolean", "Include discovered links (default true)."),
                        "max_chars": prop("integer", "Max extracted characters (default 12000, max 24000).")
                    ],
                    required: ["url"]
                ),
                fn(
                    name: Name.crawlWebsite,
                    description: "Perform a bounded multi-page crawl starting at a public URL (great for a mill's flour catalog or baking guide). Respects robots.txt and domain bounds.",
                    properties: [
                        "start_url": prop("string", "Starting public http:// or https:// URL."),
                        "url_contains": prop("string", "Optional substring filter for links to follow."),
                        "max_pages": prop("integer", "Max pages (1-10, default 5)."),
                        "max_depth": prop("integer", "Link depth from start_url (0-2, default 1)."),
                        "same_domain_only": prop("boolean", "Restrict to starting domain (default true).")
                    ],
                    required: ["start_url"]
                )
            ])
        }

        return decls
    }

    // MARK: - Shared Read Declarations

    private static func listFloursDeclaration() -> [String: Any] {
        fn(
            name: Name.listFlours,
            description: "List ALL flours in the local Flour Database in one compact call (use when asked to list all flour names or filter by brand/country/classification/grain/milling).",
            properties: [
                "brand": prop("string", "Optional brand filter (accent-insensitive)."),
                "country": prop("string", "Optional country filter (accepts country names, demonyms, or ISO codes like 'France'/'French', 'Germany'/'German', 'Netherlands'/'Dutch'/'NL')."),
                "classification": prop("string", "Optional flour type/classification filter (e.g. 'T110', 'T65', 'Type 1050', 'Tipo 00'). Matches only official classification/name, never comparison notes."),
                "grain_type": prop("string", "Optional exact grain filter (e.g. 'Wheat', 'Whole Wheat', 'Spelt', 'Rye', 'Heritage Wheat', 'Durum', 'Emmer', 'Einkorn'). 'Wheat' does not include 'Whole Wheat'."),
                "milling_method": prop("string", "Optional milling filter (e.g. 'Stone-Milled', 'Roller-Milled', 'Mixed')."),
                "names_only": prop("boolean", "True (default) for ultra-compact labels; false to include specs."),
                "sort_by": ["type": "string", "enum": ["brand", "name", "country"]],
                "offset": prop("integer", "Pagination offset (default 0)."),
                "limit": prop("integer", "Max items (default 2000, max 2000).")
            ]
        )
    }

    private static func searchFloursDeclaration() -> [String: Any] {
        fn(
            name: Name.searchFlours,
            description: "Search flours by text, classification type, or technical specs (protein %, W-value, grain, milling, organic), or pass `id` to read one flour's full technical sheet. Matches primary identity fields with diacritic-folding and word boundaries; notes-only matches are returned separately under `mentioned_in_notes_only`.",
            properties: [
                "id": prop("string", "Exact flour ID to fetch its full technical sheet."),
                "query": prop("string", "Free-text search across brand, name, classification, country, grain, milling (supports embedded type codes like 'French T110' and accent-insensitive matching)."),
                "classification": prop("string", "Filter by exact/normalized flour classification (e.g. 'T110', 'Type 65', 'Tipo 00', 'Type 1050')."),
                "brand": prop("string", "Filter by mill/brand."),
                "country": prop("string", "Filter by country (accepts names, demonyms, or ISO codes)."),
                "grain_type": prop("string", "Filter by exact grain type ('Wheat' does not include 'Whole Wheat'; supports aliases like 'wholewheat', 'volkoren', 'semolina')."),
                "milling_method": prop("string", "Filter by milling method ('stone', 'roller', 'mixed')."),
                "is_organic": prop("boolean", "Filter organic status."),
                "min_protein": prop("number", "Min protein %."),
                "max_protein": prop("number", "Max protein %."),
                "min_w": prop("integer", "Min Alveograph W."),
                "max_w": prop("integer", "Max Alveograph W."),
                "include_notes": prop("boolean", "Also check notes/recommended_uses into a separate `mentioned_in_notes_only` list (default false when query contains a flour type code)."),
                "offset": prop("integer", "Pagination offset (default 0)."),
                "limit": prop("integer", "Max results (default 50, max 500).")
            ]
        )
    }

    private static func listRecipesDeclaration() -> [String: Any] {
        fn(
            name: Name.listRecipes,
            description: "List/search saved recipes in the Recipes Database, or pass `id` to read one saved recipe's complete formula, flour blend, and baking steps. Matches name, subtitle, and flour blend strictly; notes-only matches are separated under `mentioned_in_notes_only`.",
            properties: [
                "id": prop("string", "Exact saved recipe ID to fetch full details."),
                "bread_style": ["type": "string", "enum": BreadStyleID.allCases.map(\.rawValue)],
                "query": prop("string", "Optional text filter across recipe name, subtitle, and flour blend (accent-insensitive, word-boundary aware)."),
                "include_notes": prop("boolean", "Also check recipe notes/profile into a separate `mentioned_in_notes_only` list (default false when query contains a flour type code)."),
                "names_only": prop("boolean", "True for compact id/name/subtitle rows."),
                "offset": prop("integer", "Pagination offset (default 0)."),
                "limit": prop("integer", "Max results (default 50, max 250).")
            ]
        )
    }

    private static func listBakeLogsDeclaration() -> [String: Any] {
        fn(
            name: Name.listBakeLogs,
            description: "List or search recorded Baker's Logs across bakes (filterable by recipe_id or query), or pass `id` to read one bake log's full temperatures, timeline phase actuals, sensory evaluation, and agreed coaching adjustments.",
            properties: [
                "id": prop("string", "Exact bake log ID to fetch full details."),
                "recipe_id": prop("string", "Optional saved recipe ID to filter logs tied to that recipe."),
                "bread_style": ["type": "string", "enum": BreadStyleID.allCases.map(\.rawValue)],
                "query": prop("string", "Optional text filter across recipe name, bake title, evaluation, and notes."),
                "limit": prop("integer", "Max results (default 20, max 100).")
            ]
        )
    }

    private static func workspaceRecipeDeclaration() -> [String: Any] {
        fn(
            name: Name.workspaceRecipe,
            description: "Read or modify the live calculator workspace on screen (`get` is read-only; `update`, `load_saved`, and `update_kitchen_profile` require plan approval).",
            properties: merging([
                "action": ["type": "string", "enum": ["get", "update", "load_saved", "update_kitchen_profile"]],
                "saved_recipe_id": prop("string", "For load_saved: saved recipe ID to load onto screen."),
                "ambient_temp_c": prop("string", "For update_kitchen_profile: typical room temp."),
                "cold_retard_temp_c": prop("string", "For update_kitchen_profile: fridge temp."),
                "proofing_vessel": prop("string", "For update_kitchen_profile: default proofing vessel."),
                "baking_setup": prop("string", "For update_kitchen_profile: default oven/baking setup.")
            ], recipeMutationProperties()),
            required: ["action"]
        )
    }

    private static func recallMemoriesDeclaration() -> [String: Any] {
        fn(
            name: Name.recallMemories,
            description: "Search persistent memories from past sessions, or set overview_only=true to see category counts and recent titles.",
            properties: [
                "overview_only": prop("boolean", "If true, return category counts and recent titles."),
                "query": prop("string", "Keywords or topic to search."),
                "category": ["type": "string", "enum": ["baker_preference", "equipment_environment", "bake_feedback", "flour_observation", "recipe_learning", "agent_note"]],
                "tags": ["type": "array", "items": ["type": "string"]],
                "linked_recipe_id": prop("string", "Filter by linked recipe ID."),
                "linked_flour_id": prop("string", "Filter by linked flour ID."),
                "include_superseded": prop("boolean", "Include outdated memories (default false)."),
                "offset": prop("integer", "Pagination offset (default 0)."),
                "limit": prop("integer", "Max results (default 15, max 100).")
            ]
        )
    }

    // MARK: - Schema Builders

    private static func fn(
        name: String,
        description: String,
        properties: [String: Any],
        required: [String] = []
    ) -> [String: Any] {
        var params: [String: Any] = [
            "type": "object",
            "properties": properties
        ]
        if !required.isEmpty {
            params["required"] = required
        }
        return [
            "type": "function",
            "name": name,
            "description": description,
            "parameters": params
        ]
    }

    private static func prop(_ type: String, _ description: String) -> [String: Any] {
        ["type": type, "description": description]
    }

    private static func merging(_ a: [String: Any], _ b: [String: Any]) -> [String: Any] {
        var out = a
        for (k, v) in b { out[k] = v }
        return out
    }

    private static func flourFieldProperties(includeAllowDuplicate: Bool) -> [String: Any] {
        var props: [String: Any] = [
            "brand": prop("string", "Mill or brand name."),
            "name": prop("string", "Flour product name."),
            "country": prop("string", "Country of origin."),
            "classification": prop("string", "Official type, e.g. Tipo 00, T65, Type 550."),
            "grain_type": ["type": "string", "enum": FlourGrainType.allCases.map(\.rawValue)],
            "milling_method": ["type": "string", "enum": FlourMillingMethod.allCases.map(\.rawValue)],
            "protein_percent": prop("number", "Protein %."),
            "ash_percent": prop("number", "Ash %."),
            "w_value": prop("integer", "Chopin Alveograph strength W."),
            "pl_ratio": prop("number", "Alveograph P/L ratio."),
            "water_absorption_percent": prop("number", "Farinograph absorption %."),
            "falling_number_seconds": prop("integer", "Hagberg Falling Number (s)."),
            "extraction_rate_percent": prop("number", "Extraction rate %."),
            "is_organic": prop("boolean", "Organic/Bio certified."),
            "recommended_uses": prop("string", "Recommended baking styles."),
            "notes": prop("string", "Technical & handling notes."),
            "source_url": prop("string", "Verified webpage or spec-sheet URL.")
        ]
        if includeAllowDuplicate {
            props["allow_duplicate"] = prop("boolean", "Bypass duplicate check (default false).")
        }
        return props
    }

    private static func recipeMutationProperties() -> [String: Any] {
        [
            "name": prop("string", "Recipe name."),
            "subtitle": prop("string", "Optional short subtitle."),
            "bread_style": ["type": "string", "enum": BreadStyleID.allCases.map(\.rawValue)],
            "preferment_type": ["type": "string", "enum": PrefermentType.allCases.map(\.rawValue)],
            "input_basis": ["type": "string", "enum": ["total_formula", "net_mix"]],
            "flour_grams": prop("number", "Total or net flour grams."),
            "water_grams": prop("number", "Water grams."),
            "water_percent": prop("number", "True hydration %."),
            "levain_grams": prop("number", "Preferment/levain grams."),
            "levain_percent": prop("number", "Preferment/levain % of total flour (0 to remove)."),
            "levain_hydration": prop("number", "Preferment/levain hydration %."),
            "yeast_grams": prop("number", "Commercial yeast grams."),
            "yeast_percent": prop("number", "Commercial yeast % (0 to remove)."),
            "yeast_type": ["type": "string", "enum": ["instant_dry", "active_dry", "fresh"]],
            "salt_grams": prop("number", "Salt grams."),
            "salt_percent": prop("number", "Salt %."),
            "fat_grams": prop("number", "Oil/butter/fat grams."),
            "fat_percent": prop("number", "Oil/butter/fat % of total flour (0 to remove)."),
            "fat_kind": ["type": "string", "enum": FatKind.allCases.map(\.rawValue)],
            "sweetener_grams": prop("number", "Sugar/honey/malt grams."),
            "sweetener_percent": prop("number", "Sweetener % of total flour (0 to remove)."),
            "sweetener_kind": ["type": "string", "enum": SweetenerKind.allCases.map(\.rawValue)],
            "egg_grams": prop("number", "Eggs/yolks grams."),
            "egg_percent": prop("number", "Eggs/yolks % of total flour (0 to remove)."),
            "egg_kind": ["type": "string", "enum": EggKind.allCases.map(\.rawValue)],
            "dairy_grams": prop("number", "Milk/yogurt/buttermilk grams."),
            "dairy_percent": prop("number", "Dairy % of total flour (0 to remove)."),
            "dairy_kind": ["type": "string", "enum": DairyKind.allCases.map(\.rawValue)],
            "target_dough_weight": prop("number", "Target total dough weight in grams."),
            "loaf_count": prop("integer", "Number of loaves/pieces."),
            "flour_blend": [
                "type": "array",
                "description": "Structured flours from the Flour Database summing to 100%.",
                "items": [
                    "type": "object",
                    "properties": [
                        "flour_id": prop("string", "Flour ID."),
                        "percentage": prop("number", "Percentage (0-100).")
                    ],
                    "required": ["flour_id", "percentage"]
                ]
            ],
            "flour_description": prop("string", "Optional free-text flour notes."),
            "water_temperature_c": prop("string", "Target water temp, e.g. '32°C'."),
            "levain_state": prop("string", "Levain ripeness state."),
            "target_crumb": prop("string", "Target crumb goal."),
            "target_crust": prop("string", "Target crust goal."),
            "flavor_profile": prop("string", "Flavor goal."),
            "schedule_constraints": prop("string", "Timing/schedule constraints."),
            "notes": prop("string", "Full Baker's Notes text."),
            "process_mode": ["type": "string", "enum": ["update_phases", "replace_steps", "append_note"]],
            "process_steps": [
                "type": "array",
                "description": "Structured baking process phases.",
                "items": [
                    "type": "object",
                    "properties": [
                        "phase": prop("string", "Phase name."),
                        "instruction": prop("string", "Step instruction.")
                    ],
                    "required": ["phase", "instruction"]
                ]
            ]
        ]
    }
}
