<#
.SYNOPSIS
  Biblioteca comum dos scripts de provisionamento do lab de AD.
.DESCRIPTION
  Padrões obrigatórios para todas as fases:
   - Log estruturado SEM segredos (nunca logar senha, hash, SAS, flag).
   - Idempotência por marcador de fase (reexecutar não duplica nem troca seed).
   - Valores do cenário derivados DETERMINISTICAMENTE da seed (mesmo seed => mesmo lab).
   - Retry com backoff para operações transitórias.
#>

$script:LabRoot  = 'C:\LabProvision'
$script:StateDir = 'C:\LabProvision\state'
$script:LogDir   = 'C:\LabProvision\logs'

function Initialize-LabPaths {
  foreach ($d in @($script:LabRoot, $script:StateDir, $script:LogDir)) {
    if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
  }
}

function Write-LabLog {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory)][string]$Message,
    [ValidateSet('INFO', 'WARN', 'ERROR')][string]$Level = 'INFO',
    [string]$Phase = 'geral'
  )
  Initialize-LabPaths
  $line = '{0} [{1}] ({2}) {3}' -f (Get-Date -Format o), $Level, $Phase, $Message
  $line | Tee-Object -FilePath (Join-Path $script:LogDir "$Phase.log") -Append
  # Nunca passar senha/hash/SAS para cá; registrar apenas nomes e estados.
}

function Test-PhaseComplete {
  param([Parameter(Mandatory)][string]$Phase)
  Test-Path (Join-Path $script:StateDir "$Phase.done")
}

function Set-PhaseComplete {
  param([Parameter(Mandatory)][string]$Phase)
  Initialize-LabPaths
  (Get-Date -Format o) | Set-Content -Path (Join-Path $script:StateDir "$Phase.done")
}

function Invoke-WithRetry {
  param(
    [Parameter(Mandatory)][scriptblock]$Script,
    [int]$MaxAttempts = 5,
    [int]$BaseDelaySeconds = 5
  )
  for ($i = 1; $i -le $MaxAttempts; $i++) {
    try { return & $Script }
    catch {
      if ($i -eq $MaxAttempts) { throw }
      $delay = [math]::Min(60, $BaseDelaySeconds * [math]::Pow(2, $i - 1)) + (Get-Random -Max 3)
      Write-LabLog -Level WARN -Message "Tentativa $i falhou; aguardando ${delay}s."
      Start-Sleep -Seconds $delay
    }
  }
}

function Get-SeedBytes {
  <# Deriva bytes determinísticos de (seed + label) via SHA256. Base para escolher
     nomes, descrições e índices de senha da rockyou sem aleatoriedade real. #>
  param(
    [Parameter(Mandatory)][string]$Seed,
    [Parameter(Mandatory)][string]$Label
  )
  $sha = [System.Security.Cryptography.SHA256]::Create()
  $bytes = [System.Text.Encoding]::UTF8.GetBytes("$Seed::$Label")
  return $sha.ComputeHash($bytes)
}

function Get-SeededInt {
  param(
    [Parameter(Mandatory)][string]$Seed,
    [Parameter(Mandatory)][string]$Label,
    [Parameter(Mandatory)][int]$Max   # exclusivo
  )
  $b = Get-SeedBytes -Seed $Seed -Label $Label
  $v = [System.BitConverter]::ToUInt32($b, 0)
  return [int]($v % [uint32]$Max)
}

function Assert-Precondition {
  param([Parameter(Mandatory)][bool]$Condition, [Parameter(Mandatory)][string]$Message)
  if (-not $Condition) { Write-LabLog -Level ERROR -Message "Pré-condição falhou: $Message"; throw $Message }
}

Export-ModuleMember -Function Initialize-LabPaths, Write-LabLog, Test-PhaseComplete,
Set-PhaseComplete, Invoke-WithRetry, Get-SeedBytes, Get-SeededInt, Assert-Precondition
