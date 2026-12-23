#Requires -Version 5.1

<#
.SYNOPSIS
    Installs PowerShell profile, modules, and prerequisites.

.DESCRIPTION
    This script installs and configures a complete PowerShell environment including:
    - Custom PowerShell profile
    - Custom PowerShell modules
    - Prerequisites (winget, git, Oh My Posh, Terminal-Icons, PSReadLine)
    - Windows Terminal settings (imported from WindowsTerminalSettings.json in the profile repo)

    The git identity (user.name and user.email) is not hardcoded. The script prompts
    for both unless they are supplied as parameters.

.PARAMETER RepoOwner
    GitHub account that owns the repositories (default: PostWarTacos).
    Alias: GitHubUser

.PARAMETER GitUserName
    Value for git config --global user.name. Prompted if omitted.

.PARAMETER GitUserEmail
    Value for git config --global user.email. Prompted if omitted.

.PARAMETER ProfileRepo
    Name of the PowerShellProfile repository (default: PowerShellProfile)

.PARAMETER ModulesRepo
    Name of the Powershell-Modules repository (default: Powershell-Modules)

.PARAMETER Branch
    Branch to check out for the profile and modules repositories (default: main)

.PARAMETER CodingRoot
    Folder that holds the WorkspaceMeta checkout (default: <Documents>\Coding, where Documents follows
    OneDrive redirection when it is enabled). Use a local path such as C:\Coding to keep git
    repositories out of OneDrive.

.PARAMETER TempScriptPath
    Internal use. Path of the temporary script copy created during elevation, removed on completion.

.EXAMPLE
    irm https://raw.githubusercontent.com/PostWarTacos/PowerShellProfile/main/Install-PowerShellSetup.ps1 | iex

.EXAMPLE
    .\Install-PowerShellSetup.ps1 -GitUserName "Jane Doe" -GitUserEmail "jane@example.com"

.EXAMPLE
    .\Install-PowerShellSetup.ps1 -CodingRoot C:\Coding

.NOTES
    Author: PostWarTacos
    Date: 2025-12-24
#>

[CmdletBinding()]
param(
    [Parameter()]
    [Alias('GitHubUser')]
    [string]$RepoOwner = "PostWarTacos",

    [Parameter()]
    [string]$GitUserName = "",

    [Parameter()]
    [string]$GitUserEmail = "",

    [Parameter()]
    [string]$ProfileRepo = "PowerShellProfile",
    
    [Parameter()]
    [string]$ModulesRepo = "Powershell-Modules",
    
    [Parameter()]
    [string]$Branch = "main",

    [Parameter()]
    [string]$CodingRoot = "",
      
    [Parameter()]
    [string]$TempScriptPath = ""
)

$ErrorActionPreference = 'Stop'

# Check if running as administrator, if not, elevate
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    Write-Host "This script requires administrator privileges. Attempting to elevate..." -ForegroundColor Yellow
    
    # Build arguments to pass to elevated process
    $scriptPath = $MyInvocation.MyCommand.Path
    $createdTempScript = $false
    
    # If script path is empty (running from iex), save script to temp file first
    if ([string]::IsNullOrEmpty($scriptPath)) {
        $scriptPath = Join-Path $env:TEMP "Install-PowerShellSetup-$(Get-Date -Format 'yyyyMMdd-HHmmss').ps1"
        $createdTempScript = $true
        
        # Get the script content from the current invocation
        $scriptContent = $MyInvocation.MyCommand.ScriptBlock.ToString()
        
        # Save to temp file
        try {
            $scriptContent | Out-File -FilePath $scriptPath -Encoding UTF8 -Force
        }
        catch {
            Write-Host "ERROR: Cannot elevate - script is running from pipeline and cannot be saved" -ForegroundColor Red
            Write-Host "Error: $_" -ForegroundColor Red
            exit 1
        }
    }
    
    $arguments = @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", "`"$scriptPath`""
    )
    
    # Add parameter to track temp script cleanup
    if ($createdTempScript) {
        $arguments += "-TempScriptPath", "`"$scriptPath`""
    }
    
    # Add script parameters to arguments
    if ($PSBoundParameters.ContainsKey('RepoOwner')) {
        $arguments += "-RepoOwner", "`"$RepoOwner`""
    }
    if ($PSBoundParameters.ContainsKey('GitUserName')) {
        $arguments += "-GitUserName", "`"$GitUserName`""
    }
    if ($PSBoundParameters.ContainsKey('GitUserEmail')) {
        $arguments += "-GitUserEmail", "`"$GitUserEmail`""
    }
    if ($PSBoundParameters.ContainsKey('ProfileRepo')) {
        $arguments += "-ProfileRepo", "`"$ProfileRepo`""
    }
    if ($PSBoundParameters.ContainsKey('ModulesRepo')) {
        $arguments += "-ModulesRepo", "`"$ModulesRepo`""
    }
    if ($PSBoundParameters.ContainsKey('Branch')) {
        $arguments += "-Branch", "`"$Branch`""
    }
    if ($PSBoundParameters.ContainsKey('CodingRoot')) {
        $arguments += "-CodingRoot", "`"$CodingRoot`""
    }
    
    # Determine which PowerShell to use
    $powershellCmd = if ($PSVersionTable.PSVersion.Major -ge 6) { "pwsh" } else { "powershell" }
    
    # Start elevated process
    try {
        Start-Process $powershellCmd -ArgumentList $arguments -Verb RunAs -Wait
        exit
    }
    catch {
        Write-Host "Failed to elevate. Error: $_" -ForegroundColor Red
        Write-Host "Please run this script as administrator manually." -ForegroundColor Yellow
        exit 1
    }
}

