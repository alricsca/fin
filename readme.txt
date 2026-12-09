===============================================================================
 Fin: A Fish-like PowerShell Experience for Windows
===============================================================================

## What is Fin?

Fin is a modular PowerShell enhancement suite that brings the ergonomics and
key features of the Fish shell to a Windows-native environment. It is compatible
with both Windows PowerShell 5.1 (Desktop) and PowerShell 7+ (Core/Insider).

Fin operates entirely on native PowerShell modules, .NET classes, and Windows APIs
without requiring WSL or Cygwin.

It consists of:
*   `fin.ps1`: The primary loader, environment initializer, and command dispatcher.
*   `modules/`: Discrete modules for directory history, command history, Unix shims,
    display utilities, preferences, and system info.
*   `Posh-Init.ps1`: Dynamic oh-my-posh prompt integration.
*   Automated installer and uninstaller scripts with Authenticode code-signing.

## Prerequisites & Dependencies

The following dependencies are mandatory and managed by the installer:
1.  **PSReadLine** (PowerShell module for enhanced command-line editing and history).
2.  **oh-my-posh** (Installed via winget for prompt theming).
3.  **fastfetch** (Installed via winget for high-performance system greeting).

> Note: If any required dependency cannot be acquired or verified, the automated
> installer will roll back all modifications and abort with clear instructions.

## Key Features

*   **Directory History Navigation:**
    *   `fin -d`: Display the list of visited directories.
    *   `n`: Navigate to the *next* directory in your history.
    *   `p`: Navigate to the *previous* directory in your history.
    *   `cd ..`, `cd ...`, `cd ....`: Go up multiple directory levels.
    *   `cd -`: Go back to the last directory you were in.

*   **Enhanced Command History & Status:**
    *   `history` / `fin`: Shows the standard PowerShell session history.
    *   `history -f` / `fin -f` / `fin --full`: Shows the complete, persistent global command history.
    *   `fin -<N>`: Retrieves the Nth-to-last command run across sessions.
    *   `fin --info` / `fin -i`: Reproduces the initial welcome greeting and system info screen.
    *   `<command> -?`: Displays comprehensive syntax, descriptions, and examples for Fin commands.

*   **Unix/Linux Commands on Windows (Smart Shims):**
    *   PowerShell-native implementations and wrappers for: `ls`, `grep`, `touch`,
        `rm`, `cp`, `mv`, `mkdir`, `cat`, `pwd`, `which`, `head`, `tail` (with `-f`),
        `wc`, `df`, `du`, `tar`, `gzip`, `gunzip`.
    *   Cross-platform network tools: `curl`, `wget`, `ping`, `dig`, `netstat`, `ip`.
    *   Process management: `ps`, `top`, `pkill`, `jobs`, `bg`, `fg`.
    *   Text processing: `awk`, `sed`, `tr`, `xargs`, `seq`, `yes`, `base64`,
        `md5sum`, `sha1sum`, `sha256sum`.

*   **System Information:**
    *   `sysinfo`: Displays a comprehensive summary of CPU, memory, USB, and PCI devices.
    *   `lscpu`, `lsmem`, `lsusb`, `lspci`: Granular system inspection commands.

*   **Live Editing & Helpers:**
    *   `funced <name>` / `funcsave <name>`: Edit and persist session functions.
    *   `reload`: Reloads your profile and environment cleanly.
    *   `man <command>` / `man fin`: View help topics or the Fin manual.

> Tip: For optimal monospace rendering and glyphs/ligatures, set your terminal
> font to **FiraCode** or **UbuntuMono**.

## Installation (Automated - Recommended)

The automated installer configures dependencies, copies all necessary modules to
`%USERPROFILE%\fin`, provisions a trusted self-signed code-signing certificate,
and safely injects the Fin loader into your PowerShell profiles:

1.  Open PowerShell or Command Prompt in the Fin directory.
2.  Run the batch installer:
    ```cmd
    install_fin.bat
    ```
    Or run via PowerShell:
    ```powershell
    .\install.ps1
    ```
3.  The installer automatically detects both Windows PowerShell 5.1 and PowerShell 7+
    environments (including VS Code profiles), injects an idempotent integration block,
    and signs the scripts to ensure compatibility with `RemoteSigned` and `AllSigned`
    execution policies.
4.  Restart your terminal or run `reload` to activate Fin.

> Warning: Avoid manually adding `. fin.ps1` lines to your profile. Manual entries
> will bypass the managed integration block and cause double-entry errors.

## Uninstallation

To cleanly remove Fin from your system:

1.  Run the uninstaller batch file:
    ```cmd
    uninstall.bat
    ```
    Or run directly from PowerShell:
    ```powershell
    .\uninstall.ps1
    ```
2.  The uninstaller purges all Fin integration blocks across all PowerShell 5.1
    and 7+ profile locations, removes invalid signature blocks, optionally prompts
    to remove the local code-signing certificate, and removes the `%USERPROFILE%\fin`
    directory.

## Help & Documentation

For complete command references and options, run:
```powershell
man fin
```
Or view `fin_docs.md` directly in the project directory.