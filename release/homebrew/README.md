# TeaIDE for Homebrew

TeaIDE, an IDE where people review and agents write: <https://teaide.dev>.

macOS 13 or later on Apple silicon:

```
brew install --cask teaide/tap/teaide
```

Linux (x86_64 or arm64, glibc 2.38 or later) with Homebrew on Linux:

```
brew install teaide/tap/teaide
```

Homebrew asks to trust this tap the first time (`brew trust teaide/tap` does it ahead). TeaIDE for macOS is not
notarised yet, so its first launch needs System Settings, Privacy & Security, Open Anyway, or
`xattr -dr com.apple.quarantine /Applications/TeaIDE.app`.

These files are generated for each release; changes go to TeaIDE's release scripts, not here.
