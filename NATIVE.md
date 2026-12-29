# Sequel for iPhone and iPad

Open **Sequel.xcodeproj** at the repository root with Xcode 26 or later. Choose the Sequel scheme and an iOS 26 or iPadOS 26 destination. The project uses system frameworks only. For device signing, select your development team and a bundle ID available to it.

The native app has its own bundle, sandbox and Keychain. Existing conversations, extensions, automations and provider accounts from the original cross-platform app are separate. The native target includes chat, search, temporary sessions, attachments, dictation, agent channels, a local knowledge graph and multiple model providers.

## First conversation

For local text replies, select **Sequel · On device** on a device with Apple Intelligence available. For a remote model, open **Settings → Providers → Add provider**, enter the HTTPS base URL with version path and API key, then save. Open **Agents**, create an agent and choose a provider and model. Set it as the default from the chat title, the agent context menu or Settings.

The app supports streaming Chat Completions, OpenAI Responses, Anthropic Messages and Google Gemini. Each provider has its own Keychain entry, optional system instructions, temperature, output token limit and history window. Changing the endpoint clears the draft key. Fetching models calls the provider’s models endpoint without a conversation. Sequel follows Gemini page tokens and Anthropic cursors. Other providers may restrict catalog access, return non-chat models or use unsupported pagination. Presets supply endpoints only. Multiple-key rotation and proxies are outside this build.

Version 2.0 migrates legacy native provider profiles and encrypts workspace files when opened. Back up important text before upgrading. Older releases cannot read upgraded files. Keep the same signing team and app identifier when updating. A fresh installation or different signing identity may lose access to existing data.

Each selected provider receives conversation context and attachments on send or retry. Use a vision-capable model for photos. Temporary sessions skip local history. Provider retention rules still apply. Dictation requires on-device speech support and inserts an editable draft.

## Sequel 2.14

**Settings → Device Sync** supports an encrypted HTTPS relay or compatible WebDAV file, including in Swift Playgrounds and the unsigned Codemagic build. See the [setup and pairing guide](Relay/README.md). One backend runs at a time. Devices sync on opening and periodically while unlocked. Keep the generated key separate from the server password.

## Sequel 2.13

Attach up to five documents per turn. Tap a filename to inspect the extracted text and use × to remove a draft attachment. Sending documents without a question requests a summary. File text stays separate from the editable message, shared transcript and title generator. Selected providers receive extracted text, not original files. The combined limit is 100 KB. Model context limits may be smaller.

In a channel with multiple members, enable **Team** for one message. Members respond in order and the lead synthesizes their findings. Each member can use its own provider and backups. Each call can incur charges. Only the lead can propose actions. Use Retry after interruption to continue from the first unfinished member.

## Sequel 2.12

### iCloud Sync

Use **Settings → Device Sync → Sync this device** on each device. Confirm the merge using the same Apple Account with iCloud Passwords & Keychain enabled. Check the last successful sync time or tap **Sync now**. Existing local data is included. The previous WebDAV service is no longer contacted. Download any remote-only changes using the old build before upgrading. Existing files on that server are left in place.

Saved chats and attachments, channels, folders, projects, agents, avatars, default agent, models, provider profiles, API keys, MCP servers and tokens, snippets, graph notes and layout, jobs and their results, usage, diagnostics, limits and display and keyboard preferences sync. Sequel encrypts the workspace with AES-GCM on the device before placing it in the account’s private CloudKit database. The workspace encryption key travels separately through iCloud Keychain. Keep access to that key. Losing it can prevent decryption on new devices.

Drafts, temporary chats, pending requests, sign-in sessions, history permissions, biometric lock, background response consent, automatic execution approval and private project-transfer keys stay on the device. Sign in again on each device for OAuth subscriptions. Jobs imported on another device require approval to run automatically. Enable automatic execution on one device only. Turning off sync keeps local and cloud copies.

