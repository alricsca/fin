# Fin PowerShell Environment Documentation

This document provides a user-friendly guide to the functions, aliases, and commands available in the Fin PowerShell environment.

## Core Concepts

### The `fin` Command

The `fin` command is the central hub for Fin's history features. It has two main modes:

*   **Command History (Default):** Used for searching and retrieving commands you've run previously.
*   **Directory History (`-d` flag):** Used for navigating the directories you have visited.

### Shims: Smart Commands

Most of the Unix-like commands in Fin are "shims". A shim is an intelligent wrapper that decides the best command to run.

For example, when you type `ping`, the `ping` shim will first look for the native `ping.exe` on your system. If it exists, it runs it. If it doesn't, it falls back to Fin's enhanced PowerShell version, `Test-PingEnhanced`. This provides maximum compatibility while ensuring a rich, consistent experience.

---

## Command Reference

### Main Commands

| Command | Description |
| :--- | :--- |
| `fin` | The core command for accessing directory and command history. See below for details. |
| `sysinfo` | Displays a comprehensive summary of your system's hardware, including CPU, memory, USB, and PCI devices. |

**`fin` Usage:**

*   `fin -d`: Interactively list your recent directory history.
*   `fin -d <index>`: Jump to a specific directory from the history list by its index.
*   `fin -d -<N>`: Jump `N` entries back in your directory history.
*   `history` (or `fin` with no args): Show the command history for the current session.
*   `fin -f` or `history -f`: Show the "full" global command history from all sessions.
*   `fin -<N>`: Retrieve the Nth-to-last command (e.g., `fin -1` gets the last command you ran).
*   `fin --info` or `fin -i`: Reproduce the initial greeting banner, fastfetch logo, and command overview screen.
*   `<command> -?`: Display detailed syntax, descriptions, and examples for Fin commands.

### Directory & History Navigation

| Command | Description |
| :--- | :--- |
| `cd` | Changes the current directory. All directory changes are automatically tracked by Fin's history. |
| `n` | Navigates to the **n**ext directory in your history. |
| `p` | Navigates to the **p**revious directory in your history. |

### Shell & Environment

| Command | Description |
| :--- | :--- |
| `alias` | With no arguments, lists all current aliases. With arguments, creates a new alias (e.g., `alias ll "ls -l"`). |
| `unalias`| Removes an alias. |
| `export` | Sets an environment variable for the current session (e.g., `export MYVAR "value"`). |
| `unset` | Removes an environment variable. |
| `source` | Executes a script in the current scope. |
| `reload` | Reloads your `$PROFILE` script, applying any changes. |
| `clear` | Clears the console screen. |

### Function Editing

| Command | Description |
| :--- | :--- |
| `funced <name>` | Opens the source code of the specified function in a text editor for live editing. |
| `funcsave <name>`| Saves the source of the specified function to a `.ps1` file in your profile's `Functions` directory for persistence. |

### File and Directory Management

| Command | Description |
| :--- | :--- |
| `ls` | An enhanced command to list directory contents with colors. Supports common flags like `-l` and `-a`. |
| `tree` | Displays a tree view of a directory structure. |
| `grep` | Searches for a pattern in files or pipeline input. (Wrapper for `Select-String`). |
| `cat` | Displays the contents of a file. (Alias for `Get-Content`). |
| `rm` | Removes a file or directory. (Alias for `Remove-Item`). |
| `cp` | Copies an item. (Alias for `Copy-Item`). |
| `mv` | Moves an item. (Alias for `Move-Item`). |
| `mkdir` | Creates a new directory. (Alias for `New-Item -ItemType Directory`). |
| `touch` | Creates a new empty file or updates its timestamp. (Alias for `New-Item -ItemType File`). |
| `head` | Displays the first few lines of a file or input. |
| `tail` | Displays the last few lines of a file or input. Supports `-f` to follow changes. |
| `wc` | Counts lines, words, and characters in a file or input. |
| `df` | Summarizes disk space usage for mounted drives. |
| `du` | Summarizes disk usage for a given path. |
| `tar` | A wrapper for the native `tar` command for creating and extracting archives. |
| `gzip` | Compresses a file into `.gz` format. |
| `gunzip` | Decompresses a `.gz` file. |

### Networking

| Command | Description |
| :--- | :--- |
| `curl` | Transfers data from or to a server. Wrapper for `Invoke-WebRequest`. |
| `wget` | A non-interactive network downloader. Wrapper for `Invoke-WebRequest`. |
| `ping` | Sends ICMP ECHO_REQUEST packets to network hosts. Provides an enhanced, cross-platform experience. |
| `dig` | A DNS lookup utility. |
| `netstat`| An enhanced command to show network connections, listening ports, and routing tables. |
| `ip` | An enhanced command to show IP address information. |
| `scp` | Copies files between hosts on a network using PowerShell Remoting. |

