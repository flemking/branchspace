import AppKit
import SwiftUI

/// The menu bar commands. Everything a worktree row can do is also here, with a shortcut, so the whole reclaim flow
/// works from the keyboard.
struct BranchSpaceCommands: Commands {
    let model: AppModel
    let updater: Updater

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            if updater.isAvailable {
                if let waiting = updater.waiting {
                    Button("\(waiting.title): \(waiting.action)") { updater.installWaiting() }
                        .disabled(model.isChangingFiles)
                } else {
                    Button("Check for Updates…") { updater.checkForUpdates() }
                        .disabled(!updater.canCheckForUpdates)
                }
            }
            if !model.isPro {
                Button("Buy BranchSpace Pro…") { model.buyPro() }
                Button("Enter License Key…") { model.paywall = .upgrade }
            }
        }

        // Once it's set to keep running, ⌘Q puts the window away and says so; quitting for good is one key more.
        CommandGroup(replacing: .appTermination) {
            if model.runsInBackground {
                Button("Close BranchSpace (Keeps Watching)") { AppDelegate.closeWindows() }
                    .keyboardShortcut("q", modifiers: .command)
                Button("Quit Completely") { NSApp.terminate(nil) }
                    .keyboardShortcut("q", modifiers: [.command, .option])
            } else {
                Button("Quit BranchSpace") { NSApp.terminate(nil) }
                    .keyboardShortcut("q", modifiers: .command)
            }
        }

        CommandGroup(after: .newItem) {
            Button("Add Folder…") { model.chooseAdditionalLocations() }
                .keyboardShortcut("o", modifiers: .command)
            Divider()
            Button("Scan Projects") { model.scan() }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.root == nil || model.isScanning)
            Button("Cancel Scan") { model.cancelScan() }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!model.isScanning)
        }

        CommandGroup(after: .textEditing) {
            Button("Find…") {
                if model.selection == .overview || model.selection == .myMac { model.selection = .worktrees }
                model.searchFocusRequest &+= 1
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(model.root == nil)
        }

        CommandGroup(before: .toolbar) {
            ForEach(Array(NavigationItem.groups.flatMap(\.items).enumerated()), id: \.element) { index, item in
                Button(item.title) { model.selection = item }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
            Divider()
            Button(model.isInspectorPresented ? "Hide Inspector" : "Show Inspector") {
                model.isInspectorPresented.toggle()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            .disabled(model.selection == .myMac || (model.selection == .overview && !model.isShowingWorktreeTable))
            Button(model.worktreeGrouping == .repository ? "Stop Grouping by Repository" : "Group by Repository") {
                model.worktreeGrouping = model.worktreeGrouping == .repository ? .none : .repository
            }
            .keyboardShortcut("g", modifiers: [.command, .control])
            Divider()
        }

        CommandGroup(after: .toolbar) {
            Button("Free Space Now…") { model.openRelief() }
                .keyboardShortcut("f", modifiers: [.command, .shift])
        }

        CommandGroup(replacing: .help) {
            Button("BranchSpace Website") { model.openWebsite() }
            Button("Send Feedback…") { model.sendFeedback() }
        }

        CommandMenu("Worktree") {
            let dormantCount = model.cleanUpCandidates(includingRecent: false).count
            Button(dormantCount > 0 ? "Clean Up \(dormantCount) Dormant Worktree\(dormantCount == 1 ? "" : "s")…" : "Clean Up Dormant Worktrees…") {
                model.cleanUp()
            }
            .keyboardShortcut(.delete, modifiers: [.command, .shift])
            .disabled(dormantCount == 0 || model.isScanning || model.isSearchFieldFocused || model.isBuildingCleanupReview || model.isExecutingCleanup)
            Divider()

            // Only the Worktrees table (Projects' List mode) owns a worktree selection; elsewhere these commands are off, so ⌘⌫ in Activity
            // can never review worktrees selected earlier.
            let selected = model.isShowingWorktreeTable ? model.selectedWorktrees : []
            Button(selected.count > 1 ? "Review Cleanup for \(selected.count) Worktrees…" : "Review Cleanup…") {
                model.buildPlans(for: selected)
            }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled(selected.isEmpty || model.isSearchFieldFocused || model.isBuildingCleanupReview || model.isExecutingCleanup)
            Divider()
            Button("Reveal in Finder") { selected.forEach(model.openProject) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(selected.isEmpty)
            Button("Open in Terminal") { selected.first.map(model.openTerminal) }
                .keyboardShortcut("t", modifiers: [.command, .control])
                .disabled(selected.count != 1)
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(selected.map(\.path.path).joined(separator: "\n"), forType: .string)
            }
            .keyboardShortcut("c", modifiers: [.command, .option])
            .disabled(selected.isEmpty)
        }
    }
}