# Configure execution policy for future PowerShell sessions
Write-Host
Write-Host "[*] Configuring execution policy..." -ForegroundColor Cyan
try {
    $currentUserExecutionPolicy = Get-ExecutionPolicy -Scope CurrentUser
    if ($currentUserExecutionPolicy -ne 'Bypass') {
        Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope CurrentUser -Force
        Write-Host "[+] Set CurrentUser execution policy to Bypass" -ForegroundColor Green
    } else {
        Write-Host "[+] CurrentUser execution policy already set to Bypass" -ForegroundColor Green
    }
} catch {
    Write-Host "[!] Could not set CurrentUser execution policy: $_" -ForegroundColor Yellow
}

Clear-Host
Write-Host
Write-Host "========================================" -ForegroundColor Cyan
Write-Host " PowerShell Environment Setup" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host
Write-Host "[+] Running with administrator privileges" -ForegroundColor Green
Write-Host

# ===== Configuration =====
# Windows PowerShell 5.1: no script-execution prompt on Invoke-WebRequest, no slow progress bar, TLS 1.2
$PSDefaultParameterValues['Invoke-WebRequest:UseBasicParsing'] = $true
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$metaRepo           = 'workspace-meta'   # VS Code workspace repo, cloned into WorkspaceMeta
$metaBranch         = 'main'
$irToolkitSetupUrl  = 'https://raw.githubusercontent.com/PostWarTacos/Tacos-IR-Tools/main/Setup-IRToolkit.ps1'

$wingetPackages = @(
    @{ Id = 'Git.Git';                            Name = 'Git' }
    @{ Id = 'JanDeDobbeleer.OhMyPosh';            Name = 'Oh My Posh' }
    @{ Id = 'DEVCOM.JetBrainsMonoNerdFont';       Name = 'JetBrains Mono Nerd Font' }
)
$psGalleryModules = @('PSReadLine', 'Terminal-Icons')

# ===== Helper functions =====
function Update-SessionPath {
    # Pick up PATH changes made by installers without restarting the terminal
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
                [Environment]::GetEnvironmentVariable('Path', 'User')
}

function Invoke-Native {
    # Runs an exe and throws on a bad exit code. Under 'Stop', PS 5.1 treats redirected stderr as fatal.
    param([string]$Command, [string[]]$Arguments, [int[]]$OkCodes = @(0))
    $ErrorActionPreference = 'Continue'
    $output = & $Command @Arguments 2>&1 | ForEach-Object { "$_" }
    if ($OkCodes -notcontains $LASTEXITCODE) {
        throw ("{0} exit code {1} (0x{1:X8}): {2}" -f $Command, $LASTEXITCODE, (($output | Select-Object -Last 3) -join ' '))
    }
}

