import SwiftUI

final class SettingsDraft: ObservableObject {
    @Published var source: Source
    @Published var gitlabURL: String
    @Published var refreshMinutes: Int
    @Published var token: String
    #if GLAB
    @Published var glabPath: String
    #endif
    #if CLAUDE_REVIEW
    @Published var reviewPrompt: String
    #endif

    init(_ config: Config, token: String) {
        source = config.source
        gitlabURL = config.gitlabURL
        refreshMinutes = config.refreshMinutes
        self.token = token
        #if GLAB
        glabPath = config.glabPath
        #endif
        #if CLAUDE_REVIEW
        reviewPrompt = config.reviewPrompt
        #endif
    }

    var config: Config {
        var config = Config(
            source: source,
            gitlabURL: gitlabURL.trimmingCharacters(in: .whitespacesAndNewlines),
            refreshMinutes: refreshMinutes.clamped(to: Config.refreshRange)
        )
        #if GLAB
        config.glabPath = glabPath.trimmingCharacters(in: .whitespacesAndNewlines)
        #endif
        #if CLAUDE_REVIEW
        config.reviewPrompt = reviewPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        #endif

        return config
    }
}

struct SettingsView: View {
    enum Field {
        case url
        case token
        case minutes
        #if GLAB
        case glab
        #endif
        #if CLAUDE_REVIEW
        case reviewPrompt
        #endif
    }

    @ObservedObject var draft: SettingsDraft
    let apply: () -> Void
    #if GLAB
    let chooseGlab: () -> Void
    #endif
    @FocusState private var focus: Field?

    var body: some View {
        Form {
            #if GLAB
            Picker("Fetch to-dos with:", selection: $draft.source) {
                Text("Personal access token").tag(Source.token)
                Text("glab CLI").tag(Source.glab)
            }
            .pickerStyle(.radioGroup)
            #endif

            TextField("GitLab URL:", text: $draft.gitlabURL, prompt: Text(Config.defaultGitLabURL))
                .focused($focus, equals: .url)

            VStack(alignment: .leading, spacing: 4) {
                SecureField("Token:", text: $draft.token, prompt: Text("glpat-…"))
                    .focused($focus, equals: .token)
                HStack(spacing: 4) {
                    Text("Needs the read_api scope. Saved in your Keychain.")
                        .foregroundStyle(.secondary)
                    if let url = draft.config.tokenCreationURL {
                        Link("Create a token…", destination: url)
                    }
                }
                .font(.caption)
            }
            #if GLAB
            .disabled(draft.source != .token)
            #endif

            #if GLAB
            LabeledContent("glab path:") {
                HStack {
                    TextField("glab path", text: $draft.glabPath, prompt: Text(Config.defaultGlabPath))
                        .labelsHidden()
                        .focused($focus, equals: .glab)
                    Button("Choose…", action: chooseGlab)
                }
            }
            .disabled(draft.source != .glab)
            #endif

            LabeledContent("Refresh every:") {
                HStack(spacing: 6) {
                    TextField("Minutes", value: $draft.refreshMinutes, format: .number)
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 50)
                        .focused($focus, equals: .minutes)
                    Stepper("Minutes", value: $draft.refreshMinutes, in: Config.refreshRange)
                        .labelsHidden()
                    Text("minutes")
                }
            }

            #if CLAUDE_REVIEW
            VStack(alignment: .leading, spacing: 4) {
                TextField("Review prompt:", text: $draft.reviewPrompt, prompt: Text(Config.defaultReviewPrompt), axis: .vertical)
                    .lineLimit(4, reservesSpace: true)
                    .focused($focus, equals: .reviewPrompt)
                Text("`{url}` becomes the merge request link. Clear the field to use the default.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            #endif

            if let url = AppInfo.privacyPolicyURL {
                Link("Privacy Policy", destination: url)
                    .font(.caption)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onSubmit(apply)
        .onChange(of: focus) { apply() }
        .onChange(of: draft.refreshMinutes) { apply() }
        #if GLAB
        .onChange(of: draft.source) { apply() }
        #endif
    }
}
