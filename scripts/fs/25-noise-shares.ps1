<#
.SYNOPSIS  Aplica pastas/arquivos de RUÍDO no serviço de arquivos do DC, com ACL por grupo decoy.
.DESCRIPTION
  Regenera o mesmo Get-NoiseModel (mesma seed + contagens que o DC) e cria dezenas de
  pastas com ACL de grupo decoy e vários arquivos; algumas pastas têm um arquivo de
  "credenciais" apontando para uma conta INÓCUA (beco sem saída). Idempotente.
.PARAMETER DomainNetbios  NetBIOS do domínio (ex.: AD) para montar DOMINIO\grupo.
#>
param(
  [Parameter(Mandatory)][string]$Seed,
  [Parameter(Mandatory)][string]$DomainNetbios,
  [int]$UserCount = 60, [int]$GroupCount = 10, [int]$WorkstationCount = 40, [int]$ServerCount = 30, [int]$FolderCount = 18
)
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
Import-Module "$PSScriptRoot\..\lib\noise.psm1" -Force
$phase = 'fs-noise'
if (Test-PhaseComplete $phase) { Write-LabLog -Phase $phase 'Pastas de ruído já criadas; nada a fazer.'; return }
$ErrorActionPreference = 'Stop'

$noise = Get-NoiseModel -Seed $Seed -UserCount $UserCount -GroupCount $GroupCount `
  -WorkstationCount $WorkstationCount -ServerCount $ServerCount -FolderCount $FolderCount
Write-LabLog -Phase $phase "Criando $($noise.Folders.Count) pastas de ruído no DC."

function New-Folder([string]$p) { if (-not (Test-Path $p)) { New-Item -ItemType Directory -Path $p -Force | Out-Null } }

foreach ($f in $noise.Folders) {
  New-Folder $f.Path
  if ($f.Group) {
    $code = if ($f.Right -eq 'Modify') { 'M' } else { 'RX' }
    icacls $f.Path /grant ("{0}\{1}:(OI)(CI){2}" -f $DomainNetbios, $f.Group, $code) | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Falha ao conceder ACL em $($f.Path)" }
  }
  foreach ($file in $f.Files) {
    $dest = Join-Path $f.Path $file.Name
    if (Test-Path $dest) { continue }
    if ($file.Kind -eq 'cred') {
      # Credencial de conta inócua (funciona, mas não leva a lugar nenhum). Não logar.
      $content = "Credenciais de acesso (uso interno)`r`nUsuario: $($file.Sam)`r`nSenha: $($file.Password)`r`n"
    }
    else {
      $content = "Documento interno - $($f.Name)`r`nGerado automaticamente pelo setor.`r`n"
    }
    Set-Content -Path $dest -Value $content -Encoding UTF8
  }
  if (-not (Get-SmbShare -Name $f.Name -ErrorAction SilentlyContinue)) {
    if ($f.Group) {
      $acct = "{0}\{1}" -f $DomainNetbios, $f.Group
      if ($f.Right -eq 'Modify') { New-SmbShare -Name $f.Name -Path $f.Path -ChangeAccess $acct | Out-Null }
      else { New-SmbShare -Name $f.Name -Path $f.Path -ReadAccess $acct | Out-Null }
    }
    else {
      New-SmbShare -Name $f.Name -Path $f.Path -ReadAccess 'Authenticated Users' | Out-Null
    }
  }
}

Set-PhaseComplete $phase
Write-LabLog -Phase $phase 'Pastas de ruído criadas.'