function Install-OrUpdateWinget {
    param([string]$Id, [string]$Name)
    # 0x8A15002B = no applicable update, 0x8A150061 = already installed
    $okCodes = @(0, -1978335189, -1978335135)
    try {
        $verb = 'upgrade'
        try { Invoke-Native winget @('list', '--id', $Id, '-e', '--source', 'winget', '--accept-source-agreements') }
        catch { $verb = 'install' }

        Write-Host "  Running winget $verb for $Name..." -ForegroundColor Gray
        Invoke-Native winget @($verb, '--id', $Id, '-e', '--source', 'winget', '--silent',
            '--accept-package-agreements', '--accept-source-agreements') -OkCodes $okCodes
        Update-SessionPath
        Write-Host "[+] $Name is installed and current" -ForegroundColor Green
    } catch {
        Write-Host "[!] $Name failed: $_" -ForegroundColor Yellow
    }
}

function Install-OrUpdateModule {
    param([string]$Name)
    try {
        $local  = Get-Module -ListAvailable $Name | Sort-Object Version -Descending | Select-Object -First 1
        $remote = Find-Module -Name $Name -Repository PSGallery
        if ($local -and $local.Version -ge [version]$remote.Version) {
            Write-Host "[+] $Name $($local.Version) is current" -ForegroundColor Green
        } else {
            Write-Host "  Installing $Name $($remote.Version)..." -ForegroundColor Gray
            Install-Module -Name $Name -Repository PSGallery -Scope AllUsers -Force -AllowClobber -SkipPublisherCheck
            Write-Host "[+] Installed $Name $($remote.Version)" -ForegroundColor Green
        }
    } catch {
        Write-Host "[!] $Name failed: $_" -ForegroundColor Yellow
    }
}

# Define paths. GetFolderPath returns the OneDrive path when Documents is redirected and the local path otherwise,
# so the default works in both cases. The profile derives its own paths from its location ($PSScriptRoot).
$documentsPath = [System.Environment]::GetFolderPath("MyDocuments")
if ([string]::IsNullOrWhiteSpace($CodingRoot)) {
    $CodingRoot = Join-Path $documentsPath "Coding"
}
$codingPath = Join-Path $CodingRoot "WorkspaceMeta"
$mainProfileRepoPath = Join-Path $codingPath $ProfileRepo
$modulesPath = Join-Path $codingPath $ModulesRepo
$psProfileTargetsToConfigure = @(
    $PROFILE.CurrentUserAllHosts
)

# Git repositories inside OneDrive-synced folders can be corrupted by the sync client
$oneDriveRoots = @($env:OneDrive, $env:OneDriveCommercial, $env:OneDriveConsumer) | Where-Object { $_ } | Select-Object -Unique
foreach ($oneDriveRoot in $oneDriveRoots) {
    if ($CodingRoot.StartsWith($oneDriveRoot, [StringComparison]::OrdinalIgnoreCase)) {
        Write-Host "[!] $CodingRoot is inside OneDrive. Git repositories in synced folders can be corrupted." -ForegroundColor Yellow
        Write-Host "    Re-run with -CodingRoot C:\Coding (or another local path) to keep them out of OneDrive." -ForegroundColor Yellow
        break
    }
}

# Verify GitHub connectivity
Write-Host
Write-Host "[*] Verifying GitHub connectivity..." -ForegroundColor Cyan
try {
    $testConnection = Test-Connection -ComputerName github.com -Count 2 -Quiet -ErrorAction Stop
    if ($testConnection) {
        Write-Host "[+] GitHub is accessible" -ForegroundColor Green
    } else {
        Write-Host "[!] Cannot reach github.com" -ForegroundColor Red
        Write-Host "    Please check your internet connection and try again." -ForegroundColor Yellow
        exit 1
    }
} catch {
    Write-Host "[!] Network connectivity test failed: $_" -ForegroundColor Red
    Write-Host "    Please check your internet connection and firewall settings." -ForegroundColor Yellow
    exit 1
}

# Verify git availability
Write-Host
Write-Host "[*] Checking for git..." -ForegroundColor Cyan
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Host "[!] Git is not installed. It will be installed with prerequisites." -ForegroundColor Yellow
} else {
    $gitVersion = (git --version) -replace 'git version ', ''
    Write-Host "[+] Git is installed: $gitVersion" -ForegroundColor Green
}

