import AppKit
import ImageIO
import SwiftUI
import SwiftUITSXCore

@MainActor
public final class TSXImageCache {
    public static let shared = TSXImageCache()
    private var fileIcons: [String: NSImage] = [:]
    private var appIcons: [String: NSImage] = [:]
    private var thumbnails: [String: NSImage] = [:]
    private var inFlight: [String: Task<CGImage?, Never>] = [:]

    private init() {}

    public func fileIcon(for path: String) -> NSImage {
        if let hit = fileIcons[path] { return hit }
        let img = NSWorkspace.shared.icon(forFile: path)
        img.size = NSSize(width: 22, height: 22)
        if fileIcons.count > 256 { fileIcons.removeAll(keepingCapacity: true) }
        fileIcons[path] = img
        return img
    }

    public func appIcon(for bundleId: String) -> NSImage? {
        if let hit = appIcons[bundleId] { return hit }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        img.size = NSSize(width: 22, height: 22)
        if appIcons.count > 128 { appIcons.removeAll(keepingCapacity: true) }
        appIcons[bundleId] = img
        return img
    }

    public func menuSizedAppIcon(for bundleId: String) -> NSImage? {
        guard let base = appIcon(for: bundleId), let copy = base.copy() as? NSImage else { return nil }
        copy.size = NSSize(width: 16, height: 16)
        return copy
    }

    public func menuSizedThumbnail(for path: String) -> NSImage? {
        let expanded = Self.normalizedPath(path)
        guard !expanded.isEmpty else { return nil }
        if let hit = cachedThumbnail(for: expanded, maxPixel: 64), let copy = hit.copy() as? NSImage {
            copy.size = NSSize(width: 16, height: 16)
            return copy
        }
        let url = URL(fileURLWithPath: expanded)
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: 16, height: 16))
        thumbnails[Self.cacheKey(for: expanded, maxPixel: 64)] = img
        return img
    }

    private static func normalizedPath(_ path: String) -> String {
        (path.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
    }

    public static func cacheKey(for path: String, maxPixel: Int) -> String {
        "\(normalizedPath(path))#\(maxPixel)"
    }

    public func cachedThumbnail(for path: String, maxPixel: Int = 96) -> NSImage? {
        thumbnails[Self.cacheKey(for: path, maxPixel: maxPixel)]
    }

    public func loadThumbnail(for path: String, maxPixel: Int = 96) async -> NSImage? {
        let expanded = Self.normalizedPath(path)
        guard !expanded.isEmpty else { return nil }
        let key = "\(expanded)#\(maxPixel)"
        if let hit = thumbnails[key] { return hit }
        if let existing = inFlight[key] {
            guard let cg = await existing.value else { return nil }
            if let hit = thumbnails[key] { return hit }
            let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            thumbnails[key] = img
            return img
        }

        let task = Task.detached(priority: .userInitiated) { () -> CGImage? in
            let url = URL(fileURLWithPath: expanded)
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true
            ]
            return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
        }
        inFlight[key] = task
        let cg = await task.value
        inFlight.removeValue(forKey: key)
        guard let cg else { return nil }
        let result = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        if thumbnails.count > 256 {
            thumbnails.removeAll(keepingCapacity: true)
        }
        thumbnails[key] = result
        return result
    }
}

public struct TSXIconView: View {
    public let descriptor: UIIconDescriptor
    public let size: CGFloat
    @State private var loadedKey: String?
    @State private var loadedThumb: NSImage?

    public init(descriptor: UIIconDescriptor, size: CGFloat) {
        self.descriptor = descriptor
        self.size = size
    }

