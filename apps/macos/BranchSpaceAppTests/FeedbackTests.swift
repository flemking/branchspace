import Foundation
import Testing
@testable import BranchSpaceApp

@Suite("Feedback")
struct FeedbackTests {
    @Test("the draft is addressed, titled and carries only versions")
    func draft() throws {
        let url = Feedback.mailURL(version: "1.0.1", build: "130", edition: "Pro", system: "macOS 26.0.1")
        #expect(url.scheme == "mailto")
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.path == "jb@webxify.com")
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(items["subject"] == "BranchSpace feedback")
        #expect(items["body"]?.hasSuffix("BranchSpace 1.0.1 (130) · Pro\nmacOS 26.0.1") == true)
        #expect(!url.absoluteString.contains(" "), "spaces and newlines are percent-encoded so Mail opens the draft")
    }
}