# Create directories
Write-Host
Write-Host "[*] Creating directory structure..." -ForegroundColor Cyan
if (-not (Test-Path $codingPath)) {
    New-Item -Path $codingPath -ItemType Directory -Force | Out-Null
    Write-Host "[+] Created: $codingPath" -ForegroundColor Green
} else {
    Write-Host "[+] Exists: $codingPath" -ForegroundColor Green
}

# Install prerequisites
Write-Host
Write-Host "[*] Installing prerequisites..." -ForegroundColor Cyan
    
    # Install winget
    Write-Host "  Checking winget..." -ForegroundColor Gray
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        try {
            Write-Host "  Installing winget..." -ForegroundColor Gray
            $progressPreference = 'silentlyContinue'
            Invoke-WebRequest -Uri https://aka.ms/getwinget -OutFile "$env:TEMP\Microsoft.DesktopAppInstaller.msixbundle"
            Add-AppxPackage "$env:TEMP\Microsoft.DesktopAppInstaller.msixbundle"
            Write-Host "[+] Installed winget" -ForegroundColor Green
        } catch {
            Write-Host "[!] Could not install winget: $_" -ForegroundColor Yellow
            Write-Host "    Please install manually: https://aka.ms/getwinget" -ForegroundColor Gray
        }
    } else {
        Write-Host "[+] winget already installed" -ForegroundColor Green
    }
    
    # Install or upgrade winget packages
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        foreach ($package in $wingetPackages) {
            Install-OrUpdateWinget -Id $package.Id -Name $package.Name
        }
    } else {
        Write-Host "[!] winget not available, skipping: $($wingetPackages.Name -join ', ')" -ForegroundColor Yellow
    }

    # Install or update PowerShell Gallery modules
    try {
        Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force | Out-Null
    } catch {
        Write-Host "[!] Could not prepare the NuGet provider: $_" -ForegroundColor Yellow
    }
    foreach ($moduleName in $psGalleryModules) {
        Install-OrUpdateModule -Name $moduleName
    }

    # Install or update winfetch
    Write-Host "  Checking winfetch..." -ForegroundColor Gray
    try {
        $localWinfetch  = Get-InstalledScript -Name winfetch -ErrorAction SilentlyContinue
        $remoteWinfetch = Find-Script -Name winfetch -Repository PSGallery
        if ($localWinfetch -and [version]$localWinfetch.Version -ge [version]$remoteWinfetch.Version) {
            Write-Host "[+] winfetch $($localWinfetch.Version) is current" -ForegroundColor Green
        } else {
            Install-Script -Name winfetch -Repository PSGallery -Scope CurrentUser -Force
            Write-Host "[+] Installed winfetch $($remoteWinfetch.Version)" -ForegroundColor Green
        }
    } catch {
        Write-Host "[!] winfetch failed: $_" -ForegroundColor Yellow
    }

    # Run the IR Toolkit setup script
    Write-Host "  Running IR Toolkit setup..." -ForegroundColor Gray
    try {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "irm $irToolkitSetupUrl | iex"
        if ($LASTEXITCODE -ne 0) { throw "powershell.exe exit code $LASTEXITCODE" }
        Write-Host "[+] IR Toolkit setup finished" -ForegroundColor Green
    } catch {
        Write-Host "[!] IR Toolkit setup failed: $_" -ForegroundColor Yellow
    }

