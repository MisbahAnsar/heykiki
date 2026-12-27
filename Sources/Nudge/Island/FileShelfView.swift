import SwiftUI
import AppKit
import UniformTypeIdentifiers
import NudgeCore

/// Pure-black notch File Shelf tab: drop files onto the notch, see local icons/previews,
/// click to open, reveal in Finder, or drag them back out into any other app.
struct FileShelfView: View {
    @ObservedObject var model: IslandViewModel
    let actions: CommandPanelActions
    @Binding var query: String
    var searchFocused: FocusState<Bool>.Binding

    var body: some View {
        let items = FileShelf.matching(model.shelfFiles, query: query)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField(CommandPanelTab.files.searchPrompt, text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .focused(searchFocused)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.08)))
                if !model.shelfFiles.isEmpty {
                    Button {
                        actions.clearShelf()
                    } label: {
                        Text("Clear")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.75))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(Color.white.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                }
            }

            if model.isFileDragOver {
                dropBanner(active: true)
            } else if let note = model.shelfNote, !note.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Kiki.sun)
                    Text(note).font(.system(size: 11.5, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                    Spacer(minLength: 0)
                    Text(FileShelf.label(for: model.shelfFiles.count))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.5))
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Kiki.sun.opacity(0.14)))
            }

            if items.isEmpty {
                if !model.isFileDragOver {
                    dropBanner(active: false)
                }
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(items, id: \.self) { path in
                            ShelfFileRow(
                                path: path,
                                onOpen: { actions.openFile(path) },
                                onReveal: { actions.revealFile(path) },
                                onRemove: { actions.removeFile(path) }
                            )
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $model.isFileDragOver) { providers in
            handleProviders(providers)
        }
    }

    private func dropBanner(active: Bool) -> some View {
        let full = model.shelfFiles.count >= FileShelf.limit
        return HStack(spacing: 10) {
            Image(systemName: active ? "arrow.down.doc.fill" : "folder.badge.plus")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(active ? Kiki.sun : Color.white.opacity(0.6))
            VStack(alignment: .leading, spacing: 2) {
                Text(full ? "Shelf is full (\(FileShelf.limit))" : (active ? "Drop it here" : "Drop files onto the notch"))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text(full ? "Remove a file first" : "Kiki keeps them handy here without moving them. Drag any file out to another app.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.52))
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(active ? Kiki.sun.opacity(0.15) : Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(active ? Kiki.sun.opacity(0.7) : Color.white.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                )
        )
    }

    private func handleProviders(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        for provider in fileProviders {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    lock.lock(); urls.append(url); lock.unlock()
                } else if let url = item as? URL {
                    lock.lock(); urls.append(url); lock.unlock()
                }
            }
        }
        group.notify(queue: .main) {
            if !urls.isEmpty { actions.dropFiles(urls) }
        }
        return true
    }
}

private struct ShelfFileRow: View {
    let path: String
    let onOpen: () -> Void
    let onReveal: () -> Void
    let onRemove: () -> Void

    private var url: URL { URL(fileURLWithPath: path) }
    private var name: String {
        let n = url.lastPathComponent
        return n.isEmpty ? path : n
    }

    private var meta: String {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { return "Missing" }
        if isDir.boolValue { return "Folder" }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: path),
           let size = attrs[.size] as? Int64 {
            return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }
        return url.pathExtension.uppercased()
    }

    private var snippet: String? {
        FileShelf.localTextSnippet(at: path, maxChars: 90)
    }

    private var thumbnail: NSImage {
        if FileShelf.isImagePath(path), let img = NSImage(contentsOfFile: path) {
            return img
        }
        return NSWorkspace.shared.icon(forFile: path)
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: thumbnail)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let snippet {
                    Text(snippet)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.white.opacity(0.45))
                        .lineLimit(1)
                } else {
                    Text(meta)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.white.opacity(0.42))
                }
            }
            Spacer(minLength: 4)
            Button(action: onReveal) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.65))
            }
            .buttonStyle(.plain)
            .help("Reveal in Finder")
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.55))
            }
            .buttonStyle(.plain)
            .help("Remove from shelf")
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.06)))
        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .onTapGesture(perform: onOpen)
        .onDrag {
            NSItemProvider(object: url as NSURL)
        }
    }
}
