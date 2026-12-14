# Antigravity (agy) usage for the AI Limits plugin, printed as an `omp usage
# --json` document. It runs `agy usage --json`, which reads agy's own login and
# reports each model group's 5-hour and weekly limits; no model is called.
$ErrorActionPreference = 'Stop'
# Messages follow the plugin's language (AI_LIMITS_LANG, set by the host).
function T([string]$en, [string]$pt) { if ($env:AI_LIMITS_LANG -eq 'pt') { $pt } else { $en } }

function Out-Doc($reports, $disabled) {
	$doc = @{ reports = @($reports); disabledCredentials = @($disabled); generatedAt = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }
	[Console]::Out.Write(($doc | ConvertTo-Json -Depth 10 -Compress))
}

function Out-Problem([string]$cause) {
	Out-Doc @() @(@{ provider = 'google-antigravity'; email = $null; cause = $cause })
	exit 0
}

$agy = (Get-Command agy -ErrorAction SilentlyContinue).Source
if (-not $agy) {
	$fallback = Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe'
	if (Test-Path -LiteralPath $fallback) { $agy = $fallback }
}
if (-not $agy) {
	Out-Doc @() @()
	exit 0
}

try {
	$out = & $agy usage --json 2>$null | Out-String
	$r = $out | ConvertFrom-Json
} catch {
	Out-Problem (T 'agy usage did not answer: run agy login' 'agy usage não respondeu: rode agy login')
}
$groups = $r.command.data.groups
if (-not $groups) { Out-Problem (T 'agy did not report usage: run agy login' 'o agy não informou o uso: rode agy login') }

function Ms([string]$iso) {
	if (-not $iso) { return $null }
	try { return ([DateTimeOffset]::Parse($iso)).ToUnixTimeMilliseconds() } catch { return $null }
}

# Labels end in omp's window words, so the plugin groups each model group's
# windows into one family ("Gemini 5 Hour" and "Gemini Weekly" -> "Gemini").
$windows = @{ '5h' = @('5 Hour', 18000000); 'weekly' = @('Weekly', 604800000) }
$limits = @()
foreach ($g in $groups) {
	$family = ($g.name -replace '\s+[Mm]odels$', '')
	foreach ($b in $g.buckets) {
		# A disabled bucket does not apply now (agy: the weekly limit governs).
		if ($b.disabled -or $null -eq $b.remaining_fraction) { continue }
		$w = $windows[[string]$b.window]
		if (-not $w) { continue }
		$used = [Math]::Max(0.0, [Math]::Min(1.0, 1.0 - [double]$b.remaining_fraction))
		$limit = @{
			id = $b.id
			label = "$family $($w[0])"
			window = @{ id = $b.id; durationMs = $w[1]; resetsAt = (Ms $b.reset_time) }
			amount = @{ usedFraction = $used; unit = 'percent' }
		}
		if ($used -ge 1) { $limit.status = 'exhausted' }
		$limits += $limit
	}
}
if ($limits.Count -eq 0) { Out-Problem (T 'agy did not report usage' 'o agy não informou o uso') }

Out-Doc @(@{ provider = 'google-antigravity'; metadata = @{}; limits = $limits }) @()
