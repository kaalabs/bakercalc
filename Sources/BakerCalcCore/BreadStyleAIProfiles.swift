import Foundation

/// Style-specific AI expertise profile consumed by AI Recipe Check, AI Baker Consultant Chat,
/// Interactive Multimodal AI Bake Coach, Flour Web Search, and Persistent Memory ranking.
public struct BreadStyleAIProfile: Equatable, Sendable {
    public let style: BreadStyleID
    public let authoritativeBenchmarks: String
    public let auditFocusDirective: String
    public let coachingVisualRubric: String
    public let chatStarterPrompts: [String]
    public let auditQuickFollowUps: [String]
    public let flourSearchStyleHint: String

    public init(
        style: BreadStyleID,
        authoritativeBenchmarks: String,
        auditFocusDirective: String,
        coachingVisualRubric: String,
        chatStarterPrompts: [String],
        auditQuickFollowUps: [String],
        flourSearchStyleHint: String
    ) {
        self.style = style
        self.authoritativeBenchmarks = authoritativeBenchmarks
        self.auditFocusDirective = auditFocusDirective
        self.coachingVisualRubric = coachingVisualRubric
        self.chatStarterPrompts = chatStarterPrompts
        self.auditQuickFollowUps = auditQuickFollowUps
        self.flourSearchStyleHint = flourSearchStyleHint
    }
}

public enum BreadStyleAIProfileRegistry {

    public static func profile(for style: BreadStyleID) -> BreadStyleAIProfile {
        profilesByStyle[style] ?? sourdoughProfile
    }

    private static let profilesByStyle: [BreadStyleID: BreadStyleAIProfile] = [
        .sourdoughBread: sourdoughProfile,
        .regularBread: regularBreadProfile,
        .sourdoughPizza: sourdoughPizzaProfile,
        .regularPizza: regularPizzaProfile,
        .focaccia: focacciaProfile,
        .baguetteAndCiabatta: baguetteProfile,
        .enrichedAndBrioche: enrichedProfile,
        .panAndSandwich: panSandwichProfile,
        .ryeAndWholeGrain: ryeProfile,
        .bagelsAndPretzels: bagelsProfile,
        .flatbreads: flatbreadsProfile
    ]

    private static let sourdoughProfile = BreadStyleAIProfile(
        style: .sourdoughBread,
        authoritativeBenchmarks: "Tartine Bread, Jeffrey Hamelman, SFBI, The Perfect Loaf",
        auditFocusDirective: "Prioritize wild levain inoculation & PFF % kinetics against FDT/ambient temp, gluten window & coil-fold tension for open/custardy alveoli, cold retard acidity balance, and steam-trapped Dutch oven or baking steel spring.",
        coachingVisualRubric: "Inspect crumb alveoli distribution (fool's crumb top tunnels vs dense gummy base vs uniform gelatinized lace), crust blistering/caramelization, scoring angle & ear opening, and boule/batard height-to-width dome.",
        chatStarterPrompts: [
            "Search my Flour DB for a stronger blend and adapt this sourdough for a 19°C kitchen",
            "How should I adjust bulk rise % for a 16h cold retard at 4°C?",
            "Convert this formula to a 60% stiff levain for a milder, creamier crumb",
            "Compare this sourdough with my other saved recipes and suggest improvements"
        ],
        auditQuickFollowUps: [
            "How should I adjust for 11% protein flour?",
            "Adapt fermentation for an 18°C kitchen",
            "Shorten bulk fermentation to ~3 hours",
            "What target FDT & water temp should I use?"
        ],
        flourSearchStyleHint: "Artisan sourdough bread flours (French T65/T80, strong bread flour W 260–330, stone-milled whole wheat & blending rye)."
    )