Sequel checks for changes about every 12 seconds while open, unlocked and idle, and after local changes. Background refresh depends on iOS scheduling, unlocked data and the app lock. Changes upload a complete encrypted snapshot split into 8 MiB assets. Large workspaces can use significant bandwidth and remain subject to CloudKit limits. A saved common ancestor distinguishes a new item from a deletion. Divergent conversations keep a conflict copy. Concurrent changes to the same non-chat item can favor the local edit. A pending deletion waits for an affected draft to be resolved.

### Signing and release

1. Enable iCloud with CloudKit on the app ID and associate **iCloud.app.sequel.nativechat**. For a different bundle identifier use its corresponding default container. Regenerate the development and distribution provisioning profiles, including those used by Codemagic. The widget needs no cloud entitlement.
2. Build with the signed Xcode app target and **Sequel.entitlements**. On a development device enable sync and complete the first upload. In CloudKit Console verify the **SequelWorkspace** record type with **keyID** (String) and **parts** (List of Asset). Deploy the schema to Production before TestFlight or App Store distribution. Do not grant public database access.
3. Check two signed devices in the same environment. Merge distinct local chats, edit a channel and verify photos and model settings, go offline and edit the same conversation on both, reconnect and check for a conflict copy. Verify deletions and disabled sync. Swift Playgrounds and the unsigned Codemagic build can use the encrypted relay.

### Keyboard

In **Settings → Hardware keyboard**, Return sends by default. Turn it off for multiline editing. Command+Return sends in either mode. Shift+Return always adds a line. The onscreen Return key adds a line. Escape dismisses the composer keyboard or closes the expanded editor. Test paste, selection replacement, emoji, IME candidates, Return on an empty or busy chat, switching chats and opening attachments. Only the focused composer should send. Check Next from the agent name and the keyboard controls in Daily limits.

## Sequel 2.11

On a phone, swipe right from the left third of the message area to open History. Swipe left from the right third of History to return. The directions mirror in right-to-left layouts. The system back gesture still owns the outer edge. The composer stays outside the swipe area.

New chat restores an unsent regular draft and its attachment in memory during this session. Entering a temporary conversation leaves that draft behind. Exiting discards temporary content.

Shift+Return inserts a line at the hardware keyboard cursor or replaces a selection. Test with an emoji before the cursor, a nonempty selection and two consecutive Shift+Return presses. Verify that Return sends once, the plus button opens attachments, and Shift+Return in another editor never changes the chat. Repeat on a device with the keyboard connected and after detaching it.

The renderer accepts display math directly after a paragraph, including `\[...\]`, `$$...$$`, aligned equations and fenced math. Wide equations scroll within the message. The **Calculus** scene in the simulator gallery uses the same fixture as the browser tests. Run `WEBKIT=1 node check.cjs` in NativeTests/Renderer with Playwright WebKit installed. Set `CALCULUS` to a PNG path to export the browser result.

## Sequel 2.10

Tap the row above the composer to see the text token estimate, configured history window, daily limits and any token counts reported for the latest reply. The estimate uses UTF-8 length and excludes photos, retrieved excerpts and provider-specific overhead. It does not measure the model’s maximum token capacity.

**Thinking effort** applies to the primary model of the current chat. Auto leaves effort selection to the provider. Compatible Responses, Chat Completions, Gemini and Claude endpoints accept different controls. Custom endpoints may reject explicit choices. Expand **Thinking summary** to read public summaries returned by supported Responses and Gemini models. Summaries are saved with the reply and sync with eligible personal chats. Models that omit summaries still show elapsed time during generation.

### Reviewing an agent request

Ask an agent to list channels or inspect a channel by name. Open **Review shared text** to see the exact question and data, then select **Share once** or **Deny**. A directory request includes names, member order and message counts. A channel inspection includes up to 12 recent text excerpts of 420 characters each. Lists stop at 80 entries. The preview caps the data at 5,200 characters. The agent's primary model receives the approved data with its configured instructions. There is no automatic fallback on this call. A changed preview or destination invalidates approval.

The same review applies to agent names and models, folder and project listings, project briefs and chat names, job status, notes, snippets, recent usage and named saved chats. General history lookup now excludes channels. If the model does not request access, use **+ → Channel context** to preview and insert an excerpt manually. Sending that draft uses the ordinary chat routing and retention rules.

