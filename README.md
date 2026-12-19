# JXAI IOS

A native SwiftUI GGUF chat client. Models are fetched from Hugging Face into the app’s Application Support directory; llama.cpp loads the local file and runs inference with Metal, Flash Attention, and Q4_0 K/V cache. Chat history is stored as local JSON. After a model is downloaded, generation works without a network connection.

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
