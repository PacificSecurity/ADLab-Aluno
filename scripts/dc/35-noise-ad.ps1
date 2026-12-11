<#
.SYNOPSIS  Cria as contas e grupos de distração no AD antes do cenário principal (40).
.DESCRIPTION
  Cria OUs departamentais, grupos, usuários (com descrição/depto/cargo), computadores e
  ACLs decoy->decoy a partir de Get-NoiseModel (determinístico pela seed). Seguro por
  construção: nenhum decoy entra em grupo privilegiado nem recebe direito sobre objeto real.
  Idempotente. Não grava lista de decoys em disco (validate-noise regenera da seed).
#>
param(
  [Parameter(Mandatory)][string]$Seed,
  [int]$UserCount = 60, [int]$GroupCount = 10, [int]$WorkstationCount = 40, [int]$ServerCount = 30, [int]$FolderCount = 18
)
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
Import-Module "$PSScriptRoot\..\lib\scenario.psm1" -Force
Import-Module "$PSScriptRoot\..\lib\ad-helpers.psm1" -Force
Import-Module "$PSScriptRoot\..\lib\noise.psm1" -Force
Import-Module ActiveDirectory
$phase = 'dc-noise'
if (Test-PhaseComplete $phase) { Write-LabLog -Phase $phase 'Ruído já aplicado; nada a fazer.'; return }
$ErrorActionPreference = 'Stop'

$domain = Get-ADDomain
$domainDN = $domain.DistinguishedName
$noise = Get-NoiseModel -Seed $Seed -UserCount $UserCount -GroupCount $GroupCount `
  -WorkstationCount $WorkstationCount -ServerCount $ServerCount -FolderCount $FolderCount
Write-LabLog -Phase $phase "Aplicando ruído: $($noise.Users.Count) usuários, $($noise.Groups.Count) grupos, $($noise.Computers.Count) computadores, $($noise.Aces.Count) ACLs decoy."

function Ensure-OU([string]$name, [string]$parentDN) {
  $dn = "OU=$name,$parentDN"
  if (-not (Get-ADOrganizationalUnit -Filter "distinguishedName -eq '$dn'" -ErrorAction SilentlyContinue)) {
    New-ADOrganizationalUnit -Name $name -Path $parentDN -ProtectedFromAccidentalDeletion $false
  }
  return $dn
}
$corpDN = Ensure-OU 'Corp' $domainDN
$wsOU = Ensure-OU 'Workstations' $corpDN
$srvOU = Ensure-OU 'Servers' $corpDN

foreach ($g in $noise.Groups) {
  $gou = Ensure-OU $g.Dept $corpDN
  if (-not (Get-ADGroup -Filter "Name -eq '$($g.Name)'" -ErrorAction SilentlyContinue)) {
    New-ADGroup -Name $g.Name -SamAccountName $g.Name -GroupScope Global -GroupCategory Security -Path $gou -Description $g.Desc
  }
}

foreach ($u in $noise.Users) {
  $uou = Ensure-OU $u.Dept $corpDN
  if (-not (Get-ADUser -Filter "SamAccountName -eq '$($u.Sam)'" -ErrorAction SilentlyContinue)) {
    New-ADUser -Name $u.Sam -SamAccountName $u.Sam -Path $uou -Enabled $u.Enabled `
      -AccountPassword (ConvertTo-SecureString $u.Password -AsPlainText -Force) `
      -Description $u.Desc -Department $u.Dept -Title $u.Title -PasswordNeverExpires $true
  }
  # Falsos positivos: roastáveis/AS-REP com RC4, mas senha FORTE (não quebram).
  if ($u.Asrep) { Set-DisabledPreauth -SamAccountName $u.Sam -Enabled $true }
  if ($u.Roastable -and $u.Spn) { Set-ADUser -Identity $u.Sam -ServicePrincipalNames @{ Replace = $u.Spn } }
  if ($u.Roastable -or $u.Asrep) { Set-Rc4Only -SamAccountName $u.Sam }
}

foreach ($u in $noise.Users) {
  foreach ($gn in $u.Groups) { Add-ADGroupMember -Identity $gn -Members $u.Sam -ErrorAction SilentlyContinue }
}

foreach ($c in $noise.Computers) {
  $path = if ($c.Type -eq 'server') { $srvOU } else { $wsOU }
  if (-not (Get-ADComputer -Filter "Name -eq '$($c.Name)'" -ErrorAction SilentlyContinue)) {
    New-ADComputer -Name $c.Name -Path $path -Enabled $true -OperatingSystem $c.OS -Description $c.Desc
  }
}

# ACLs decoy -> decoy (fonte e alvo sempre no conjunto decoy, por construção).
foreach ($a in $noise.Aces) {
  $sid = Get-PrincipalSid -SamAccountName $a.SourceSam
  $tdn = if ($a.TargetGroup) { (Get-ADGroup -Identity $a.TargetGroup).DistinguishedName } else { (Get-ADUser -Identity $a.TargetSam).DistinguishedName }
  [void](Grant-GraphEdge -Sid $sid -TargetDN $tdn -Right $a.Right)
}

Set-PhaseComplete $phase
Write-LabLog -Phase $phase 'Ruído aplicado.'
