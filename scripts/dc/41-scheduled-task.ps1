<#
.SYNOPSIS  Cria a tarefa agendada no DC que executa o sync.ps1 compartilhado no próprio DC como DA (B5).
.DESCRIPTION
  A conta executora (U_TASK_DA) é derivada do mesmo modelo/seed; a senha nunca é logada.
  Ação não-interativa com ExecutionPolicy Bypass sobre caminho UNC. Idempotente.
#>
param(
  [Parameter(Mandatory)][string]$Seed,
  [int]$IntervalMinutes
)
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
Import-Module "$PSScriptRoot\..\lib\scenario.psm1" -Force
Import-Module ActiveDirectory
$phase = 'dc-task'
if (Test-PhaseComplete $phase) { Write-LabLog -Phase $phase 'Tarefa já criada; nada a fazer.'; return }
$ErrorActionPreference = 'Stop'

$domain = Get-ADDomain
$model = Get-ScenarioModel -Seed $Seed -DomainName $domain.DNSRoot
$proofDir = $model.Task.ProofPath
if (-not (Test-Path $proofDir)) { New-Item -ItemType Directory -Path $proofDir -Force | Out-Null }
icacls $proofDir /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Falha ao proteger $proofDir" }
if (-not $IntervalMinutes) { $IntervalMinutes = $model.Task.IntervalMinutes }

$taskUser = '{0}\{1}' -f $domain.NetBIOSName, $model.Users[$model.Task.RunAsLogical].Sam
$taskPass = $model.Users[$model.Task.RunAsLogical].Password
$scriptUnc = $model.Task.ScriptUnc
Write-LabLog -Phase $phase "Registrando tarefa '$($model.Task.Name)' (intervalo ${IntervalMinutes}min) -> $scriptUnc"

$action = New-ScheduledTaskAction -Execute 'powershell.exe' `
  -Argument "-ExecutionPolicy Bypass -NonInteractive -WindowStyle Hidden -File `"$scriptUnc`""
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) `
  -RepetitionInterval (New-TimeSpan -Minutes $IntervalMinutes)
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable

Register-ScheduledTask -TaskName $model.Task.Name -Action $action -Trigger $trigger -Settings $settings `
  -User $taskUser -Password $taskPass -RunLevel Highest -Force | Out-Null

Set-PhaseComplete $phase
Write-LabLog -Phase $phase 'Tarefa agendada criada (validar após reboot).'
