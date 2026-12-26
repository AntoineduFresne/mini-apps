# Mini apps

Three small Mac apps. They're in French and need macOS 14 or later.

- **Relancer**: press Control + Option + Command + R, and the app you're using quits and opens again.
- **Rester actif**: keeps your Mac awake for as long as you like, even with the lid closed.
- **Garder contact**: picks one person for you to call each day, and keeps reminding you until you've jotted down how it went.

## Install or update

Open Terminal in this folder and run the line for the app you want:

```
zsh relancer/installer.zsh
zsh rester-actif/installer.zsh
zsh garder-contact/installer.zsh
```

The app gets built right on your Mac, so you need Apple's developer tools. If you don't have them yet, run `xcode-select --install` first.

Rester actif asks for your Mac password once. Garder contact asks to see your contacts so you can pick people from them. It never changes them, and your list and notes stay on your Mac.

## Remove

Each script deletes the app and whatever it had running in the background. Garder contact leaves your notes on your Mac, in case you come back.

```
zsh relancer/desinstaller.zsh
zsh rester-actif/desinstaller.zsh
zsh garder-contact/desinstaller.zsh
```