System actions require review. Mail and Messages open drafts. Calendar opens the native event editor with a suggested time one hour ahead. A contact picker inserts only the selected name in the draft. Maps and DuckDuckGo searches send the displayed query. Clipboard and share actions use the displayed text. Availability depends on the device and configured accounts.

The manual Codemagic **sequel-layout** workflow uses disposable simulators and sample data for iPhone and iPad PNGs. It requires an installed iOS 26 Simulator runtime.

## Sequel 2.9

Main pages replace the detail column. On compact devices use the native back control to reach the sidebar. New chat lives in the sidebar and the temporary toggle appears only before the first message of an ordinary chat.

A prior active provider migrates to a default Sequel agent. Agents previously following the chat inherit the former provider and model. Existing channels use their first member as lead. Review the lead before sending. The first three messages of an ordinary saved chat trigger a separate title request to the primary model. This may cost tokens. Titles are limited to three words. Manual names take priority.

### One-time permissions

A configured agent can propose a single supported action as structured data. Inspect the target and values in the permission card. **Allow once** accepts only that proposal for the latest reply in this chat. Switching chats, a new turn or rejecting the request invalidates the proposal. Temporary chats do not offer actions. There is no permanent grant.

Supported operations include creating channels, collections and agents, changing the lead, filing or deleting the current chat, writing graph notes, drafting jobs and changing display preferences. History access needs a separate confirmation. Account setup, files, external tools and other sensitive actions open the corresponding controls for manual completion. Model output cannot supply executable code, credentials or arbitrary settings keys.

### Continuing a response

Enable **Settings → Continue after closing** for a compatible model using the direct OpenAI Responses API. This opts into provider storage. Wait for the cloud status before closing Sequel. The provider runs the request and the encrypted workspace records its ID. Open and unlock the app to fetch the result. Stop requests cancellation and discards local tracking. Streaming, backups and temporary chats are excluded from this mode. A failed submission or expired response may require retrying.

Other models use normal streaming with a limited iOS background time allowance. Force quitting ends local processing.

## Sequel 2.8

Use the toolbar to start a temporary chat. On a hardware keyboard, Return sends and Shift+Return adds a line. The software keyboard keeps multiline editing. Agents and other workspaces open full screen.

**More → Use other chats** requests permission for the current chat on this device. Future requests can include up to three keyword-matched excerpts of 560 characters each plus titles. The selected model, agents and backup providers may receive them. Temporary sessions are excluded. **Revoke chat access** stops future lookups. It cannot retract previous requests.

**Settings → Diagnostics** tests a provider with a short request that may incur charges. The latest 20 recorded reports use structured categories and omit raw response bodies, keys and prompts.

### Local chat renderer

The native app ships prebuilt datasets for Markdown, KaTeX MathML, syntax highlighting, Mermaid and license notices. Remote images require a tap. To rebuild, run `npm ci` and `node build.cjs` inside `NativeTests/Renderer`. For browser regression checks, make Playwright available to Node and run `CHROMIUM=/path/to/chromium node check.cjs`.

## Sequel 2.7

In the agent editor, tap **Model** or **Add backup**. The model list opens inside the editor. Tap a model to check it, then **Done** to apply it to the draft. Back cancels the selection. Save the agent to keep the draft. Invalid or duplicate choices leave the picker open.

## Sequel 2.6

In the agent editor, the primary provider can be **On device** or a connected service. Choose a specific model for a connected service. Saving an agent pins the model ID.

**Add backup** accepts a specific model. Use the ellipsis to reorder, replace or remove backups. The same provider can appear with different models. Duplicate destinations and stale backup endpoints are skipped. A removed primary provider must be reassigned. Backups can receive the conversation, attachments and agent instructions. Review each provider's terms before adding one.

Before any text is displayed, a timeout, rate limit, unavailable model, selected HTTP errors or an empty response can trigger the next backup. Cancellation and an interrupted partial reply stop retries. Daily limits apply to each attempt. A successful backup is identified below the agent's name. The next turn starts with the primary again.

