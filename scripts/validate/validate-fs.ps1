<# Verifica que o DC apresenta os shares e as ACLs do cenário. #>
param([Parameter(Mandatory)][string]$Seed, [Parameter(Mandatory)][string]$DomainNetbios)
Import-Module "$PSScriptRoot\..\lib\scenario.psm1" -Force
Import-Module ActiveDirectory
$ErrorActionPreference = 'Stop'
$model = Get-ScenarioModel -Seed $Seed
$results = [System.Collections.Generic.List[object]]::new()
function Add-Check([string]$Name, [bool]$Pass, [string]$Detail = '') {
  $results.Add([pscustomobject]@{ Name = $Name; Pass = $Pass; Detail = $Detail })
}
function Has-Access([string]$Path, [string]$Account, [string]$Right) {
  $acl = (Get-Acl -LiteralPath $Path).Access
  return [bool]($acl | Where-Object {
    $_.IdentityReference.Value -eq $Account -and $_.FileSystemRights.ToString().Contains($Right) -and
    $_.AccessControlType -eq 'Allow'
  })
}
function Has-OnlyGoalReaders([string]$Path, [string]$DaSid) {
  $acl = Get-Acl -LiteralPath $Path
  if (-not $acl.AreAccessRulesProtected) { return $false }
  $seenDa = $false
  foreach ($rule in $acl.Access) {
    if ($rule.AccessControlType -ne 'Allow') { continue }
    try { $sid = $rule.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier]).Value }
    catch { return $false }
    if ($sid -eq $DaSid) { $seenDa = $true; continue }
    if ($sid -ne 'S-1-5-18') { return $false } # SYSTEM: acesso local de provisionamento
  }
  return $seenDa
}
foreach ($share in $model.Shares) {
  $s = Get-SmbShare -Name $share.Name -ErrorAction SilentlyContinue
  Add-Check "share:$($share.Name)" ([bool]($s -and $s.Path -eq $share.Path))
}
$suporte = $model.Shares | Where-Object Name -EQ 'suporte'
$auto = $model.Shares | Where-Object Name -EQ 'automacao'
$pessoal = $model.Shares | Where-Object Name -EQ $model.Goal.Share
$uArquivos = "$DomainNetbios\$($model.Users['U_ARQUIVOS'].Sam)"
$gAuto = "$DomainNetbios\$($model.Groups['G_TI_AUTOMACAO'].Name)"
Add-Check 'loot:arquivo-presente' (Test-Path -LiteralPath (Join-Path $suporte.Path $suporte.Loot.File))
Add-Check 'loot:ntfs-restrito' (Has-Access $suporte.Path $uArquivos 'Read')
Add-Check 'script:arquivo-presente' (Test-Path -LiteralPath (Join-Path $auto.Path $auto.Script))
Add-Check 'script:ntfs-modify' (Has-Access $auto.Path $gAuto 'Modify')
$shareAcl = Get-SmbShareAccess -Name 'automacao' -ErrorAction SilentlyContinue
Add-Check 'script:share-change' ([bool]($shareAcl | Where-Object {
  $_.AccountName -eq $gAuto -and $_.AccessRight -eq 'Change' -and $_.AccessControlType -eq 'Allow'
}))
$daSid = "$((Get-ADDomain).DomainSID.Value)-512"
$daSam = (Get-ADGroup -Identity $daSid).SamAccountName
$domainAdmins = "$DomainNetbios\$daSam"
$piiPath = Join-Path $pessoal.Path $model.Goal.File
$piiShareAcl = @(Get-SmbShareAccess -Name $pessoal.Name -ErrorAction SilentlyContinue)
Add-Check 'objetivo:arquivo-presente' (Test-Path -LiteralPath $piiPath)
Add-Check 'objetivo:share-da-read' ([bool]($piiShareAcl | Where-Object {
  $_.AccountName -eq $domainAdmins -and $_.AccessRight -eq 'Read' -and $_.AccessControlType -eq 'Allow'
}))
Add-Check 'objetivo:share-sem-outras-contas' (-not [bool]($piiShareAcl | Where-Object {
  $_.AccessControlType -eq 'Allow' -and $_.AccountName -ne $domainAdmins
}))
Add-Check 'objetivo:pasta-ntfs-restrita' (Has-OnlyGoalReaders $pessoal.Path $daSid)
if (Test-Path -LiteralPath $piiPath) {
  Add-Check 'objetivo:arquivo-ntfs-restrito' (Has-OnlyGoalReaders $piiPath $daSid)
  $records = @(Import-Csv -LiteralPath $piiPath)
  Add-Check 'objetivo:csv-ficticio-e-codigo-da-seed' ([bool]($records.Count -eq 8 -and
    @($records | Where-Object {
      $_.codigo_lote -ne $model.Goal.EvidenceCode -or
      $_.email -notlike '*@example.invalid' -or
      $_.documento -notlike 'DOC-FICTICIO-*'
    }).Count -eq 0))
}
$results | ConvertTo-Json -Depth 4
if (@($results | Where-Object { -not $_.Pass }).Count -eq 0) { Write-Output 'LAB_VALIDATION_OK:fs' }
