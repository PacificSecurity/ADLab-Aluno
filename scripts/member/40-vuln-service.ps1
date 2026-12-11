<#
.SYNOPSIS  Serviço local vulnerável (privesc) + 2º serviço sob U_SERVICO (loot por LSA secrets).
.DESCRIPTION
  Entrada por elevação de privilégio local:
   - LabUpdater: roda como LocalSystem; a DACL do serviço é afrouxada para o usuário local
     poder reconfigurá-lo (ex.: alterar binPath) e assim executar como SYSTEM.
   - LabAgent: configurado para logar como U_SERVICO (conta de domínio comum). Isso grava a
     senha em LSA secret (_SC_LabAgent), recuperável por admin local (caminho canônico do loot).
  Idempotente. Em 2022 o Credential Guard não é padrão, então a recuperação por LSA secret funciona.
#>
param([Parameter(Mandatory)][string]$DomainNetbios, [string]$ProfilePath = 'C:\LabProvision\member-profile.json')
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
$phase = 'member-vuln'
if (Test-PhaseComplete $phase) { Write-LabLog -Phase $phase 'Serviços já configurados; nada a fazer.'; return }
$ErrorActionPreference = 'Stop'

$profile = Get-Content -LiteralPath $ProfilePath -Raw | ConvertFrom-Json
$localUser = $profile.localAccount.Name
$svcDir = 'C:\LabSvc'; if (-not (Test-Path $svcDir)) { New-Item -ItemType Directory -Path $svcDir -Force | Out-Null }
$svcExe = Join-Path $svcDir 'LabAgent.exe'
if (-not (Test-Path $svcExe)) {
  Add-Type -Path (Join-Path $PSScriptRoot 'LabAgent.cs') -ReferencedAssemblies 'System.ServiceProcess.dll' `
    -OutputAssembly $svcExe -OutputType ConsoleApplication
}
icacls $svcDir /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-11:(OI)(CI)RX' | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Falha ao proteger $svcDir" }

# --- 1º serviço: LabUpdater (SYSTEM) com DACL afrouxada para o usuário local ---
if (-not (Get-Service -Name 'LabUpdater' -ErrorAction SilentlyContinue)) {
  sc.exe create LabUpdater binPath= $svcExe start= demand obj= LocalSystem | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Falha ao criar LabUpdater' }
}
# Afrouxa a DACL: concede ao usuário local direitos de (re)configuração do serviço.
$localSid = (New-Object System.Security.Principal.NTAccount($env:COMPUTERNAME, $localUser)).Translate([System.Security.Principal.SecurityIdentifier]).Value
$cur = (sc.exe sdshow LabUpdater) -join ''
if ($LASTEXITCODE -ne 0) { throw 'Falha ao ler DACL de LabUpdater' }
if ($cur -notmatch [regex]::Escape($localSid)) {
  $ace = "(A;;CCDCLCSWRPWPDTLOCRRC;;;$localSid)"   # DC=change config; RP=start
  $new = $cur -replace '^D:', "D:$ace"
  sc.exe sdset LabUpdater "$new" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Falha ao aplicar DACL de LabUpdater' }
  Write-LabLog -Phase $phase 'DACL do LabUpdater afrouxada para o usuário local.'
}

# --- 2º serviço: LabAgent sob U_SERVICO (conta de domínio) -> LSA secret ---
$svcAcct = '{0}\{1}' -f $DomainNetbios, $profile.service.sam
$svcPass = $profile.service.password
if (-not $svcAcct -or -not $svcPass) { throw 'Perfil do serviço incompleto' }
# O logon de serviço é um direito local do host membro.
$sid = (New-Object System.Security.Principal.NTAccount($svcAcct)).Translate([System.Security.Principal.SecurityIdentifier]).Value
$cfg = Join-Path $env:TEMP 'lab-service-rights.inf'
$db = Join-Path $env:TEMP 'lab-service-rights.sdb'
secedit /export /cfg $cfg /areas USER_RIGHTS | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Falha ao exportar direitos de logon' }
$lines = @(Get-Content -LiteralPath $cfg)
$found = $false
for ($i = 0; $i -lt $lines.Count; $i++) {
  if ($lines[$i] -match '^SeServiceLogonRight\s*=') {
    $found = $true
    if ($lines[$i] -notmatch [regex]::Escape($sid)) { $lines[$i] += ",*$sid" }
    break
  }
}
if (-not $found) {
  $idx = [Array]::IndexOf($lines, '[Privilege Rights]')
  if ($idx -lt 0) { throw 'Seção Privilege Rights ausente no secedit' }
  $updated = [System.Collections.Generic.List[string]]::new()
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $updated.Add($lines[$i])
    if ($i -eq $idx) { $updated.Add("SeServiceLogonRight = *$sid") }
  }
  $lines = $updated.ToArray()
}
$lines | Set-Content -LiteralPath $cfg -Encoding Unicode
secedit /configure /db $db /cfg $cfg /areas USER_RIGHTS /quiet | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Falha ao conceder Log on as a service' }
Remove-Item $cfg, $db -Force -ErrorAction SilentlyContinue
if (-not (Get-Service -Name 'LabAgent' -ErrorAction SilentlyContinue)) {
  sc.exe create LabAgent binPath= $svcExe start= auto obj= "$svcAcct" password= "$svcPass" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'Falha ao criar LabAgent' }
  Write-LabLog -Phase $phase 'Serviço LabAgent configurado sob conta de domínio (senha não logada).'
}
if ((Get-Service -Name LabAgent).Status -ne 'Running') { Start-Service -Name LabAgent -ErrorAction Stop }
if ((Get-Service -Name LabAgent).Status -ne 'Running') { throw 'LabAgent não permaneceu em execução' }

Set-PhaseComplete $phase
Write-LabLog -Phase $phase 'Serviços configurados.'
