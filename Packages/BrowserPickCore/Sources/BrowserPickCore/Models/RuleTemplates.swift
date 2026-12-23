import Foundation

/// One-click starter rule sets. Rules created from a template stay disabled until the user picks a browser.
public struct RuleTemplate: Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let symbol: String
    public let summary: String
    public let domains: [String]

    public func makeRules(target: BrowserTarget? = nil) -> [Rule] {
        let action = RuleAction.open(target ?? BrowserTarget(bundleID: ""))
        return domains.map { domain in
            Rule(
                name: "\(name): \(domain)",
                isEnabled: target != nil,
                conditions: [.domain(domain)],
                action: action,
                origin: .template
            )
        }
    }

    public static let all: [RuleTemplate] = [
        RuleTemplate(
            id: "work",
            name: "Work domains",
            symbol: "briefcase",
            summary: "Your company's sites plus common work tools.",
            domains: ["*.hubspot.com", "*.asana.com", "*.atlassian.net", "*.notion.so", "*.linear.app"]
        ),
        RuleTemplate(
            id: "google-workspace",
            name: "Google Workspace",
            symbol: "doc.text",
            summary: "Docs, Sheets, Drive, Meet, Calendar and Gmail.",
            domains: ["docs.google.com", "drive.google.com", "meet.google.com", "calendar.google.com", "mail.google.com"]
        ),
        RuleTemplate(
            id: "microsoft-365",
            name: "Microsoft 365",
            symbol: "square.grid.2x2",
            summary: "Office on the web, Teams, Outlook and SharePoint.",
            domains: ["*.office.com", "*.sharepoint.com", "teams.microsoft.com", "outlook.office365.com", "*.microsoft365.com"]
        ),
        RuleTemplate(
            id: "video",
            name: "Video & streaming",
            symbol: "play.rectangle",
            summary: "YouTube, Netflix, Twitch, Vimeo and more.",
            domains: ["*.youtube.com", "youtu.be", "*.netflix.com", "*.twitch.tv", "*.vimeo.com", "*.primevideo.com"]
        ),
        RuleTemplate(
            id: "developer",
            name: "Developer sites",
            symbol: "chevron.left.forwardslash.chevron.right",
            summary: "GitHub, GitLab, Stack Overflow, Apple Developer and docs.",
            domains: ["*.github.com", "*.gitlab.com", "*.stackoverflow.com", "developer.apple.com", "*.vercel.app"]
        )
    ]
}
