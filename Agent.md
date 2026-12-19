# Fin Framework Engineering & Contributor Guidelines

## 1. Compatibility & Safety Mandates (High Priority)

- **PowerShell Dual-Version Parity:** All code must be compatible with both **Windows PowerShell 5.1** (Desktop) and **PowerShell 7+** (Core/Insider).
- **Version Handling:** Always use `if ($PSVersionTable.PSVersion.Major -ge 7) { ... } else { ... }` for version-specific logic (avoid PS 7-only syntax such as ternary `? :`, null-coalescing `??`, or `&&` / `||` operators in shared files).
- **Failure Protocol:** If version parity is impossible for a feature, document the limitation clearly and provide a modular fallback.

---

## 2. The "Fin" Framework (Fish-like PowerShell)

"Fin" is a Windows-native, PowerShell-idiomatic implementation of Fish shell ergonomics.

### 2.1 Core Implementation Principles

1. **Windows-Native First:** Use `PSReadLine`, .NET classes, and Windows APIs. No WSL/Cygwin required.
2. **Use the Platform:** Favor native `param()` blocks over custom parsers, and avoid `[CmdletBinding()]` on pass-through shim wrappers where PowerShell common parameters (`-Debug`, `-Verbose`, `-WarningAction`) would collide with Unix flags (`-d`, `-v`, `-w`).
3. **Document, Don't Obfuscate:** Use readable native PowerShell syntax and comment-based help.

### 2.2 Unified Command Suite & Tools

- **Navigation:** `fin -d` (Directory history), `cd` (tracked, with `cd -` and `cd ...`), `n` (Next), `p` (Previous).
- **History:** Persistent directory history in `$env:USERPROFILE\fin_history.json`, plus unified command history (`history`, `fin -f`, `fin -<N>`).
- **Unix Shims:** Over 40 shims and utilities including `ls`, `grep`, `cat`, `tail -f`, `tar`, `curl`, `top`, `touch`, `which`, `gzip`/`gunzip`, `sed`, `tr`, and `awk`.
- **Live Editing:** `funced <name>` and `funcsave <name>` (persisted to `<ProfileDir>\Functions`).
- **Help:** `man <command>` and `<command> -?` / `--help`.

### 2.3 Grammar & Logic Mapping

| Fish Concept | PowerShell Equivalent (5.1 + 7+ Safe) |
| :--- | :--- |
| `function` | Native `function { ... }` |
| `and` / `or` | `-and` / `-or` (expressions) or `if ($?)` (commands) |
| `argparse` | Native `param()` blocks |
| `psub` | Sub-expressions `$(...)` |
| `status` | `$LASTEXITCODE` and `$?` |
| `umask` | Not used (use `Get-Acl` / `Set-Acl`) |

---

## 3. Modular Code Structure

- Keep scripts modular and implement complex features as discrete functions.
- Every module/script must be sourcing-safe (`$PROFILE` via `fin.ps1`) and safe under `reload`.
- Prevent built-in `AllScope` aliases (`ls`, `ps`, `man`, `curl`, `wget`, `history`, `clear`, `cd`) from silently shadowing Fin shims/aliases.

---

## 4. Lifecycle, Installation & Profile Architecture

### 4.1 Profile Delimiters & Idempotency

- **Canonical Delimiters:** All profile injections MUST use the exact delimiters:

  ```powershell
  # --- BEGIN FIN INTEGRATION ---
  # --- END FIN INTEGRATION ---
  ```

- **Cleanup of Legacy & Manual Injections:** Before injecting, installers must purge legacy delimiters (`### Fin PowerShell Environment - Start/End ###`, `### Fin import start/end`) and unmanaged bare dot-sourcing lines (`. ...fin.ps1`) to avoid duplicate execution.
- **Session Re-Entrancy Guard:** `fin.ps1` MUST maintain `$global:FinLoaded = $true` and return immediately if already loaded (`reload` explicitly resets `$global:FinLoaded = $false`).

### 4.2 Cross-Shell Profile Targeting

- Profile injection and uninstallation must target user profiles across both **Windows PowerShell 5.1** (`Documents\WindowsPowerShell`) and **PowerShell 7+** (`Documents\PowerShell`), for both console (`Microsoft.PowerShell_profile.ps1`) and VS Code (`Microsoft.VSCode_profile.ps1`).
- Avoid injecting into `CurrentUserAllHosts` (`profile.ps1`) to prevent double execution.

### 4.3 Critical Dependencies & Rollback Policy

- `PSReadLine`, `oh-my-posh`, and `fastfetch` (`Fastfetch-cli.Fastfetch`) are **mandatory** dependencies.
- If any required dependency cannot be acquired, installed, or verified in `$env:PATH`, the installer MUST:
  1. Roll back any file copies and certificate generation performed during that run.
  2. Restore all modified profile files to their pre-installation state.
  3. Abort execution with clear, actionable remediation instructions.

### 4.4 Code Signing, Authenticode & Windows Security Preflight

- Scripts are signed using a dedicated self-signed certificate: `CN=Fin PowerShell Scripts`.
- The certificate is trusted in `Cert:\CurrentUser\TrustedPeople` (requiring no administrative elevation).
- When modifying profile files, existing trailing Authenticode signature blocks (`# SIG # Begin signature block...`) must be stripped cleanly using CRLF-aware expressions before injecting content, and re-signed after injection to avoid hash mismatch errors under `AllSigned` execution policies.
- **Read-Only Security Preflight & Consent Policy:** `install.ps1` MUST run read-only preflight checks (`Test-FinSecurityPreconditions`) before making changes to detect Constrained Language Mode, Windows 11 Smart App Control (`VerifiedAndReputablePolicyState`), Mark of the Web (`Zone.Identifier`), Group Policy execution policy locks, and Controlled Folder Access.
  - All interactive remediation or override prompts MUST use `[y/N]` with **No as the default** (and default to `No` in non-interactive hosts).
  - The installer MUST **never** modify Smart App Control registry keys or disable Microsoft Defender / antivirus protection programmatically; it may only launch official Windows Security UI pages (`windowsdefender://appbrowser/`, `windowsdefender://ransomwareprotection/`) or run `Unblock-File` on downloaded Fin files after explicit user confirmation, and MUST abort cleanly (with rollback if any state was modified) when declined or blocked.