# Configure git identity
Write-Host
Write-Host "[*] Configuring git identity..." -ForegroundColor Cyan
if (Get-Command git -ErrorAction SilentlyContinue) {
    try {
        if ([string]::IsNullOrWhiteSpace($GitUserName)) {
            $existingName = (& git config --global user.name 2>$null)
            do {
                $GitUserName = Read-Host "Enter your git user.name"
                if ([string]::IsNullOrWhiteSpace($GitUserName)) { $GitUserName = $existingName }
            } while ([string]::IsNullOrWhiteSpace($GitUserName))
        }
        if ([string]::IsNullOrWhiteSpace($GitUserEmail)) {
            $existingEmail = (& git config --global user.email 2>$null)
            do {
                $GitUserEmail = Read-Host "Enter your git user.email"
                if ([string]::IsNullOrWhiteSpace($GitUserEmail)) { $GitUserEmail = $existingEmail }
            } while ([string]::IsNullOrWhiteSpace($GitUserEmail) -or $GitUserEmail -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$')
        }
        Invoke-Native git @('config', '--global', 'user.name', $GitUserName)
        Invoke-Native git @('config', '--global', 'user.email', $GitUserEmail)
        Write-Host "[+] Set git user.name to '$GitUserName' and user.email to '$GitUserEmail'" -ForegroundColor Green
    } catch {
        Write-Host "[!] Could not configure git identity: $_" -ForegroundColor Yellow
    }
} else {
    Write-Host "[!] Git not available yet, skipping identity configuration" -ForegroundColor Yellow
}

# Clone repositories
Write-Host
Write-Host "[*] Cloning repositories..." -ForegroundColor Cyan
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Host "[!] Git is not available. Cannot clone repositories." -ForegroundColor Red
    Write-Host "    Please install git and run this script again." -ForegroundColor Yellow
    Read-Host "Press Enter to exit"
    exit 1
}

# Clone or update the VS Code workspace repo. The profile and modules repos are submodules inside it.
Write-Host "  Syncing $metaRepo (private repo: a GitHub sign-in window may open)..." -ForegroundColor Gray
$metaRepoUrl = "https://github.com/$RepoOwner/$metaRepo.git"
Push-Location $codingPath
try {
    Invoke-Native git @('ls-remote', $metaRepoUrl, 'HEAD')
    if (-not (Test-Path (Join-Path $codingPath '.git'))) {
        # init + fetch, because git clone refuses a folder that already contains the two repos
        Invoke-Native git @('init')
        Invoke-Native git @('remote', 'add', 'origin', $metaRepoUrl)
        Invoke-Native git @('fetch', 'origin')
        Invoke-Native git @('checkout', '-B', $metaBranch, "origin/$metaBranch")
    } else {
        Invoke-Native git @('pull', '--ff-only', 'origin', $metaBranch)
    }
    # Only fill in missing submodules; updating existing ones would move them off their branch
    foreach ($submodule in @($ProfileRepo, $ModulesRepo)) {
        $submodulePath = Join-Path $codingPath $submodule
        if (-not (Test-Path (Join-Path $submodulePath '.git'))) {
            Invoke-Native git @('submodule', 'update', '--init', '--', $submodule)
            Invoke-Native git @('-C', $submodulePath, 'checkout', $Branch)
        } else {
            Invoke-Native git @('submodule', 'init', '--', $submodule)
        }
    }
    Write-Host "[+] Synced: $metaRepo" -ForegroundColor Green
} catch {
    Write-Host "[!] Could not sync $metaRepo, continuing with separate clones: $_" -ForegroundColor Yellow
}
Pop-Location

# Clone PowerShell Profile
$profileRepoUrl = "https://github.com/$RepoOwner/$ProfileRepo.git"
if (Test-Path (Join-Path $mainProfileRepoPath '.git')) {
    Write-Host "  Updating PowerShell Profile..." -ForegroundColor Gray
    Push-Location $mainProfileRepoPath
    try {
        Invoke-Native git @('pull', 'origin', $Branch)
        Write-Host "[+] Updated: $ProfileRepo" -ForegroundColor Green
    } catch {
        Write-Host "[!] Could not update $ProfileRepo`: $_" -ForegroundColor Yellow
    }
    Pop-Location
} else {
    Write-Host "  Cloning PowerShell Profile..." -ForegroundColor Gray
    try {
        Invoke-Native git @('clone', $profileRepoUrl, $mainProfileRepoPath)
        if ($Branch -ne "main") {
            Push-Location $mainProfileRepoPath
            Invoke-Native git @('checkout', $Branch)
            Pop-Location
        }
        Write-Host "[+] Cloned: $ProfileRepo" -ForegroundColor Green
    } catch {
        Write-Host "[!] Could not clone $ProfileRepo`: $_" -ForegroundColor Yellow
    }
}