    private static let regularBreadProfile = BreadStyleAIProfile(
        style: .regularBread,
        authoritativeBenchmarks: "Jeffrey Hamelman, King Arthur Baking, SFBI",
        auditFocusDirective: "Evaluate commercial yeast dosage (1:1.25:3 IDY:ADY:Fresh) or hybrid levain+yeast balance, straight-dough vs poolish/pâte fermentée flavor depth, dependable same-day or overnight scheduling, and clean golden crust & even crumb.",
        coachingVisualRubric: "Inspect crumb uniformity, cell wall tenderness, crust browning & scoring expansion, and signs of yeast over-proofing (flattened shoulders, hollow under-crust) vs under-proofing (tight tearing).",
        chatStarterPrompts: [
            "Convert this straight dough to an overnight poolish for deeper flavor",
            "Scale and adapt this recipe for a quick 4-hour same-day bake",
            "What water temperature hits a 25°C FDT in my kitchen?",
            "Refine my Baker's Notes into crisp step-by-step bench phases"
        ],
        auditQuickFollowUps: [
            "Add an overnight poolish for better aroma",
            "Convert yeast dosage to fresh yeast",
            "Make this work as a 4-hour same-day bake",
            "How do I get a thinner, crisper crust?"
        ],
        flourSearchStyleHint: "Versatile everyday bread flours (Type 550, French T55/T65, strong white bread flour W 220–290)."
    )

    private static let sourdoughPizzaProfile = BreadStyleAIProfile(
        style: .sourdoughPizza,
        authoritativeBenchmarks: "Gabriele Bonci (Lievito Madre), Franco Pepe, The Perfect Loaf, Tartine Pizza",
        auditFocusDirective: "Evaluate wild levain inoculation (10–25%, PFF <= 25–30%) and levain hydration (100% liquid vs 60% stiff pasta madre) to avoid protease-driven gluten degradation and tearing during 18–48h cold fermentation; match flour strength (W 280–340) and P/L (0.50–0.65) to wild acidity, check bulk rise % before staglio, salt (2.2–3.0%), oil/sugar heat tolerance at deck temp, and ball weight vs diameter (g/cm²).",
        coachingVisualRubric: "Inspect cornicione rim airiness & honeycomb cell structure, leopard-spotting vs pale/scorched top, undercarriage crispness & charring, and signs of over-acidified gluten tearing vs balanced extensibility in the proofing box.",
        chatStarterPrompts: [
            "Tune my levain % and Flour DB blend for a 24h cold ferment at 4°C",
            "Convert this to a 60% stiff pasta madre levain for a taller canotto rim",
            "Why did my sourdough pizza dough tear while stretching?",
            "Adapt this sourdough pizza for a 280°C home oven on a baking steel"
        ],
        auditQuickFollowUps: [
            "Prevent dough tearing after a 36h cold retard",
            "Switch to a 60% stiff levain for milder acidity",
            "Adapt fermentation for a 20°C kitchen",
            "Convert to a 30×40 cm sourdough Roman Teglia"
        ],
        flourSearchStyleHint: "Strong Italian Tipo 00 / Tipo 0 / Tipo 1 pizza flours (W 280–340, balanced P/L 0.50–0.65 that resist sourdough protease over 24–48h cold retards) and semolina rimacinata."
    )

    private static let regularPizzaProfile = BreadStyleAIProfile(
        style: .regularPizza,
        authoritativeBenchmarks: "AVPN Neapolitan Regulations, Gabriele Bonci (Roman Teglia), Franco Pepe, Ken Forkish",
        auditFocusDirective: "Evaluate flour strength (W-value) and extensibility (P/L 0.45–0.65) against total cold maturation hours (24–72h) so dough stretches without snapping back or tearing; check salt (2.2–3.0%), ultra-low commercial yeast or Biga/Poolish preferment for long cold ferment, olive oil/sugar appropriateness for oven deck temp (never add sugar/high oil at 450°C AVPN decks where it burns; beneficial at 250–290°C home ovens), and ball weight vs diameter (g/cm²).",
        coachingVisualRubric: "Inspect cornicione rim airiness & honeycomb cell structure, leopard-spotting vs pale/scorched top, undercarriage crispness & charring, and dough ball spread/relaxation in the proofing box.",
        chatStarterPrompts: [
            "Tune my yeast % and Flour DB choice for a 48h cold ferment at 4°C",
            "Adapt this Neapolitan formula for a 275°C home oven on a baking steel",
            "Convert this direct pizza dough into a 50% stiff Biga formula",
            "What ball weight and thickness factor should I use for 32 cm pies?"
        ],
        auditQuickFollowUps: [
            "Adapt this for a 72h cold maturation at 4°C",
            "Tune oil & sugar for a 260°C home oven steel",
            "Why did my dough snap back while stretching?",
            "Convert to a 30×40 cm Roman Teglia pan pizza"
        ],
        flourSearchStyleHint: "Italian Tipo 00 / Tipo 0 pizza flours (W 250–340, balanced P/L 0.50–0.65 for 24–72h cold maturation) and semolina rimacinata."
    )

