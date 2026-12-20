import CoreGraphics
import CoreText
import Foundation

enum PDFTranscriptRenderer {
    private static let pageSize = CGSize(width: 595.2, height: 841.8)
    private static let margin: CGFloat = 48
    private static let footerReserve: CGFloat = 28

    static func makePDF(title: String, messages: [ChatMessage]) -> Data {
        let pageRect = CGRect(origin: .zero, size: pageSize)
        let contentRect = CGRect(
            x: margin,
            y: margin + footerReserve,
            width: pageSize.width - margin * 2,
            height: pageSize.height - margin * 2 - footerReserve
        )
        let document = makeDocument(title: title, messages: messages)
        let pages = paginate(document, in: contentRect)
        guard !pages.isEmpty else {
            return minimalPDF()
        }

        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else {
            return minimalPDF()
        }
        var mediaBox = pageRect
        let info: [CFString: Any] = [
            kCGPDFContextTitle: cleanTitle(title),
            kCGPDFContextCreator: "JXAI"
        ]
        guard let context = CGContext(consumer: consumer, mediaBox: &mediaBox, info as CFDictionary) else {
            return minimalPDF()
        }

        for (index, range) in pages.enumerated() {
            context.beginPDFPage(nil)
            context.textMatrix = .identity
            drawFrame(document, range: range, in: context, rect: contentRect)
            drawFooter(page: index + 1, pageCount: pages.count, in: context, pageRect: pageRect)
            context.endPDFPage()
        }
        context.closePDF()

        let result = data as Data
        return result.isEmpty ? minimalPDF() : result
    }

    private static func makeDocument(title: String, messages: [ChatMessage]) -> NSAttributedString {
        let document = NSMutableAttributedString()
        document.append(titleBlock(title))
        for message in messages {
            let content = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else { continue }
            document.append(labelBlock(message.role == .user ? "USER" : "ASSISTANT"))
            document.append(bodyBlock(content))
        }
        return document
    }

