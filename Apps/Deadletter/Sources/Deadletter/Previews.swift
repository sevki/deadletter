#if !os(Android)
import SkipFuseUI

// Xcode previews of the snapshot screens (SnapshotScreens.swift).
// SnapshotPreviews renders each one to a PNG in CI
// (.github/workflows/snapshots.yml), compared with the goldens in
// Apps/Deadletter/Snapshots/Goldens/iOS. The display names match
// SnapshotScreen's, which the Android snapshots use as their image names.

#Preview("Sign in") { SnapshotScreen.signIn.view }
#Preview("Mailboxes") { SnapshotScreen.mailboxes.view }
#Preview("Inbox") { SnapshotScreen.inbox.view }
#Preview("Inbox, empty") { SnapshotScreen.inboxEmpty.view }
#Preview("Message") { SnapshotScreen.message.view }
#Preview("Reply") { SnapshotScreen.reply.view }
#endif
