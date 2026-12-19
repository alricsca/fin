# Fin Framework Engineering & Contributor Guidelines

## 1. Operational & Safety Mandates (High Priority)

- **PowerShell Dual-Version Parity:** All code must be compatible with **PowerShell 5.1** (Desktop) and **PowerShell 7+** (Core/Insider).
- **Version Handling:** Always use: `if ($PSVersionTable.PSVersion.Major -ge 7) { ... } else { ... }` for version-specific logic.
- **Failure Protocol:** If version parity is impossible, alert the user immediately with a modular alternative.

---

## 2. The "Fin" Framework (Fish-like PowerShell)

"Fin" is a Windows-native, PowerShell-idiomatic implementation of fish shell ergonomics.

### 2.1 Core Implementation Principles

1. **Windows-Native First:** Use `PSReadLine`, .NET classes, or Windows APIs. No WSL/Cygwin.
2. **Use the Platform:** Favor `param()` blocks over `argparse`. Use `PSReadLine` for keybindings.
3. **Document, Don't Obfuscate:** Use native PS syntax (if/for/while) rather than unstable aliases.

### 2.2 Unified Command Suite & Tools

The following native shims and functions are available in the environment:

- **Navigation:** `fin -d` (History), `n` (Next), `p` (Previous).
- **History:** Persistent storage in `$env:USERPROFILE\fin_history.json`.
- **Unix Shims:** Over 40 shims including `ls`, `grep`, `cat`, `tail -f`, `tar`, `curl`, and `top`.
- **Live Editing:** `funced <name>` (edit in notepad) and `funcsave <name>` (persist to `$HOME\Functions`).
- **Help:** `man <command>` (shims to `Get-Help`).

### 2.3 Grammar & Logic Mapping

When generating code, adhere to these PowerShell equivalents:

| fish Concept | PowerShell Implementation |
| :--- | :--- |
| `function` | Native `function { ... }` |
| `and` / `or` | `&&` / ` | | ` (pipeline) or `-and` / `-or` (logic) |
| `argparse` | Native `param()` blocks |
| `psub` | Sub-expressions `$(...)` |
| `status` | `$LASTEXITCODE` and `$?` |
| `umask` | Not used (use `Get-Acl` / `Set-Acl`) |

---

## 3. Modular Code Structure

- All scripts should be modular.
- Complex features should be implemented as discrete functions.
- Every script must be "sourcing-safe" (can be loaded into `$PROFILE` via `fin.ps1`).

---

## 4. Lifecycle, Installation & Profile Architecture

### 4.1 Profile Delimiters & Idempotency

- **Canonical Delimiters:** All profile injections MUST use the following exact delimiters:

  ```powershell
  # --- BEGIN FIN INTEGRATION ---
  # --- END FIN INTEGRATION ---
  ```

- **Cleanup of Legacy & Manual Injections:** Before injecting, installers must search for and purge legacy delimiters (`### Fin PowerShell Environment - Start/End ###`, `### Fin import start/end`) as well as manual dot-sourcing lines (`. ...fin.ps1`) to avoid duplicate execution.
- **Session Re-Entrancy Guard:** `fin.ps1` MUST maintain `$global:FinLoaded = $true` and return immediately if already loaded, preventing duplicate module imports or prompt event handler registrations.

### 4.2 Cross-Shell Profile Targeting

- Profile injection and uninstallation must target user profiles across both **Windows PowerShell 5.1** (`Documents\WindowsPowerShell`) and **PowerShell 7+** (`Documents\PowerShell`), for both console (`Microsoft.PowerShell_profile.ps1`) and VS Code (`Microsoft.VSCode_profile.ps1`).
- Avoid injecting into `CurrentUserAllHosts` (`profile.ps1`) to prevent double execution in hosts that execute both host-specific and generic profiles.

### 4.3 Critical Dependencies & Rollback Policy

- `PSReadLine`, `oh-my-posh`, and `fastfetch` are **mandatory** dependencies.
- If any required dependency cannot be acquired, installed, or verified in `$env:PATH`, the installer MUST:
  1. Roll back any file copies and certificate generation performed during that run.
  2. Restore all profile files to their pre-installation state.
  3. Abort execution and output clear, actionable instructions explaining the root cause and remediation steps.

### 4.4 Code Signing, Authenticode & Windows Security Preflight

- Scripts are signed using a dedicated self-signed certificate: `CN=Fin PowerShell Scripts`.
- The certificate is trusted in `Cert:\CurrentUser\TrustedPeople` (requiring no administrative elevation).
- When modifying profile files, existing trailing Authenticode signature blocks (`# SIG # Begin signature block...`) must be stripped cleanly using CRLF-aware expressions before injecting content, and re-signed after injection to avoid hash mismatch errors under `AllSigned` execution policies.
- **Read-Only Security Preflight & Consent Policy:** `install.ps1` MUST run read-only preflight checks (`Test-FinSecurityPreconditions`) before making changes to detect Constrained Language Mode, Windows 11 Smart App Control (`VerifiedAndReputablePolicyState`), Mark of the Web (`Zone.Identifier`), Group Policy execution policy locks, and Controlled Folder Access.
  - All interactive remediation or override prompts MUST use `[y/N]` with **No as the default** (and default to `No` in non-interactive hosts).
  - The installer MUST **never** modify Smart App Control registry keys or disable Microsoft Defender / antivirus protection programmatically; it may only launch official Windows Security UI pages (`windowsdefender://appbrowser/`, `windowsdefender://ransomwareprotection/`) or run `Unblock-File` on downloaded Fin files after explicit user confirmation, and MUST abort cleanly (with rollback if any state was modified) when declined or blocked.
