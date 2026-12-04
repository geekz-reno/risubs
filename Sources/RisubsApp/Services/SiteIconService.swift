import AppKit
import CoreGraphics
import Foundation
import ImageIO
import RisubsCore
import UniformTypeIdentifiers

@MainActor
final class SiteIconService {
    private let store: LocalStore
    private let memoryCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 80
        return cache
    }()
    private var missingDomains: Set<String> = []
    private var badgePNGCache: [String: Data] = [:]

    nonisolated private static let linkTagRegex = try! NSRegularExpression(
        pattern: "<link\\b[^>]*>",
        options: [.caseInsensitive]
    )
    nonisolated private static let relAttrRegex = try! NSRegularExpression(
        pattern: "\\brel\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))",
        options: [.caseInsensitive]
    )
    nonisolated private static let hrefAttrRegex = try! NSRegularExpression(
        pattern: "\\bhref\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))",
        options: [.caseInsensitive]
    )

    init(store: LocalStore) {
        self.store = store
    }

    func cachedImage(for domain: String?) -> NSImage? {
        guard let domain = domain?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !domain.isEmpty else {
            return nil
        }
        let key = domain as NSString
        if let hit = memoryCache.object(forKey: key) {
            return hit
        }
        if missingDomains.contains(domain) {
            return nil
        }
        let fileURL = store.iconFileURL(for: domain)
        guard
            FileManager.default.fileExists(atPath: fileURL.path),
            let image = NSImage(contentsOf: fileURL)
        else {
            missingDomains.insert(domain)
            return nil
        }
        memoryCache.setObject(image, forKey: key)
        return image
    }

    func fetchAndCacheIcon(
        for rawURLOrDomain: String,
        forceRefresh: Bool = false
    ) async -> (domain: String, image: NSImage)? {
        guard let domain = LocalStore.normalizedPublicHost(from: rawURLOrDomain) else {
            return nil
        }
        if !forceRefresh, let existing = cachedImage(for: domain) {
            return (domain, existing)
        }

        let storeRef = store
        let normalizedPNG: Data? = await Task.detached(priority: .utility) {
            let candidates = await Self.discoverCandidateURLs(for: domain)
            for candidateURL in candidates {
                guard let rawData = await Self.downloadImageBytes(from: candidateURL, maxBytes: 1_500_000) else {
                    continue
                }
                guard let png = Self.normalizeToPNG128(data: rawData) else {
                    continue
                }
                try? storeRef.ensureDirectoriesExist()
                let destination = storeRef.iconFileURL(for: domain)
                try? png.write(to: destination, options: [.atomic])
                return png
            }
            return nil
        }.value

        guard let normalizedPNG, let finalImage = NSImage(data: normalizedPNG) else {
            return nil
        }
        missingDomains.remove(domain)
        memoryCache.setObject(finalImage, forKey: domain as NSString)
        return (domain, finalImage)
    }

    func writeTemporaryNotificationIcon(
        iconDomain: String?,
        symbolName: String,
        accentHex: String
    ) -> URL? {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("risubs-notif-\(UUID().uuidString).png", isDirectory: false)

        if let domain = iconDomain?.lowercased(), !domain.isEmpty {
            let cachedURL = store.iconFileURL(for: domain)
            if FileManager.default.fileExists(atPath: cachedURL.path) {
                do {
                    try FileManager.default.copyItem(at: cachedURL, to: tempURL)
                    return tempURL
                } catch {
                    // Fall through to rendered badge icon
                }
            }
        }

        let badgeKey = "\(symbolName)|\(accentHex)"
        let badgePNG: Data?
        if let cached = badgePNGCache[badgeKey] {
            badgePNG = cached
        } else if let rendered = renderBadgePNG128(symbolName: symbolName, accentHex: accentHex) {
            badgePNGCache[badgeKey] = rendered
            badgePNG = rendered
        } else {
            badgePNG = nil
        }

        guard let badgePNG else { return nil }
        do {
            try badgePNG.write(to: tempURL, options: [.atomic])
            return tempURL
        } catch {
            return nil
        }
    }

    // MARK: - Candidate Discovery & Download (off-main)

    private nonisolated static func discoverCandidateURLs(for domain: String) async -> [URL] {
        var urls: [URL] = []

        if let pageURL = URL(string: "https://\(domain)"),
           let html = await downloadHTMLHead(from: pageURL, maxBytes: 65_536)
        {
            urls.append(contentsOf: extractIconLinks(from: html, baseURL: pageURL))
        }

        if let touchIcon = URL(string: "https://\(domain)/apple-touch-icon.png") {
            urls.append(touchIcon)
        }

        if let googleFavicon = URL(string: "https://www.google.com/s2/favicons?domain=\(domain)&sz=128") {
            urls.append(googleFavicon)
        }

        var seen: Set<String> = []
        return urls.filter { url in
            guard let host = url.host, LocalStore.normalizedPublicHost(from: host) != nil else {
                return false
            }
            return seen.insert(url.absoluteString).inserted
        }
    }

    private nonisolated static func extractIconLinks(from html: String, baseURL: URL) -> [URL] {
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        let matches = linkTagRegex.matches(in: html, range: range)

        var appleTouch: [URL] = []
        var standardIcons: [URL] = []

        for match in matches {
            guard let swiftRange = Range(match.range, in: html) else { continue }
            let tag = String(html[swiftRange])
            let rel = firstCapture(regex: relAttrRegex, in: tag)?.lowercased() ?? ""
            guard rel.contains("icon") else { continue }
            guard let href = firstCapture(regex: hrefAttrRegex, in: tag), !href.isEmpty else { continue }
            guard let resolved = URL(string: href, relativeTo: baseURL)?.absoluteURL else { continue }
            guard resolved.scheme == "https" || resolved.scheme == "http" else { continue }
            if resolved.pathExtension.lowercased() == "svg" { continue }

            if rel.contains("apple-touch-icon") {
                appleTouch.append(resolved)
            } else {
                standardIcons.append(resolved)
            }
        }
        return appleTouch + standardIcons
    }

    private nonisolated static func firstCapture(regex: NSRegularExpression, in text: String) -> String? {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range) else { return nil }
        for group in 1...3 {
            if let r = Range(match.range(at: group), in: text) {
                return String(text[r])
            }
        }
        return nil
    }

    private nonisolated static func downloadHTMLHead(from url: URL, maxBytes: Int) async -> String? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            var buffer = Data()
            buffer.reserveCapacity(min(maxBytes, 16_384))
            for try await byte in bytes {
                buffer.append(byte)
                if buffer.count >= maxBytes { break }
                if byte == 0x3E, buffer.count >= 7,
                   let tail = String(data: buffer.suffix(7), encoding: .ascii),
                   tail.caseInsensitiveCompare("</head>") == .orderedSame
                {
                    break
                }
            }
            guard !buffer.isEmpty else { return nil }
            return String(data: buffer, encoding: .utf8) ?? String(data: buffer, encoding: .isoLatin1)
        } catch {
            return nil
        }
    }

    private nonisolated static func downloadImageBytes(from url: URL, maxBytes: Int) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            guard !data.isEmpty, data.count <= maxBytes else {
                return nil
            }
            return data
        } catch {
            return nil
        }
    }

    // MARK: - 128x128 PNG Normalization (thread-safe CoreGraphics / ImageIO)

    private nonisolated static func normalizeToPNG128(data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let frameCount = CGImageSourceGetCount(source)
        guard frameCount > 0 else { return nil }

        // Pick the highest-resolution frame (matters for multi-size .ico favicons).
        var bestImage: CGImage?
        var bestArea = 0
        for idx in 0..<frameCount {
            if let img = CGImageSourceCreateImageAtIndex(source, idx, nil) {
                let area = img.width * img.height
                if area > bestArea {
                    bestArea = area
                    bestImage = img
                }
            }
        }
        guard let cgImage = bestImage, cgImage.width >= 16, cgImage.height >= 16 else {
            return nil
        }

        let targetPx = 128
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: targetPx,
            height: targetPx,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        let canvas = CGRect(x: 0, y: 0, width: targetPx, height: targetPx)
        let clipPath = CGPath(roundedRect: canvas, cornerWidth: 26, cornerHeight: 26, transform: nil)
        ctx.addPath(clipPath)
        ctx.clip()

        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 0.96)
        ctx.fill(canvas)

        let inset: CGFloat = 10
        let drawBox = canvas.insetBy(dx: inset, dy: inset)
        let aspect = CGFloat(cgImage.width) / CGFloat(cgImage.height)
        let drawRect: CGRect
        if aspect >= 1 {
            let h = drawBox.width / aspect
            drawRect = CGRect(x: drawBox.minX, y: drawBox.midY - h / 2, width: drawBox.width, height: h)
        } else {
            let w = drawBox.height * aspect
            drawRect = CGRect(x: drawBox.midX - w / 2, y: drawBox.minY, width: w, height: drawBox.height)
        }
        ctx.draw(cgImage, in: drawRect)

        guard let outputImage = ctx.makeImage() else { return nil }
        let outData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(outData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, outputImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return outData as Data
    }

    // MARK: - Fallback Notification Badge

    private func renderBadgePNG128(symbolName: String, accentHex: String) -> Data? {
        let targetPx = 128
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: targetPx,
            pixelsHigh: targetPx,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = NSSize(width: targetPx, height: targetPx)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let canvas = NSRect(x: 0, y: 0, width: targetPx, height: targetPx)
        NSBezierPath(roundedRect: canvas, xRadius: 28, yRadius: 28).addClip()

        let baseColor = ColorHex.nsColor(from: accentHex)
        let endColor = baseColor.blended(withFraction: 0.25, of: .black) ?? baseColor
        if let gradient = NSGradient(starting: baseColor, ending: endColor) {
            gradient.draw(in: canvas, angle: -45)
        } else {
            baseColor.setFill()
            canvas.fill()
        }

        let config = NSImage.SymbolConfiguration(pointSize: 56, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        let resolvedSymbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: "creditcard.fill", accessibilityDescription: nil)
        if let symbol = resolvedSymbol?.withSymbolConfiguration(config) {
            let symSize = symbol.size
            let drawRect = NSRect(
                x: (CGFloat(targetPx) - symSize.width) / 2,
                y: (CGFloat(targetPx) - symSize.height) / 2,
                width: symSize.width,
                height: symSize.height
            )
            symbol.draw(in: drawRect)
        }

        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
