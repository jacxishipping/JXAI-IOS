# JXAI IOS

A native SwiftUI GGUF chat client. Models are fetched from Hugging Face into the app’s Application Support directory; llama.cpp loads the local file and runs inference with Metal, Flash Attention, and Q4_0 K/V cache. Chat history is stored as local JSON. After a model is downloaded, generation works without a network connection.

## What the app does

- **Model library:** curated GGUF starter catalog, Files app import, RAM suitability badges, storage readout, resumable downloads with pause/resume/cancel, a persisted queue for downloading several models in order, and safe deletion.
- **Local inference:** context length, GPU layers, K/V cache type, Flash Attention, temperature, top-p, max new tokens, and system prompt presets, with live token rates, time to first token, K/V cache estimate, and memory usage.
- **Conversations:** offline persistence, search across titles and messages, rename, pin, delete, and folders that can be created, renamed, and deleted, with conversations moved into or out of them from history.
- **In-chat tools:** find in the open conversation with match count and previous/next navigation, jump to any user prompt in a long chat, edit and resend user messages, regenerate, continue a reply that hit the token limit or was stopped, branch a conversation from any reply, copy, bookmark replies, share or export Markdown transcripts or a paginated PDF of the current conversation, import transcripts, and read replies aloud with a configurable system voice and speech rate.
- **Privacy and backup:** an optional Face ID / device-passcode app lock for launch and returning from the background, plus a single-file backup and restore of conversations, folders, pins, bookmarks, prompt presets, and settings. A Storage sheet in the Model Library shows space used by models, chats, and backup exports, and can delete downloaded models or clear chats and backups with confirmation.
- **Branding:** a generated app icon and a matching dark launch screen plus animated in-app splash built around the chip-and-waveform mark, with a teal accent color for both appearances.
- **Privacy:** no account, no analytics, no cloud inference. Conversations and models stay in the app’s Application Support directory; everything except model downloads works with the network off.

## Data recovered after a failure

Conversations are written atomically. If a saved conversations file cannot be decoded, it is copied to `Conversations/conversations-unreadable.json` before the app starts fresh, so the original data is not lost. Pending app state is flushed when the app moves to the background.


## Xcode setup

1. Open `JXAI IOS.xcodeproj` in Xcode. In the app target’s **General** settings, set **iOS Deployment Target** to **17.0**. The source uses iOS 17-compatible SwiftUI APIs.
2. The `llama.swift` package (`LlamaSwift` product) is already attached to the app target. Xcode resolves the project’s 3.x package requirement on the first build; it wraps upstream llama.cpp and re-exports its C API (`import LlamaSwift`).
3. Confirm the app target’s Code Signing Entitlements file is `JXAI IOS/JXAI IOS.entitlements`. It includes the increased-memory entitlement:

   ```xml
   <key>com.apple.developer.kernel.increased-memory-limit</key>
   <true/>
   ```

   The complete file is already attached to the app target. Whether this entitlement is granted for a particular signing setup is controlled by Apple’s provisioning.

## Run on a physical iPhone

The upstream llama.cpp XCFramework used by `llama.swift` contains an `ios-arm64` device slice and does not include an iOS Simulator slice. Use a physical iPhone or iPad for building and running this app.

1. Connect the device, trust the computer, and enable Developer Mode if iOS asks.
2. In Xcode, select the `JXAI IOS` app target, choose your Apple development team under **Signing & Capabilities**, and select the connected iPhone as the run destination.
3. Build and run. Open **Model library**, download a model while online, then select **Use this model**. Once its download is complete, chatting and saved conversations stay on-device.

## Performance build

Debug builds use unoptimized code and can be substantially slower during token generation. For meaningful performance, use the **Release** configuration: in **Product → Scheme → Edit Scheme → Run**, set **Build Configuration** to **Release**, or archive/build the app with Release selected. The inference engine performs model loading, prompt tokenization, batch evaluation, and sampling in its llama.cpp actor rather than on the main actor.
