param(
    [string]$resultsDirectory = "$PSScriptRoot/results/scaling_runtime",
    [string]$profilePath = "$PSScriptRoot/results/scaling_profiles.txt"
)

$ErrorActionPreference = 'Stop'
$INVARIANT_CULTURE = [Globalization.CultureInfo]::InvariantCulture

function getNumber([string]$value) {
    [double]::Parse($value, $INVARIANT_CULTURE)
}

function getMedian([double[]]$values) {
    $sorted = @($values | Sort-Object)
    if (-not $sorted.Count) { throw 'Cannot summarize an empty sample' }
    $middle = [int][Math]::Floor($sorted.Count / 2)
    if ($sorted.Count % 2) { return $sorted[$middle] }
    ($sorted[$middle - 1] + $sorted[$middle]) / 2
}

$profileText = Get-Content -LiteralPath $profilePath -Raw
$expectedProfiles = [int][regex]::Match($profileText, '\(settings (\d+)\)').Groups[1].Value
$pattern = '\(scalingProfile (\w+) (\d+) (\w+) (\w+) (\d+) \(scalingResult (\w+) (\w+) (\d+) ([^ ]+) (\(\)|\(\(stv [^()]+\) \([^()]*\)\))\) (\d+) (\d+) (\d+) (\d+)\)'
$profiles = @{}
foreach ($match in [regex]::Matches($profileText, $pattern)) {
    $g = $match.Groups
    $key = $g[1].Value, $g[2].Value, $g[3].Value, $g[4].Value -join '|'
    if ($profiles.ContainsKey($key)) { throw "Duplicate profile: $key" }
    $profiles[$key] = [pscustomobject]@{
        family = $g[1].Value; size = [int]$g[2].Value; order = $g[3].Value
        policy = $g[4].Value; initialBeliefs = [int]$g[5].Value
        answerStatus = $g[6].Value; quality = $g[7].Value
        applications = [int]$g[8].Value; estimatedCost = getNumber $g[9].Value
        answer = $g[10].Value; pairChecks = [int]$g[11].Value
        freshProposals = [int]$g[12].Value; peakProposals = [int]$g[13].Value
        finalBeliefs = [int]$g[14].Value
    }
}
if ($expectedProfiles -eq 0 -or $profiles.Count -ne $expectedProfiles) { throw 'Missing or malformed profiles' }

$environment = Get-Content -LiteralPath "$resultsDirectory/environment.txt" -Raw
$repeats = [int][regex]::Match($environment, '(?m)^Repeats: (\d+)').Groups[1].Value
$timings = @(Import-Csv -LiteralPath "$resultsDirectory/timings.csv")
if (@($timings | Where-Object { $_.status -ne 'ok' -or $_.exitCode -ne '0' }).Count) {
    throw 'Some timed runs failed; inspect timings.csv and logs'
}
$startup = @($timings | Where-Object kind -eq 'startup')
$reasoning = @($timings | Where-Object kind -eq 'reasoning')
if ($repeats -lt 1 -or $startup.Count -ne $repeats -or $reasoning.Count -ne $profiles.Count * $repeats) {
    throw 'The complete timing grid is required'
}
$startupWall = @($startup | ForEach-Object { getNumber $_.wallSeconds })
$startupMedian = getMedian $startupWall
$startupCpu = @($startup | ForEach-Object { (getNumber $_.userSeconds) + (getNumber $_.systemSeconds) })
$startupRss = @($startup | ForEach-Object { getNumber $_.peakRssKiB })

