<div align="center">

# 🐟 Fin — A Fish-like PowerShell Experience for Windows

**A modular, Windows-native Fish-inspired enhancement suite for Windows PowerShell 5.1 & PowerShell 7+**

[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20%7C%207%2B-5391FE?logo=powershell&logoColor=white)](https://github.com/alricsca/fin)
[![Platform](https://img.shields.io/badge/Platform-Windows-0078D6?logo=windows&logoColor=white)](https://github.com/alricsca/fin)
[![License](https://img.shields.io/badge/License-GPLv3%20%7C%20BSD--2--Clause-blue)](LICENSE.txt)
[![Issues](https://img.shields.io/github/issues/alricsca/fin)](https://github.com/alricsca/fin/issues)

</div>

---

## What is Fin?

**Fin** brings the ergonomics and everyday commands of the Fish shell to PowerShell using native PowerShell modules, .NET classes, and Windows APIs — no WSL or Cygwin required.

- `fin.ps1` — Primary loader, environment initializer, and command dispatcher.
- `modules/` — Discrete modules for directory history, command history, Unix shims, display utilities, preferences, and system info.
- `Posh-Init.ps1` — Dynamic `oh-my-posh` prompt integration.
- `install.ps1` / `uninstall.ps1` — Automated installer and uninstaller with security preflight checks, rollback protection, and Authenticode code signing.

---

## Prerequisites & Dependencies

The following dependencies are mandatory and managed by the installer:

1. **PSReadLine** — PowerShell module for command-line editing and persistent history.
2. **oh-my-posh** — Prompt theme engine (installed via WinGet).
3. **fastfetch** — Fast system summary greeting (installed via WinGet).

> [!NOTE]
> If any required dependency cannot be acquired or verified, `install.ps1` automatically rolls back all modifications and aborts with remediation instructions.

---

## Windows Security & Self-Signed Code (Important)

Fin signs its installed PowerShell scripts using a locally generated, self-signed certificate (`CN=Fin PowerShell Scripts`) so they can run under standard PowerShell execution policies (`RemoteSigned`).

However, newer Windows 11 security features—specifically **Smart App Control**—do **not** trust locally self-signed certificates because they lack a publicly trusted Certificate Authority (CA) and Microsoft cloud reputation.

When you run `install.ps1`, it performs **read-only security preflight checks** before modifying your system and prompts you (`[y/N]`, defaulting to **No**) whenever an environment issue is detected.

### Common Windows Security Blocks & How to Resolve Them

1. **Smart App Control (Windows 11)**
   - **Why it happens:** When Smart App Control is **On (Enforced)**, Windows blocks unsigned and locally self-signed `.ps1`/`.psm1` scripts or forces PowerShell into *Constrained Language Mode* (`ConstrainedLanguage`), which prevents Fin's installer and `.NET`-backed modules from running.
   - **How to resolve it:**
     1. Open **Windows Security** → **App & browser control** → **Smart App Control settings** (the installer can open this page for you if you confirm `[y/N]`).
     2. Switch **Smart App Control** to **Off**.
     3. Re-run `.\install.ps1` in a fresh `FullLanguage` PowerShell session.
   - > [!WARNING]
     > Turning off Smart App Control lowers protection against untrusted apps, and on some Windows 11 builds it cannot be re-enabled without resetting Windows. Do **not** attempt to disable it via the registry (editing Code Integrity policy keys can break Windows script execution). Only turn it off if you have reviewed Fin's source code and are comfortable running local scripts.

2. **Controlled Folder Access (Ransomware Protection)**
   - **Why it happens:** Controlled Folder Access protects `%USERPROFILE%\Documents`, which can block `install.ps1` from updating `Documents\WindowsPowerShell` and `Documents\PowerShell` profile scripts.
   - **How to resolve it:** Open **Windows Security** → **Virus & threat protection** → **Ransomware protection** → **Controlled folder access** → **Allow an app through Controlled folder access**, and allow `powershell.exe` / `pwsh.exe`. You do not need to disable real-time antivirus protection.

3. **Mark of the Web (`Zone.Identifier`) on Downloaded Archives**
   - **Why it happens:** Files extracted from a downloaded `.zip` archive are tagged by Windows as internet-origin and blocked under `RemoteSigned`.
   - **How to resolve it:** `install.ps1` detects blocked files and offers to run `Unblock-File` (`[y/N]`, default No), or you can run `Get-ChildItem -Recurse | Unblock-File` manually after inspecting the repository.

4. **Antivirus Heuristic / False-Positive Flags**
   - Because Fin creates a local code-signing certificate and modifies your PowerShell profiles, heuristic scanners may occasionally flag `%USERPROFILE%\fin`. Rather than disabling your antivirus, review the scripts and add a scoped folder exclusion for `%USERPROFILE%\fin` if needed.

5. **Group Policy Execution Policies (`MachinePolicy` / `UserPolicy`)**
   - If your organization enforces `Restricted` via Group Policy, `Set-ExecutionPolicy -Scope CurrentUser` cannot override it. If `AllSigned` is enforced, a locally self-signed certificate in `CurrentUser\TrustedPeople` alone is usually insufficient without root CA trust.

---

## Installation (Automated — Recommended)

1. Open PowerShell or Command Prompt in the Fin directory.
2. Run the batch launcher:
   ```cmd
   install_fin.bat
   ```
   Or run directly in PowerShell:
   ```powershell
   .\install.ps1
   ```
3. Review any Windows Security preflight prompts (`[y/N]`, default **No**). If you decline or an error occurs, the installer aborts cleanly and rolls back any changes.
4. Restart your terminal to activate Fin.

> [!TIP]
> For optimal glyph and prompt rendering with `oh-my-posh`, set your terminal font to a Nerd Font such as **FiraCode Nerd Font** or **UbuntuMono Nerd Font**.

---

## Key Features

- **Directory History Navigation:** `fin -d`, `n` (next), `p` (previous).
- **Unified Command History & Info:** `history`, `fin -f` / `fin --full`, `fin -<N>`, `fin --info` / `fin -i`.
- **Unix/Linux Shims:** `ls`, `tree`, `grep`, `cat`, `rm`, `cp`, `mv`, `mkdir`, `head`, `tail`, `wc`, `df`, `du`, `tar`, `gzip`, `gunzip`, `curl`, `wget`, `ping`, `dig`, `netstat`, `ip`, `ps`, `top`, `pkill`, `jobs`, `bg`, `fg`, `awk`, `sed`, `tr`, `xargs`, `seq`, `yes`, `base64`, `md5sum`, `sha1sum`, `sha256sum`.
- **System Inventory:** `sysinfo`, `lscpu`, `lsmem`, `lsusb`, `lspci`, `uptime`.
- **Live Helpers:** `funced`, `funcsave`, `alias`, `unalias`, `export`, `unset`, `reload`, `man`.

---

## Uninstallation

Run `uninstall.bat` or `.\uninstall.ps1` (supports `-Force` and `-RemoveCert`). The uninstaller purges all Fin profile integration blocks across PowerShell 5.1 and 7+, optionally removes the local code-signing certificate, and deletes `%USERPROFILE%\fin`.

---

## Documentation & Community

- 📖 [Full Command Reference (`fin_docs.md`)](fin_docs.md)
- 💬 [GitHub Discussions](https://github.com/alricsca/fin/discussions) — Questions, ideas, and setups
- 🐛 [Issue Tracker](https://github.com/alricsca/fin/issues) — Bug reports

---

## License

This project is dual-licensed:
- [GNU GPL v3 (or later)](LICENSE.txt)
- [BSD 2-Clause License](BSD-2-Clause.txt)

You may choose which license you prefer to use.
