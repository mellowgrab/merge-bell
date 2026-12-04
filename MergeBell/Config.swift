import Foundation

enum AppInfo {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Merge Bell"
    static let privacyPolicyURL = (Bundle.main.object(forInfoDictionaryKey: "PrivacyPolicyURL") as? String)
        .flatMap { $0.isEmpty ? nil : URL(string: $0) }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

enum Source: String {
    case token
    #if GLAB
    case glab
    #endif
}

struct Config: Equatable {
    static let defaultGitLabURL = "https://gitlab.com"
    static let refreshRange = 1...240
    #if GLAB
    static let defaultGlabPath = "/opt/homebrew/bin/glab"
    #endif
    #if CLAUDE_REVIEW
    static let reviewURLPlaceholder = "{url}"
    static let defaultReviewPrompt = "Review the GitLab merge request {url}. Read its description, discussion and diff. "
        + "Report your findings here and don't post anything to GitLab without asking me."
    #endif

    var source: Source
    var gitlabURL: String
    var refreshMinutes: Int
    #if GLAB
    var glabPath = Config.defaultGlabPath
    #endif
    #if CLAUDE_REVIEW
    var reviewPrompt = ""
    #endif

    static func load() -> Config {
        let defaults = UserDefaults.standard
        var config = Config(
            source: defaults.string(forKey: "source").flatMap(Source.init(rawValue:)) ?? .token,
            gitlabURL: defaults.string(forKey: "gitlabURL") ?? defaultGitLabURL,
            refreshMinutes: (defaults.object(forKey: "refreshMinutes") as? Int ?? 20).clamped(to: refreshRange)
        )
        #if GLAB
        config.glabPath = defaults.string(forKey: "glabPath") ?? defaultGlabPath
        #endif
        #if CLAUDE_REVIEW
        config.reviewPrompt = defaults.string(forKey: "reviewPrompt") ?? ""
        #endif

        return config
    }

    func save() {
        let defaults = UserDefaults.standard
        defaults.set(source.rawValue, forKey: "source")
        defaults.set(gitlabURL, forKey: "gitlabURL")
        defaults.set(refreshMinutes, forKey: "refreshMinutes")
        #if GLAB
        defaults.set(glabPath, forKey: "glabPath")
        #endif
        #if CLAUDE_REVIEW
        defaults.set(reviewPrompt, forKey: "reviewPrompt")
        #endif
    }

    #if CLAUDE_REVIEW
    func reviewMessage(for mergeRequest: URL) -> String {
        let template = reviewPrompt.isEmpty ? Config.defaultReviewPrompt : reviewPrompt
        let link = mergeRequest.absoluteString
        guard template.contains(Config.reviewURLPlaceholder) else {
            return template + "\n" + link
        }

        return template.replacingOccurrences(of: Config.reviewURLPlaceholder, with: link)
    }
    #endif

    var baseURL: URL? {
        var text = gitlabURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") {
            text = "https://" + text
        }
        while text.hasSuffix("/") {
            text.removeLast()
        }
        guard let url = URL(string: text), url.host() != nil else {
            return nil
        }

        return url
    }

    var tokenCreationURL: URL? {
        baseURL?
            .appending(path: "-/user_settings/personal_access_tokens")
            .appending(queryItems: [URLQueryItem(name: "name", value: AppInfo.name), URLQueryItem(name: "scopes", value: "read_api")])
    }
}
