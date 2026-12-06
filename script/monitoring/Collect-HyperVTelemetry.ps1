param(
    [Parameter(Mandatory=$true)]
    [string]$CollectorCode,

    [Parameter(Mandatory=$true)]
    [int]$ConfigurationItemId,

    [Parameter(Mandatory=$true)]
    [string]$OutputFile
)

$ErrorActionPreference = "Stop"

if (Test-Path -LiteralPath $OutputFile) {
    throw "Output file already exists"
}

Import-Module Hyper-V -ErrorAction Stop

$Samples = [System.Collections.Generic.List[object]]::new()
$VMs = @(Get-VM)

$Samples.Add(@{
    metric_name = "vm.count"
    unit = "count"
    value = $VMs.Count
    dimension = ""
})

foreach ($VM in $VMs) {
    $Identity = $VM.Id.ToString()

    if ($VM.State -in @("Running", "Off")) {
        $Samples.Add(@{
            metric_name = "vm.running"
            unit = "boolean"
            value = [int]($VM.State -eq "Running")
            dimension = $Identity
        })
    }

    if ($VM.State -eq "Running") {
        $Samples.Add(@{
            metric_name = "vm.cpu.utilisation"
            unit = "percent"
            value = [int]$VM.CPUUsage
            dimension = $Identity
        })

        $Samples.Add(@{
            metric_name = "vm.memory_bytes"
            unit = "bytes"
            value = [decimal]$VM.MemoryAssigned
            dimension = $Identity
        })
    }
}

$Payload = @{
    schema_version = 1
    platform = "HyperV"
    collector_code = $CollectorCode
    execution_id = [guid]::NewGuid().ToString()
    configuration_item_id = $ConfigurationItemId
    observed_at = [datetime]::UtcNow.ToString("o")
    samples = @($Samples.ToArray())
    events = @()
}

[System.IO.File]::WriteAllText(
    $OutputFile,
    ($Payload | ConvertTo-Json -Depth 8),
    [System.Text.UTF8Encoding]::new($false)
)

Write-Host "Collected $($Samples.Count) Hyper-V telemetry samples"