$observed = @{}
$currentRun = $null
foreach ($line in Get-Content -LiteralPath "$resultsDirectory/outputs.txt") {
    if ($line.StartsWith('RUN|')) { $currentRun = $line.Split('|'); continue }
    if ($line.StartsWith('(scalingResult ')) {
        if ($null -eq $currentRun -or $currentRun[1] -ne 'reasoning') { throw 'Unexpected timed result' }
        $key = $currentRun[2..5] -join '|'
        if (-not $profiles.ContainsKey($key)) { throw "Unexpected setting: $key" }
        $caseProfile = $profiles[$key]
        $result = [regex]::Match($line, '^\(scalingResult (\w+) (\w+) (\d+) ([^ ]+) (.*)\)$')
        if (-not $result.Success -or $result.Groups[1].Value -ne $caseProfile.answerStatus -or
            $result.Groups[2].Value -ne $caseProfile.quality -or
            [int]$result.Groups[3].Value -ne $caseProfile.applications -or
            (getNumber $result.Groups[4].Value) -ne $caseProfile.estimatedCost -or
            $result.Groups[5].Value -ne $caseProfile.answer) { throw "Profile mismatch: $key" }
        $runKey = "$key|$($currentRun[6])"
        if ($observed.ContainsKey($runKey)) { throw "Duplicate timed output: $runKey" }
        $observed[$runKey] = $true
    }
}
if ($observed.Count -ne $reasoning.Count) { throw 'Timed outputs missing' }

$summary = foreach ($key in ($profiles.Keys | Sort-Object)) {
    $caseProfile = $profiles[$key]
    $runs = @($reasoning | Where-Object {
        ($_.family, $_.size, $_.order, $_.policy -join '|') -eq $key
    })
    if ($runs.Count -ne $repeats -or @($runs.repeat | Sort-Object -Unique).Count -ne $repeats) {
        throw "Timing repeats missing: $key"
    }
    foreach ($run in $runs) {
        if (-not $observed.ContainsKey("$key|$($run.repeat)")) { throw "Output missing: $key" }
    }
    $wall = @($runs | ForEach-Object { getNumber $_.wallSeconds })
    $cpu = @($runs | ForEach-Object { (getNumber $_.userSeconds) + (getNumber $_.systemSeconds) })
    $rss = @($runs | ForEach-Object { getNumber $_.peakRssKiB })
    [pscustomobject]@{
        family = $caseProfile.family; size = $caseProfile.size; order = $caseProfile.order; policy = $caseProfile.policy
        samples = $repeats; initialBeliefs = $caseProfile.initialBeliefs
        answerStatus = $caseProfile.answerStatus; quality = $caseProfile.quality
        applications = $caseProfile.applications; estimatedCost = $caseProfile.estimatedCost
        pairChecks = $caseProfile.pairChecks; freshProposals = $caseProfile.freshProposals
        peakProposals = $caseProfile.peakProposals; finalBeliefs = $caseProfile.finalBeliefs
        medianWallSeconds = getMedian $wall
        minWallSeconds = ($wall | Measure-Object -Minimum).Minimum
        maxWallSeconds = ($wall | Measure-Object -Maximum).Maximum
        medianCpuSeconds = getMedian $cpu
        medianPeakRssKiB = getMedian $rss
        minPeakRssKiB = ($rss | Measure-Object -Minimum).Minimum
        maxPeakRssKiB = ($rss | Measure-Object -Maximum).Maximum
        startupWallMedianSeconds = $startupMedian
        wallMinusStartupSeconds = (getMedian $wall) - $startupMedian
    }
}
$summary | Export-Csv -LiteralPath "$resultsDirectory/summary.csv" -NoTypeInformation -Encoding UTF8
[pscustomobject]@{
    samples = $repeats; medianWallSeconds = $startupMedian
    minWallSeconds = ($startupWall | Measure-Object -Minimum).Minimum
    maxWallSeconds = ($startupWall | Measure-Object -Maximum).Maximum
    medianCpuSeconds = getMedian $startupCpu
    medianPeakRssKiB = getMedian $startupRss
    minPeakRssKiB = ($startupRss | Measure-Object -Minimum).Minimum
    maxPeakRssKiB = ($startupRss | Measure-Object -Maximum).Maximum
} | Export-Csv -LiteralPath "$resultsDirectory/startup_summary.csv" -NoTypeInformation -Encoding UTF8
Write-Output "Verified $($reasoning.Count) timed outputs against $($profiles.Count) profiles; saved summary.csv and startup_summary.csv."
