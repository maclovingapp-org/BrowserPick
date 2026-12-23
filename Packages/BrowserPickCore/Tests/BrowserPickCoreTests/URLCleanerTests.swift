import Foundation
import Testing
@testable import BrowserPickCore

private func url(_ string: String) -> URL { URL(string: string)! }
private func clean(_ string: String, _ options: CleaningOptions = .all) -> String {
    URLCleaner.clean(url(string), options: options).cleaned.absoluteString
}

@Suite("Tracking parameter stripping")
struct TrackingTests {
    @Test("Each default tracking parameter is removed", arguments: CleaningOptions.defaultParameters)
    func eachParameter(_ parameter: String) {
        let name = parameter.hasSuffix("*") ? String(parameter.dropLast()) + "campaign" : parameter
        let result = URLCleaner.clean(url("https://example.com/page?keep=1&\(name)=abc"), options: .all)
        #expect(result.cleaned.absoluteString == "https://example.com/page?keep=1")
        #expect(result.removedParameters == [name])
        #expect(result.changed)
    }

    @Test("utm_ wildcard, case-insensitivity and order preservation")
    func wildcardAndOrder() {
        #expect(clean("https://a.com/?b=2&UTM_Source=x&a=1&utm_medium=y&c=3") == "https://a.com/?b=2&a=1&c=3")
    }

    @Test("Removing every parameter drops the question mark; fragments survive")
    func emptyQuery() {
        #expect(clean("https://a.com/p?utm_source=x&fbclid=y#section") == "https://a.com/p#section")
    }

    @Test("Already-clean URLs are untouched, byte for byte")
    func alreadyClean() {
        for link in ["https://a.com/", "https://a.com/p?q=hello%20world&x=%2F", "https://a.com/#frag", "https://a.com/?"] {
            let result = URLCleaner.clean(url(link), options: .all)
            #expect(result.cleaned.absoluteString == link)
            #expect(!result.changed)
            #expect(result.removedParameters.isEmpty)
        }
    }

    @Test("Percent-encoding of kept parameters is preserved")
    func encodingPreserved() {
        #expect(clean("https://a.com/?q=a%26b%3Dc&gclid=1") == "https://a.com/?q=a%26b%3Dc")
    }

    @Test("Disabled stripping and custom lists")
    func options() {
        var options = CleaningOptions.all
        options.stripTracking = false
        #expect(clean("https://a.com/?utm_source=x", options) == "https://a.com/?utm_source=x")
        options = CleaningOptions(parameters: ["session*", "  ", "*", "ref"])
        #expect(clean("https://a.com/?sessionid=1&ref=2&utm_source=3", options) == "https://a.com/?utm_source=3")
    }

    @Test("Malformed and odd URLs do not crash")
    func malformed() {
        for link in ["mailto:a@b.com?subject=hi&utm_source=x", "https://a.com?=&&", "https://[::1]:8080/?utm_x=1", "about:blank"] {
            _ = URLCleaner.clean(url(link), options: .all)
        }
        #expect(clean("https://[::1]:8080/?utm_x=1") == "https://[::1]:8080/")
        #expect(URLCleaner.unwrap(url("about:blank")) == nil)
    }
}

@Suite("Redirector unwrapping")
struct RedirectorTests {
    @Test("Google /url?q=")
    func google() {
        #expect(clean("https://www.google.com/url?sa=t&q=https%3A%2F%2Fexample.com%2Fa&usg=x") == "https://example.com/a")
        #expect(clean("https://google.co.uk/url?url=https://example.com/") == "https://example.com/")
        #expect(clean("https://www.google.com/search?q=https%3A%2F%2Fexample.com") == "https://www.google.com/search?q=https%3A%2F%2Fexample.com")
        #expect(clean("https://google.evil.example.com/url?q=https://x.com") == "https://google.evil.example.com/url?q=https://x.com")
    }

    @Test("Slack slack-redir.net")
    func slack() {
        #expect(clean("https://slack-redir.net/link?url=https%3A%2F%2Fgithub.com%2Fa%3Futm_source%3Dslack") == "https://github.com/a")
    }

    @Test("Outlook Safe Links")
    func outlook() {
        let link = "https://nam12.safelinks.protection.outlook.com/?url=https%3A%2F%2Fwww.asana.com%2Fx&data=05%7C01&reserved=0"
        #expect(clean(link) == "https://www.asana.com/x")
    }

    @Test("HubSpot tracking links with the target in the query")
    func hubspot() {
        let link = "https://abc.hs-sites.com/e3t/Ctc/x/y?target=https%3A%2F%2Fexample.com%2Fpricing&_hsenc=1"
        #expect(clean(link) == "https://example.com/pricing")
        #expect(clean("https://d2v8tf04.na1.hubspotlinks.com/e3t/Ctc/ZZ/abc") == "https://d2v8tf04.na1.hubspotlinks.com/e3t/Ctc/ZZ/abc")
    }

    @Test("Facebook l.php")
    func facebook() {
        #expect(clean("https://l.facebook.com/l.php?u=https%3A%2F%2Fexample.com%2F&h=AT0") == "https://example.com/")
    }

    @Test("Nested redirectors unwrap recursively, reporting each host")
    func nested() {
        let inner = "https://www.google.com/url?q=https%3A%2F%2Fexample.com%2F%3Ffbclid%3D1"
        let outer = "https://eur01.safelinks.protection.outlook.com/?url=" + inner.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        let result = URLCleaner.clean(url(outer), options: .all)
        #expect(result.cleaned.absoluteString == "https://example.com/")
        #expect(result.unwrappedHosts == ["eur01.safelinks.protection.outlook.com", "www.google.com"])
        #expect(result.removedParameters == ["fbclid"])
    }

    @Test("Non-web or missing targets are not unwrapped")
    func unsafeTargets() {
        #expect(URLCleaner.unwrap(url("https://www.google.com/url?q=javascript:alert(1)")) == nil)
        #expect(URLCleaner.unwrap(url("https://slack-redir.net/link")) == nil)
        #expect(URLCleaner.unwrap(url("https://slack-redir.net/link?url=https%3A%2F%2F")) == nil)
    }

    @Test("Individual unwrapping toggles are respected")
    func toggles() {
        let options = CleaningOptions(stripTracking: false, unwrapGoogle: false, unwrapSlack: false,
                                      unwrapOutlook: false, unwrapHubSpot: false, unwrapFacebook: false)
        #expect(!options.anyUnwrapping)
        let link = "https://slack-redir.net/link?url=https%3A%2F%2Fgithub.com"
        #expect(clean(link, options) == link)
    }
}
