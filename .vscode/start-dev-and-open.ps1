param([switch]$NoBrowser)
$ErrorActionPreference = 'Stop'

$localPort = 5173
$localUrl = 'http://127.0.0.1:5173/'
$localRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$launchMutex = [Threading.Mutex]::new($false, 'Local\VPC-local-server-5173')
$ownsLaunchMutex = $false
try {
    try { $ownsLaunchMutex = $launchMutex.WaitOne(0) }
    catch [Threading.AbandonedMutexException] { $ownsLaunchMutex = $true }
    $listeners = @(Get-NetTCPConnection -LocalPort $localPort -State Listen -ErrorAction SilentlyContinue)
    if ($listeners.Count -gt 0) {
        foreach ($listener in $listeners) {
            $current = Get-CimInstance Win32_Process -Filter "ProcessId = $($listener.OwningProcess)"
            $belongsToProject = $false
            for ($depth = 0; $current -and $depth -lt 12; $depth++) {
                if ($current.CommandLine -and $current.CommandLine.IndexOf($localRoot, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $belongsToProject = $true; break }
                $current = Get-CimInstance Win32_Process -Filter "ProcessId = $($current.ParentProcessId)" -ErrorAction SilentlyContinue
            }
            if (-not $belongsToProject) { throw "Porta $localPort ocupada por outro processo. Nenhum processo foi encerrado." }
        }
        Invoke-WebRequest -Uri $localUrl -UseBasicParsing -TimeoutSec 10 | Out-Null
        Write-Host "VPC_READY Servidor existente reutilizado: $localUrl"
        if (-not $NoBrowser) { Start-Process $localUrl }
        exit 0
    }
    if (-not $ownsLaunchMutex) { throw 'Esta aplicacao ja esta iniciando em outro terminal. Aguarde a inicializacao.' }
$ErrorActionPreference = 'Stop'
$siteDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\site'))
Set-Location -LiteralPath $siteDir
$browserJob = $null
try {
    if (-not $NoBrowser) {
        $browserJob = Start-Job -ArgumentList $localUrl -ScriptBlock {
            param($url)
            $deadline = [DateTime]::UtcNow.AddSeconds(120)
            while ([DateTime]::UtcNow -lt $deadline) {
                try {
                    $response = Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 2
                    if ($response.StatusCode -eq 200) { Start-Process $url; return }
                } catch {}
                Start-Sleep -Milliseconds 500
            }
            throw 'Servidor institucional nao respondeu em 120 segundos.'
        }
    }
    & npm.cmd run dev
    exit $LASTEXITCODE
} finally {
    if ($browserJob) { Stop-Job $browserJob; Remove-Job $browserJob -Force }
}

} finally {
    if ($ownsLaunchMutex) { $launchMutex.ReleaseMutex() }
    $launchMutex.Dispose()
}
