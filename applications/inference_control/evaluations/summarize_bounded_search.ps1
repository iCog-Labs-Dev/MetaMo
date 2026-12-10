param([string]$ResultsDirectory = (Join-Path $PSScriptRoot 'results'))
$ErrorActionPreference = 'Stop'
$raw = Get-Content (Join-Path $ResultsDirectory 'bounded_search_results.txt') -Raw
if ($raw -match 'ERROR|validationError|partial ') { throw 'Benchmark contains an evaluation error.' }
$pattern = '\(boundedSearchRow (?<mode>\w+) (?<family>\w+) (?<size>\d+) (?<order>\w+) \(scalingResult (?<status>\w+) (?<quality>\w+) (?<steps>\d+) (?<cost>[\d.]+) (?<answer>.*?)\) \(inferenceSearchWork (?<pairs>\d+) (?<proposals>\d+) (?<peak>\d+) (?<truncated>\d+)\)\)'
$profiles = @([regex]::Matches($raw, $pattern) | ForEach-Object {
    [pscustomobject]@{
        mode = $_.Groups['mode'].Value; family = $_.Groups['family'].Value
        size = [int]$_.Groups['size'].Value; order = $_.Groups['order'].Value
        status = $_.Groups['status'].Value; quality = $_.Groups['quality'].Value
        applications = [int]$_.Groups['steps'].Value; estimatedCost = $_.Groups['cost'].Value
        answer = $_.Groups['answer'].Value; pairChecks = [int]$_.Groups['pairs'].Value
        proposals = [int]$_.Groups['proposals'].Value; peakCandidates = [int]$_.Groups['peak'].Value
        truncatedBatches = [int]$_.Groups['truncated'].Value
    }
})
if ($profiles.Count -ne 64) { throw "Expected 64 scaling rows, found $($profiles.Count)." }
foreach ($row in $profiles) {
    if ($row.mode -eq 'bounded' -and ($row.pairChecks -gt 512 -or $row.peakCandidates -gt 16)) { throw 'Bounded limits exceeded.' }
    if ($row.mode -eq 'tight' -and ($row.pairChecks -gt 64 -or $row.peakCandidates -gt 1)) { throw 'Tight limits exceeded.' }
}
$profiles | Export-Csv (Join-Path $ResultsDirectory 'bounded_search_scaling.csv') -NoTypeInformation
$qualityPattern = '\(boundedSearchQuality (\w+) (\w+) (\w+) ([\d.]+) \(inferenceQualityOutcome (\w+) ([\d.eE+-]+) ([\d.eE+-]+) (\w+) (\d+) ([\d.]+)\)\)'
$quality = @([regex]::Matches($raw, $qualityPattern) | ForEach-Object {
    [pscustomobject]@{
        mode = $_.Groups[1].Value; fixture = $_.Groups[2].Value; order = $_.Groups[3].Value
        threshold = $_.Groups[4].Value; status = $_.Groups[5].Value; strength = $_.Groups[6].Value
        confidence = $_.Groups[7].Value; quality = $_.Groups[8].Value
        applications = [int]$_.Groups[9].Value; estimatedCost = $_.Groups[10].Value
    }
})
if ($quality.Count -ne 160) { throw "Expected 160 quality rows, found $($quality.Count)." }
$quality | Export-Csv (Join-Path $ResultsDirectory 'bounded_search_quality.csv') -NoTypeInformation
$quality | Group-Object mode | ForEach-Object {
    [pscustomobject]@{
        mode = $_.Name; settings = $_.Count
        correct = @($_.Group | Where-Object quality -eq correct).Count
        incorrect = @($_.Group | Where-Object quality -eq incorrect).Count
        unanswered = @($_.Group | Where-Object quality -eq unanswered).Count
    }
} | Export-Csv (Join-Path $ResultsDirectory 'bounded_search_quality_summary.csv') -NoTypeInformation

$runtimeDirectory = Join-Path $ResultsDirectory 'bounded_runtime'
$timings = @(Import-Csv (Join-Path $runtimeDirectory 'timings.csv'))
$repeats = @($timings | Where-Object mode -eq startup).Count
if ($repeats -lt 1 -or $timings.Count -ne 9*$repeats -or @($timings | Where-Object status -ne ok).Count) { throw 'Incomplete or unsuccessful timing runs.' }
$output = Get-Content (Join-Path $runtimeDirectory 'outputs.txt') -Raw
$timedResults = [regex]::Matches($output, 'RUN\|(exhaustive|bounded)\|(\w+)\|(\d+)\|(\w+)\|(\d+)\r?\n.*?(\(scalingResult[^\r\n]+)', 'Singleline')
if ($timedResults.Count -ne 8*$repeats) { throw 'Missing timed reasoning outputs.' }
foreach ($match in $timedResults) {
    $reference = @($profiles | Where-Object {
        $_.mode -eq $match.Groups[1].Value -and $_.family -eq $match.Groups[2].Value -and
        $_.size -eq [int]$match.Groups[3].Value -and $_.order -eq $match.Groups[4].Value
    })
    if ($reference.Count -ne 1) { throw 'Ambiguous timing reference.' }
    $r = $reference[0]
    $expected = "(scalingResult $($r.status) $($r.quality) $($r.applications) $($r.estimatedCost) $($r.answer))"
    if ($match.Groups[6].Value.Trim() -ne $expected) { throw "Timed result mismatch: $expected" }
}
function getMedian($values) {
    ($values[[int][math]::Floor(($values.Count-1)/2)] + $values[[int][math]::Floor($values.Count/2)]) / 2
}
$timings | Group-Object mode,family,size,order | ForEach-Object {
    $rows = $_.Group; $first = $rows[0]
    $wall = @($rows | ForEach-Object { [double]::Parse($_.wallSeconds, [cultureinfo]::InvariantCulture) } | Sort-Object)
    $cpu = @($rows | ForEach-Object {
        [double]::Parse($_.userSeconds, [cultureinfo]::InvariantCulture) +
        [double]::Parse($_.systemSeconds, [cultureinfo]::InvariantCulture)
    } | Sort-Object)
    $rss = @($rows | ForEach-Object { [int]$_.peakRssKiB } | Sort-Object)
    [pscustomobject]@{
        mode = $first.mode; family = $first.family; size = $first.size; order = $first.order
        runs = $rows.Count; medianWallSeconds = getMedian $wall; minWallSeconds = $wall[0]; maxWallSeconds = $wall[-1]
        medianCpuSeconds = getMedian $cpu; medianPeakRssKiB = getMedian $rss
    }
} | Export-Csv (Join-Path $runtimeDirectory 'summary.csv') -NoTypeInformation
Write-Output 'Validated scaling limits, quality rows, and timed results; saved CSV summaries.'
