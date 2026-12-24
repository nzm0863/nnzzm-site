# R2 Gallery incremental uploader (parallel edition v3)
# Changes vs v2: wrangler is called directly from the project's
# node_modules instead of through npx, so the shared _npx cache that
# 8 parallel npx processes used to fight over (EPERM / ENOTEMPTY /
# tar ENOENT, and the v1 hang) is out of the picture entirely.
# One-time setup in the site folder:  npm install -D wrangler
# Then drop this file into scripts/ next to the manifest and run it
# the same way as v2 (npm run upload).
# R2 Gallery incremental uploader (parallel edition)
# Uploads only new or modified WebP files, several at a time.
# Does not delete remote files.
# Parallel upload uses ForEach-Object -Parallel on PowerShell 7+;
# on Windows PowerShell 5.1 it falls back to the original serial loop.
# The manifest is saved once after the upload phase, so if a run is
# interrupted, finished files are simply re-uploaded on the next run.

$Bucket = "nnzzm-images"
$DryRun = $false

# How many files to upload at the same time (PowerShell 7+ only).
$Throttle = 8

# Locate the local gallery directory.
$candidate1 = Join-Path $PSScriptRoot "..\public\images\gallery"
$candidate2 = Join-Path $PSScriptRoot "..\..\site\public\images\gallery"

if (Test-Path -LiteralPath $candidate1 -PathType Container) {
    $SourceRoot = $candidate1
    $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
} elseif (Test-Path -LiteralPath $candidate2 -PathType Container) {
    $SourceRoot = $candidate2
    $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..\site")).Path
} else {
    Write-Host "Gallery directory not found." -ForegroundColor Red
    Write-Host $candidate1
    Write-Host $candidate2
    exit 1
}