# Clone PowerShell Modules
$modulesRepoUrl = "https://github.com/$RepoOwner/$ModulesRepo.git"
if (Test-Path (Join-Path $modulesPath '.git')) {
    Write-Host "  Updating PowerShell Modules..." -ForegroundColor Gray
    Push-Location $modulesPath
    try {
        Invoke-Native git @('pull', 'origin', $Branch)
        Write-Host "[+] Updated: $ModulesRepo" -ForegroundColor Green
    } catch {
        Write-Host "[!] Could not update $ModulesRepo`: $_" -ForegroundColor Yellow
    }
    Pop-Location
} else {
    Write-Host "  Cloning PowerShell Modules..." -ForegroundColor Gray
    try {
        Invoke-Native git @('clone', $modulesRepoUrl, $modulesPath)
        if ($Branch -ne "main") {
            Push-Location $modulesPath
            Invoke-Native git @('checkout', $Branch)
            Pop-Location
        }
        Write-Host "[+] Cloned: $ModulesRepo" -ForegroundColor Green
    } catch {
        Write-Host "[!] Could not clone $ModulesRepo`: $_" -ForegroundColor Yellow
    }
}

# Add custom modules to PSModulePath
Write-Host
Write-Host "[*] Configuring module path..." -ForegroundColor Cyan
$currentPSModulePath = [Environment]::GetEnvironmentVariable("PSModulePath", [EnvironmentVariableTarget]::User)
if ($currentPSModulePath -notlike "*$modulesPath*") {
    try {
        $newPSModulePath = "$modulesPath;$currentPSModulePath"
        [Environment]::SetEnvironmentVariable("PSModulePath", $newPSModulePath, [EnvironmentVariableTarget]::User)
        $env:PSModulePath = "$modulesPath;$env:PSModulePath"
        Write-Host "[+] Added $modulesPath to PSModulePath" -ForegroundColor Green
    } catch {
        Write-Host "[!] Could not update PSModulePath: $_" -ForegroundColor Yellow
    }
} else {
    Write-Host "[+] $modulesPath already in PSModulePath" -ForegroundColor Green
}

# Clean up existing profiles (backed up first). Files that already load this repo's profile are left alone.
Write-Host
Write-Host "[*] Cleaning existing profiles..." -ForegroundColor Cyan
$profileScriptPath = Join-Path $mainProfileRepoPath 'PowerShellProfile.ps1'
$psProfileTargetsToClear = @(
    $PROFILE.AllUsersAllHosts, $PROFILE.AllUsersCurrentHost,
    $PROFILE.CurrentUserAllHosts, $PROFILE.CurrentUserCurrentHost,
    (Join-Path $documentsPath 'WindowsPowerShell\profile.ps1'),
    (Join-Path $documentsPath 'WindowsPowerShell\Microsoft.PowerShell_profile.ps1'),
    (Join-Path $documentsPath 'PowerShell\profile.ps1'),
    (Join-Path $documentsPath 'PowerShell\Microsoft.PowerShell_profile.ps1')
) | Select-Object -Unique

$profileBackupDir = Join-Path $CodingRoot "ProfileBackups\$(Get-Date -Format 'yyyyMMdd-HHmmss')"
foreach ($psTargetToClear in $psProfileTargetsToClear) {
    if (-not (Test-Path $psTargetToClear)) { continue }
    try {
        $existingContent = Get-Content -Path $psTargetToClear -Raw -ErrorAction SilentlyContinue
        if ([string]::IsNullOrWhiteSpace($existingContent)) { continue }
        if ($existingContent -match [regex]::Escape($profileScriptPath)) { continue }

        New-Item -Path $profileBackupDir -ItemType Directory -Force | Out-Null
        $backupName = ($psTargetToClear -replace '[:\\]', '_')
        Copy-Item -Path $psTargetToClear -Destination (Join-Path $profileBackupDir $backupName) -Force
        Set-Content -Path $psTargetToClear -Value "" -Force
        Write-Host "[+] Backed up and cleared: $psTargetToClear" -ForegroundColor Green
    } catch {
        Write-Host "[!] Could not clear $psTargetToClear`: $_" -ForegroundColor Yellow
    }
}
if (Test-Path $profileBackupDir) {
    Write-Host "  Backups: $profileBackupDir" -ForegroundColor Gray
}

# Configure PowerShell Profile
Write-Host
Write-Host "[*] Configuring PowerShell Profile..." -ForegroundColor Cyan
$loaderContent = @"
# Auto-generated profile loader
# Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')

