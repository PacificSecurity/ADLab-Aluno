<#
.SYNOPSIS  Valida (no DC) as INVARIANTES de segurança do ruído contra o AD vivo.
.DESCRIPTION
  Regenera os modelos real e de ruído da seed e confere:
   - amostra de usuários/grupos/computadores decoy existe;
   - NENHUM decoy pertence a grupo privilegiado ou a grupo real;
   - NENHUM decoy tem ACE sobre objeto real ou sobre a raiz do domínio.
  Isso, somado à segurança por construção do gerador, garante que o ruído não cria
  caminho não-intencional. Emite JSON por verificação.
#>
param(
  [Parameter(Mandatory)][string]$Seed,
  [int]$UserCount = 60, [int]$GroupCount = 10, [int]$WorkstationCount = 40, [int]$ServerCount = 30, [int]$FolderCount = 18
)
Import-Module "$PSScriptRoot\..\lib\common.psm1" -Force
Import-Module "$PSScriptRoot\..\lib\scenario.psm1" -Force
Import-Module "$PSScriptRoot\..\lib\noise.psm1" -Force
Import-Module ActiveDirectory
$ErrorActionPreference = 'Stop'

$results = New-Object System.Collections.Generic.List[object]
function Add-Check { param($Name, [bool]$Pass, $Detail = '') $results.Add([pscustomobject]@{ Name = $Name; Pass = $Pass; Detail = "$Detail" }) }

$domain = Get-ADDomain
$domainDN = $domain.DistinguishedName
$real = Get-ScenarioModel -Seed $Seed -DomainName $domain.DNSRoot
$noise = Get-NoiseModel -Seed $Seed -UserCount $UserCount -GroupCount $GroupCount `
  -WorkstationCount $WorkstationCount -ServerCount $ServerCount -FolderCount $FolderCount

$decoyNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($s in @($noise.Users.Sam)) { [void]$decoyNames.Add($s) }
foreach ($n in @($noise.Groups.Name)) { [void]$decoyNames.Add($n) }

# Presença (amostra)
$sU = @($noise.Users | Select-Object -First 5)
Add-Check 'ruido:usuarios-amostra' (@($sU | Where-Object { Get-ADUser -Filter "SamAccountName -eq '$($_.Sam)'" -ErrorAction SilentlyContinue }).Count -eq $sU.Count)
$sG = @($noise.Groups | Select-Object -First 3)
Add-Check 'ruido:grupos-amostra' (@($sG | Where-Object { Get-ADGroup -Filter "Name -eq '$($_.Name)'" -ErrorAction SilentlyContinue }).Count -eq $sG.Count)
$sC = @($noise.Computers | Select-Object -First 3)
Add-Check 'ruido:computadores-amostra' (@($sC | Where-Object { Get-ADComputer -Filter "Name -eq '$($_.Name)'" -ErrorAction SilentlyContinue }).Count -eq $sC.Count)

# INVARIANTE 1: nenhum decoy em grupo privilegiado ou real
$privGroups = @('Domain Admins', 'Enterprise Admins', 'Administrators') + @($real.Groups.Values | ForEach-Object { $_.Name })
$leak = New-Object System.Collections.Generic.List[string]
foreach ($pg in $privGroups) {
  $members = Get-ADGroupMember -Identity $pg -Recursive -ErrorAction SilentlyContinue
  foreach ($mem in $members) { if ($decoyNames.Contains($mem.SamAccountName)) { $leak.Add("$($mem.SamAccountName) em $pg") } }
}
Add-Check 'invariante:decoy-fora-de-grupos-privilegiados' ($leak.Count -eq 0) ($leak -join '; ')

# INVARIANTE 2: nenhum decoy tem ACE sobre objeto real ou sobre a raiz
$realDNs = New-Object System.Collections.Generic.List[string]
$realDNs.Add($domainDN)
foreach ($k in $real.Users.Keys) { $realDNs.Add((Get-ADUser -Identity $real.Users[$k].Sam).DistinguishedName) }
foreach ($k in $real.Groups.Keys) { $realDNs.Add((Get-ADGroup -Identity $real.Groups[$k].Name).DistinguishedName) }
$aceLeak = New-Object System.Collections.Generic.List[string]
foreach ($dn in $realDNs) {
  $acl = Get-Acl -Path "AD:\$dn"
  foreach ($ace in $acl.Access) {
    if ($ace.AccessControlType -ne 'Allow') { continue }
    try { $acct = $ace.IdentityReference.Translate([System.Security.Principal.NTAccount]).Value } catch { $acct = "$($ace.IdentityReference)" }
    $name = ($acct -split '\\')[-1]
    if ($decoyNames.Contains($name)) { $aceLeak.Add("$name -> $dn") }
  }
}
Add-Check 'invariante:decoy-sem-ace-em-objeto-real' ($aceLeak.Count -eq 0) ($aceLeak -join '; ')

$results | ConvertTo-Json -Depth 4
if (@($results | Where-Object { -not $_.Pass }).Count -eq 0) { Write-Output 'LAB_VALIDATION_OK:noise' }
