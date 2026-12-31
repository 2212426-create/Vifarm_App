[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$reportRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$reportInput = Join-Path $reportRoot '32_BaoCao_HocThuat_DoiChieuPhanBien.docx'
$reportOutput = Join-Path $reportRoot '32_BaoCao_HocThuat_DoiChieuPhanBien_CapNhatMucLuc.docx'
$reportEvidence = Join-Path $reportRoot 'docs\report-review\word-fields-update.json'
$reportApp = $null
$reportDoc = $null
$reportSaved = $false

try {
    if (-not (Test-Path -LiteralPath $reportInput -PathType Leaf)) {
        throw "Report not found: $reportInput"
    }
    $reportApp = New-Object -ComObject Word.Application
    $reportApp.Visible = $false
    $reportApp.DisplayAlerts = 0
    # Disable document macros. This script only updates fields in the report copy.
    $reportApp.AutomationSecurity = 3
    $reportDoc = $reportApp.Documents.Open($reportInput, $false, $false)
    if ($reportDoc.ReadOnly) { throw 'Word opened the report read-only. Close its existing Word window and retry.' }
    if (-not $reportDoc.Bookmarks.Exists('vf_report_body')) {
        throw 'Expected body bookmark is missing; refusing to regenerate a TOC that includes the attached outline.'
    }
    if ($reportDoc.TablesOfContents.Count -ne 1) { throw 'Expected exactly one table of contents.' }
    $reportFormat = 12 # wdFormatXMLDocument
    $reportDoc.SaveAs2([ref]$reportOutput, [ref]$reportFormat)
    [void]$reportDoc.Fields.Update()
    foreach ($reportStory in $reportDoc.StoryRanges) {
        $reportRange = $reportStory
        while ($null -ne $reportRange) {
            [void]$reportRange.Fields.Update()
            $reportRange = $reportRange.NextStoryRange
        }
    }
    $reportDoc.Repaginate()
    $reportDoc.TablesOfContents.Item(1).Update()
    $reportDoc.Repaginate()
    $reportDoc.TablesOfContents.Item(1).UpdatePageNumbers()
    $reportDoc.Repaginate()
    $reportDoc.TablesOfContents.Item(1).UpdatePageNumbers()
    $reportTocText = $reportDoc.TablesOfContents.Item(1).Range.Text
    if ($reportTocText -notmatch '\t\d+\s*(\r|$)') {
        throw 'No numeric page references found in the updated TOC.'
    }
    $reportPages = $reportDoc.ComputeStatistics(2) # wdStatisticPages
    $reportDoc.Save()
    $reportSaved = $true
    $reportWordVersion = $reportApp.Version
    $reportDoc.Close(0)
    [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($reportDoc)
    $reportDoc = $null
    $reportHash = (Get-FileHash -LiteralPath $reportOutput -Algorithm SHA256).Hash
    [ordered]@{
        executedAt = [DateTime]::UtcNow.ToString('o')
        output = [IO.Path]::GetFileName($reportOutput)
        sha256 = $reportHash
        wordVersion = $reportWordVersion
        pages = $reportPages
        tocUpdatedInWord = $true
        pageNumbersUpdatedInWord = $true
        visualPaginationReviewed = $false
    } | ConvertTo-Json | Set-Content -LiteralPath $reportEvidence -Encoding UTF8
    Write-Output "Updated in Word: $reportOutput"
    Write-Output "Pages: $reportPages. Please inspect page breaks and table layout in this copy."
} catch {
    Write-Error -ErrorAction Continue ("Word update failed: " + $_.Exception.Message)
    if (-not $reportSaved) { Write-Output 'No successful field update is claimed. Run this script in your normal Windows desktop session with Microsoft Word installed.' }
    exit 1
} finally {
    if ($null -ne $reportDoc) {
        $reportDoc.Close(0)
        [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($reportDoc)
    }
    if ($null -ne $reportApp) {
        $reportApp.Quit()
        [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($reportApp)
    }
}
