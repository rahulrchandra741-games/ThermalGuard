param(
    [string]$Message = ""
)

$ErrorActionPreference = "Continue"
Set-Location -Path $PSScriptRoot

# Ensure newly installed Git / GitHub CLI are visible in PATH
$extraPaths = @(
    "C:\Program Files\Git\cmd",
    "C:\Program Files\GitHub CLI"
)
foreach ($p in $extraPaths) {
    if ((Test-Path $p) -and ($env:Path -notlike "*$p*")) {
        $env:Path = "$p;$env:Path"
    }
}

Write-Host "=== ThermalGuard GitHub Upload ===" -ForegroundColor Cyan

# 1. Verify Git is installed
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Host "Git is not installed yet." -ForegroundColor Yellow
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        $installChoice = Read-Host "Install Git for Windows now using winget? (Y/n)"
        if ($installChoice -eq "" -or $installChoice -match "^[Yy]") {
            winget install --id Git.Git -e --source winget
            if ($LASTEXITCODE -ne 0) {
                Write-Host "Git installation failed. Install manually from https://git-scm.com/download/win" -ForegroundColor Red
                exit 1
            }
            if (Test-Path "C:\Program Files\Git\cmd") {
                $env:Path = "C:\Program Files\Git\cmd;$env:Path"
            }
        } else {
            Write-Host "Please install Git and re-run gitupload." -ForegroundColor Red
            exit 1
        }
    } else {
        Write-Host "Install Git from https://git-scm.com/download/win and re-run." -ForegroundColor Red
        exit 1
    }
}

# 2. Verify GitHub CLI is installed and authenticated (with workflow scope for Actions)
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    Write-Host "GitHub CLI (gh) not found. Install via: winget install --id GitHub.cli -e" -ForegroundColor Red
    exit 1
}

cmd /c "gh auth status >nul 2>&1"
if ($LASTEXITCODE -ne 0) {
    Write-Host "You are not signed in to GitHub CLI." -ForegroundColor Yellow
    Write-Host "A browser window (or one-time code) will open. Sign in and authorize access." -ForegroundColor Gray
    gh auth login --hostname github.com --git-protocol https --scopes workflow --web
    if ($LASTEXITCODE -ne 0) {
        Write-Host ""
        Write-Host "Browser login did not complete. Trying interactive login (you can paste a GitHub token)..." -ForegroundColor Yellow
        gh auth login --hostname github.com --git-protocol https --scopes workflow
        if ($LASTEXITCODE -ne 0) {
            Write-Host "GitHub login failed. Run 'gh auth login --scopes workflow' manually to inspect the error." -ForegroundColor Red
            exit 1
        }
    }
} else {
    # Ensure existing session also has workflow scope for .github/workflows/build-ios.yml
    $statusText = cmd /c "gh auth status 2>&1" | Out-String
    if ($statusText -notmatch "workflow") {
        Write-Host "Refreshing GitHub login to include 'workflow' permission for GitHub Actions..." -ForegroundColor Yellow
        gh auth refresh -h github.com -s workflow
    }
}

# Link Git HTTPS credentials to gh so git push never asks for a password
gh auth setup-git
if ($LASTEXITCODE -ne 0) {
    Write-Host "Warning: 'gh auth setup-git' returned an error, continuing anyway..." -ForegroundColor Yellow
}

# 3. Initialize local repo if needed
if (-not (Test-Path ".git")) {
    Write-Host "Initializing new Git repository (branch: main)..." -ForegroundColor Green
    git init -b main
    if ($LASTEXITCODE -ne 0) { exit 1 }
}

# 4. Ensure git user.name and user.email are configured
$gitName = (cmd /c "git config user.name 2>nul") | Out-String
$gitEmail = (cmd /c "git config user.email 2>nul") | Out-String
if ([string]::IsNullOrWhiteSpace($gitName) -or [string]::IsNullOrWhiteSpace($gitEmail)) {
    $ghRaw = gh api user 2>$null
    if ($LASTEXITCODE -eq 0 -and $ghRaw) {
        $ghUserJson = $ghRaw | ConvertFrom-Json
        if ([string]::IsNullOrWhiteSpace($gitName)) {
            $nameToSet = if ($ghUserJson.name) { $ghUserJson.name } else { $ghUserJson.login }
            git config user.name "$nameToSet"
        }
        if ([string]::IsNullOrWhiteSpace($gitEmail)) {
            $noreplyEmail = "$($ghUserJson.id)+$($ghUserJson.login)@users.noreply.github.com"
            git config user.email "$noreplyEmail"
        }
        Write-Host "Configured local git identity from your GitHub account." -ForegroundColor Gray
    }
}

# 5. Stage and commit changes
git add -A
if ($LASTEXITCODE -ne 0) { exit 1 }

$changes = git status --porcelain
$hasCommits = $false
cmd /c "git rev-parse --verify HEAD >nul 2>&1"
if ($LASTEXITCODE -eq 0) { $hasCommits = $true }

if ($changes) {
    if ([string]::IsNullOrWhiteSpace($Message)) {
        $defaultMsg = "Update ThermalGuard $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
        $inputMsg = Read-Host "Commit message (Enter for '$defaultMsg')"
        $Message = if ([string]::IsNullOrWhiteSpace($inputMsg)) { $defaultMsg } else { $inputMsg }
    }
    git commit -m "$Message"
    if ($LASTEXITCODE -ne 0) { exit 1 }
    $hasCommits = $true
} elseif (-not $hasCommits) {
    Write-Host "No files found to commit." -ForegroundColor Red
    exit 1
} else {
    Write-Host "No new local changes to commit." -ForegroundColor Yellow
}

# 6. Create GitHub remote on first run, otherwise push
$originUrl = (cmd /c "git remote get-url origin 2>nul") | Out-String
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($originUrl)) {
    $repoNameInput = Read-Host "GitHub public repository name (Enter for 'ThermalGuard')"
    $repoName = if ([string]::IsNullOrWhiteSpace($repoNameInput)) { "ThermalGuard" } else { $repoNameInput }
    Write-Host "Creating public GitHub repository '$repoName' and pushing..." -ForegroundColor Green
    gh repo create $repoName --public --source=. --remote=origin --push
    if ($LASTEXITCODE -ne 0) { exit 1 }
} else {
    Write-Host "Pushing changes to $($originUrl.Trim())..." -ForegroundColor Green
    git push -u origin HEAD
    if ($LASTEXITCODE -ne 0) { exit 1 }
}

# 7. Show GitHub Actions link and optionally watch build
$repoWebUrl = (cmd /c "gh repo view --json url -q .url 2>nul") | Out-String
$repoWebUrl = $repoWebUrl.Trim()
if ($repoWebUrl) {
    Write-Host ""
    Write-Host "Push complete! Free macOS build triggered at:" -ForegroundColor Green
    Write-Host "$repoWebUrl/actions" -ForegroundColor Cyan
}

$watchChoice = Read-Host "Watch the iOS build progress live in this window? (y/N)"
if ($watchChoice -match "^[Yy]") {
    Start-Sleep -Seconds 3
    gh run watch
}
