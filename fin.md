# `fin.md`: A Fish-like PowerShell Experience (Windows-Native)

## 1. Executive Summary & Guiding Principles

This document outlines the implementation of "Fin," a series of PowerShell scripts and modules designed to bring the ergonomics and key features of the `fish` shell to a **Windows-native** PowerShell environment (Windows PowerShell 5.1 and PowerShell 7+).

The goal is **not** to create a 1:1 port or a POSIX-compatibility layer. The goal is to build a *fish-like* experience using **PowerShell-idiomatic** solutions.

**Guiding Principles:**

1.  **Windows-Native First:** All solutions must rely on PowerShell modules (like `PSReadLine`), .NET classes, or Windows APIs. No `WSL`, `Cygwin`, or other Linux pseudo-environments are used.
2.  **Use the Platform:** Do not reinvent a feature if a robust, idiomatic PowerShell equivalent exists. For example, `param()` blocks are the (superior) equivalent of `argparse`. `PSReadLine` handles all keybindings.
3.  **Document, Don't Obfuscate:** For features that have a direct PowerShell-native equivalent (e.g., `if`, `for`), this manual documents the correct PowerShell syntax rather than attempting to create unstable aliases.
4.  **Modularity:** Features are implemented as discrete functions or modules that are loaded by the main `fin.ps1` script.

---

## 2. Core Features

Fin is loaded by sourcing `fin.ps1` in your `$PROFILE`. It provides the following enhancements to your PowerShell environment.

### 2.1 Unified History System (`fin`, `n`, `p`)

The `fin` command serves as a powerful, multi-purpose history tool for both commands and directories.

**Directory History:**

The system tracks your directory changes and allows you to navigate them easily. The history is stored persistently in `$env:USERPROFILE\fin_history.json`.

*   `fin -d`: Interactively list your recent directory history. The current directory is marked with `->`.
*   `fin -d <index>`: Jump to a specific directory from the list by its index number.
*   `fin -d -<N>`: Jump `N` entries back in your directory history (e.g., `fin -d -1`).
*   `p` (previous): Navigate to the previous directory in your history.
*   `n` (next): Navigate to the next directory in your history.

**Command History:**

The `fin` command also enhances PowerShell's built-in history.

*   `history` (or `fin`): Shows the command history for the current session.
*   `fin -f` or `history -f`: Shows the "full" global command history from all sessions, powered by `PSReadLine`.
*   `fin -<N>`: Retrieves the Nth-to-last command (e.g., `fin -1` gets the very last command you ran).

### 2.2 Unix-like Command Suite

Fin provides over 40 PowerShell-native implementations of common Unix commands. These are implemented via an intelligent "shim" system that will prefer the native external command (e.g. `curl.exe` on Windows) if it exists, but fall back to a PowerShell implementation if it doesn't.

This provides a familiar, cross-platform experience. Key commands include:

*   **File & Directory:** `ls` (colorized), `head`, `tail` (with `-f` follow), `cat`, `rm`, `cp`, `mv`, `mkdir`, `touch`, `grep`, `df`, `du`, `wc`, `tar`, `gzip`, `gunzip`.
*   **Networking:** `curl`, `wget`, `ping` (enhanced), `dig`, `netstat` (enhanced), `ip` (enhanced).
*   **System & Process:** `ps` (enhanced), `top`, `pkill`, `lscpu`, `lsmem`, `lsusb`, `lspci`, `uptime`, `time`.
*   **Shell Utilities:** `alias`, `unalias`, `export`, `unset`, `source`, `reload` (re-sources your `$PROFILE`), `history`.
*   **Text Manipulation:** `awk` (basic), `sed` (basic), `tr`, `xargs`, `seq`, `yes`, `base64`.
*   **Helpers:** `calc` or `math` (e.g., `calc "1+1"`), `clip` (sends pipeline output to clipboard), `weather`.

### 2.3 Interactive Function Editing

