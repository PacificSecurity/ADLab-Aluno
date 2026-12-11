<# Conta comum e temporária para ingressar WS no domínio (sem Domain Admin). #>
param([Parameter(Mandatory)][string]$Sam, [Parameter(Mandatory)][string]$Password)
Import-Module ActiveDirectory
$ErrorActionPreference = 'Stop'
if ($Sam -notmatch '^[a-zA-Z][a-zA-Z0-9._-]{2,19}$') { throw 'JOIN_USER deve ser um samAccountName simples' }
$domain = Get-ADDomain
$quota = (Get-ADObject -Identity $domain.DistinguishedName -Properties 'ms-DS-MachineAccountQuota').'ms-DS-MachineAccountQuota'
if ($quota -lt 1) { throw 'O domínio não permite que a conta comum ingresse WS; delegue join antes do deploy.' }
$secure = ConvertTo-SecureString $Password -AsPlainText -Force
$existing = Get-ADUser -Filter "SamAccountName -eq '$Sam'" -Properties MemberOf -ErrorAction SilentlyContinue
if ($existing) {
  if ($existing.MemberOf) { throw 'Conta de join existente possui grupos; revisão manual necessária.' }
  Set-ADAccountPassword -Identity $existing -Reset -NewPassword $secure
  Enable-ADAccount -Identity $existing
  Write-Output 'Conta comum de ingresso reativada para retomar o deploy.'
} else {
  New-ADUser -Name $Sam -SamAccountName $Sam -Path "CN=Users,$($domain.DistinguishedName)" `
    -AccountPassword $secure -Enabled $true -PasswordNeverExpires $true
  Write-Output 'Conta comum de ingresso criada (sem grupos privilegiados).'
}
