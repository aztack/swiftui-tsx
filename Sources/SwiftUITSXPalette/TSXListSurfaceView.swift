import AppKit
import SwiftUI
import SwiftUITSX
import SwiftUITSXCore

struct TSXListSurfaceView: View {
    let listNode: UINode
    @ObservedObject var controller: TSXSessionController
    @State private var lastTappedKey: String?
    @State private var lastTapTime: Date = .distantPast

    var body: some View {
        let sections = controller.filteredListSections(for: listNode)
        let isShowingDetail = listNode.boolProp("isShowingDetail", default: false)
        let selectedItem = controller.selectedListItemNode()

        if sections.isEmpty {
            if let empty = controller.store.slotNode("emptyView", of: listNode.id)
                ?? controller.store.childNodes(of: listNode.id).first(where: { $0.type == "List.EmptyView" }) {
                VStack(spacing: 10) {
                    if let ic = UIIconDescriptor.decode(from: empty.props["icon"]) {
                        TSXIconView(descriptor: ic, size: 30)
                    }
                    Text(empty.stringProp("title") ?? "No Results")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                    if let desc = empty.stringProp("description"), !desc.isEmpty {
                        Text(desc).font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("No matching items")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if isShowingDetail {
            HSplitView {
                listScrollColumn(sections: sections)
                    .frame(minWidth: 260, idealWidth: 320, maxWidth: 380)
                let resolvedDetail = selectedItem.flatMap { controller.store.slotNode("detail", of: $0.id) }
                    ?? controller.store.slotNode("detail", of: listNode.id)
                if let detailNode = resolvedDetail {
                    TSXDetailSurfaceView(detailNode: detailNode, controller: controller, compactStacked: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Text("Select an item to preview")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        } else {
            listScrollColumn(sections: sections)
        }
    }

    private func listScrollColumn(sections: [TSXSessionController.ListSectionViewData]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(sections) { sec in
                        if !sec.title.isEmpty {
                            HStack(spacing: 6) {
                                Text(sec.title)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                if let sub = sec.subtitle, !sub.isEmpty {
                                    Text(sub).font(.system(size: 11)).foregroundStyle(.tertiary)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.top, 8)
                            .padding(.bottom, 2)
                        }
                        ForEach(sec.items) { item in
                            let key = controller.itemKey(item)
                            let isFocused = key == controller.selectedItemId
                            let isMultiSelected = controller.selectedItemIds.contains(key)
                            let showMultiCheck = controller.isMultiSelectEnabled && controller.selectedItemIds.count > 1
                            TSXListRowView(
                                title: item.stringProp("title") ?? "",
                                subtitle: item.stringProp("subtitle") ?? "",
                                icon: UIIconDescriptor.decode(from: item.props["icon"]),
                                accessories: UIAccessory.decodeList(from: item.props["accessories"]),
                                highlightQuery: controller.searchText,
                                isSelected: isFocused || isMultiSelected,
                                isMultiChecked: showMultiCheck && isMultiSelected,
                                isFocused: isFocused
                            )
                            .equatable()
                            .id(key)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                let mods = NSEvent.modifierFlags.intersection([.command, .shift])
                                let now = Date()
                                let isDoubleClick = mods.isEmpty && (lastTappedKey == key && now.timeIntervalSince(lastTapTime) <= NSEvent.doubleClickInterval)
                                lastTappedKey = key
                                lastTapTime = now
                                controller.selectListItem(item, modifiers: mods)
                                if isDoubleClick {
                                    lastTappedKey = nil
                                    controller.executePrimaryOrSelectedAction()
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .onChange(of: controller.selectedItemId) { _, newKey in
                if let newKey {
                    proxy.scrollTo(newKey)
                }
            }
        }
    }
}

private struct TSXListRowView: View, Equatable {
    let title: String
    let subtitle: String
    let icon: UIIconDescriptor?
    let accessories: [UIAccessory]
    let highlightQuery: String
    let isSelected: Bool
    let isMultiChecked: Bool
    let isFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            if isMultiChecked {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.accentColor)
            }
            if let icon {
                TSXIconView(descriptor: icon, size: 20)
            }
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                tsxHighlightedText(title, query: highlightQuery, baseColor: .primary)
                    .font(.system(size: 13.5, weight: .medium))
                    .lineLimit(1)
                if !subtitle.isEmpty {
                    tsxHighlightedText(subtitle, query: highlightQuery, baseColor: .secondary)
                        .font(.system(size: 12))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 8)
            ForEach(Array(accessories.enumerated()), id: \.offset) { _, acc in
                HStack(spacing: 4) {
                    if let ic = acc.icon {
                        TSXIconView(descriptor: ic, size: 13)
                    }
                    if let tag = acc.tag, !tag.isEmpty {
                        let tint = acc.tagColor.flatMap(Color.tsxHex) ?? Color.accentColor
                        Text(tag)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(tint)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(tint.opacity(0.14), in: Capsule())
                    } else if let txt = acc.text, !txt.isEmpty {
                        Text(txt)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(height: 32)
        .padding(.horizontal, 10)
        .background(
            isMultiChecked
                ? Color.accentColor.opacity(isFocused ? 0.22 : 0.13)
                : (isSelected ? Color.primary.opacity(0.1) : Color.clear),
            in: RoundedRectangle(cornerRadius: 8)
        )
    }
}