Like `fish`, Fin allows you to edit functions live in your session and persist them.

*   `funced <function-name>`: Opens the body of a loaded function in your default text editor (`notepad` by default). When you save and close the file, the function is updated in your current session.
*   `funcsave <function-name>`: Saves the definition of a function to a `.ps1` file in the `$env:USERPROFILE\Functions` directory, allowing it to be persisted across shell sessions.

### 2.4 Configuration (`preferences.ps1`)

Fin's behavior can be customized by creating and editing a `preferences.ps1` file in the same directory as `fin.ps1`. You can override default settings here.

```powershell
# Example: C:\fin\preferences.ps1
$global:FinPreferences = @{
    LogoCommand = 'fastfetch' # Command to run for the greeting logo. Set to $null to disable.
    Colors      = @{
        Success   = 'Green'
        Warning   = 'Yellow'
        Error     = 'Red'
        Info      = 'Cyan'
        Highlight = 'Green'
    }
}
```

### 2.5 Help System (`man`)

The `man` command is shimmed to provide help.

*   `man fin`: Shows the help content for the `fin` script and its features.
*   `man <other-command>`: For any other command, it passes the request through to PowerShell's native `Get-Help` system.

---

## 3. PowerShell Equivalents (The "Manual")

This section documents features that are **not** implemented as shims, because PowerShell provides a direct, native, and often more powerful equivalent.

### 3.1 Core Language Constructs

These `fish` commands are fundamental language keywords. PowerShell has its own equivalent grammar, which must be used.

| fish Keyword | PowerShell Equivalent | Notes |
| :--- | :--- | :--- |
| `function` | `function` | Syntax is different, but the concept is identical. |
| `if`, `else` | `if`, `else`, `elseif` | PowerShell's `if` requires `( )` and `{ }`. |
| `for` | `foreach` / `for` | PS `foreach ($item in $collection)` is the most common equivalent. |
| `while` | `while` | Nearly identical in function. |
| `switch`, `case`| `switch` | PowerShell's `switch` is significantly more powerful (regex, wildcards, etc.). |
| `begin`, `end` | `{ }` (Script Blocks) | PowerShell uses script blocks for code grouping, not `begin`/`end` keywords. |
| `break` | `break`, `continue` | Functionally identical. |
| `return` | `return` | PowerShell also implicitly returns any non-captured output. |
| `try`, `catch` | `try`, `catch`, `finally`| PowerShell's error handling structure. |

### 3.2 Shell Operators

| fish Operator | PowerShell Equivalent | Notes |
| :--- | :--- | :--- |
| `and` | `&&` or `-and` | `&&` is a pipeline chain operator. `-and` is a logical operator for `if`. |
| `or` | `||` or `-or` | `||` is a pipeline chain operator. `-or` is a logical operator for `if`. |
| `not` | `!` or `-not` | `!` and `-not` are logical operators. |

### 3.3 Platform-Specific Exclusions

-   `umask`: Windows uses **Access Control Lists (ACLs)** (`Get-Acl`/`Set-Acl`), not file creation mode masks.
-   `ulimit`: Resource limits are managed by the Windows OS and are not typically configurable from a shell.
-   `isatty`: The equivalent concept is checking `$Host.UI.SupportsVirtualTerminal` or `[Console]::IsOutputRedirected`.

### 3.4 Other Equivalents

-   **`argparse`**: Use a `param()` block at the top of your functions.
-   **`status`**: Use the automatic variables `$?` (boolean success of last command) and `$LASTEXITCODE` (integer exit code of last program).
-   **`psub`**: Use sub-expressions `$(...)`. For example: `Get-Content (which.exe my-cli)`.
-   **`bind`**: Use `Set-PSReadLineKeyHandler`.
-   **`fish_config`**: Edit your `$PROFILE` directly. A `reload` command is provided to re-source it.
-   **`breakpoint`**: Use the native `Set-PSBreakpoint` cmdlet.
