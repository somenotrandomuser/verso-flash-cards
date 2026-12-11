# Verso

A native macOS flashcard app with a Telegram bot that uses the same local library. Requires macOS 13 or later. The supplied app is built for Apple silicon.

## Start studying

1. Unzip the Mac download, move Verso to Applications, and open it.
2. Click **Import word list** and select a UTF-8 text file. Each file becomes one collection. Each group of 25 consecutive lines becomes a stack. Blank lines are ignored. Verso reports malformed lines before importing.
3. Study the English prompt, then click **Flip** to reveal Georgian. **Learnt** removes the card from future sessions. **Again** returns it to the end of the current queue. **Good** sets it aside for this session.
4. At the end of a stack, start another session to review the remaining words or move to the next stack. The stack menu lets you switch at any time. **Edit cards** lets you select words and change their learnt status.

Example file contents

```text
ფოტო - photo
მზე - sun
კი - yes
```

Use a space on each side of the separator when a word contains a hyphen. The import preserves spelling, order and repeated entries.

## Connect Telegram

1. In Telegram, open [@BotFather](https://t.me/BotFather) and send `/newbot`. Follow its prompts to obtain a token for this bot.
2. In Verso, click **Telegram**, paste the token, and click **Connect**. Verso stores the token in macOS Keychain.
3. Open a private chat with your bot and send `/start`. Select a collection or send a .txt document to import another one.

The bot runs inside Verso. Keep the app running and your Mac awake and online. All private chats share the same collections, active stack, card, and revealed side. Telegram normally refreshes within a few seconds of a Mac action. Stop any other polling client for the same bot token before connecting.

The bot edits one message per chat and removes incoming commands and file uploads after processing them. Telegram restricts deletion of messages older than 48 hours. Messages from before the bot tracked the chat may also remain.

## Data and development

Verso saves collections and unfinished sessions atomically in `~/Library/Application Support/Verso/library.json`. To back up the collection, quit the app and copy this file.

The source is a Swift Package Manager project with no external packages. Use Xcode 15 or newer on macOS. Run `swift test` to test imports, study transitions, persistence and the simulated Telegram interaction. Run `./build.sh` to create `dist/Verso.app` for the build machine's architecture.

The supplied app is locally signed and has not been notarized by Apple. If macOS blocks the first launch, review the app in System Settings → Privacy & Security → Open Anyway. The source package can also build a local copy.