    private static func cleanTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Conversation" : trimmed
    }

    private static func paragraphStyle(
        spaceBefore: CGFloat,
        spaceAfter: CGFloat,
        lineSpacing: CGFloat
    ) -> CTParagraphStyle {
        var lineBreakMode = CTLineBreakMode.byWordWrapping
        var lineSpacingValue = lineSpacing
        var paragraphSpacingValue = spaceAfter
        var paragraphSpacingBeforeValue = spaceBefore
        return withUnsafePointer(to: &lineBreakMode) { lineBreakModePointer in
            withUnsafePointer(to: &lineSpacingValue) { lineSpacingPointer in
                withUnsafePointer(to: &paragraphSpacingValue) { paragraphSpacingPointer in
                    withUnsafePointer(to: &paragraphSpacingBeforeValue) { beforePointer in
                        let settings = [
                            CTParagraphStyleSetting(
                                spec: .lineBreakMode,
                                valueSize: MemoryLayout<CTLineBreakMode>.size,
                                value: lineBreakModePointer
                            ),
                            CTParagraphStyleSetting(
                                spec: .lineSpacingAdjustment,
                                valueSize: MemoryLayout<CGFloat>.size,
                                value: lineSpacingPointer
                            ),
                            CTParagraphStyleSetting(
                                spec: .paragraphSpacing,
                                valueSize: MemoryLayout<CGFloat>.size,
                                value: paragraphSpacingPointer
                            ),
                            CTParagraphStyleSetting(
                                spec: .paragraphSpacingBefore,
                                valueSize: MemoryLayout<CGFloat>.size,
                                value: beforePointer
                            )
                        ]
                        return CTParagraphStyleCreate(settings, settings.count)
                    }
                }
            }
        }
    }

    private static func titleBlock(_ title: String) -> NSAttributedString {
        let style = paragraphStyle(spaceBefore: 0, spaceAfter: 18, lineSpacing: 2)
        return NSAttributedString(
            string: cleanTitle(title) + "\n",
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): systemFont(size: 22, bold: true),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.08, alpha: 1),
                NSAttributedString.Key(kCTParagraphStyleAttributeName as String): style
            ]
        )
    }

    private static func labelBlock(_ label: String) -> NSAttributedString {
        let style = paragraphStyle(spaceBefore: 14, spaceAfter: 4, lineSpacing: 0)
        return NSAttributedString(
            string: label + "\n",
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): monospacedFont(size: 9, bold: true),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.42, alpha: 1),
                .kern: 1.2,
                NSAttributedString.Key(kCTParagraphStyleAttributeName as String): style
            ]
        )
    }

    private static func bodyBlock(_ content: String) -> NSAttributedString {
        let style = paragraphStyle(spaceBefore: 0, spaceAfter: 8, lineSpacing: 4.5)
        return NSAttributedString(
            string: content + "\n",
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): systemFont(size: 12, bold: false),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.1, alpha: 1),
                NSAttributedString.Key(kCTParagraphStyleAttributeName as String): style
            ]
        )
    }

    private static func systemFont(size: CGFloat, bold: Bool) -> CTFont {
        let base = CTFontCreateUIFontForLanguage(.system, size, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        guard bold else { return base }
        return CTFontCreateCopyWithSymbolicTraits(base, size, nil, .traitBold, .traitBold) ?? base
    }

    private static func monospacedFont(size: CGFloat, bold: Bool) -> CTFont {
        let base = CTFontCreateUIFontForLanguage(.userFixedPitch, size, nil)
            ?? CTFontCreateWithName("Courier" as CFString, size, nil)
        guard bold else { return base }
        return CTFontCreateCopyWithSymbolicTraits(base, size, nil, .traitBold, .traitBold) ?? base
    }

    private static func paginate(_ document: NSAttributedString, in contentRect: CGRect) -> [NSRange] {
        let framesetter = CTFramesetterCreateWithAttributedString(document)
        let path = CGPath(rect: CGRect(origin: .zero, size: contentRect.size), transform: nil)
        var pages: [NSRange] = []
        var location = 0
        let length = document.length
        while location < length {
            let frame = CTFramesetterCreateFrame(
                framesetter,
                CFRange(location: location, length: 0),
                path,
                nil
            )
            let visible = CTFrameGetVisibleStringRange(frame)
            guard visible.length > 0 else { break }
            pages.append(NSRange(location: visible.location, length: visible.length))
            location = visible.location + visible.length
            guard pages.count < 500 else { break }
        }
        return pages
    }

    private static func drawFrame(
        _ document: NSAttributedString,
        range: NSRange,
        in context: CGContext,
        rect: CGRect
    ) {
        let framesetter = CTFramesetterCreateWithAttributedString(document)
        let path = CGPath(rect: rect, transform: nil)
        let frame = CTFramesetterCreateFrame(
            framesetter,
            CFRange(location: range.location, length: range.length),
            path,
            nil
        )
        CTFrameDraw(frame, context)
    }

    private static func drawFooter(
        page: Int,
        pageCount: Int,
        in context: CGContext,
        pageRect: CGRect
    ) {
        let footer = NSAttributedString(
            string: "JXAI  ·  Page \(page) of \(pageCount)",
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): monospacedFont(size: 8.5, bold: false),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.45, alpha: 1)
            ]
        )
        let line = CTLineCreateWithAttributedString(footer)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        context.textPosition = CGPoint(x: (pageRect.width - width) / 2, y: margin)
        CTLineDraw(line, context)
    }

    private static func minimalPDF() -> Data {
        var pdf = Data("%PDF-1.4\n".utf8)
        var offsets: [Int] = []
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] >>"
        ]
        for (index, body) in objects.enumerated() {
            offsets.append(pdf.count)
            pdf.append(Data("\(index + 1) 0 obj\n\(body)\nendobj\n".utf8))
        }
        let xrefOffset = pdf.count
        pdf.append(Data("xref\n0 \(objects.count + 1)\n".utf8))
        pdf.append(Data("0000000000 65535 f \n".utf8))
        for offset in offsets {
            pdf.append(Data(String(format: "%010d 00000 n \n", offset).utf8))
        }
        pdf.append(Data("trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xrefOffset)\n%%EOF\n".utf8))
        return pdf
    }
}