    private static let focacciaProfile = BreadStyleAIProfile(
        style: .focaccia,
        authoritativeBenchmarks: "Samin Nosrat (Ligurian Focaccia), Ezio Marinato, Gabriele Bonci",
        auditFocusDirective: "Evaluate high hydration (72–88%) against flour W-value (W 280–340), dough olive oil % and incorporation timing (after initial gluten development), pan-area dough loading (g/cm²: 0.48 thin Genovese vs 0.65 classic vs 0.82 tall pillowy), salamoia brine salinity vs dough salt %, and bottom-heat pan contact for a crisp oil-fried undercarriage.",
        coachingVisualRubric: "Inspect interior bubble openness & tenderness, oil-fried bottom crust crispness vs greasy/pale underside, dimple retention & top blistering, and even height across pan corners.",
        chatStarterPrompts: [
            "Calculate a classic Ligurian salamoia brine emulsion for my pan size",
            "Optimize this focaccia for big wild bubbles with a 24h cold ferment",
            "How do I get a crisp oil-fried bottom without burning the top?",
            "Pick the best high-W flour from my Flour DB for 82% hydration focaccia"
        ],
        auditQuickFollowUps: [
            "Add a Ligurian salamoia brine step to my notes",
            "Convert this to a 24h cold-fermented sourdough focaccia",
            "Scale cleanly for a 23×33 cm (9×13\") pan",
            "Why did my focaccia turn out dense or greasy?"
        ],
        flourSearchStyleHint: "High-strength Tipo 0 / Tipo 00 / bread flours (W 290–350) capable of holding 75–88% hydration and olive oil."
    )

    private static let baguetteProfile = BreadStyleAIProfile(
        style: .baguetteAndCiabatta,
        authoritativeBenchmarks: "Raymond Calvel, Jeffrey Hamelman, SFBI, Piergiorgio Giorilli (Ciabatta)",
        auditFocusDirective: "Evaluate Poolish/Biga/Liquid Levain PFF %, moderate-strength extensible flour rheology (French Tradition T65 W 210–250, P/L 0.50–0.60 for baguettes; stronger W 300–330 for high-hydration ciabatta), diastatic malt/Falling Number for crust caramelization, gentle degassing preservation, couche proofing, overlapping grigne scoring, and intense early steam.",
        coachingVisualRubric: "Inspect irregular open alveoli & creamy crumb sheen, paper-thin shattering crust vs thick/leathery shell, grigne opening along the central third (for baguettes), and taper/height symmetry.",
        chatStarterPrompts: [
            "Search my Flour DB for authentic French T65 or Italian Tipo 0 for this bake",
            "Compare Poolish vs Pointage en Bac cold bulk for this baguette formula",
            "How do I maximize steam in a home oven for a shattering thin crust?",
            "Adapt this formula into an 82% hydration Biga ciabatta"
        ],
        auditQuickFollowUps: [
            "Tune my poolish yeast % for a 16h overnight ferment",
            "How do I improve grigne opening and crust thinness?",
            "Adjust hydration for lower-protein French T65 flour",
            "Add a bassinage step for cleaner ciabatta handling"
        ],
        flourSearchStyleHint: "French Tradition T65 (W 210–250, P/L ~0.55) for baguettes and strong Italian Tipo 0 / bread flour (W 300+) for ciabatta."
    )