Scheduled agent jobs list their backup endpoints and models at confirmation. Re-save a job to approve new backups. The runner only uses backups that are still on the agent and that match the saved approval. Tool jobs have no model retries.

## Sequel 2.5

**Add provider → OAuth sign-in** and **Subscriptions** share sign-in options. Google Gemini requires a Google Cloud project with the Generative Language API enabled and a registered public iOS client matching the signed bundle ID shown in the form. Enable the custom URL scheme and configure the OAuth consent screen. Review the cloud-platform and generative-language.retriever permissions before authorizing. The project ID is sent in the Google quota header. Gemini consumer plans do not establish API credit.

GitHub Models and Hugging Face use a public client ID registered for device flow with models:read or inference-api access respectively. The generic registered OAuth option is for providers that accept public PKCE clients and bearer tokens. Use only trusted endpoints. API keys are available separately.

**Agents → Avatar** now uses a two-eyed animated shape with optional color. Existing user photos are preserved. Use **Use shape avatar** to replace a photo. The avatar preview stays above the mood and color controls while scrolling.

## Sequel 2.4

The app icon and empty conversation use the same violet and lavender waves on white. System glass is used for controls and the composer.

## Features from Sequel 2.1

- **Models** opens in the agent editor. Search by name, narrow the list to a provider or use **Find models**. Add an ID if the provider does not list a supported model.
- **Composer** provides a full-screen draft editor, dictation, character count, saved snippets, graph note insertion, optional MCP results and file imports. Text imports are limited to 100 KB. PDF import reads selectable text from unlocked documents up to 15 MB and 200 pages. The same text limit applies. Inspect imported text before sending. Expand the draft, then tap the menu to save snippets. Temporary chats cannot save snippets or create jobs from drafts.
- **Sidebar** opens projects, scheduled jobs, agents, Graph and Library in the detail column. Create a channel from the plus beside Channels.
- **Scheduled jobs** supports once, hourly, weekdays, daily and weekly. Select **Usage report** to test without a model. AI actions run a saved agent, a single model or a project digest. A digest includes the project brief and the last 2,400 characters of up to 12 recent chats. An MCP job calls a selected tool with fixed JSON arguments, which can cause external changes. Automatic execution requires confirmation at setup. Tap a job to run, pause, resume, edit or inspect the most recent 30 attempts. Swipe to delete. Results are also saved in Library → Jobs.
- **Timing** depends on iOS background refresh and device data protection. Open and unlock Sequel for catch-up. The app requests background refresh when app lock is off. A locked device, disabled refresh or a force-quit can delay jobs. Missed intervals coalesce into one attempt. A running operation may be interrupted and external actions cannot be rolled back. Notifications are generic reminders and do not confirm completion.


- **Settings → Subscriptions** starts browser-based device sign-in for ChatGPT/Codex, Kimi Code or Grok. Only approve a code you initiated. Open the connected account to discover models, enter a model ID, check plan usage where available or disconnect locally. Plan support, device login and client permissions depend on the provider. The device flows use the public client configuration from the upstream Kelivo implementation. Review the providers’ terms and client registration requirements before distribution.
- **Other plans** include seven coding-plan key presets, custom HTTPS endpoints and a registered OAuth 2.0 client with PKCE. OAuth requires provider approval, a public client ID, the callback `sequel://oauth/callback` and a compatible inference endpoint. There are 32 API presets plus a custom option. A plan key, separately billed API key and consumer chat subscription have different access rights. Verify them directly with each provider.
- **Settings → Usage and limits** reports requests, tokens, response times, failures and activity by model and agent over up to a year. Choose All models, On device or an individual provider for daily caps. Each attempt, including a temporary request, counts. Token counts are approximate if a provider omits usage. A reply in progress can exceed the cap.
- **Move to folder** is available from a saved chat’s menu or by long-pressing it. Choose an existing folder or create one to move the chat immediately. Folders appear under Chats. Project and category assignments are independent. Search also matches folder and project names.
- **Workspace** opens Library. Legacy dashboard links open Library as well.
- **Settings → MCP servers** supports HTTPS Streamable HTTP with optional bearer tokens, tool discovery and manually approved calls. Choose **+ → Use a tool** to browse, submit JSON and optionally add a result to your draft. Agent assignments prioritize shortcuts. An explicitly authorized MCP job can repeat a tool call automatically. Tool servers receive the supplied arguments and can perform actions.
- **Quick chat** and **Workspace** widgets use app links and show no private workspace content. The widget edition needs an additional signed app extension. Keep the extension when signing. The basic IPA contains only the main app. Both editions share the same bundle ID. In Xcode change both identifiers together, preserving the app prefix for the extension, and configure both signing teams.