$SourceRoot = (Resolve-Path $SourceRoot).Path.TrimEnd('\', '/')

# Use the project's own wrangler, never npx. This is what removes the
# shared-cache race: every worker runs the same already-installed
# wrangler.js, nothing is downloaded or cleaned up mid-run.
$WranglerJs = Join-Path $RepoRoot "node_modules\wrangler\bin\wrangler.js"

if (-not (Test-Path -LiteralPath $WranglerJs)) {
    Write-Host "Local wrangler not found." -ForegroundColor Red
    Write-Host "Run this once in the site folder, then run the upload again:"
    Write-Host "    npm install -D wrangler"
    Write-Host "Looked for: $WranglerJs"
    exit 1
}

# Store the manifest next to this script.
$ManifestPath = Join-Path $PSScriptRoot "r2-gallery-manifest.json"

function Get-R2Key($file) {
    $relative = $file.FullName.Substring($SourceRoot.Length).TrimStart('\', '/')
    return "gallery/" + $relative.Replace('\', '/')
}

function Get-FileHashValue($file) {
    $sha256 = [System.Security.Cryptography.SHA256]::Create()

    try {
        $stream = [System.IO.File]::OpenRead($file.FullName)

        try {
            $hashBytes = $sha256.ComputeHash($stream)
            return ([System.BitConverter]::ToString($hashBytes)).Replace("-", "")
        }
        finally {
            $stream.Dispose()
        }
    }
    finally {
        $sha256.Dispose()
    }
}


function Save-Manifest {
    $entries = @(
        foreach ($entryKey in $manifest.Keys) {
            [PSCustomObject]@{
                key  = [string]$entryKey
                hash = [string]$manifest[$entryKey]
            }
        }
    )

    $json = ConvertTo-Json -InputObject $entries -Depth 3
    $utf8 = New-Object System.Text.UTF8Encoding($false)

    [System.IO.File]::WriteAllText(
        $ManifestPath,
        $json,
        $utf8
    )
}


$files = @(Get-ChildItem -LiteralPath $SourceRoot -Recurse -File -Filter "*.webp")

Write-Host "Source: $SourceRoot"
Write-Host "Local WebP files: $($files.Count)"
Write-Host "Wrangler: $WranglerJs"

if ($files.Count -eq 0) {
    Write-Host "No WebP files found. Aborting." -ForegroundColor Red
    exit 1
}

# First run: create a baseline manifest without uploading.
# Assumes the current local files already match R2.
if (-not (Test-Path -LiteralPath $ManifestPath)) {
    Write-Host ""
    Write-Host "No manifest found. Creating initial baseline." -ForegroundColor Yellow
    Write-Host "No files will be uploaded during this run."

    $manifest = @{}
    $index = 0

    foreach ($file in $files) {
        $index++
        $key = Get-R2Key $file
        $manifest[$key] = Get-FileHashValue $file

        if ($index % 100 -eq 0 -or $index -eq $files.Count) {
            Write-Progress `
                -Activity "Building baseline manifest" `
                -Status "$index / $($files.Count)" `
                -PercentComplete (($index / $files.Count) * 100)
        }
    }

    Write-Progress -Activity "Building baseline manifest" -Completed
    Save-Manifest

    Write-Host "Baseline created: $ManifestPath" -ForegroundColor Green
    Write-Host "Review the manifest before the next run."
    exit 0
}


# Load existing manifest.
try {
    Write-Host "Manifest path: $ManifestPath"
    Write-Host "Manifest file size: $((Get-Item -LiteralPath $ManifestPath).Length) bytes"
    $json = [System.IO.File]::ReadAllText($ManifestPath)

    Write-Host "JSON starts with: $($json.Substring(0, [Math]::Min(80, $json.Length)))"
    Write-Host "JSON starts with [: $($json.TrimStart().StartsWith('['))"

    $entries = $json | ConvertFrom-Json -ErrorAction Stop
    Write-Host "Entries type: $($entries.GetType().FullName)"
    Write-Host "First item type: $($entries[0].GetType().FullName)"
    Write-Host "First item key: $($entries[0].key)"

    Write-Host "Entries loaded from JSON: $($entries.Count)"

    $manifest = @{}

    foreach ($entry in $entries) {
        if ([string]::IsNullOrWhiteSpace([string]$entry.key) -or
            [string]::IsNullOrWhiteSpace([string]$entry.hash)) {
            throw "Invalid manifest entry."
        }

        $manifest[[string]$entry.key] = [string]$entry.hash
    }

    Write-Host "Manifest keys after loading: $($manifest.Count)"
} catch {
    Write-Host "Could not read manifest. Aborting." -ForegroundColor Red
    Write-Host $_.Exception.Message
    exit 1
}


# Identify new and modified files.
$pending = @()
$unchanged = 0
Write-Host "Loaded manifest keys: $($manifest.Count)"

foreach ($file in $files) {
    $key = Get-R2Key $file
    $hash = Get-FileHashValue $file

    if (-not $manifest.ContainsKey($key) -or
        $manifest[$key] -ne $hash) {
        $pending += [PSCustomObject]@{
            File = $file
            Key  = $key
            Hash = $hash
        }
    } else {
        $unchanged++
    }
}

Write-Host ""
Write-Host "New or modified: $($pending.Count)"
Write-Host "Unchanged:       $unchanged"
Write-Host "Remote deletion: disabled"
if ($DryRun) {
    Write-Host "Preview mode. Nothing will be uploaded." -ForegroundColor Yellow
    Write-Host "Pending file count: $($pending.Count)"
    exit 0
}

if ($pending.Count -eq 0) {
    Write-Host "Nothing to upload." -ForegroundColor Green
    exit 0
}

# Preview mode.
if ($DryRun) {
    Write-Host ""
    Write-Host "Preview mode. Nothing was uploaded." -ForegroundColor Yellow

    $pending | ForEach-Object {
        Write-Host $_.Key
    }

    Write-Host ""
    Write-Host 'Set $DryRun = $false to upload these files.'
    exit 0
}

# Upload differences.
$success = 0
$failed = 0

if ($PSVersionTable.PSVersion.Major -ge 7) {
    Write-Host "Parallel upload (throttle: $Throttle)"

    $results = @($pending | ForEach-Object -Parallel {
        $item = $_
        $out = & node "$($using:WranglerJs)" r2 object put "$($using:Bucket)/$($item.Key)" `
            --file "$($item.File.FullName)" `
            --content-type "image/webp" `
            --remote 2>&1 | Out-String
        $exitCode = $LASTEXITCODE

        if ($exitCode -eq 0) {
            Write-Host "done: $($item.Key)"
        } else {
            Write-Host "failed: $($item.Key)" -ForegroundColor Red
            Write-Host $out
        }

        [PSCustomObject]@{
            Key     = $item.Key
            Hash    = $item.Hash
            Success = ($exitCode -eq 0)
        }
    } -ThrottleLimit $Throttle)

    foreach ($result in $results) {
        if ($result.Success) {
            $manifest[$result.Key] = $result.Hash
            $success++
        } else {
            $failed++
            Write-Host "Upload failed: $($result.Key)" -ForegroundColor Red
        }
    }

    Save-Manifest
} else {
    Write-Host "Serial upload (PowerShell 5.1 fallback)"
    $index = 0

    foreach ($item in $pending) {
        $index++

        Write-Progress `
            -Activity "Uploading changes to R2" `
            -Status "$index / $($pending.Count): $($item.Key)" `
            -PercentComplete (($index / $pending.Count) * 100)

        & node "$WranglerJs" r2 object put "$Bucket/$($item.Key)" `
            --file "$($item.File.FullName)" `
            --content-type "image/webp" `
            --remote

        if ($LASTEXITCODE -eq 0) {
            $manifest[$item.Key] = $item.Hash
            Save-Manifest
            $success++
        } else {
            $failed++
            Write-Host "Upload failed: $($item.Key)" -ForegroundColor Red
        }
    }
}

Write-Progress -Activity "Uploading changes to R2" -Completed

Write-Host ""
Write-Host "Upload finished."
Write-Host "Success: $success"
Write-Host "Failed:  $failed"

if ($failed -gt 0) {
    Write-Host "Failed files will be retried on the next run." -ForegroundColor Yellow
}