    private static let enrichedProfile = BreadStyleAIProfile(
        style: .enrichedAndBrioche,
        authoritativeBenchmarks: "Jeffrey Hamelman, Michel Suas (*Advanced Bread and Pastry*), Modernist Bread",
        auditFocusDirective: "ALWAYS evaluate **Effective Liquid Hydration %** (counting 87% water in milk, 75% in whole eggs, 50% in yolks, 16% in butter, 18% in honey) rather than pure water % alone! Check flour strength (Manitoba / Gruau T45 / W 330+ for high butter/egg loads), delayed cold butter incorporation AFTER full windowpane development, osmotic sugar load (>12% requires osmotolerant yeast or sweet stiff levain), proofing temp ceiling (<28°C so butter never melts out), and internal core doneness (90–93°C).",
        coachingVisualRubric: "Inspect cotton-soft crumb shred/featheriness vs dense cakey tightness, butter emulsion stability (no greasy pooling or weeping), glossy golden egg-wash color, and oven rise/dome without tearing.",
        chatStarterPrompts: [
            "Add a 6% Tangzhong roux to make this crumb stay featherlight for days",
            "Check my Effective Liquid Hydration and butter-to-flour strength balance",
            "How do I keep dough temperature below 24°C during butter mixing?",
            "Find a W 340+ Manitoba or French Gruau flour in my Flour DB"
        ],
        auditQuickFollowUps: [
            "Add a 1:5 Tangzhong step and adjust net water",
            "Convert this to a sweet stiff sourdough levain",
            "How do I prevent butter from weeping during proof?",
            "Scale cleanly for 12 × 85 g soft burger buns"
        ],
        flourSearchStyleHint: "Extra-strong enriched-dough flours: Italian Manitoba (W 350–400), French Gruau T45/T55, or high-protein bread flours (13–14.5% protein)."
    )

    private static let panSandwichProfile = BreadStyleAIProfile(
        style: .panAndSandwich,
        authoritativeBenchmarks: "King Arthur Baking, Jeffrey Hamelman, SFBI",
        auditFocusDirective: "Evaluate Effective Liquid Hydration % (milk/butter/honey contributions), tin volumetric fill ratio (`g/cm³`: 0.22 lidded Pullman/Shokupan vs 0.26 open-top sandwich vs 0.30 whole-wheat tin), gentle rolling tension for uniform air-pocket-free slices, tin-proof height targets (2 cm crown above rim or 1.5 cm below Pullman lid), and immediate unmolding at 94–96°C core to prevent sidewall keyholing/collapse.",
        coachingVisualRubric: "Inspect slice uniformity (no big caverns or swirl separation), sidewall straightness (no keyholing/caving in), crown symmetry or sharp Pullman corners, and thin soft golden crust.",
        chatStarterPrompts: [
            "Check if my dough weight matches my loaf tin's volume (g/cm³)",
            "Add Tangzhong or milk powder for softer, longer-lasting sandwich slices",
            "How do I prevent sidewall cave-in (keyholing) after unmolding?",
            "Adapt this tin loaf with 35% stone-milled whole wheat"
        ],
        auditQuickFollowUps: [
            "Rescale for a 23×10×10 cm Pullman tin (lidded)",
            "Swap 30% of the flour to whole wheat cleanly",
            "Why did my sandwich loaf have a big gap under the top crust?",
            "Adapt for an overnight cold proof in the tin"
        ],
        flourSearchStyleHint: "Medium-strong bread flours (11.5–13% protein, W 240–300) and finely milled wholemeal flours for soft tin loaves."
    )

    private static let ryeProfile = BreadStyleAIProfile(
        style: .ryeAndWholeGrain,
        authoritativeBenchmarks: "Jeffrey Hamelman, Stanley Ginsberg (*The Rye Baker*), Richemont Craft School",
        auditFocusDirective: "Do NOT apply wheat gluten-folding or coil-fold assumptions to >50% rye doughs! Evaluate rye pentosan water absorption (75–100% hydration), acidified rye flour share (35–55% Sauerteig PFF at 26–28°C is essential to drop pH and inhibit alpha-amylase starch attack / gummy crumb), Hagberg Falling Number of rye flours, scald/soaker (Brühstück/Quellstück) moisture control, warm FDT (28–30°C), baking to 97–98°C core, and mandatory 16–24h post-bake crumb curing.",
        coachingVisualRubric: "Inspect post-cure crumb cohesion (clean sliceability vs starch-attack gumminess or horizontal separation below top crust), even fine rustic surface cracks vs side blowouts, and seed distribution.",
        chatStarterPrompts: [
            "Check if my rye Sauerteig acidification is high enough to prevent starch attack",
            "Add a boiling-water cracked rye & seed soaker (Quellstück) to this formula",
            "Search my Flour DB for German Type 1150/1370 or wholegrain rye flours",
            "How should I adjust fermentation temp and tin fill for 100% rye?"
        ],
        auditQuickFollowUps: [
            "Prevent gummy crumb / horizontal crust separation",
            "Convert to a Detmolder or 1-stage overnight Sauerteig",
            "Add a 20% toasted sunflower & flax seed soaker",
            "Scale for a 30×11×8 cm rye baking tin"
        ],
        flourSearchStyleHint: "Rye & whole-grain flours (German Type 997/1150/1370/Roggenvollkorn, French Seigle T130/T170, Nordic whole rye, dark/medium rye, wheat Type 1050)."
    )