## Privacy and sharing

App files for chats, agents, graph notes, providers, usage and automation use CryptoKit AES-GCM and iOS file protection. A device-bound Keychain entry holds the key. Credentials and the private sharing key use Keychain. The optional app lock uses device authentication. Preferences such as font size and lock state remain in UserDefaults. File metadata and system backups may remain visible. Do not remove the app or change its signing identity to update it. The key does not migrate to a new device. There is no recovery service. The app cannot erase historical copies or protect a compromised device.

Remote models receive the messages, instructions and attachments you send. Servers and providers have their own retention rules. Explicit text export and clipboard operations expose readable data. Use an on-device model and avoid external tools if the content must stay local.

**Library → Receive project** displays your device public key. Verify both public keys over a trusted channel. The sender opens a project, taps **Share encrypted copy**, pastes the recipient key, and encrypts a text snapshot. Send the encrypted file or publish it through your own authenticated HTTPS IPFS Kubo API. The recipient supplies the verified sender public key and opens the file or downloads its content ID. CryptoKit authenticated HPKE binds the copy to the sender and recipient. IPFS can retain ciphertext, the sender public key and network metadata indefinitely. Recipients can read and redistribute decrypted text. This is a point-in-time copy without live synchronization, revocation, photos or author credentials.

## Agent channels

Open **Agents** in the sidebar. Create an agent with your own name and instructions. Assign a primary model and optional backups. Changing the default agent affects ordinary conversations. Channel leads use their own configurations.

Tap the avatar to customize a two-eyed shape. Select one of 14 moods and 12 colors, select a symbol or choose a photo and adjust its framing. Choose Natural, Float, Orbit, Bounce, Rock, Nod, Pulse, Glide or Still. System Reduce Motion disables portrait animation. Set a greeting, context, example replies and generation preferences. Swipe an agent to start a direct chat or long-press to duplicate a profile.

Tap **+** beside Channels to select members. Choose one lead. By default only the lead responds. Team is optional for each message. Tap the channel name to change the lead or membership. The new lead and its configured providers can receive the existing channel history and attachments on the next request.

## Graph

Open **Graph** in the sidebar. The graph reads saved conversations, current channel memberships, local notes and your agents. It excludes temporary sessions. A long press on a saved message reveals **Save to Graph**, which makes an editable local copy linked to that conversation.

- Tap **+** to write a note. Reference a unique title with `[[title]]` or `[[title|label]]`. A shared `#tag` links items through a tag node. Automatic text matches come from note titles and bodies, conversation titles and user messages.
- Tap a node and choose the link icon to add or remove a manual link. Manual links survive title changes. **Focus** shows only the selected node and immediate neighbors. Use the list icon to navigate connections.
- Pinch to zoom, drag the grid to pan, or drag a node to save its position. Use the graph menu to reset positions. Find lets you select a node by name.
- Notes, layout and manual links stay in the local app sandbox. Notes saved from a conversation persist independently when you delete the source chat. Graph content is never appended to prompts. References you type into a chat are part of its message text.
- This feature uses a local graph and does not access or sync an Obsidian vault.

