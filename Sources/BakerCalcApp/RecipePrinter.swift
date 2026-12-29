import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import BakerCalcCore

/// Native macOS ISO A4 Landscape printing and vector PDF export engine (2× ISO A5 portrait templates per A4 sheet).
@MainActor
enum RecipePrinter {

    /// Renders an ISO A4 Landscape sheet (841.89 × 595.28 pt = 297 × 210 mm) holding 2 ISO A5 templates side-by-side.
    static func renderPDFData(viewModel: RecipeViewModel) -> Data {
        let a4Sheet = PrintableA4SheetView(
            recipeName: viewModel.recipeName,
            bakerNotes: viewModel.bakerNotes,
            bakingContext: viewModel.bakingContext,
            loafCount: viewModel.loafCount,
            geometrySpec: viewModel.geometrySpec,
            roundingMode: viewModel.roundingMode,
            solved: viewModel.solved,
            layout: viewModel.printLayout,
            date: Date()
        )

        let pageSize = PrintableA4SheetView.a4LandscapeSize
        let renderer = ImageRenderer(content: a4Sheet)
        renderer.proposedSize = ProposedViewSize(pageSize)

        let pdfData = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: pageSize)

        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let cgContext = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return Data()
        }

        renderer.render { _, renderInContext in
            cgContext.beginPDFPage(nil)
            renderInContext(cgContext)
            cgContext.endPDFPage()
            cgContext.closePDF()
        }

        return pdfData as Data
    }

    /// Configures NSPrintInfo for exact ISO A4 Landscape media (297 × 210 mm = 841.89 × 595.28 pt) holding 2× A5 templates.
    private static func makeA4LandscapePrintInfo() -> NSPrintInfo {
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.paperName = NSPrinter.PaperName("iso-a4")
        // Set portrait base A4 dimensions before orientation = .landscape so AppKit flips cleanly to 842 × 595 pt.
        info.paperSize = NSSize(width: 595.28, height: 841.89)
        info.orientation = .landscape
        // PrintableA4SheetView embeds 18 pt safe margins inside each A5 slot.
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = true
        return info
    }

    /// Presents the native macOS Print dialog pre-configured for ISO A4 Landscape (2× A5 templates).
    static func printRecipe(viewModel: RecipeViewModel) {
        guard viewModel.solved.isPrintable else { return }

        let pdfData = renderPDFData(viewModel: viewModel)
        guard let pdfDoc = PDFDocument(data: pdfData), let page = pdfDoc.page(at: 0) else { return }

        let printView = A4PDFPrintView(
            page: page,
            frame: NSRect(origin: .zero, size: PrintableA4SheetView.a4LandscapeSize)
        )
        let printInfo = makeA4LandscapePrintInfo()
        let op = NSPrintOperation(view: printView, printInfo: printInfo)
        op.jobTitle = viewModel.recipeName.isEmpty ? "BakerCalc Recipe (A4 · 2× A5)" : "\(viewModel.recipeName) (A4 · 2× A5)"
        op.showsPrintPanel = true
        op.showsProgressPanel = true

        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            op.run()
        }
    }

    /// Saves the A4 Landscape (2× A5 templates) sheet directly as a crisp vector PDF file.
    static func exportPDF(viewModel: RecipeViewModel) {
        guard viewModel.solved.isPrintable else { return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true
        let sanitizedName = viewModel.recipeName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
        panel.nameFieldStringValue = "\(sanitizedName.isEmpty ? "BakerCalc-Recipe" : sanitizedName)-A4-2xA5.pdf"

        let handleResponse: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            let pdfData = renderPDFData(viewModel: viewModel)
            try? pdfData.write(to: url, options: .atomic)
        }

        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            panel.beginSheetModal(for: window, completionHandler: handleResponse)
        } else {
            handleResponse(panel.runModal())
        }
    }
}

/// Lightweight NSView that draws the single ISO A4 Landscape vector PDFPage crisply into AppKit's print pipeline.
private final class A4PDFPrintView: NSView {
    private let page: PDFPage

    init(page: PDFPage, frame: NSRect) {
        self.page = page
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(bounds)
        page.draw(with: .mediaBox, to: ctx)
    }
}
