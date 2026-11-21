import SwiftUI

/// Mid-playback source switch: a source that fails to play must never be a dead end.
struct SourceSwitcherView: View {
    let candidates: [StreamItem]
    let currentId: String
    var metaId = ""
    let onPick: (StreamItem) -> Void
    let onDismiss: () -> Void

    var body: some View {
        SourcePanel(onDismiss: onDismiss) {
            SourceList(title: "Switch source", streams: candidates, currentId: currentId, lastUsed: LastSource.get(metaId), onPick: { s in LastSource.save(metaId: metaId, stream: s); onPick(s) })
        }
    }
}
