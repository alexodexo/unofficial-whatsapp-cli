<img src="docs/icon.png" width="96" alt="">

# Unofficial WhatsApp CLI

Let Claude Code, or any tool that can run a command, read the WhatsApp chats you choose, and write only where you allow it.

![The app: chats that are not shared on the left, shared chats on the right](docs/screenshot.png)

> Not affiliated with, endorsed by or connected to WhatsApp or Meta. It uses the WhatsApp Web protocol through
> [wacli](https://github.com/openclaw/wacli), which is not an official interface. WhatsApp may restrict accounts that use such tools.

## How it works

- **Mac app:** decides what is shared. Drag a chat to the right, or press its plus button.
- **`wa` command:** reads the shared chats. It sends only in chats with write access.
- **Background sync:** wacli runs as a login service, so new messages arrive on their own.

## Install

Needs macOS 14 or newer and [Homebrew](https://brew.sh).

1. Install wacli, which connects to WhatsApp:

   ```bash
   brew install openclaw/tap/wacli
   ```

2. Download the zip from the [latest release](https://github.com/alexodexo/unofficial-whatsapp-cli/releases/latest), unpack it and move the app to your Applications folder.
3. Open it. macOS warns you because the app is not registered with Apple. Go to **System Settings → Privacy & Security**, scroll down and press **Open Anyway**. You do this once.
4. In the app: show the QR code and scan it with your phone, press **Start** for the sync, press **Connect to Claude Code**.

Prefer to build it yourself? Then there is no warning:

```bash
git clone https://github.com/alexodexo/unofficial-whatsapp-cli && cd unofficial-whatsapp-cli
./install.sh
```

### Voice messages

Voice messages and videos are turned into text by [Deepgram](https://deepgram.com). This is optional and needs your own key:

```bash
mkdir -p ~/.config/deepgram && pbpaste > ~/.config/deepgram/api-key && chmod 600 ~/.config/deepgram/api-key
```

Copy the key first, the command takes it from the clipboard. Recordings go to Deepgram's EU server, with its model improvement program switched off.

## Choose what is shared

| Setting | Effect |
|---|---|
| Only selected chats | Nothing is shared except what you choose. This is the default. |
| All except blocked | Everything is shared, including new chats, except what you block. |
| Always share names with … | Chats whose name contains a word starting with yours are shared, new ones too. |
| Always block names with … | The same, for blocking. |

Your choice for a single chat wins over the words. Block words win over share words. Words win over the setting at the top.

Every shared chat starts read-only. **Read and write** is given chat by chat in the app, never by a word or by the setting at the top.

Other people can name groups, and unsaved contacts choose their own name. Anyone who uses one of your share words in a name is shared.

## Commands

```bash
wa latest                         # newest messages across all shared chats
wa read "Studio Nord" --limit 20
wa search "invoice" --since 2027-01-01
wa media "Studio Nord"            # newest image, voice message, video or file
wa transcribe "Studio Nord"       # newest voice message or video as text
wa transcribe --file memo.m4a     # any audio or video file on your Mac
wa read "Studio Nord" --ids       # with message IDs, for replies and reactions

# only in chats with write access
wa send "Studio Nord" "On my way"
wa send "Studio Nord" "Agreed" --reply-to MESSAGE_ID
wa send "Studio Nord" "The draft" --file draft.pdf
wa send "Studio Nord" --file voice.ogg
wa send "Studio Nord" "Office" --location 52.52 13.405
wa send "Studio Nord" --contact "Jane Doe" "+15550100"
wa send "Studio Nord" "Lunch?" --poll "Pizza" "Sushi"
wa react "Studio Nord" MESSAGE_ID 👍
wa chats
wa status
```

## Where your data is

Your data stays on your Mac, except what you send, what your AI reads, and recordings you have transcribed by Deepgram. This project has no server and collects nothing.

| Folder | Content |
|---|---|
| `~/.wacli` | **All** your chats and the key of the linked device, written by wacli. Not encrypted, readable by your user account. |
| `~/.config/wa/config.json` | What you share: mode, words, chosen chats, write access |
| `~/.cache/wa/media` | Images, voice messages and files that were fetched. Files older than a day are removed the next time `wa` runs. |
| `~/.cache/wa/avatars` | Profile pictures, refreshed after a week |

WhatsApp usually sends about three months of history when you link. Messages deleted on the phone are hidden by `wa`, but wacli can keep their text in its database.

## Security

- `wa` filters what it prints. It does not protect the files in `~/.wacli`, so turn on FileVault.
- To keep Claude Code from going around `wa`, add this to `permissions.deny` in `~/.claude/settings.json`:

  ```json
  "Bash(wacli)", "Bash(wacli *)", "Read(~/.wacli/**)", "Edit(~/.wacli/**)", "Edit(~/.config/wa/**)"
  ```

  This stops ordinary access. It is not a sandbox against a program that runs as your user and wants to get around it.
- With write access an AI can send messages in your name. To be asked every time, add `"Bash(wa send *)"` to `permissions.ask` in the same file.
- `wa send` refuses files from folders with keys and settings, such as `~/.ssh` and `~/.config`.
- Sharing and write access can only be changed in the app, not with the `wa` command.
- What an AI reads through `wa` is sent to that AI's provider. Messages can contain instructions meant to trick it.

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/alexodexo/unofficial-whatsapp-cli/main/uninstall.sh | bash
```

This keeps your chats in `~/.wacli`. To unlink the device and remove them, run `wacli auth logout` and delete that folder.

## Development

```bash
python3 tests/test_wa.py   # uses a fake wacli with made-up chats
./build.sh
```

`wa` holds all rules, `app/WhatsAppCLI.swift` is only the window.

## License

MIT. wacli is MIT, its WhatsApp library [whatsmeow](https://github.com/tulir/whatsmeow) is MPL 2.0. Neither is included here.
