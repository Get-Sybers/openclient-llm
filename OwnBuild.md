# Building With Your Own Apple Account

Xcode signs an app only under identifiers that belong to your account, and those in this repository belong to its
author's. `scripts/own-build.sh` writes a copy of the project that has yours. The repository stays as it is, so a pull
never runs into a conflict.

You need a Mac with the [Xcode version that the README names](README.md#requirements) and an Apple account. Sign in to
it in Xcode, under **Settings → Apple Accounts**. A
[paid membership](https://developer.apple.com/support/compare-memberships/) is not required:

| | With a membership | Without one |
|---|---|---|
| A build opens for | A year | 7 days. Then run it from Xcode again |
| Your chats sync over iCloud | Yes | [No](https://developer.apple.com/help/account/reference/supported-capabilities-ios/). They stay on the device they are on |
| [Projects](Projects.md), models and tools of your server | Yes | Yes |

## First Build

1. Make the copy, from the folder of the repository. Take an identifier that no other app has:

   ```bash
   sh scripts/own-build.sh --id com.example.openclient --name "My OpenClient"
   ```

   - The name stands below the icon and is the file name of the Mac app. Without `--name` it is OpenClient, and your app
     would take the place of the published one in **Applications**.
   - `--team ABCDE12345` saves you step 3. The team is under **Membership details** at
     [developer.apple.com/account](https://developer.apple.com/account).
   - Without a membership, add `--free`. It leaves out iCloud and push, which such an account cannot sign.

2. Open the copy, which is beside the repository:

   ```bash
   open ../openclient-own/openclient-llm.xcodeproj
   ```

   If Xcode has the repository open as well, close that window. The two look the same.

3. Choose your team, if the script did not get it. Click **openclient-llm** at the top of the list of files, then the
   one below **PROJECT**, and **Build Settings**. Show **All**, search for `Development Team` and choose yours. It
   counts for every part of the app.

   Is there only one with **(Personal Team)** after its name? Then this Apple account has no active membership. Look at
   [developer.apple.com/account](https://developer.apple.com/account) whether it has ended, or sign in to Xcode with the
   account that has it. To build without one, make the copy again with `--id` and `--free`.

4. For an iPhone or iPad:

   - [Pair it with your Mac](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub)
     the first time, and turn on [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)
     on it, under **Settings → Privacy & Security**.
   - Choose the scheme `openclient-llm` and your device at the top of the window, and press **Run**. The app stays on the
     device when you unplug it.
   - Without a membership, also trust your account under **Settings → General → VPN & Device Management** when the device
     asks for it.

5. For your Mac:

   - Choose the scheme `openclient-llm-macOS` and **My Mac**, and press **Run**.
   - To keep the app, quit it, choose **Product → Show Build Folder in Finder**, and drag **My OpenClient** from
     **Products → Release** to **Applications**.

Two questions come up the first time:

- Xcode stops and asks whether to trust `MLXHuggingFaceMacros`. That is a small program that runs on your Mac during a
  build. It belongs to [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm), which the offline models need. If you
  agree, click the issue, choose **Trust & Enable** and press **Run** again.
- macOS asks for the password of your login keychain, where Xcode keeps the certificate that it signs with. With
  **Always Allow** it does not ask again for each part of the app.

Your build is an app of its own, beside the one from the App Store, and starts empty. Enter the address and the key of
your server again. To take your chats along, choose **Export Backup** in the list of chats of the other app and
**Import Conversations** in yours.

## After an Update

```bash
git pull
sh scripts/own-build.sh
```

The script remembers your answers and brings the copy to the new version. It undoes changes that you made in the copy,
so make them in the repository and commit them. Then press **Run** again, and on your Mac drag the app to
**Applications** again. It keeps its chats and settings.

## What Is Different

- What the author announces for the published app does not reach yours: no update to install, no maintenance break, no
  news, and no request for a review. You update it as above.
- Feedback and tips are off. They go to the author's services and need keys for them in `Secrets.xcconfig`.
