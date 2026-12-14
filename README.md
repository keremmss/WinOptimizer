# WinOptimizer v1.0
<img width="2784" height="1503" alt="win11ui" src="https://github.com/user-attachments/assets/fa76c337-2a5b-49bd-a593-d57b49e95d6a" />


Modern, lightweight, and multi-language Windows 10/11 optimization, privacy, and debloat utility built with PowerShell and WPF (Fluent Dark UI).

## Features

- Modern Fluent Dark UI with sidebar navigation, live search bar, toggle switches, real-time progress bar, and live RAM/Service metrics.
- 5 Languages Supported: English (EN), Turkish (TR), German (DE), French (FR), and Arabic (AR with RTL layout support).
- 27 Advanced System Tweaks categorized under Privacy, AI Features, Performance, System, Interface, and Bloatware.
- Automatic Windows System Restore Point creation and JSON registry/service backups with 1-click restore.
- Detailed timestamped .txt execution reports automatically saved to the Desktop after every operation.

## Quick Start (One-Line Command)

Open PowerShell as Administrator and run:

    irm "https://raw.githubusercontent.com/keremmss/WinOptimizer/main/Main.ps1" | iex

## Silent / CLI Modes

Apply all Safe tweaks automatically:

    & ([scriptblock]::Create((irm "https://raw.githubusercontent.com/keremmss/WinOptimizer/main/Main.ps1"))) -Recommended

Restore last registry and service backup:

    & ([scriptblock]::Create((irm "https://raw.githubusercontent.com/keremmss/WinOptimizer/main/Main.ps1"))) -Restore

## Local Usage

Download or clone this repository and double-click Start.bat to launch the GUI as Administrator without a background console window.

## License

MIT License