### System Information & Process Management

| Command | Description |
| :--- | :--- |
| `ps` | An enhanced command to list currently running processes. |
| `top` | Displays a continuously updating view of the top processes sorted by CPU usage. |
| `pkill` | Stops a process based on its name. |
| `lscpu` | Displays detailed CPU information. |
| `lsmem` | Displays detailed memory information. |
| `lsusb` | Displays information about USB buses and the devices connected to them. |
| `lspci` | Displays information about PCI buses and the devices connected to them. |
| `uptime` | Shows how long the system has been running. |
| `jobs` | Lists the current background jobs in the session. |
| `bg` | Resumes a suspended job in the background. |
| `fg` | Brings a job to the foreground. |

### Text Processing & Utilities

| Command | Description |
| :--- | :--- |
| `awk` | A basic implementation of the `awk` pattern-scanning and processing language. |
| `sed` | A basic implementation of the `sed` stream editor, supporting substitution. |
| `tr` | Translates or deletes characters from pipeline input. |
| `xargs` | Builds and executes command lines from standard input. |
| `seq` | Prints a sequence of numbers. |
| `yes` | Prints a string repeatedly. |
| `base64` | Encodes or decodes data in base64 format. |
| `md5sum` | Calculates the MD5 hash of a file. |
| `sha1sum`| Calculates the SHA1 hash of a file. |
| `sha256sum`| Calculates the SHA256 hash of a file. |

### Miscellaneous

| Command | Description |
| :--- | :--- |
| `calc` | A simple calculator; evaluates a mathematical expression string. (e.g., `calc "5 * (2+2)"`). |
| `math` | An alias for `calc`. |
| `clip` | Copies pipeline input to the system clipboard. (e.g., `Get-Location | clip`). |
| `date` | An enhanced `Get-Date` wrapper. |
| `time` | Measures the execution time of a command or script block. (e.g., `time { sleep 2 }`). |
| `weather`| Gets the weather for a specified city from the `wttr.in` service. |
| `sudo` | Runs a command with elevated (Administrator) privileges. |

---

## Troubleshooting: Windows Security & Self-Signed Code

Modern Windows 11 security controls can block Fin even though `install.ps1` signs every installed script with a local self-signed certificate (`CN=Fin PowerShell Scripts`).

### Why Self-Signed Scripts Can Be Blocked

- **Smart App Control (SAC):** Built on Windows App Control (WDAC), Smart App Control only trusts code with Microsoft cloud reputation or a publicly trusted Certificate Authority (CA). Locally self-signed certificates do not qualify. When SAC is **On**, Windows blocks Fin scripts or forces PowerShell into **Constrained Language Mode** (`ConstrainedLanguage`), disabling the `.NET` APIs Fin requires.
- **Controlled Folder Access:** Protects `Documents\` by default, which can cause `Access Denied` errors when `install.ps1` updates `Documents\WindowsPowerShell` or `Documents\PowerShell` profiles.
- **Mark of the Web (`Zone.Identifier`):** Scripts extracted from a downloaded `.zip` archive are tagged as internet-origin and blocked under `RemoteSigned`.
- **Group Policy (`MachinePolicy` / `UserPolicy`):** Organization-enforced `Restricted` or `AllSigned` policies override `CurrentUser` execution policy changes.

### What `install.ps1` Detects Automatically

Before modifying any files or profiles, `install.ps1` runs read-only preflight checks (`Test-FinSecurityPreconditions`) for:
1. PowerShell `LanguageMode` (`FullLanguage` vs `ConstrainedLanguage`).
2. Smart App Control state (`Off`, `On/Enforced`, or `Evaluation`).
3. Mark of the Web (`Zone.Identifier`) streams on Fin scripts.
4. Group Policy execution policy locks (`MachinePolicy` / `UserPolicy`).
5. Controlled Folder Access status.

Every prompt defaults to **No (`[y/N]`)**. If you decline or cancel—or if an error occurs later in installation—`install.ps1` aborts cleanly and rolls back any changes.

### Recommended Resolutions

- **Smart App Control:** Open **Windows Security → App & browser control → Smart App Control settings** and switch it to **Off** only if you have inspected Fin's scripts and accept the trade-off (lower protection against untrusted apps; on some Windows 11 builds turning SAC off cannot be undone without resetting Windows). **Never** try to disable SAC via registry edits.
- **Controlled Folder Access:** Open **Windows Security → Virus & threat protection → Ransomware protection → Controlled folder access** and allow `powershell.exe` / `pwsh.exe` rather than disabling antivirus protection.
- **Mark of the Web:** Confirm the `Unblock-File` prompt during `install.ps1`, or run `Get-ChildItem -Recurse | Unblock-File` in the Fin folder.
- **Antivirus False Positives:** Inspect the scripts first, then add a scoped folder exclusion for `%USERPROFILE%\fin` instead of disabling real-time protection.