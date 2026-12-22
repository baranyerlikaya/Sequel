# Sequel for iPhone and iPad

Open **Sequel.xcodeproj** at the repository root with Xcode 26 or later. Choose the Sequel scheme and an iOS 26 or iPadOS 26 destination. The project uses system frameworks only. For device signing, select your development team and a bundle ID available to it.

The native app has its own bundle, sandbox and Keychain. Existing conversations, extensions, automations and provider accounts from the original cross-platform app are separate. The native target currently covers chat, search, temporary sessions, attachments, dictation, sharing and model configuration.

## First conversation

On a supported device with Apple Intelligence enabled and its model downloaded, select **On device** from the title menu. The on-device model receives recent text only. For other devices and simulators, open **Settings** and enter an HTTPS Chat Completions base URL including the version path, the model ID and a key if required. Sequel appends `/chat/completions` and expects streamed server-sent events. Select a vision-capable model to send photos.

A connected provider receives the current thread, including previous turns and attachments, on each send or retry. Only use providers you trust. Temporary chats skip the local history archive. Provider retention rules still apply. Dictation requires on-device speech support and inserts an editable draft.

## Agent channels

Open **Agents** in the sidebar or conversation menu. The library starts empty. Create an agent with your own name and instructions. Select it in the library to edit or delete it. Changes affect future replies, while earlier messages keep their original attribution.

Choose **New channel** and select your agents in reply order. Tap the channel name to change membership or order. Each participant uses the selected model with its own instructions and reads earlier replies. Connected providers receive one request per participant, including previous attachments. Use the **@** menu to ask just one member. Unknown mentions do not send.

## Controls

- Use the system back gesture for history on iPhone. On iPad, toggle the sidebar or resize the window.
- Long-press a message to copy, share, edit a prompt as a new chat or regenerate a response. Long-press a conversation to pin, rename, share or delete it.
- Press Command-N for a new chat or Command-Return to send a draft.
- Closing a conversation stops its active reply. Saved threads retain partial text. Drafts remain in memory while switching between saved threads.

## Build and check

On macOS with Xcode 26 and its simulator SDK installed, run the following from the project root.

```sh
xcodebuild -project Sequel.xcodeproj -scheme Sequel -configuration Debug -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

The core checks use Foundation. Linux also exercises the workspace with a deterministic reply and in-memory credential doubles.

```sh
swiftc SequelNative/Chat.swift SequelNative/Workspace.swift NativeTests/*.swift -o /tmp/sequel-checks
/tmp/sequel-checks
```

Run the core command on Linux. On macOS the workspace needs the app's provider implementations, so use `swiftc SequelNative/Chat.swift NativeTests/Checks.swift -o /tmp/sequel-checks` instead.

## Native screenshots

With Xcode 26 and the iOS 26 simulator runtime installed, run `bash NativeTests/capture.sh`. It builds the app with a simulator-only launch switch and creates fresh iPhone and iPad simulators. It captures the empty app before adding isolated test records for the channel views. The screenshots in `Captures` come from `xcrun simctl io screenshot`. Normal launches never seed accounts, agents or messages.
