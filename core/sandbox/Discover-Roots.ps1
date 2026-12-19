# Called by the host launcher before bwrap. Return UTF-8 NUL-delimited pairs.
param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference = 'Stop'
$root = [IO.DirectoryInfo]::new($Workspace)
$exclude = [IO.FileAttributes]'Hidden,System,ReparsePoint'
if ($root.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected workspace redirection' }
# Existing mixed, private and explicitly mounted paths always keep their own rules.
$reserved = @('projects','repos','outputs')
$privateName = 'backup|back[-_ ]?up|secret|private|sensitive|password|passwd|credential|cookie|token(?!iz)|archive|confidential|api[-_ ]?key|備份|備分|备份|機密|机密|敏感|私密|私人|隱私|隐私|封存|密碼|密码|金鑰|憑證|凭证|(^|[^a-z0-9])(bak\d*|auth|keys?|certs?|vault|ssh|env|login)([^a-z0-9]|$)'
$readOnlyName = '程式|程序|軟體|软件|模型|技能|工具|(^|[^a-z0-9])(apps?|programs?|program files|models?|weights?|skills?|extensions?|tools?|bin|runtime|basalt|comfyui|ollama|lora[s]?|gguf|pi[-_ ]?lite)([^a-z0-9]|$)'
$privateFile = '^\.env($|\.)|^(\.npmrc|\.netrc|id_rsa|id_ed25519|\.git-credentials|\.ssh|\.aws|\.gnupg|\.codex|\.pi-lite)$|\.(pfx|p12|kdbx|pem|key|bak\d*)$'
$readOnlyFile = '^SKILL\.md$|\.(gguf|safetensors|basalt|onnx|exe|msi|dll)$'
$out = [Console]::OpenStandardOutput()
foreach ($dir in $root.EnumerateDirectories()) {
    $name = $dir.Name
    if ($name -in $reserved -or $name.StartsWith('.') -or $name -match $privateName -or
        $name -match '[\x00-\x1f]|[. ]$' -or ($dir.Attributes -band $exclude)) { continue }
    $mode = 'bind'
    if ($name -match $readOnlyName) { $mode = 'ro-bind' }
    # Inspect names and attributes only. Never follow a directory link or read contents.
    try {
        foreach ($entry in $dir.EnumerateFileSystemInfos()) {
            if (($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
                $entry.Name -match $privateFile -or $entry.Name -match $privateName) {
                $mode = 'skip'
                break
            }
            if ($entry.Name -match $readOnlyFile -or
                (($entry.Attributes -band [IO.FileAttributes]::Directory) -and
                 ($entry.Name -match $readOnlyName -or $entry.Name -eq '.agents'))) {
                $mode = 'ro-bind'
            }
        }
    } catch { $mode = 'skip' }
    if ($mode -eq 'skip') { continue }
    $bytes = [Text.Encoding]::UTF8.GetBytes($mode + [char]0 + $name + [char]0)
    $out.Write($bytes, 0, $bytes.Length)
}
$out.Flush()
