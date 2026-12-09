param(
    [Parameter(Mandatory = $true)]
    [string] $Gmad,
    [string] $OutputPath = 'talksmith_dialogue.gma'
)

$ErrorActionPreference = 'Stop'
$addonRoot = Split-Path -Parent $PSScriptRoot
$gmadPath = (Resolve-Path -LiteralPath $Gmad).ProviderPath
$output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)

$tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).ProviderPath
$stage = Join-Path $tempRoot ('talksmith-dialogue-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage | Out-Null

try {
    foreach ($entry in @('addon.json', 'data_static', 'lua', 'materials', 'resource')) {
        Copy-Item -LiteralPath (Join-Path $addonRoot $entry) -Destination $stage -Recurse
    }

    $notices = [ordered]@{
        'Talksmith Dialogue (MIT)' = [IO.File]::ReadAllText((Join-Path $addonRoot 'LICENSE'))
        'Manrope (SIL Open Font License 1.1)' = [IO.File]::ReadAllText((Join-Path $addonRoot 'licenses/OFL.txt'))
    }
    $noticePath = Join-Path $stage 'data_static/talksmith/licenses.json'
    [IO.File]::WriteAllText($noticePath, ($notices | ConvertTo-Json), [Text.UTF8Encoding]::new($false))

    & $gmadPath create -folder $stage -out $output
    if ($LASTEXITCODE -ne 0) {
        throw "GMad exited with code $LASTEXITCODE."
    }
} finally {
    $resolvedStage = (Resolve-Path -LiteralPath $stage).ProviderPath
    if ($resolvedStage -eq $stage -and (Split-Path -Parent $resolvedStage) -eq $tempRoot.TrimEnd('\', '/')) {
        Remove-Item -LiteralPath $resolvedStage -Recurse
    }
}
