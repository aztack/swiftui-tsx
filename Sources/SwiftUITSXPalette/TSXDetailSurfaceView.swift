import AppKit
import SwiftUI
import SwiftUITSX
import SwiftUITSXCore

struct TSXDetailSurfaceView: View {
    let detailNode: UINode
    @ObservedObject var controller: TSXSessionController
    var compactStacked: Bool = false

    var body: some View {
        let markdown = detailNode.stringProp("markdown") ?? ""
        let html = detailNode.stringProp("html")
        let imagePath = detailNode.stringProp("imagePath")
        let colorHex = detailNode.stringProp("colorHex")
        let plainText = detailNode.boolProp("plainText", default: false)
        let monospaced = detailNode.boolProp("monospaced", default: false)
        let metadataNode = controller.store.slotNode("metadata", of: detailNode.id)
            ?? controller.store.childNodes(of: detailNode.id).first(where: { $0.type == "Detail.Metadata" })

        if compactStacked {
            VStack(spacing: 0) {
                contentScrollView(markdown: markdown, html: html, imagePath: imagePath, colorHex: colorHex, plainText: plainText, monospaced: monospaced)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let metadataNode {
                    Divider().opacity(0.6)
                    stackedMetadataView(metadataNode)
                }
            }
        } else {
            HStack(spacing: 0) {
                contentScrollView(markdown: markdown, html: html, imagePath: imagePath, colorHex: colorHex, plainText: plainText, monospaced: monospaced)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let metadataNode {
                    Divider().opacity(0.6)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(controller.store.childNodes(of: metadataNode.id)) { row in
                                metadataRowView(row)
                            }
                        }
                        .padding(14)
                    }
                    .frame(width: 240)
                }
            }
        }
    }

    private func contentScrollView(
        markdown: String,
        html: String?,
        imagePath: String?,
        colorHex: String?,
        plainText: Bool,
        monospaced: Bool
    ) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let colorHex, let swatch = Color.tsxHex(colorHex) {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(swatch)
                            .frame(width: 56, height: 56)
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.18), lineWidth: 1))
                        Text(colorHex)
                            .font(.system(size: 18, weight: .semibold, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
                if let imagePath, !imagePath.isEmpty {
                    TSXAsyncImageView(path: imagePath, maxPixel: 512)
                }
                if let html, !html.isEmpty {
                    Text(TSXRichTextCodec.swiftUIAttributedString(fromHTML: html, fontSize: 13.5))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if !markdown.isEmpty {
                    if plainText || monospaced || markdown.contains("```") {
                        let detailQuery = markdown.count <= 12_000 ? controller.searchText : ""
                        tsxHighlightedText(markdown, query: detailQuery, baseColor: .primary)
                            .font(monospaced ? .system(size: 12.5, design: .monospaced) : .system(size: 13.5))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else if let attributed = try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
                        Text(attributed)
                            .font(.system(size: 13.5))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(markdown)
                            .font(.system(size: 13.5))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(16)
        }
    }

    private func stackedMetadataView(_ metadataNode: UINode) -> some View {
        let rows = controller.store.childNodes(of: metadataNode.id)
        let sectionTitle = metadataNode.stringProp("title") ?? "Information"
        return ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                if !sectionTitle.isEmpty {
                    Text(sectionTitle)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 4)
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                    stackedMetadataRowView(row, zebra: idx.isMultiple(of: 2))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(maxHeight: 225)
    }

    @ViewBuilder
    private func stackedMetadataRowView(_ row: UINode, zebra: Bool) -> some View {
        switch row.type {
        case "Detail.Metadata.Separator":
            Divider().opacity(0.45).padding(.vertical, 3)
        case "Detail.Metadata.Label":
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(row.stringProp("title") ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 10)
                HStack(spacing: 5) {
                    if let ic = UIIconDescriptor.decode(from: row.props["icon"]) {
                        TSXIconView(descriptor: ic, size: 12)
                    }
                    Text(row.stringProp("text") ?? "")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(zebra ? Color.primary.opacity(0.04) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        case "Detail.Metadata.Link":
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(row.stringProp("title") ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 10)
                let target = row.stringProp("target") ?? ""
                Button(row.stringProp("text") ?? target) {
                    if let url = URL(string: target) { NSWorkspace.shared.open(url) }
                }
                .buttonStyle(.link)
                .font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(zebra ? Color.primary.opacity(0.04) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        case "Detail.Metadata.TagList":
            let tags = controller.store.childNodes(of: row.id)
            HStack(alignment: .center, spacing: 10) {
                Text(row.stringProp("title") ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 10)
                HStack(spacing: 4) {
                    ForEach(tags) { tag in
                        let tint = tag.stringProp("color").flatMap(Color.tsxHex) ?? Color.accentColor
                        Text(tag.stringProp("text") ?? "")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(tint)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(tint.opacity(0.14), in: Capsule())
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(zebra ? Color.primary.opacity(0.04) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func metadataRowView(_ row: UINode) -> some View {
        switch row.type {
        case "Detail.Metadata.Separator":
            Divider()
        case "Detail.Metadata.Label":
            VStack(alignment: .leading, spacing: 2) {
                Text(row.stringProp("title") ?? "")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    if let ic = UIIconDescriptor.decode(from: row.props["icon"]) {
                        TSXIconView(descriptor: ic, size: 13)
                    }
                    Text(row.stringProp("text") ?? "")
                        .font(.caption)
                        .textSelection(.enabled)
                }
            }
        case "Detail.Metadata.Link":
            VStack(alignment: .leading, spacing: 2) {
                Text(row.stringProp("title") ?? "")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                let target = row.stringProp("target") ?? ""
                Button(row.stringProp("text") ?? target) {
                    if let url = URL(string: target) { NSWorkspace.shared.open(url) }
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        case "Detail.Metadata.TagList":
            VStack(alignment: .leading, spacing: 4) {
                Text(row.stringProp("title") ?? "")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                let tags = controller.store.childNodes(of: row.id)
                HStack(spacing: 4) {
                    ForEach(tags) { tag in
                        let tint = tag.stringProp("color").flatMap(Color.tsxHex) ?? Color.accentColor
                        Text(tag.stringProp("text") ?? "")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(tint)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(tint.opacity(0.14), in: Capsule())
                    }
                }
            }
        default:
            EmptyView()
        }
    }
}