    private static let bagelsProfile = BreadStyleAIProfile(
        style: .bagelsAndPretzels,
        authoritativeBenchmarks: "Jeffrey Hamelman, Modernist Bread, German Baking Guild (Laugengebäck)",
        auditFocusDirective: "Evaluate stiff hydration (50–58% — never flag as 'too dry'!), high-gluten protein strength (13–14.5% for NY bagels; Type 550 for Bavarian pretzels), barley malt / sweetener % for flavor & Maillard gloss, float-test proofing before cold retard (14–24h @ 4°C for micro-blisters), boiling bath duration (45–60s/side for bagels) or alkaline lye dip (3–4% NaOH cold dip after skin-chill for pretzels), and hot hearth/stone baking.",
        coachingVisualRubric: "Inspect dense-yet-chewy crumb vs overly airy/bready interior, glossy micro-blistered skin or deep chestnut lye sheen vs matte/wrinkled skin, and ring fullness / pretzel belly burst.",
        chatStarterPrompts: [
            "Tune my cold retard and boil bath for classic NY glossy micro-blisters",
            "Convert this bagel dough into a 100% stiff-levain sourdough bagel",
            "Compare food-grade lye (Lauge) vs baked baking soda bath for pretzels",
            "Check which high-protein flour in my Flour DB gives the best NY chew"
        ],
        auditQuickFollowUps: [
            "Why did my bagels wrinkle or come out dull/matte?",
            "Adapt this formula for Bavarian lye pretzels",
            "Shorten the schedule to a same-day bagel bake",
            "Scale cleanly for 12 × 120 g bagels"
        ],
        flourSearchStyleHint: "High-gluten bread flours (13.5–14.5% protein, W 320+) for NY bagels, or German Type 550 / strong white flour for Bavarian pretzels."
    )

    private static let flatbreadsProfile = BreadStyleAIProfile(
        style: .flatbreads,
        authoritativeBenchmarks: "Classic Levantine Pita & Tandoor Bakery Standards, Modernist Bread",
        auditFocusDirective: "Evaluate Effective Liquid Hydration % (accounting for yogurt ~85% water & milk ~87% water) for thin, tear-free rolling (62–72% eff. hydration), moderate protein (11–12%) so discs roll cleanly without snapping back, critical post-rolling 10–15 min rest under towel so pita skins seal for full steam-pocket inflation, blazing-hot skillet/steel contact (260°C+ for 60–90 sec/side), and post-bake towel steaming for pliability.",
        coachingVisualRubric: "Inspect full hollow pocket inflation (pita) or dramatic char blisters & tender layering (naan), foldable pliability vs brittle cracker-dry cracking, and balanced char spotting.",
        chatStarterPrompts: [
            "Troubleshoot why only half of my pitas puffed into full pockets",
            "Add yogurt and ghee to turn this into ultra-soft skillet naan",
            "Adjust flour choice & bench rest so rolled discs stop shrinking back",
            "Scale this formula for 10 × 85 g pitas with same-day 2.5h timing"
        ],
        auditQuickFollowUps: [
            "How do I guarantee 100% full pita pocket inflation?",
            "Add sourdough discard to this flatbread formula",
            "Keep naan soft and foldable after cooling",
            "Adapt baking steps for a cast-iron skillet vs baking steel"
        ],
        flourSearchStyleHint: "All-purpose / Tipo 0 / French T55 / Type 550 flours (10.5–12% protein, low P/L) that roll thin cleanly without snap-back."
    )
}
