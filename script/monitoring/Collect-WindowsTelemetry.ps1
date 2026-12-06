param(
    [Parameter(Mandatory=$true)]
    [string]$CollectorCode,

    [Parameter(Mandatory=$true)]
    [int]$ConfigurationItemId,

    [Parameter(Mandatory=$true)]
    [string]$OutputFile,

    [string[]]$ServiceNames = @(),

    [switch]$IncludeEvents
)

$ErrorActionPreference = "Stop"

if (Test-Path -LiteralPath $OutputFile) {
    throw "Output file already exists"
}

$Samples = [System.Collections.Generic.List[object]]::new()
$Events = [System.Collections.Generic.List[object]]::new()

function Add-Metric {
    param($Name, $Unit, $Value, $Dimension = "")

    $Samples.Add(@{
        metric_name = $Name
        unit = $Unit
        value = $Value
        dimension = $Dimension
    })
}

$OS = Get-CimInstance Win32_OperatingSystem

$CPU = Get-CimInstance Win32_Processor |
    Measure-Object -Property LoadPercentage -Average

if ($null -ne $CPU.Average) {
    Add-Metric "cpu.utilisation" "percent" (
        [math]::Round($CPU.Average, 4)
    )
}

if ($OS.TotalVisibleMemorySize -gt 0) {
    Add-Metric "memory.utilisation" "percent" (
        [math]::Round(
            100 * (1 - $OS.FreePhysicalMemory /
            $OS.TotalVisibleMemorySize), 4
        )
    )
}

Add-Metric "system.uptime" "seconds" (
    [math]::Max(
        0,
        ((Get-Date) - $OS.LastBootUpTime).TotalSeconds
    )
)

Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" |
    ForEach-Object {
        if ($_.Size -gt 0) {
            Add-Metric "disk.utilisation" "percent" (
                [math]::Round(
                    100 * (1 - $_.FreeSpace / $_.Size), 4
                )
            ) $_.DeviceID

            Add-Metric "disk.free_bytes" "bytes" (
                [decimal]$_.FreeSpace
            ) $_.DeviceID
        }
    }

foreach ($ServiceName in ($ServiceNames | Sort-Object -Unique)) {
    $Service = Get-Service -Name $ServiceName -ErrorAction Stop

    if ($Service.Status -in @("Running", "Stopped")) {
        Add-Metric "service.running" "boolean" (
            [int]($Service.Status -eq "Running")
        ) $Service.Name
    }
}

if ($IncludeEvents) {
    $Start = (Get-Date).AddMinutes(-15)

    $Records = Get-WinEvent -FilterHashtable @{
        LogName = "System"
        StartTime = $Start
        Level = @(1,2,3)
    } -MaxEvents 200 -ErrorAction SilentlyContinue

    foreach ($Record in $Records) {
        $Severity = switch ($Record.Level) {
            1 { "Critical" }
            2 { "Error" }
            3 { "Warning" }
        }

        $Message = [string]$Record.Message

        if ([string]::IsNullOrWhiteSpace($Message)) {
            continue
        }

        if ($Message.Length -gt 10000) {
            $Message = $Message.Substring(0,10000)
        }

        $Events.Add(@{
            source_event_id = [string]$Record.RecordId
            source = [string]$Record.ProviderName
            severity = $Severity
            category = "WindowsSystem"
            message = $Message
            occurred_at = $Record.TimeCreated.ToUniversalTime().ToString("o")
        })
    }
}

$Payload = @{
    schema_version = 1
    platform = "Windows"
    collector_code = $CollectorCode
    execution_id = [guid]::NewGuid().ToString()
    configuration_item_id = $ConfigurationItemId
    observed_at = [datetime]::UtcNow.ToString("o")
    samples = @($Samples.ToArray())
    events = @($Events.ToArray())
}

$JSON = $Payload | ConvertTo-Json -Depth 8

[System.IO.File]::WriteAllText(
    $OutputFile,
    $JSON,
    [System.Text.UTF8Encoding]::new($false)
)

Write-Host "Collected $($Samples.Count) Windows telemetry samples"
Write-Host "Collected $($Events.Count) operational events"
