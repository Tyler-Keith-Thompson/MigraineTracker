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
            question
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

    /// What is asked, or that the deletion failed.
    @ViewBuilder private var question: some View {
        if record.deletion == .failed {
            // An InlineNote but for its color, which marks a failure.
            Text(SharingRecordWords.deleteFailed)
                .font(.footnoteRegular)
                .foregroundStyle(Color.signal)
                .fixedSize(horizontal: false, vertical: true)
                .leadingReadableWidth()
                .accessibilityIdentifier("sharedDeleteQuestion")
        } else {
            InlineNote(SharingRecordWords.deleteQuestion)
                .leadingReadableWidth()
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