    public var body: some View {
        switch descriptor {
        case .sfSymbol(let name, let tintHex):
            let tint = tintHex.flatMap(Color.tsxHex) ?? Color.accentColor
            Image(systemName: name)
                .font(.system(size: size * 0.72, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
        case .appIcon(let bundleId):
            if let img = TSXImageCache.shared.appIcon(for: bundleId) {
                Image(nsImage: img).resizable().interpolation(.high).frame(width: size, height: size)
            } else {
                Image(systemName: "app.fill").font(.system(size: size * 0.75)).frame(width: size, height: size)
            }
        case .fileIcon(let path):
            Image(nsImage: TSXImageCache.shared.fileIcon(for: path))
                .resizable().interpolation(.high).frame(width: size, height: size)
        case .imagePath(let path):
            let maxPixel = Int(size * 3)
            let key = TSXImageCache.cacheKey(for: path, maxPixel: maxPixel)
            let activeThumb = TSXImageCache.shared.cachedThumbnail(for: path, maxPixel: maxPixel)
                ?? (loadedKey == key ? loadedThumb : nil)
            ZStack {
                if let img = activeThumb {
                    Image(nsImage: img).resizable().scaledToFill().frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: 4))
                } else {
                    RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)).frame(width: size, height: size)
                }
            }
            .task(id: key) {
                if let hit = TSXImageCache.shared.cachedThumbnail(for: path, maxPixel: maxPixel) {
                    loadedThumb = hit
                    loadedKey = key
                    return
                }
                let result = await TSXImageCache.shared.loadThumbnail(for: path, maxPixel: maxPixel)
                guard !Task.isCancelled else { return }
                loadedThumb = result
                loadedKey = result != nil ? key : nil
            }
        case .colorSwatch(let hex):
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.tsxHex(hex) ?? Color.accentColor)
                .frame(width: size, height: size)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.primary.opacity(0.2), lineWidth: 1))
        }
    }
}

public struct TSXAsyncImageView: View {
    public let path: String
    public let maxPixel: Int
    public let maxHeight: CGFloat
    @State private var loadedKey: String?
    @State private var loadedImage: NSImage?
    @State private var failedKey: String?

    public init(path: String, maxPixel: Int = 512, maxHeight: CGFloat = 260) {
        self.path = path
        self.maxPixel = maxPixel
        self.maxHeight = maxHeight
    }

    public var body: some View {
        let key = TSXImageCache.cacheKey(for: path, maxPixel: maxPixel)
        let activeImage = TSXImageCache.shared.cachedThumbnail(for: path, maxPixel: maxPixel)
            ?? (loadedKey == key ? loadedImage : nil)

        ZStack {
            if let activeImage {
                Image(nsImage: activeImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: maxHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else if failedKey == key {
                Image(systemName: "photo")
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary)
                    .frame(height: 120)
            } else {
                ProgressView().frame(height: 120)
            }
        }
        .task(id: key) {
            if let hit = TSXImageCache.shared.cachedThumbnail(for: path, maxPixel: maxPixel) {
                loadedImage = hit
                loadedKey = key
                failedKey = nil
                return
            }
            let result = await TSXImageCache.shared.loadThumbnail(for: path, maxPixel: maxPixel)
            guard !Task.isCancelled else { return }
            loadedImage = result
            loadedKey = result != nil ? key : nil
            failedKey = result == nil ? key : nil
        }
    }
}

public extension Color {
    static func tsxHex(_ raw: String) -> Color? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed.lowercased() {
        case "primary": return .primary
        case "secondary": return .secondary
        case "accent", "accentcolor": return .accentColor
        case "red": return .red
        case "green": return .green
        case "blue": return .blue
        case "orange": return .orange
        case "yellow": return .yellow
        case "purple": return .purple
        case "pink": return .pink
        case "teal": return .teal
        case "indigo": return .indigo
        case "clear": return .clear
        default: break
        }
        var hex = trimmed
        if hex.hasPrefix("#") { hex.removeFirst() }
        if hex.count == 8, let val = UInt64(hex, radix: 16) {
            return Color(
                red: Double((val >> 24) & 0xFF) / 255.0,
                green: Double((val >> 16) & 0xFF) / 255.0,
                blue: Double((val >> 8) & 0xFF) / 255.0,
                opacity: Double(val & 0xFF) / 255.0
            )
        }
        guard hex.count == 6, let val = UInt64(hex, radix: 16) else { return nil }
        return Color(
            red: Double((val >> 16) & 0xFF) / 255.0,
            green: Double((val >> 8) & 0xFF) / 255.0,
            blue: Double(val & 0xFF) / 255.0
        )
    }
}

public func tsxHighlightedText(_ text: String, query: String, baseColor: Color) -> Text {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !text.isEmpty else {
        return Text(text).foregroundStyle(baseColor)
    }
    let ranges = TextSearchMatcher.matchRanges(query: trimmed, in: text)
    guard !ranges.isEmpty else {
        return Text(text).foregroundStyle(baseColor)
    }
    var attributed = AttributedString(text)
    attributed.foregroundColor = baseColor
    for r in ranges {
        if let attrRange = Range(r, in: attributed) {
            attributed[attrRange].foregroundColor = .accentColor
            attributed[attrRange].backgroundColor = Color.accentColor.opacity(0.18)
            attributed[attrRange].inlinePresentationIntent = .stronglyEmphasized
        }
    }
    return Text(attributed)
}
