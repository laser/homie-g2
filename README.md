# Homie G2

<img src="HomieG2/Assets.xcassets/AppIcon.appiconset/HomieG2.png" width="104" alt="Homie G2 app icon">

Hold the Even R1 ring to ask a question, release to send it, and read the answer on Even G2 glasses. With [**Location**](#find-nearby-places-and-identify-landmarks) enabled, Homie G2 can use your iPhone’s position and Apple Maps to find nearby businesses or help identify a landmark you describe.

> “I’m looking west at a clock tower about 300 metres away. What’s it called, and who built it?”

![Simulated Even G2 glasses overlooking Westminster. Both lenses show Checking map, then identify Elizabeth Tower and name its builders.](docs/big-ben.gif)

*Simulated demo over an AI-generated London scene. The wearer supplies the direction and distance. The iPhone supplies the location. The green text in the lenses uses the app’s chat layout. The question and captions outside the glasses explain the demo.*

Homie G2 saves chats on your iPhone and includes optional web search and a quiet clock. The iPhone sends your audio directly to OpenAI over Wi-Fi or cellular. Once installed, the app works without a Mac nearby.

**Homie G2 is not on the App Store.** Build and sign it on a Mac with Xcode, then run it on your own iPhone. **Check your Even enterprise access first.** The app needs an Even license for your exact glasses serial number and iOS bundle ID. A clone alone cannot authorize the glasses.

## What the assistant can and can’t do

Homie G2 answers questions using the model’s own knowledge and reasoning. With **Web access** enabled, it can also search the public web for current information and cite sources.

The assistant can’t currently control a browser, sign in to websites, or take actions on your behalf. It can look up a restaurant’s hours and draft an email asking for a reservation, but it can’t send the email or book the table.

### Find nearby places and identify landmarks

In the demo, the wearer never says “London” or “Big Ben.” Homie G2 uses the iPhone’s position, the spoken direction and the estimated distance to search Apple Maps near the likely tower. Web search can then help answer follow-up questions such as [who built Elizabeth Tower](https://www.parliament.uk/about/living-heritage/building/palace/big-ben/building-clock-tower/building-elizabeth-tower/).

The same **Location** setting works for nearby businesses and landmarks.

- “What’s the name of the Turkish döner kebab restaurant near me on Lincoln?” The phone can look up your city and search Apple Maps for nearby businesses. Include any street or neighborhood clues you know.
- “I’m looking east at a large gray building about three miles away. What could it be?” Include your compass direction and estimated distance so the phone can search that area. The glasses can’t see the building or tell which way you’re looking. Treat the answer as a possible match.

Tap **Location: Off → Enable**. Allow location access with **Precise Location** on. For locked use, tap **Location: On → Request Always access** or select **Always** under **Settings → Privacy & Security → Location Services → Homie G2**. Background use depends on iOS and Bluetooth.

**Location is off by default**, including after an upgrade from the Landmarks setting. When enabled, the model can request a single fresh location fix for a relevant question. The glasses show **Checking map**. Apple receives location and search queries. Homie G2 sends your **precise latitude and longitude**, accuracy, available locality and map matches to OpenAI in a second API request. This may incur additional charges. The app doesn’t continuously track you. Location details included in answers can appear in saved chats and later prompts. Turn off **Location** to disable both tools. **Web access** controls web search separately.

## What you need

- Even G2 glasses, a paired R1 ring for voice controls, and access to the [Even enterprise licensing portal](https://hub.evenrealities.com/docs/enterprise/licenses).
- A Mac with [Xcode](https://developer.apple.com/xcode/) compatible with your iPhone's iOS version, an Apple Account, and a cable for initial pairing. The project targets iOS 15 or later. A physical iPhone is required for Bluetooth testing.
- An [OpenAI API key](https://platform.openai.com/api-keys) with Responses write permission, access to GPT-6.3 Astra, and available API billing or credits. Requests and web searches may incur charges. Keep the key on the phone.

## Supported models

Homie G2 currently supports **GPT-6.3 Astra** (`gpt-6.3-astra`) only. The iPhone sends your spoken question directly to Astra through the OpenAI Responses API. The same request returns both the transcript and the answer.

The iPhone app displays the model name. You can adjust **Reasoning effort** (Low, Medium, High, Extra high, or Max) and **Web access** without switching models. If your API project lacks access to Astra, Homie G2 has no fallback model.

## Install on your iPhone

**Updating an earlier checkout?** Git leaves ignored files in the old source folder. Move your private `Local.xcconfig` and license export into `HomieG2/` and `HomieG2/Licenses/` respectively. Keep your existing team and bundle ID. Skip the template copy if you already have local settings.

### 1. Download the project

Run these commands in Terminal on the Mac.

```sh
git clone https://github.com/laser/homie-g2.git
cd homie-g2
cp HomieG2/Local.xcconfig.example HomieG2/Local.xcconfig
open HomieG2.xcodeproj
```

Let Swift Package Manager resolve [EvenDevicesSDK 0.1.0-beta.17](https://github.com/even-realities/enterprise_sdk/blob/0.1.0-beta.17/docs/enterprise/enterprise-ios-sdk.md).

### 2. Set up signing and obtain the matching license

1. In Xcode, open **Settings → Accounts** and add your Apple Account. Select the blue **HomieG2** project, then **Targets → HomieG2 → Signing & Capabilities**. Keep automatic signing enabled and choose your team. A Personal Team can be used for personal device testing.
2. Choose a unique reverse-domain bundle ID that your team can sign. If you already have an Even license, use its exact app ID and the corresponding signing team. Edit **HomieG2/Local.xcconfig** in a text editor. This file is ignored by Git. Replace both example values below.

   ```xcconfig
   PRODUCT_BUNDLE_IDENTIFIER = com.example.HomieG2
   G2_SERIAL = S000ABCD000001
   ```

3. Find the 14-character serial on the glasses box or in the Even app under **My devices → Glasses info**. Verify the bundle ID shown in Xcode matches your local file. Resolve any signing conflicts before registering the ID with Even. To keep team settings out of the Xcode project, you can set `DEVELOPMENT_TEAM` in the local file instead of choosing it in Xcode.
4. In [Devices and licenses](https://hub.evenrealities.com/docs/enterprise/licenses), register the serial against that app ID and download the license export. Copy the original **`<app ID>.licenses.json`** into **`HomieG2/Licenses/`** using Finder. For the example above, the path is `HomieG2/Licenses/com.example.HomieG2.licenses.json`. Keep the filename and contents unchanged. Xcode copies this folder into the app. Keep only the intended export there and never share a build containing private licenses.
5. Optional: set `G2_RIGHT_NAME` and `R1_NAME` to the exact device names in **Settings → Bluetooth**. The first helps match an already-connected right temple during setup. The second enables an optional battery check. Leave them blank if unsure.

### 3. Run the app on the phone

1. Connect the unlocked iPhone to the Mac, accept the trust prompts, and allow Xcode to finish pairing. Select **HomieG2** as the scheme and your **iPhone** as the run destination.
2. If prompted, enable [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) under **Settings → Privacy & Security → Developer Mode**. Restart and confirm on the phone. This setting may appear only after pairing with Xcode.
3. Choose **Product → Run** (⌘R). If iOS asks you to trust the developer, follow its instructions under **Settings → General → VPN & Device Management**, then run again.
4. Once installed, stop the Xcode run and launch **Homie G2** from the iPhone Home Screen. You can disconnect the cable.

**Renewal:** Apple [Personal Team provisioning profiles expire after seven days](https://developer.apple.com/support/compare-memberships/). Reconnect the phone and run the project again using the same team and bundle ID. Avoid deleting the app, which removes its local chat files. To update later, pull the latest changes and repeat the build with the same local configuration.

### 4. Connect and ask a question

1. Close the official Even app, put on the glasses and ring, and turn on Bluetooth. In Homie G2, tap **Initialize SDK** if needed and allow Bluetooth. The app scans for the two temples.
2. Tap **Connect selected SN** when both appear. If only the right-side name is offered for confirmation, check it against iOS Bluetooth settings first. Wait for **Both temples authorized**.
3. Tap **Enable GPT**, paste your own restricted API key in the masked field, and tap **Save and enable**. Use **API key** to replace or remove it later. Removing it from the phone does not revoke it on the API platform.
4. On **Home**, hold the ring until **Listening** appears. Ask your question and release to send. The app records up to 90 seconds, shows a warning with 10 seconds left, and keeps the captured audio in memory until release if you reach the limit. iOS may shorten background recording time. **Thinking** or **Searching** appears before the answer. For a local test without uploading audio, leave GPT disabled and tap **Open on G2**.

After setup, launching with a saved key attempts to reconnect and open Home. **Disable GPT** keeps local mode selected across launches until you enable it again.

## Ring controls

| Gesture | Home | In a chat |
| --- | --- | --- |
| Slide up or down | Highlight previous or next chat | Previous or next page |
| Tap | Resume the highlighted chat | No action |
| Double-tap | Enter Quiet | Return Home and cancel any pending request |
| Hold and release | Start a new chat | Ask a follow-up |

Each chat numbers messages in order. A blank line separates **(1) You** from **(2) Bot**, and so on. A new answer opens on the page containing its first line. Slide up or down to move one page at a time, up to five lines per page. Pages stop at either end. Homie G2 saves your reading position and appends new exchanges without changing earlier ones. **Chats** on the phone lets you switch chats or delete the selected chat.

**Quiet is manual.** Double-tap on Home to show a small 12-hour clock. Tap or double-tap to return to the previous screen. Holds and slides are ignored while quiet. Battery percentages appear only if a device reports them over the standard Bluetooth Battery Service. The tested hardware did not provide these readings.

### Lock ring and glasses inputs

On Home, in a chat, or in Quiet, **double-tap the ring twice**. Try tap-tap, pause half a second, tap-tap. A small **Locked** label appears outside the reading area. Repeat the gesture to unlock. Both actions leave the current screen in place. You can also use **Lock inputs** or **Unlock inputs** on the iPhone.

While locked, Homie G2 ignores other ring and glasses gestures, including microphone holds. The lock survives reconnections and app restarts. The Quiet clock keeps updating. A single ring double-tap waits 1.2 seconds for another pair before navigating. During recording or while waiting for an answer, double-tap still cancels immediately. Finish or cancel the question before locking.

## Display position

With Homie G2 open on the glasses, tap **Position** on the iPhone. The outline on the glasses marks the area used for Home, recording status and chats. Move it with the arrows or tap **Center** to reset. Changes save automatically. Tap **Done** to remove the border. The Quiet clock and battery indicators stay in place.

## Settings and privacy

- **Reasoning effort** and **Web access** apply to the next question across chats. They default to Low and Auto. Off omits the web tool, Auto lets Astra decide, and Always requests a search every time. Select **Sources** for links in the selected chat. Web search has no access to your Safari sign-ins.
- The phone sends the recording and up to four recent question-answer pairs from the selected chat to OpenAI with `store: false`. The app does not save recordings. It stores chat text, citations and reading positions in protected local files excluded from backups. Titles and transcriptions are model-generated and may contain errors.
- The key is stored in device-only Keychain and becomes available after the first unlock following a restart. This is a personal build with access to your key at runtime. Use a restricted key and spending limit. Never put a key in source code or a shared build.
- **Close on G2** stops the glasses interface and ring controls while keeping Bluetooth connected. After an unexpected disconnect, Homie G2 tries to reconnect both temples and reopen the display if it was open. **Disconnect** stops automatic recovery. **Reconnect** starts a fresh connection and opens the display. Locking the phone can leave ring controls active. Background operation depends on iOS and the Bluetooth connection.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| No bundled license | Check the filename, folder, and bundle ID. Rebuild after copying the export. **Import portal license JSON** loads a license for the current session only. |
| License rejected | Check the serial and app ID against the Even portal. Download a fresh export after adding a device. |
| Only one temple appears | Close other glasses apps, check the optional right-side name, and tap **Scan / refresh candidates**. |
| Glasses blank after reinstall | Wait about 15 seconds for the old session to expire, then tap **Open on G2**. |
| Clock only | Tap the ring briefly to wake. Check ring position if taps register as holds. |
| Connection lost while locked | Bring the phone and glasses together and open Homie G2 if needed. If the display stays blank, tap **Reconnect**. |
| API access error | Check the key, Responses permission, model access, and billing on the OpenAI platform. |

## Development

Run `./tests/run.sh` on macOS with the Xcode command-line tools. The offline tests cover request formatting, web modes, citations, settings migration, chat history, scrolling, recording limits, display positioning, recovery retries, input locking, and Quiet. They do not require a license or API key.

- `build-diagnostics.py` builds a separate debug project with SDK transport logging. First resolve the pinned dependency with `xcodebuild -resolvePackageDependencies -project HomieG2.xcodeproj -scheme HomieG2 -derivedDataPath .build/iOS`. Configure signing in the local file before running the script.
- `g2.py` is a separate macOS USB charging-case diagnostic for B200 cases. Disconnect other CH340 adapters first. Opening the serial port can briefly interrupt charging.
- `relay/` is an earlier Mac relay prototype. The iPhone app does not use it. Its offline tests run with `node --test relay/test.mjs`.

The app adapts the [Even enterprise iOS sample](https://github.com/even-realities/enterprise_sdk/tree/0.1.0-beta.17/examples/ios). See [SDK license](SDK-LICENSE), [attribution](SDK-NOTICE), and [third-party notices](SDK-THIRD_PARTY_NOTICES.md).
