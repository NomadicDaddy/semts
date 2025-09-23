#
# set-semts.ps1: Applies a Semantic Timestamp to a release artifact.
# Conforms to SemTS v1.0.0 specification.
#
# This script converts a semantic version string into a timestamp and applies
# it to a file's modification time, enabling chronological sorting of releases.
#
# Usage:
#   .\set-semts.ps1 -Version <semver> -File <target-file> [-ReleaseDate <YYYY-MM-DD>] [-Quiet] [-Verbose]
# Examples:
#   .\set-semts.ps1 -Version "v2.3.1" -ReleaseDate 2025-09-23 -File my-app.dist
#   .\set-semts.ps1 -Version "v2.3.1-rc.2" -ReleaseDate 2025-09-23 -File my-app.dist
#   .\set-semts.ps1 -Version "1.0.0-alpha.1+build.123" -ReleaseDate 2025-09-23 -File my-app.dist -Quiet

[CmdletBinding()]
param(
	[Parameter(Mandatory = $true, Position = 0)]
	[string]$Version,
	[Parameter(Mandatory = $false, Position = 1)]
	[datetime]$ReleaseDate = (Get-Date).ToUniversalTime(),
	[Parameter(Mandatory = $true, Position = 2)]
	[string]$File,
	[Parameter(Mandatory = $false, Position = 3)]
	[switch]$Quiet = $false
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Show-Usage {
	Write-Host 'Usage:' -ForegroundColor Yellow
	Write-Host '  .\set-semts.ps1 -Version <semver> -File <path> [-ReleaseDate <YYYY-MM-DD>] [-Quiet] [-Verbose]' -ForegroundColor Yellow
	Write-Host ''
	Write-Host 'Applies a Semantic Timestamp (SemTS) to a file based on semantic version.' -ForegroundColor Gray
	Write-Host ''
	Write-Host 'Examples:' -ForegroundColor Gray
	Write-Host '  .\set-semts.ps1 -Version "v2.3.1" -File my-app.dist -ReleaseDate 2025-09-23' -ForegroundColor Gray
	Write-Host '  .\set-semts.ps1 -Version "v2.3.1-rc.2" -File my-app.dist -ReleaseDate 2025-09-23 -Verbose' -ForegroundColor Gray
	Write-Host '  .\set-semts.ps1 -Version "1.0.0-alpha.1+build.123" -File my-app.dist -ReleaseDate 2025-09-23 -Quiet' -ForegroundColor Gray
	Write-Host ''
	Write-Host 'Notes:' -ForegroundColor Gray
	Write-Host '  - Output is a single summary line unless -Quiet is specified.' -ForegroundColor Gray
	Write-Host '  - Use -Verbose to see detailed parsing and verification output.' -ForegroundColor Gray
	Write-Host '  - Supported pre-release tags: alpha, beta, rc' -ForegroundColor Gray
}

function Write-Error-Exit {
	param([string]$Message, [int]$ExitCode = 1)
	Write-Error $Message
	exit $ExitCode
}

if (-not (Test-Path $File)) {
	Write-Error-Exit "Error: File '$File' does not exist."
}

Write-Verbose "Processing version: $Version"
Write-Verbose "Target file: $File"

# --- Parse the SemVer string ---
# Remove leading 'v' and build metadata (+anything)
$VersionClean = $Version -replace '^v', '' -replace '\+.*', ''
Write-Verbose "Cleaned version: $VersionClean"

# Split core version from pre-release part
$VersionParts = $VersionClean -split '-', 2
$CoreVersion = $VersionParts[0]
$PreRelease = if ($VersionParts.Length -gt 1) { $VersionParts[1] } else { '' }

# Split core into major/minor/patch
$CoreParts = $CoreVersion -split '\.'
$Major = if ($CoreParts.Length -gt 0) { $CoreParts[0] } else { '0' }
$Minor = if ($CoreParts.Length -gt 1) { $CoreParts[1] } else { '0' }
$Patch = if ($CoreParts.Length -gt 2) { $CoreParts[2] } else { '0' }

# Handle pre-release parsing
$Tag = ''
$TagNum = 0
if ($PreRelease) {
	$PreParts = $PreRelease -split '\.'
	$Tag = $PreParts[0]
	$TagNum = if ($PreParts.Length -gt 1) { [int]$PreParts[1] } else { 0 }
}

# Validate numeric values
try {
	$Major = [int]$Major
	$Minor = [int]$Minor
	$Patch = [int]$Patch
	$TagNum = [int]$TagNum
} catch {
	Write-Error-Exit 'Error: Invalid version format. Major, minor, and patch must be numeric.'
}

# Check for overflow (max 23:59:59)
if ($Major -gt 23 -or $Minor -gt 59 -or $Patch -gt 59) {
	Write-Error-Exit 'Error: Version numbers too large for timestamp format (max: 23.59.59).'
}

if ($Tag) {
	# Enforce pre-release number bounds per spec (0-99 inclusive)
	if ($TagNum -lt 0 -or $TagNum -gt 99) {
		Write-Error-Exit 'Error: Pre-release number must be between 0 and 99.'
	}
}

Write-Verbose 'Parsed version components:'
Write-Verbose "  Major: $Major, Minor: $Minor, Patch: $Patch"
Write-Verbose "  Pre-release tag: $(if ($Tag) { $Tag } else { 'none' }), Number: $TagNum"

# --- Convert version to timestamp components ---
$HH = $Major.ToString('00')
$MM = $Minor.ToString('00')
$SS = $Patch.ToString('00')

# --- Determine millisecond value from pre-release tag ---
$MS = '999'  # Default for final release per spec
if ($Tag) {
	$Base = switch ($Tag) {
		'alpha' { 100 }
		'beta' { 200 }
		'rc' { 300 }
		default {
			Write-Warning "Unknown pre-release tag '$Tag'. Using base 900."
			900
		}
	}
	$MSVal = $Base + $TagNum
	$MS = $MSVal.ToString('000')
}

# --- Generate timestamp (using UTC for consistency) ---
$Date = $ReleaseDate.ToUniversalTime().ToString('yyyy-MM-dd')
$TimeString = "${HH}:${MM}:${SS}.${MS}"
$Timestamp = "${Date} ${TimeString}"

Write-Verbose ''
Write-Verbose 'Applying SemTS timestamp:'
Write-Verbose "  Version: $VersionClean"
Write-Verbose "  Timestamp: $Timestamp UTC"
Write-Verbose "  Target: $File"

# Apply timestamp
try {
	# Create DateTime object from timestamp
	$DateTimeString = "${Date}T${HH}:${MM}:${SS}.${MS}Z"
	$DateTime = [DateTime]::Parse($DateTimeString, $null, [System.Globalization.DateTimeStyles]::RoundtripKind)

	# Set file timestamps
	$FileItem = Get-Item $File
	$FileItem.LastWriteTimeUtc = $DateTime
	$FileItem.CreationTimeUtc = $DateTime

	Write-Verbose '✓ Timestamp applied successfully!'
} catch {
	Write-Error-Exit "Error: Failed to set timestamp. $_"
}

# Verification
Write-Verbose 'Verification:'
$FileInfo = Get-Item $File
Write-Verbose "  File: $($FileInfo.Name)"
Write-Verbose "  Modified (UTC): $($FileInfo.LastWriteTimeUtc.ToString('yyyy-MM-dd HH:mm:ss.fff')) UTC"
Write-Verbose "  Created (UTC):  $($FileInfo.CreationTimeUtc.ToString('yyyy-MM-dd HH:mm:ss.fff')) UTC"

Write-Verbose 'SemTS mapping summary:'
$PreReleaseDisplay = if ($PreRelease) { "-$PreRelease" } else { '' }
Write-Verbose "  ${Major}.${Minor}.${Patch}${PreReleaseDisplay} → ${HH}:${MM}:${SS}.${MS}"

if (-not $Quiet) {
	Write-Output "$($FileInfo.Name): ${Major}.${Minor}.${Patch}${PreReleaseDisplay} → ${HH}:${MM}:${SS}.${MS} → $($FileInfo.CreationTimeUtc.ToString('yyyy-MM-dd HH:mm:ss.fff')) UTC"
}