# Load the main PowerShell profile
. "$mainProfileRepoPath\PowerShellProfile.ps1"
"@

foreach ($psTarget in $psProfileTargetsToConfigure) {
    try {
        $targetDir = Split-Path $psTarget -Parent
        if (-not (Test-Path $targetDir)) {
            New-Item -Path $targetDir -ItemType Directory -Force | Out-Null
        }

        Set-Content -Path $psTarget -Value $loaderContent -Force
        Write-Host "[+] Configured profile at: $psTarget" -ForegroundColor Green
    } catch {
        Write-Host "[!] Could not configure profile at $psTarget`: $_" -ForegroundColor Yellow
    }
}

# Import Windows Terminal settings from the cloned profile repo (no network dependency)
Write-Host
Write-Host "[*] Importing Windows Terminal settings..." -ForegroundColor Cyan
$wtSource = Join-Path $mainProfileRepoPath 'WindowsTerminalSettings.json'
$wtTargetDirs = @(
    "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState",
    "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState",
    "$env:LOCALAPPDATA\Microsoft\Windows Terminal"
)
if (Test-Path $wtSource) {
    $wtImported = $false
    foreach ($wtDir in $wtTargetDirs) {
        # Skip Terminal builds that are not installed
        $wtRoot = if ($wtDir -like '*\Packages\*') { Split-Path $wtDir -Parent } else { $wtDir }
        if (-not (Test-Path $wtRoot)) { continue }
        try {
            New-Item -Path $wtDir -ItemType Directory -Force | Out-Null
            $wtDest = Join-Path $wtDir 'settings.json'
            if (Test-Path $wtDest) {
                if ((Get-FileHash $wtDest).Hash -eq (Get-FileHash $wtSource).Hash) {
                    Write-Host "[+] Already current: $wtDest" -ForegroundColor Green
                    $wtImported = $true
                    continue
                }
                Copy-Item -Path $wtDest -Destination "$wtDest.bak-$(Get-Date -Format 'yyyyMMddHHmmss')" -Force
            }
            Copy-Item -Path $wtSource -Destination $wtDest -Force
            Write-Host "[+] Imported Windows Terminal settings to: $wtDest" -ForegroundColor Green
            $wtImported = $true
        } catch {
            Write-Host "[!] Could not import Windows Terminal settings to $wtDir`: $_" -ForegroundColor Yellow
        }
    }
    if (-not $wtImported) {
        Write-Host "[!] Windows Terminal not found; settings not imported" -ForegroundColor Yellow
    }
} else {
    Write-Host "[!] Not found: $wtSource" -ForegroundColor Yellow
}

# Summary
Write-Host
Write-Host "========================================" -ForegroundColor Cyan
Write-Host " Installation Complete!" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Cyan
Write-Host

Write-Host "Profile Location: " -ForegroundColor White -NoNewline
Write-Host $mainProfileRepoPath -ForegroundColor Yellow

Write-Host "Modules Location: " -ForegroundColor White -NoNewline
Write-Host $modulesPath -ForegroundColor Yellow

Write-Host
Write-Host "Next Steps:" -ForegroundColor Cyan
Write-Host "  1. Restart your PowerShell session" -ForegroundColor Gray
Write-Host "  2. Run: " -ForegroundColor Gray -NoNewline
Write-Host ". `$PROFILE" -ForegroundColor Yellow -NoNewline
Write-Host " to load the new profile" -ForegroundColor Gray
Write-Host "  3. Verify modules: " -ForegroundColor Gray -NoNewline
Write-Host "Get-Module -ListAvailable" -ForegroundColor Yellow

if (-not (Get-Command oh-my-posh -ErrorAction SilentlyContinue)) {
    Write-Host
    Write-Host "  Note: If Oh My Posh is not available, restart your terminal or add it to PATH" -ForegroundColor Yellow
}

Write-Host
Write-Host "To update in the future, run this script again!" -ForegroundColor Cyan
Write-Host

# Clean up temp script if it was created
if (-not [string]::IsNullOrEmpty($TempScriptPath) -and (Test-Path $TempScriptPath)) {
    try {
        Remove-Item -Path $TempScriptPath -Force -ErrorAction SilentlyContinue
    }
    catch {
        # Silently ignore cleanup errors
    }
}

Read-Host "Press Enter to exit"
