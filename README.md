# Merge Bell

A Mac menu bar app that shows your pending GitLab to-dos and notifies you when a new one arrives: a review request, an
assignment, a mention, a failed pipeline.

- The number of pending to-dos in the menu bar, and the list one click away. Choosing a to-do opens it in your browser.
- A notification for each new to-do; clicking it opens the merge request or issue.
- Works with GitLab.com and self-managed GitLab.
- Checks every 20 minutes by default (1 to 240) and again when your Mac wakes.
- Hold Option with the menu open to send a merge request to Claude for review.

Requires macOS 14 Sonoma or later, on Apple silicon or Intel.

## Install

1. Download `Merge-Bell-<version>.zip` from the [Releases](../../releases) page and double-click it to unzip.
2. Move **Merge Bell.app** to your Applications folder before you open it.
3. Open it. macOS won't open it the first time, because the app isn't notarized by Apple. Close the message.
4. Open System Settings → Privacy & Security, scroll down to Security, and click **Open Anyway** next to Merge Bell.
   Confirm with your password or Touch ID.

Instead of steps 3 and 4 you can run this once in Terminal, then open the app normally:

```bash
xattr -dr com.apple.quarantine "/Applications/Merge Bell.app"
```

If you'd rather not run a downloaded app that isn't notarized, [build it yourself](#build-from-source).

## Set up

Merge Bell's icon, a merge request symbol, appears in the menu bar. Settings opens on the first launch. Allow
notifications when macOS asks.

Merge Bell can read your to-dos in one of two ways:

- **Personal access token** (the default): enter your GitLab URL if it isn't gitlab.com, then click "Create a token…".
  GitLab opens with the name and the `read_api` scope filled in. Create the token and paste it into Settings. It's
  saved in your Keychain.
- **glab CLI**: if you use [glab](https://gitlab.com/gitlab-org/cli) and are logged in (`glab auth login`), choose
  "glab CLI". The default path is `/opt/homebrew/bin/glab`; on an Intel Mac with Homebrew, choose
  `/usr/local/bin/glab` with Choose….

Settings saves as you go: on Enter, when you move to another field, and when you close the window.

## Review with Claude

With the [Claude desktop app](https://claude.com/download) installed, hold Option while the menu is open: each merge
request row changes to "Review with Claude". Choosing it opens a new session in the Claude app with a review prompt
and the merge request link filled in. Pick the folder to work in and press Enter to start; nothing is sent until you
do.

Change the prompt in Settings → Review prompt. `{url}` is replaced with the merge request link. Leave it empty for the
default. The Claude app treats the prompt as plain text, so slash commands in it don't run.

## Update

Download the new zip and replace the app in Applications. On the first launch of a new version, macOS may ask whether
Merge Bell may use its token in your Keychain: allow it (Always Allow). It can ask because each version of an app that
isn't signed with an Apple Developer ID looks like a different app to the Keychain.

## Privacy

Your token stays in your Mac's Keychain and is sent only to the GitLab server you enter. Merge Bell has no accounts,
analytics or tracking, and sends nothing to its developer.

## Build from source

You need Xcode 26 or later.

- `./build.sh` builds a copy for your own Mac and installs it in `~/Applications`. Open it afterwards with
  `open ~/Applications/"Merge Bell.app"`.
- `./release.sh` builds the universal zip in `dist/` that the Releases page offers.

If `xcodebuild` reports a plug-in error after an Xcode update, run `sudo xcodebuild -runFirstLaunch` once.

---

Merge Bell is not affiliated with or endorsed by GitLab Inc. or Anthropic. GitLab is a trademark of GitLab Inc.;
Claude is a trademark of Anthropic.
