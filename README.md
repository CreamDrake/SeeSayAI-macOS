# SeeSay AI

### AI assistance, close to the work you are already doing.

SeeSay AI is a native macOS floating assistant built with **SwiftUI and AppKit**. Capture a screen region, drop in a document, or speak a question without repeatedly moving between your working app and a separate AI chat window.

The product brings context collection, questions, and answers into one desktop surface: a compact input bar, an expanded answer workspace, configurable model connections, and experimental read-only project tools.

**Platform:** macOS · **Language:** Swift · **Status:** active prototype

## Why SeeSay AI

The challenge is often the work around a question: taking a screenshot, finding a file, copying context, opening a chat app, and returning to the original task.

SeeSay AI is designed to shorten that loop:

1. **Stay near the source.** Wake the floating assistant while reading, writing, or reviewing another app.
2. **Bring the relevant context.** Capture a region or window, drag in files, or dictate a question.
3. **Ask with less setup.** Use a short contextual suggestion or type your own request.
4. **Keep the work visible.** Read a formatted answer, follow tool progress, or revisit local conversation history.

This is a desktop workflow layer around model services. It does not train its own foundation model or automatically choose the best provider for every task.

## Features

| Area | Implemented behavior |
| --- | --- |
| Floating workspace | Compact and expanded layouts, a draggable desktop surface, wake/sleep controls, and an adjustable idle timeout. |
| Appearance | Light, dark, and macOS-following settings, animated materials, and a dimensional orb identity. |
| Screen context | Region and window capture, cancellation, and multiple screenshot attachments. |
| File attachments | Picker and drag-and-drop import, a horizontal attachment carousel, content thumbnails where available, and file-type fallback icons. |
| Voice-to-draft input | macOS speech recognition inserts the original transcript into the composer while model-assisted cleanup runs. The refined text is applied when ready; the question is not automatically sent. |
| Contextual suggestions | Short attachment-aware questions, local task-category preference signals, and a fallback to immediate suggestions. Selecting a suggestion sends it. |
| Answers | Streaming cloud responses, formatted text, completion feedback, and follow-up actions for selected answer text. |
| Local history | Searchable questions and answers, conversation reopening, and saved snapshots for continuing interrupted text responses. |
| Model connections | User-configured Qwen / Alibaba Cloud Model Studio and official DeepSeek endpoints. Model availability depends on the account, region, and selected model ID. |
| Offline demonstration | Built-in example material and preset responses for exploring the interaction without a model key. |
| Project tools | Experimental Agent-mode listing, reading, and searching of eligible project text files after explicit project-directory selection. |
| Desktop controls | Configurable shortcuts and idle sleep, with a default idle timeout of 45 seconds. |

File previews and model input are separate capabilities. A file-type icon or thumbnail does not imply that the selected model can understand the entire file. Parsing includes images, bounded PDF content, selected Office Open XML formats, and text-based files. Office extraction does not include embedded images, charts, or objects. Image understanding requires an available model with image-input support.

## Quick start

### Requirements

- A Mac running **macOS 14.6 or later** for the application target.
- **macOS 15.2 or later** for the checked-in native test targets.
- Xcode with a macOS SDK. This snapshot was build-checked with **Xcode 27.2**, using Swift 5 language mode. Earlier toolchains have not been verified for this export.
- A provider account and an API key only for live cloud features.

### Open and run

```bash
git clone https://github.com/CreamDrake/SeeSayAI-macOS.git
cd SeeSayAI-macOS
open SeeSayAI.xcodeproj
```

In Xcode, select the **SeeSayAI** scheme and **My Mac**, configure signing if requested, and run the app. Keep the project layout intact: project metadata is stored in `SeeSayAI.xcodeproj/project.xcproj` in this snapshot.

For a command-line build without code signing:

```bash
xcodebuild \
  -project SeeSayAI.xcodeproj \
  -scheme SeeSayAI \
  -configuration Debug \
  -destination 'platform=macOS' \
  -derivedDataPath /tmp/SeeSayAI-Build \
  CODE_SIGNING_ALLOWED=NO \
  build
```

This checks compilation. It does not produce a notarized distribution or replace testing the running app on a Mac.

### Try the app

1. Start with the offline demonstration to explore the input bar and preset examples.
2. Open Settings with **Command + comma** to choose appearance, idle timeout, shortcuts, and answer mode.
3. For live answers, select a provider, enter an account-supported model ID, and supply an API key in the app. Test the connection, then apply it for the current session.
4. Add a screenshot or file, or dictate a question. Send your question or select a suggested one.
5. To try project tools, select Agent mode and explicitly choose the permitted project directory. Readable project text may then be included in model requests.

Some app labels are currently in Simplified Chinese. The repository documentation is in English; the app does not yet have complete English localization.

### Default shortcuts

| Action | Default shortcut |
| --- | --- |
| Wake / sleep | Control + Option + Space |
| Region / window capture | Control + Option + S |
| Settings | Command + comma |
| New conversation | Command + N |

Global shortcut bindings can be changed in Settings. Registration may fail if another app owns the chosen combination.

### macOS permissions

Allow **Screen Recording** for capture, and **Microphone** and **Speech Recognition** for voice input when macOS asks. Permissions belong to the installed app identity. If a rebuilt or moved app keeps reporting a capture permission problem, quit it, verify the correct app entry in System Settings, and relaunch it.

## Agent architecture and current boundaries

Two execution paths need to be distinguished:

