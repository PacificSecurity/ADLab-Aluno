<# Desativa a credencial de join após WS ingressar. #>
param([Parameter(Mandatory)][string]$Sam)
Import-Module ActiveDirectory
$ErrorActionPreference = 'Stop'
$user = Get-ADUser -Identity $Sam -Properties MemberOf
if ($user.MemberOf) { throw 'Conta de join recebeu grupos inesperados; revisão manual necessária.' }
Disable-ADAccount -Identity $user
Write-Output 'Conta temporária de ingresso desativada.'
