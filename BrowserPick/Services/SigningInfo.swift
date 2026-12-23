import Foundation
import Security

/// Inspects BrowserPick's own code signature to decide whether the Gatekeeper help page is needed.
enum SigningInfo {
    enum Kind: String {
        case adhoc
        case development
        case developerID

        var title: String {
            switch self {
            case .adhoc: String(localized: "Signed locally (ad-hoc)")
            case .development: String(localized: "Signed with an Apple Development certificate")
            case .developerID: String(localized: "Signed with Developer ID")
            }
        }
    }

    struct Status {
        let kind: Kind
        let teamID: String?
        let notarized: Bool

        /// macOS will block the first launch unless the build is Developer ID-signed *and* notarized.
        var needsGatekeeperHelp: Bool { !(kind == .developerID && notarized) }
    }

    static let current: Status = inspect()

    private static func inspect() -> Status {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else {
            return Status(kind: .adhoc, teamID: nil, notarized: false)
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else {
            return Status(kind: .adhoc, teamID: nil, notarized: false)
        }
        var info: CFDictionary?
        SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        let dictionary = info as? [String: Any] ?? [:]
        let teamID = dictionary[kSecCodeInfoTeamIdentifier as String] as? String
        let certificates = dictionary[kSecCodeInfoCertificates as String] as? [SecCertificate] ?? []
        let leafName = certificates.first.flatMap { SecCertificateCopySubjectSummary($0) as String? } ?? ""

        let kind: Kind
        if certificates.isEmpty || teamID == nil {
            kind = .adhoc
        } else if leafName.hasPrefix("Developer ID Application") {
            kind = .developerID
        } else {
            kind = .development
        }

        var notarized = false
        if kind == .developerID {
            var requirement: SecRequirement?
            if SecRequirementCreateWithString("notarized" as CFString, [], &requirement) == errSecSuccess, let requirement {
                notarized = SecStaticCodeCheckValidity(staticCode, [], requirement) == errSecSuccess
            }
        }
        return Status(kind: kind, teamID: teamID, notarized: notarized)
    }
}
