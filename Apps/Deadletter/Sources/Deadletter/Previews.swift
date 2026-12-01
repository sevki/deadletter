#if !os(Android)
import SkipFuseUI

// Xcode previews of the snapshot screens (SnapshotScreens.swift), which the
// UI snapshot tests render in CI (see Apps/Deadletter/Snapshots).

#Preview("Sign in") { SnapshotScreen.signIn.view }
#Preview("Mailboxes") { SnapshotScreen.mailboxes.view }
#Preview("Inbox") { SnapshotScreen.inbox.view }
#Preview("Inbox, empty") { SnapshotScreen.inboxEmpty.view }
#Preview("Message") { SnapshotScreen.message.view }
#Preview("Reply") { SnapshotScreen.reply.view }
#endif