| Component | Current status |
| --- | --- |
| Project-tool chat | Connected to the live question flow in Agent mode after explicit selection of the permitted project folder. It exposes bounded read-only tools and tool execution status. |
| Secretary / multi-worker runtime | Implemented in source and covered by offline smoke tests. It includes deterministic planning, dependency-aware workers, budgets, evidence structures, and review. The ordinary send action does not currently launch this orchestration path. |
| Plan/progress UI | Components exist for plans, worker status, and individual outputs. Their presence should not be taken as proof that the full multi-worker workflow is connected end to end. |
| Task persistence / resume | Supporting structures exist; the task store is not connected to the current UI as a complete task-management product. |

The independent Secretary runtime has a maximum of **three concurrent steps** and a shared budget of **four specialist model calls per user-initiated run**. A dedicated context worker receives prepared multimodal content; other workers receive extracted context. These limits describe that runtime, not every call made by the separate project-tool loop.

Project tools provide allowlisted listing, text reading, search, and local time. The folder picker currently accepts only `~/AI-Projects/SeeSay-AI`. A clone elsewhere can build, but it will not automatically satisfy that project-read policy. The implementation constrains relative paths, symlink boundaries, filenames, extensions, and sizes. It does not offer shell execution, file editing, deletion, or general desktop control.

This is an inspectable prototype. It does not promise autonomous background work, arbitrary computer operation, connected external research, or production-grade recovery. Review structures do not establish that model answers have been independently fact-checked.

## Model connections and data handling

**API keys are session-only.** `SessionCredentials` holds keys in process memory; the app does not intentionally persist them to configuration, the Keychain, or application logs. Keys are cleared when the app exits. Non-secret connection preferences can persist, and legacy credential cleanup code is included.

Live features communicate with the selected supported provider. Connection tests, answers, model-backed suggestions, voice-text cleanup, and applicable Agent calls may send the text or prepared attachment context needed for the feature and consume the provider account's quota.

After live mode is enabled and a session key is supplied, adding attachments can automatically request suggested questions. Selecting a question, sending, and retrying can also call the provider without another per-request confirmation.

Additional boundaries:

- Offline answers are **preset demonstrations**, not analysis of arbitrary uploaded content.
- Speech recognition prefers on-device processing where supported; Apple speech services may be used when local recognition is unavailable.
- Conversation history is stored on the Mac and can contain questions, answers, and attachment names. Original attachment files and upload payloads are not saved in text history; reusing attachment-based tasks may require adding the files again.
- Explicitly saved Agent task data can contain task context and outputs. Do not commit runtime task data or conversation exports.
- Local suggestion preferences record task-category signals rather than copies of attachments.
- Provider selection is manual. Unsupported endpoints are rejected rather than silently forwarding requests to another service.
- Filename filtering and credential-pattern redaction are bounded safeguards, not guarantees that all sensitive content will be detected.

Never put real keys, tokens, private conversation exports, or personal files into source files, commits, screenshots, or Issues.

## Repository layout

```text
SeeSayAI/
  SeeSayAIApp.swift          App lifecycle, menus, and shortcuts
  ContentView.swift         Floating input and answer workflow
  AgentCollaborationPanel.swift
  AgentEngine/              Planning, workers, budgets, tools, and review
  CaptureSupport.swift      Capture workflow
  Attachment*.swift         Attachment UI, types, and model context
  VoiceInput.swift          Speech recognition and text cleanup
  Qwen*.swift               Provider transport and streaming
  AI*.swift                 Provider configuration and settings
  SessionCredentials.swift  In-memory credential storage
  ConversationHistory*.swift
  *Renderer.swift           Animated surface rendering
  Assets.xcassets/          App assets and icons
SeeSayAI.xcodeproj/          Project and shared workspace metadata
SeeSayAITests/               Native unit tests
SeeSayAIUITests/             Native UI tests
tests/                      Standalone offline smoke tests
```

The transport retains historical `Qwen` filenames while supporting both configured provider families. These names do not imply automatic provider switching.

## Validation

The clean source export was checked on **December 3, 2026**:

| Check | Result |
| --- | --- |
| macOS Debug build, signing disabled | Passed |
| Secretary core offline smoke test | Passed |
| Shared four-call budget under concurrent requests | Passed |
| Flow25 multimodal planning smoke test | Passed |

Run the checked-in secretary-core smoke-test runner from the repository root:

```bash
bash tests/run_secretary_tests.sh
```

The other smoke-test sources are in `tests/`; the runner above launches the secretary-core suite. Smoke tests use synthetic models and do not make live model requests. Native UI tests, real capture and microphone permissions, live provider behavior, and end-to-end desktop interactions require separate runtime validation. No API key or live AI request was used for the export checks.

## Source snapshot scope

This is a clean source snapshot of the current local project, including its existing application changes. It contains **80 files**: application source and assets, Xcode project metadata, native tests, offline smoke tests, this README, and `.gitignore`.

Excluded items include original Git history, keys and runtime data, build products, Xcode user state, backups, release archives, the separate website, investor material, and unrelated research or governance documents. Legacy verification scripts and integration notes that relied on obsolete paths or interfaces were excluded rather than presented as current instructions.

## Development notes

Keep changes focused and preserve the distinction between preset demonstrations and live model behavior. When reporting a problem, include macOS and Xcode versions, reproduction steps, and a redacted error message. Never include a key or private attachment. Test UI, capture, voice, and permission changes in the running native app as well as checking compilation.
