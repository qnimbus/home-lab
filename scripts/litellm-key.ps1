# Keeps the claude-code LiteLLM key for Claude Code in Windows Credential Manager.
# Claude Code on Windows and in WSL2 both use this script; it holds no key itself.
#
#   litellm-key.ps1            print the header JSON for Claude Code (headersHelper)
#   litellm-key.ps1 -Refresh   read the key from 1Password once and store it
#
# The entry is called "claude-litellm/claude-code" in Credential Manager. Windows
# encrypts it for this account on this computer. Any program running as this
# account can read it.
#
# Claude Code runs this at every connection and waits at most 10 seconds, too
# short for a 1Password prompt at each start. WSL2 has to call the pwsh.exe in
# AppData\Local\Microsoft\WindowsApps: Windows PowerShell 5.1 refuses script files.
param([switch]$Refresh)

$ErrorActionPreference = 'Stop'
$target = 'claude-litellm/claude-code'
$reference = 'op://homelab/claude-code-litellm/api-key'

Add-Type -Namespace ClaudeLiteLLM -Name Cred -MemberDefinition @'
[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
public struct Credential {
    public int Flags; public int Type; public string TargetName; public string Comment;
    public long LastWritten; public int BlobSize; public IntPtr Blob; public int Persist;
    public int AttributeCount; public IntPtr Attributes; public string TargetAlias; public string UserName;
}
[DllImport("advapi32", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern bool CredWriteW(ref Credential credential, int flags);
[DllImport("advapi32", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern bool CredReadW(string target, int type, int flags, out IntPtr credential);
[DllImport("advapi32")]
public static extern void CredFree(IntPtr credential);
'@
$marshal = [Runtime.InteropServices.Marshal]

function Stop-WithError([string]$Message) {
    [Console]::Error.WriteLine($Message)
    exit 1
}

if ($Refresh) {
    $key = "$(op read --no-newline $reference)".Trim()
    if ($LASTEXITCODE -ne 0) { Stop-WithError 'Could not read 1Password. The stored key is unchanged.' }
    if ($key -notmatch '^sk-\S+$') { Stop-WithError 'That is not a LiteLLM key. The stored key is unchanged.' }

    $credential = New-Object ClaudeLiteLLM.Cred+Credential
    $credential.Type = 1       # generic
    $credential.Persist = 2    # this computer only, kept after a restart
    $credential.TargetName = $target
    $credential.UserName = 'claude-code'
    $credential.Comment = 'LiteLLM key for Claude Code'
    $credential.Blob = $marshal::StringToCoTaskMemUni($key)
    $credential.BlobSize = $key.Length * 2
    $written = [ClaudeLiteLLM.Cred]::CredWriteW([ref]$credential, 0)
    $marshal::ZeroFreeCoTaskMemUnicode($credential.Blob)
    if (-not $written) { Stop-WithError 'Credential Manager did not accept the key.' }
    Write-Output "Stored $target in Credential Manager."
    exit 0
}

$pointer = [IntPtr]::Zero
if (-not [ClaudeLiteLLM.Cred]::CredReadW($target, 1, 0, [ref]$pointer)) {
    Stop-WithError "No $target in Credential Manager. Run: & '$PSCommandPath' -Refresh"
}
$credential = $marshal::PtrToStructure($pointer, [Type][ClaudeLiteLLM.Cred+Credential])
$key = $marshal::PtrToStringUni($credential.Blob, $credential.BlobSize / 2)
[ClaudeLiteLLM.Cred]::CredFree($pointer)
[Console]::Out.Write((@{ 'x-litellm-api-key' = "Bearer $key" } | ConvertTo-Json -Compress))
