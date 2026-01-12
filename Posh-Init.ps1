# Dynamic oh-my-posh initializer for Fin
if (Get-Command oh-my-posh -ErrorAction SilentlyContinue) {
    oh-my-posh init pwsh | Out-String | Invoke-Expression
}