# BakerCalc

A native macOS baker's recipe calculator built with SwiftUI & AppKit using professional artisan bakery math standards (SFBI / Jeffrey Hamelman / King Arthur Baking).

## Features

- **Bidirectional Baker's Math Solver**: Enter any combination of **Flour**, **Water**, **Levain**, **Yeast**, optional **Salt**, and optional **Target Dough Weight** (in grams and/or baker's percentages) — leave any field blank and BakerCalc automatically calculates all missing variables.
- **Levain Flour & Water Distribution**: Automatically breaks down levain at any hydration (e.g., 50%/60% stiff levain, 100% liquid levain, 125% wet levain) into its constituent flour and water, distributing them into the **Final Dough Mix (Net Dosages)**:
  - $\text{Levain Flour} = \frac{\text{Levain Weight}}{1 + H_{\text{levain}}/100}$
  - $\text{Levain Water} = \text{Levain Weight} - \text{Levain Flour}$
  - $\text{Net Flour} = \text{Total Flour} - \text{Levain Flour}$
  - $\text{Net Water} = \text{Total Water} - \text{Levain Water}$
- **Two Input Bases**:
  - **Total Formula** (SFBI / Master Formula): Flour & Water gram inputs represent overall totals (Total Flour = 100%); Net Mix bowl weights are computed by subtraction.
  - **Final Mix (Net)**: Flour & Water gram inputs represent mixing-bowl weights added alongside the levain; Total Flour and True Hydration are computed by addition.
- **Professional Bakery Metrics**:
  - **True (Overall) Hydration** vs. **Mix Hydration**
  - **Pre-Fermented Flour % (PFF)** alongside **Levain Inoculation %**
  - **No Double-Counting** in Total Dough Weight or backwards batch scaling (`Total Mass % = 100% + True Hydration % + Yeast % + Salt %`)
  - **Yeast Type Conversion** using the professional `1 : 1.25 : 3` ratio (Instant Dry : Active Dry : Fresh)
  - Real-time conflict detection, negative net-dosage prevention, and non-blocking professional range advisories.
