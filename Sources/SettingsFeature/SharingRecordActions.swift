import DesignSystem
import SharingRecord
import SwiftUI
import UniformTypeIdentifiers

/// The record's export as JSON, through the share sheet, and its deletion, asked once more before
/// it happens.
struct SharingRecordActions: View {
    @Bindable var record: SharingRecordModel
    /// Every item read, whatever the filter shows.
    let items: [SharedItem]
    @ScaledSpacing(.betweenItems) private var spacing

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            // The document is made when the share sheet asks for it, dated then.
            ShareLink(
                item: SharingRecordExportFile(items: items),
                preview: SharePreview(SharingRecordExport.fileName)
            ) {
                Text("Export as JSON")
            }
            .buttonStyle(.compact)
            .accessibilityIdentifier("sharedExport")
            deletion
        }
    }

    @ViewBuilder private var deletion: some View {
        switch record.deletion {
        case .idle:
            Button("Delete this record") { record.deletion = .confirming }
                .buttonStyle(.destructive)
                .accessibilityIdentifier("sharedDelete")
        case .confirming, .failed:
            InlineNote(record.deletion == .failed ? SharingRecordWords.deleteFailed : SharingRecordWords.deleteQuestion)
                .leadingReadableWidth()
                .accessibilityIdentifier("sharedDeleteQuestion")
            HStack(spacing: spacing) {
                Button("Delete") { record.delete() }
                    .buttonStyle(.destructive)
                    .accessibilityIdentifier("sharedDeleteConfirm")
                Button("Keep it") { record.deletion = .idle }
                    .buttonStyle(.compact)
                    .accessibilityIdentifier("sharedDeleteCancel")
            }
        case .deleting:
            InlineNote("Deleting…")
                .accessibilityIdentifier("sharedDeleteQuestion")
        }
    }
}

/// The record as a JSON file the share sheet hands on.
struct SharingRecordExportFile: Transferable {
    /// The items it holds.
    let items: [SharedItem]

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { file in
            SharingRecordExport.json(of: file.items, exportedAt: Date())
        }
        .suggestedFileName(SharingRecordExport.fileName)
    }
}
