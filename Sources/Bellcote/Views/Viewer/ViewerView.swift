import AppKit
import SwiftUI

// MARK: - Media viewer

struct ViewerView: View {
    let model: MediaViewerModel
    let store: MediaStore
    let state: AppState
    let onAction: (FileAction, ChatMessage) -> Void
    let onClose: () -> Void
    var onFullScreenChange: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(spacing: 0) {
            if let item = model.current {
                toolbar(item)
                content(item)
                    .id(item.id)
                    .transition(Motion.transition(state.animationCharacter, reduceMotion: reduceMotion))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding([.horizontal, .bottom], 10)
            }
        }
        .animation(Motion.morph(state.animationCharacter, reduceMotion: reduceMotion), value: model.current?.id)
    }

    // MARK: Toolbar

    private func toolbar(_ item: ViewerItem) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(senderName(item.message))
                    .font(.headline)
                    .lineLimit(1)
                Text(item.message.time)
                    .font(.caption)
                    .foregroundStyle(Contrast.secondary(contrast))
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if !model.position.isEmpty { navigation }
            HStack(spacing: 4) {
                toolButton("square.and.arrow.down", SaveFolder.menuTitle(for: state.saveFolder)) {
                    onAction(.save, item.message)
                }
                toolButton("folder", String(localized: "Show in Finder")) { onAction(.reveal, item.message) }
                toolButton("arrow.up.forward.app", externalTitle(item)) { onAction(.openExternally, item.message) }
                toolButton("xmark", String(localized: "Close"), action: onClose)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var navigation: some View {
        HStack(spacing: 6) {
            toolButton("chevron.left", String(localized: "Previous")) { model.previous() }
                .disabled(model.index == 0)
            Text(model.position)
                .font(.callout.monospacedDigit())
                .foregroundStyle(Contrast.secondary(contrast))
                .accessibilityLabel(String(localized: "Item \(model.index + 1) of \(model.items.count)"))
            toolButton("chevron.right", String(localized: "Next")) { model.next() }
                .disabled(model.index + 1 >= model.items.count)
        }
    }

    private func toolButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 16, height: 16)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .help(title)
        .accessibilityLabel(title)
    }

    private func senderName(_ msg: ChatMessage) -> String {
        if msg.outgoing { return String(localized: "You", comment: "Author of your own message in the reply bar and media viewer.") }
        if !msg.sender.isEmpty { return msg.sender }
        return model.chat ?? ""
    }

    private func externalTitle(_ item: ViewerItem) -> String {
        if case .ready(_, .video) = model.load { return String(localized: "Open in QuickTime Player") }
        return item.message.attachment?.kind == .video
            ? String(localized: "Open in QuickTime Player") : String(localized: "Open in Preview")
    }

    // MARK: Content

    @ViewBuilder private func content(_ item: ViewerItem) -> some View {
        switch model.load {
        case .loading:
            ZStack {
                if let thumb = store.thumbnail(item.thumbKey) {
                    Image(nsImage: thumb).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                ProgressView()
                    .controlSize(.regular)
                    .padding(14)
                    .glassEffect(.regular, in: Circle())
            }
            .accessibilityLabel("Loading")
        case .ready(let url, .image):
            LoadedImage(url: url, placeholder: store.thumbnail(item.thumbKey),
                        failure: MediaViewerModel.failureText(for: item.message.attachment?.kind ?? .photo))
                .accessibilityLabel(item.message.attachment?.label ?? String(localized: "Photo"))
        case .ready(let url, .video):
            ViewerVideo(url: url, onFullScreenChange: onFullScreenChange)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("Video")
        case .failed(let text):
            ViewerFailure(text: text)
        }
    }
}

private struct ViewerFailure: View {
    let text: String
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 28, weight: .light))
            Text(text)
                .font(.callout)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(Contrast.secondary(contrast))
        .padding(20)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct LoadedImage: View {
    let url: URL
    let placeholder: NSImage?
    let failure: String
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                ZoomableImage(image: image)
            } else if failed {
                ViewerFailure(text: failure)
            } else if let placeholder {
                Image(nsImage: placeholder).resizable().scaledToFit()
            } else {
                ProgressView()
            }
        }
        .task(id: url) {
            failed = false
            // Decode off the main thread so a large photo doesn't stall the opening animation.
            let cg = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
            }.value
            if let cg {
                image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            } else {
                failed = true // e.g. a video with a .jpeg extension: fail instead of waiting forever
            }
        }
    }
}
