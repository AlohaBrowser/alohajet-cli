import Foundation
import CDP
import ToolABI

/// The text of the PDF documents a tab shows, read by the browser itself with
/// `HeadlessExperimental.getPdfText`. A PDF has no DOM to serialize, so without this the
/// read of a PDF tab is empty. The method is not in upstream Chromium: an endpoint that
/// does not implement it answers `-32601 Method not found`, and the read then says the
/// browser cannot extract the text instead of leaving the agent with an empty page.
/// Whether the method exists is learned from that answer, never from which browser this is.
extension CDPTabHandle {
    /// The most characters of PDF text one read carries, over every PDF frame of the tab.
    static let pdfTextLimit = 50_000

    /// The PDF text section of a read, or nil when no frame of the tab shows a PDF.
    func pdfTextSection() async -> String? {
        let debugger = domService.getDebugger()
        guard let tree = try? await debugger.sendCommand("Page", "getFrameTree", .object([])),
              let root = tree["frameTree"] else { return nil }
        let frames = pdfFrames(in: root, isMain: true)
        guard !frames.isEmpty else { return nil }

        var parts: [String] = []
        var budget = Self.pdfTextLimit
        for frame in frames {
            let label = frame.isMain ? "PDF document" : "PDF document in an iframe (\(frame.url))"
            do {
                let result = try await debugger.sendCommand(
                    "HeadlessExperimental", "getPdfText", .object([("frameId", .string(frame.id))]))
                parts.append(renderPdfText(result, label: label, budget: &budget))
            } catch CDPError.remote(code: -32601, _) {
                parts.append("\(label): this browser cannot extract the text of a PDF")
                break
            } catch CDPError.remote(_, let message) {
                parts.append("\(label): its text could not be read (\(message))")
            } catch {
                parts.append("\(label): its text could not be read (\(error))")
            }
        }
        return parts.joined(separator: "\n\n")
    }
}

struct PdfFrame: Equatable {
    let id: String
    let url: String
    let isMain: Bool
}

/// The frames of a `Page.getFrameTree` tree whose document is a PDF, in tree order.
func pdfFrames(in node: JSValue, isMain: Bool) -> [PdfFrame] {
    var frames: [PdfFrame] = []
    if let frame = node["frame"], frame["mimeType"]?.stringValue == "application/pdf",
       let id = frame["id"]?.stringValue {
        frames.append(PdfFrame(id: id, url: frame["url"]?.stringValue ?? "", isMain: isMain))
    }
    for child in node["childFrames"]?.arrayValue ?? [] {
        frames += pdfFrames(in: child, isMain: false)
    }
    return frames
}

/// One PDF's `getPdfText` result as a read section: a header, then the text page by page.
/// `budget` is the characters still allowed in this read; a page that does not fit is cut,
/// and the pages after it are named rather than shown.
func renderPdfText(_ result: JSValue, label: String, budget: inout Int) -> String {
    let pages = (result["pages"]?.arrayValue ?? []).map { $0.stringValue ?? "" }
    let count = result["pageCount"]?.intValue ?? pages.count
    var header = "\(label), \(count) page\(count == 1 ? "" : "s")"
    if let title = result["title"]?.stringValue, !title.isEmpty { header += ", title: \(title)" }
    var lines = [header + ":"]
    for (index, text) in pages.enumerated() {
        let number = index + 1
        if budget <= 0 {
            let rest = number == pages.count ? "page \(number)" : "pages \(number)–\(pages.count)"
            lines.append("(text cut here: \(rest) not shown)")
            break
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            lines.append("--- page \(number) ---\n(no text layer: a scanned page)")
            continue
        }
        let shown = String(trimmed.prefix(budget))
        budget -= shown.count
        let cut = shown.count < trimmed.count ? "\n(page \(number) cut here)" : ""
        lines.append("--- page \(number) ---\n\(shown)\(cut)")
    }
    return lines.joined(separator: "\n")
}
