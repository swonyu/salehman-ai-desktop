# Salehman AI for Mac

A SwiftUI desktop workspace for local chat, notes and document search. This study edition keeps the earlier desktop interface, a research module and the tests for the underlying Swift code. It opens with model requests disabled. You can explore the interface and try scratchpad notes without a server.

[Why can I save a server address while model access is off?](docs/LOCAL_MODELS.md) Follow `127.0.0.1:8000` from the chat command to the code that decides whether a request can leave the app.

## Check model endpoints offline

With model access disabled, the [endpoint rule](Salehman%20AI/App/PublicAccess.swift) rejects even `http://127.0.0.1:11434`. With access enabled, it accepts that address and rejects `http://localhost.example.invalid:11434`.

Run the [URL cases](tools/CheckEndpoints.swift) from the repository root on macOS with Swift 6.2 or newer. The check calls `PublicAccess.permits` directly. It sends no requests and needs no model server or app build.

```sh
tools/check-endpoints.sh
```

Expect 17 `PASS` lines. A passing `deny` means the rule rejected the address as expected. The [Swift Testing suite](Salehman%20AITests/StudyEditionTests.swift) also checks the disabled transport in Xcode.

## Build the desktop app

Use an Apple silicon Mac running macOS 26.5 or later. Your Xcode installation needs at least Swift 6.2 and the macOS 26.5 SDK. Open **Salehman AI.xcodeproj**, select the **Salehman AI** scheme and **My Mac**, then choose **Sign to Run Locally** if prompted.

To compile the app and its tests without launching the interface, run this from the project root.

~~~sh
BUILD_DIR=$(mktemp -d)
xcodebuild build-for-testing \
  -project 'Salehman AI.xcodeproj' \
  -scheme 'Salehman AI' \
  -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$BUILD_DIR" \
  CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO DEVELOPMENT_TEAM=
~~~

Start with the Swift Testing suites named **StudyEditionTests**, **ConnectURLTests** and **LiveTranscriptionViewPromptTests** in the Xcode test navigator. They exercise the network and tool restrictions, server address validation and transcript handling. The UI tests are separate and can open windows.

## Try a local model

1. Run a model service you trust on this Mac. For Ollama, check your installed model name and the local HTTP address. The usual port is 11434.
2. In the Xcode scheme editor, add the environment variable `STUDY_LOCAL_MODELS` with the value `1` to **Run → Arguments**. Start the app again.
3. In Settings, set the model name and server. Use `http://127.0.0.1:11434` for an Ollama server on the default port. For a compatible vLLM service, use its own port and model.
4. Send a short sample question. To turn model requests off again, remove the environment variable and relaunch.

The app accepts HTTP model endpoints at localhost or 127.0.0.1 with an explicit port from 1024 through 65535. A base path such as `/v1` is allowed. Leave out credentials, query parameters and fragments. The app connects over IPv4 and refuses redirects. The server can see prompts and any context sent to it. Its own network use and logging depend on its configuration.

## Data and limitations

- The app uses its own sandbox, storage folders and Keychain service. Chat history, notes, memory and imported documents can persist locally. Use sample material when evaluating it. Keep account settings, exported chats and model files outside source control.
- Screenshot attachments use a file picker. System audio transcription requires macOS capture permission and an available on-device speech recognizer. Get permission from everyone involved before transcribing. Closing the transcription window stops capture and clears its working text. Copies sent to chat or placed on the clipboard can remain there.
- The checked-in target leaves microphone access off. Voice controls require a local build with the audio input capability. Language support depends on installed speech resources. Window exclusion may vary across capture tools.
- Shell execution, automatic app control, web search and live market feeds are disabled. Some inherited controls and research views need services unavailable in this edition. Links you choose to open can still launch your browser.

## GE Flips for Mac

[Open the standalone GE Flips project](https://github.com/swonyu/ge-flips-desktop) for the English and Arabic market viewer and budget calculator. It builds as a Mac app without this workspace, RuneLite or Java.

## Separate examples

The [Swift framework demo](AIFramework/README.md) runs with generated input. The [RuneLite plugin](runelite-plugin/README.md) has a Java build and a separate [BSD license](runelite-plugin/LICENSE). Its price feed starts disabled. Neither example is needed to build the desktop app.
