import Foundation

/// Persists user-saved recipes as pretty-printed JSON on disk so they appear in the recipe picker
/// alongside built-in example recipes across app launches.
public struct SavedRecipeStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static var defaultFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("BakerCalc", isDirectory: true)
            .appendingPathComponent("saved-recipes.json", isDirectory: false)
    }

    public static let `default` = SavedRecipeStore(fileURL: defaultFileURL)

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// Loads all saved user recipes from disk. Returns an empty array if no file exists yet.
    public func loadRecipes() throws -> [RecipePreset] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        let data = try Data(contentsOf: fileURL)
        guard !data.isEmpty else { return [] }
        let decoded = try Self.makeDecoder().decode([RecipePreset].self, from: data)
        return decoded.map { recipe in
            if recipe.isBuiltIn {
                return RecipePreset(
                    id: recipe.id,
                    name: recipe.name,
                    subtitle: recipe.subtitle,
                    notes: recipe.notes,
                    input: recipe.input,
                    loafCount: recipe.loafCount,
                    metadataDefaults: recipe.metadataDefaults.recipeMetadataOnly,
                    isBuiltIn: false,
                    savedAt: recipe.savedAt
                )
            }
            return recipe
        }
    }

    /// Atomically writes the full list of saved recipes to disk.
    public func saveRecipes(_ recipes: [RecipePreset]) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let normalized = recipes.map { recipe in
            RecipePreset(
                id: recipe.id,
                name: recipe.name,
                subtitle: recipe.subtitle,
                notes: recipe.notes,
                input: recipe.input,
                loafCount: recipe.loafCount,
                metadataDefaults: recipe.metadataDefaults.recipeMetadataOnly,
                isBuiltIn: false,
                savedAt: recipe.savedAt ?? Date()
            )
        }
        let data = try Self.makeEncoder().encode(normalized)
        try data.write(to: fileURL, options: .atomic)
    }

    /// Inserts a new recipe at the top or updates an existing recipe in-place by `id`, then persists.
    @discardableResult
    public func upsert(_ recipe: RecipePreset) throws -> [RecipePreset] {
        var recipes = (try? loadRecipes()) ?? []
        if let existingIndex = recipes.firstIndex(where: { $0.id == recipe.id }) {
            recipes[existingIndex] = recipe
        } else {
            recipes.insert(recipe, at: 0)
        }
        try saveRecipes(recipes)
        return recipes
    }

    /// Removes the recipe with the given `id` and persists the updated list.
    @discardableResult
    public func delete(id: String) throws -> [RecipePreset] {
        var recipes = (try? loadRecipes()) ?? []
        recipes.removeAll { $0.id == id }
        try saveRecipes(recipes)
        return recipes
    }
}
