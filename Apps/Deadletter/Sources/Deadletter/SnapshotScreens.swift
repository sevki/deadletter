import Foundation
import SkipFuseUI
import DeadletterKit
#if os(Android)
import Android
#endif

// The screens the UI snapshot tests render, on fixed sample data with no
// client, so each render is the same on every run:
//
// - iOS: the DeadletterSnapshotTests target (Snapshots/) renders each with
//   SnapshotPreviews' renderer. Previews.swift has them as #Previews too.
// - Android: Scripts/android-snapshots.sh sets the debug.deadletter.snapshot
//   system property to each screen's name, launches the app, which then
//   shows just that screen, and takes a screenshot.
//
// The names are the image names, so keep them stable.

enum SnapshotScreen: String, CaseIterable {
    case signIn = "Sign in"
    case mailboxes = "Mailboxes"
    case inbox = "Inbox"
    case inboxEmpty = "Inbox, empty"
    case message = "Message"
    case reply = "Reply"

    @MainActor @ViewBuilder
    var view: some View {
        switch self {
        case .signIn:
            SignInView(model: .preview(signedIn: false))
        case .mailboxes:
            MailView(model: .preview())
        case .inbox:
            NavigationStack {
                EmailListView(model: .preview(), mailbox: PreviewData.mailboxes[0], compose: { _ in })
            }
        case .inboxEmpty:
            NavigationStack {
                EmailListView(model: .preview(emails: []), mailbox: PreviewData.mailboxes[0], compose: { _ in })
            }
        case .message:
            NavigationStack {
                EmailView(model: .preview(), summary: PreviewData.emails[1], compose: { _ in }, detail: PreviewData.detail)
            }
        case .reply:
            ComposeView(model: .preview(), draft: Draft.reply(to: PreviewData.detail, me: "jane@example.com"))
        }
    }

    /// The screen the app was asked to show instead of itself: from the
    /// DEADLETTER_SNAPSHOT_SCREEN environment variable or, on Android, the
    /// debug.deadletter.snapshot system property, which only `adb shell`
    /// (or root) can set.
    static var requested: SnapshotScreen? {
        if let value = ProcessInfo.processInfo.environment["DEADLETTER_SNAPSHOT_SCREEN"] {
            return SnapshotScreen(rawValue: value)
        }
        #if os(Android)
        var buffer = [CChar](repeating: 0, count: 92) // PROP_VALUE_MAX
        let length = __system_property_get("debug.deadletter.snapshot", &buffer)
        if length > 0 {
            return SnapshotScreen(rawValue: String(cString: buffer))
        }
        #endif
        return nil
    }
}

enum PreviewData {
    /// 30 November 2026, 09:41 UTC.
    static let now = Date(timeIntervalSince1970: 1_796_031_660)

    static let jane = EmailAddress(name: "Jane Doe", email: "jane@example.com")
    static let alice = EmailAddress(name: "Alice Liddell", email: "alice@example.org")
    static let bob = EmailAddress(name: "Bob", email: "bob@example.net")

    static let mailboxes = [
        Mailbox(id: "inbox", name: "Inbox", role: "inbox", sortOrder: 0, totalEmails: 4, unreadEmails: 2),
        Mailbox(id: "drafts", name: "Drafts", role: "drafts", sortOrder: 10, totalEmails: 1),
        Mailbox(id: "sent", name: "Sent", role: "sent", sortOrder: 20, totalEmails: 12),
        Mailbox(id: "archive", name: "Archive", role: "archive", sortOrder: 30, totalEmails: 140),
        Mailbox(id: "junk", name: "Junk", role: "junk", sortOrder: 40),
        Mailbox(id: "trash", name: "Trash", role: "trash", sortOrder: 50, totalEmails: 3),
        Mailbox(id: "projects", name: "Projects", sortOrder: 60, totalEmails: 8, unreadEmails: 1),
    ]

    static let emails = [
        EmailSummary(
            id: "e1", threadId: "t1", mailboxIds: ["inbox": true], keywords: [:],
            from: [alice], to: [jane], subject: "Lunch on Thursday?",
            preview: "There's a new ramen place by the station. Noon works for me if it works for you.",
            receivedAt: now.addingTimeInterval(-1_800)
        ),
        EmailSummary(
            id: "e2", threadId: "t2", mailboxIds: ["inbox": true], keywords: ["$flagged": true],
            from: [bob], to: [jane], subject: "Quarterly report draft",
            preview: "Attached is the draft. The numbers in section 3 still need a second look.",
            receivedAt: now.addingTimeInterval(-86_400), hasAttachment: true
        ),
        EmailSummary(
            id: "e3", threadId: "t3", mailboxIds: ["inbox": true], keywords: ["$seen": true],
            from: [EmailAddress(name: "deadletter", email: "noreply@example.com")], to: [jane],
            subject: "Welcome to deadletter",
            preview: "Your mailbox is ready. Point any JMAP client at your server to get started.",
            receivedAt: now.addingTimeInterval(-3 * 86_400)
        ),
        EmailSummary(
            id: "e4", threadId: "t1", mailboxIds: ["inbox": true], keywords: ["$seen": true],
            from: [alice], to: [jane], subject: "Re: Weekend plans",
            preview: "Sounds good. I'll bring the map.",
            receivedAt: now.addingTimeInterval(-6 * 86_400)
        ),
    ]

    static let detail = EmailDetail(
        summary: emails[1], cc: [alice], sentAt: emails[1].receivedAt,
        messageId: ["report@example.net"],
        textBody: """
            Hi Jane,

            Attached is the draft of the quarterly report. The numbers in section 3 still need a second look before Friday.

            Thanks,
            Bob
            """,
        attachments: [Attachment(blobId: "b1", name: "Q4 report.pdf", type: "application/pdf", size: 482_133)]
    )
}