- **Native macOS A4 Printing (2× A5 Templates) & PDF Export**: Prints onto standard **ISO A4 Landscape (297 × 210 mm)** paper holding **two ISO A5 Portrait (148.5 × 210 mm)** bench templates side-by-side with a subtle vertical center cut guide (`⌘P` to print, `⇧⌘E` to export vector PDF). Supports `2× A5 Copies`, `A5 Recipe + Bench Log`, and `1× A5 (Left Half)` layouts.
- **European Flour Brand Properties Database**:
  - Pre-populated with **78 curated European quality flours** across **16 renowned mills** and **10 countries** (Grutterij-Molen De Hoop Oud-Zevenaar, Minoterie Girardeau / L'Émilie, Molino Caputo, Molino Quaglia Petra, Molino Dallagiovanna, Foricher Bagatelle, Moulins Bourgeois, Moulins Viron, Adler-Mühle, Shipton Mill, Matthews Cotswold Flour, Marriage's Millers, De Zuidmolen, Swissmill, Fini's Feinstes, Saltå Kvarn, Aurion, and Farinera Roca) with documented technical properties (**Protein %**, **Strength W**, **P/L Ratio**, **Ash %**, **Water Absorption %**, **Hagberg Falling Number**, **Extraction %**, grain type, and milling method).
  - Select single flours or multi-flour blends directly as part of any recipe with live per-flour gram weights (both Total Flour and Net Bowl Flour), weighted composite rheology metrics, saved-recipe persistence, and A5 printout inclusion.
  - Open **Flour DB** (`⇧⌘F` or toolbar button) to browse, search, filter, inspect, add custom flours, modify existing specs, duplicate, or delete any flour.
  - **AI-Assisted Flour Web Search (`⌥⌘F`)**: Multi-stage pipeline using **Gemini Decision 2** (`.auto` scope classification + grounding & cross-language duplicate audit) and **Gemini Helium** with **Google Search + URL Context** (actually opening and reading official mill product pages & spec sheets, followed by fast structured verification) — for one-click import or **Auto-Fill from Web** directly inside the Flour editor.
  - Both **AI Recipe Check** and **AI Baker Consultant Chat** automatically receive the recipe's exact brand-specific flour properties and weighted blend profile for tailored hydration, autolyse, mixing, fermentation, and substitution advice.
- **AI Recipe Check, Baker Consultant Chat & Best-Fit Multi-Model Routing (Gemini Interactions API `v1` + Decisions API `v1beta`)**:
  - Open the live side-by-side **AI Check** inspector (`⇧⌘A` or toolbar `AI Check` button) to audit your solved formula across five professional dimensions: **Baker's Math Verification**, **Fermentation Kinetics**, **Batch Scale & Thermal Mass**, **Flour Strength & Gluten Development**, and **Shaping, Cold Retard & Baking Mechanics**.
  - **Best Fit (Auto) Routing (Default):** Matches each workflow stage to the optimal Gemini model — **`gemini-4-carbon`** (`medium` + Python `code_execution` when needed) for complex recipe audits & deep formula re-engineering, **`gemini-4-neon`** for standard recipe audits, **`gemini-helium`** for fast audit follow-ups & consistency patches, everyday Baker Consultant chat, and parallel Search+URL flour research, **`gemini-decision-2`** (`v1beta/decisions`) for zero-output-token routing, proposal gating, consistency checks, and flour grounding audits, and **`gemini-3.5-flash-lite`** (`minimal`) for mechanical proposal extraction & sub-second API key validation. Also includes a **Fast / Free Tier** profile (`gemini-helium` + `gemini-decision-2`) and optional manual model pins in **AI Settings** (`⌘,`).
  - Streams live reasoning summaries while evaluating your recipe, then renders a structured report with a **Verdict**, **Benchmark Comparison Table** (Tartine, Hamelman, SFBI, The Perfect Loaf), **Prioritized Recommendations** with **one-click Formula Adjustments & Undo**, **Missing Variable Assumptions**, **Revised Baker's Notes** (one-click apply for A5 printing), and **Stateful Follow-Up Q&A** (`previous_interaction_id`).
  - Configure your Gemini API key securely in **macOS Keychain** via **AI Settings** (`⌘,`), or export `GEMINI_API_KEY` in your shell environment.
- **Automatic Self-Updating (GitHub Releases)**:
  - Periodically checks [GitHub Releases](https://github.com/kaalabs/bakercalc/releases) every 5 minutes in the background for newer macOS `.dmg` releases and verifies every download against its **SHA-256 digest** before staging or installing.
  - **Floating Liquid Glass Update Pill & Anchored Popover**: Hidden when up to date; floats unobtrusively in the bottom-right corner when an update is available, downloading (with circular progress ring), or ready to install. Clicking opens a 308pt popover with version/size/date metadata, `Skip`, `Later`, `Install and Relaunch` / `Relaunch Now`, and `View Release Notes`. Supports `⇧⌘U` when an update is ready and **BakerCalc → Check for Updates…** in the app menu.
  - **Settings → Updates (`⌘,`)**: Shows installed version and build number, manual **Check for Updates**, **Automatic Updates** mode (`Off`, `Notify`, `Download`), and **Update Channel** (`Stable`, `Pre-release`).
  - **Native macOS Safe Replacement**: Silently mounts the verified `.dmg`, checks bundle ID (`com.bakercalc.mac`), marketing version, `codesign --verify --deep --strict`, and signing team continuity, atomically swaps `BakerCalc.app` (with administrator elevation prompt if installed in a protected folder), and relaunches automatically.

## Quick Start

### Launch the macOS App
Double-click `build/BakerCalc.app` in Finder, or run:
```bash
open build/BakerCalc.app
```

### Build `.app` Bundle & Release `.dmg` from Source
```bash
./scripts/build_app.sh          # Build build/BakerCalc.app
./scripts/build_app.sh --dmg    # Also package build/BakerCalc-v<version>-macOS-<arch>.dmg
./scripts/bump-version.sh patch # Bump patch version & build number in AppVersion.swift
```

### Run Unit Tests
```bash
swift test
```