**Settings** also includes text size, spacing, auto-scroll, haptics, motion, graph labels, grid and tag controls, and a share action for saved chat text. System Reduce Motion takes precedence.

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
swiftc SequelNative/Chat.swift SequelNative/Knowledge.swift SequelNative/Providers.swift SequelNative/Personal.swift SequelNative/CloudWorkspace.swift SequelNative/Workspace.swift NativeTests/*.swift -o /tmp/sequel-checks
/tmp/sequel-checks
```

Run these core checks on Linux. Use `bash NativeTests/Jobs/check.sh` for the runner, with local doubles for the tool, notification and model services. The doubles in NativeTests do not exercise Apple Keychain, CryptoKit, network access or rendering. Use the Xcode target for device testing.

## Native screenshots

With Xcode 26 and the iOS 26 simulator runtime installed, run `bash NativeTests/capture.sh`. It builds the app with a simulator-only launch switch and creates fresh iPhone and iPad simulators. It captures the empty app before adding isolated test records for the channel views. The screenshots in `Captures` come from `xcrun simctl io screenshot`. Normal launches never seed accounts, agents or messages.

On a Mac, open `NativeTests/Capture.command` or use `bash NativeTests/Capture.command` from the project root to open a local gallery after capture. Each run creates a new folder with fourteen unmodified PNGs, a ZIP and the gallery. The first three screens on each device show a clean installation. The remaining four use sample data for the channel, a directed mention, reply order and history.

## iPad app playground

Run `bash NativeTests/Playground/package.sh` to create `Sequel-iPad.zip`. Extract it in Files on iPadOS 26. Open the resulting `Sequel.swiftpm` in Swift Playground 4.7 or later and tap Run. The playground shares the main app Swift sources. It omits app lock, background refresh and WidgetKit. Registered OAuth depends on the callback scheme in the main app. To inspect the native channel UI without connecting a provider, create two agents in **Agents**, choose **New channel** and select them. Replies require an available model.

Use **More → Phone width** in the iPad app playground to constrain the conversation to 393 points and switch to the compact navigation layout. Toggle it again to restore the sidebar. The keyboard, sheets and safe areas still belong to the iPad. This tool is exclusive to the playground and is omitted from the Xcode app.

The Swift package is a directory that Files presents as a single item. In the editor sidebar, choose **ContentView.swift** to inspect its SwiftUI preview, or press Run to launch the whole app. Both use the same root view. The app needs no microphone permissions at launch.

## Browser layout review

Serve `NativeTests/WebPreview` over HTTP for an interactive review of the original 1.0 chat layout. The browser preview predates the native 1.1 graph, settings and provider features. Use `/?example` to open the sample writing conversation directly. The example is separate from the agent library. The preview uses browser blur, keeps edits in memory and sends no model requests. The Swift app remains the reference for native materials and system interactions.

## Device build for testing

The unsigned IPA targets ARM64 iPhones and iPads running version 26 or later. Its bundle identifier is `app.sequel.nativechat`. It requires a valid Apple signing identity and a matching provisioning profile for the intended device before installation. Opening an unsigned IPA in Files does not install it.

The test build was cross-compiled on Linux with Swift 6.2 and linked with LLVM LLD 19. It used Swift interfaces and headers from the [iOS 26.0 SDK mirror](https://github.com/xybp888/iOS-SDKs/releases/tag/iOS26.0-SDKs) and 26.5 text-based linker stubs for Symbols, PhotosUI, _PhotosUI_SwiftUI, FoundationModels, CoreGraphics, CryptoKit, LocalAuthentication, UserNotifications, WidgetKit, AppIntents and libswiftCore from the same repository. The device build also used [LLVM compiler-rt’s OS version check](https://github.com/llvm/llvm-project/blob/llvmorg-19.1.7/compiler-rt/lib/builtins/os_version_check.c) under Apache 2.0 with the LLVM exception. It uses PNG icon variants in place of an Xcode asset catalog. The SDK and toolchain are external build dependencies.

For a signed release, rebuild from source with Apple's SDK in Xcode 26 or later. Select the signing team and an available bundle ID, choose a device destination and use Product → Archive. In Organizer, select Distribute App and choose a distribution method supported by the team. Keep signing material outside the repository.
