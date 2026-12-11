<#
.SYNOPSIS  Helpers de Active Directory: ACEs do grafo, DCSync, senhas, pré-auth, SPN.
.DESCRIPTION
  Funções idempotentes usadas pelo aplicador do cenário e pela validação. Dependem do
  módulo ActiveDirectory (drive AD:). Não registrar senhas/hashes aqui.
#>

# GUIDs de direitos estendidos / atributos usados nas arestas.
$script:Guid = @{
  ForceChangePassword     = [guid]'00299570-246d-11d0-a768-00aa006e0529' # User-Force-Change-Password
  ReplGetChanges          = [guid]'1131f6aa-9c07-11d1-f79f-00c04fc2dcd2' # DS-Replication-Get-Changes
  ReplGetChangesAll       = [guid]'1131f6ad-9c07-11d1-f79f-00c04fc2dcd2' # DS-Replication-Get-Changes-All
  ReplGetChangesFiltered  = [guid]'89e95b76-444d-4c62-991a-0facbeda640c' # Get-Changes-In-Filtered-Set
}

function Get-PrincipalSid {
  param([Parameter(Mandatory)][string]$SamAccountName)
  $o = Get-ADObject -Filter "sAMAccountName -eq '$SamAccountName'" -Properties objectSid
  if (-not $o) { throw "Principal não encontrado: $SamAccountName" }
  return [System.Security.Principal.SecurityIdentifier]$o.objectSid
}

function Add-AdAce {
  <# Adiciona uma ACE Allow ao objeto alvo (idempotente: não duplica ACE equivalente). #>
  param(
    [Parameter(Mandatory)][string]$TargetDN,
    [Parameter(Mandatory)][System.Security.Principal.SecurityIdentifier]$Sid,
    [Parameter(Mandatory)][System.DirectoryServices.ActiveDirectoryRights]$Right,
    [guid]$ObjectType = [guid]::Empty,
    [System.DirectoryServices.ActiveDirectorySecurityInheritance]$Inheritance = 'None'
  )
  $path = "AD:\$TargetDN"
  $acl = Get-Acl -Path $path
  $already = $acl.Access | Where-Object {
    $_.AccessControlType -eq 'Allow' -and
    $_.ActiveDirectoryRights.HasFlag($Right) -and
    ($_.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier]) -eq $Sid) -and
    ($_.ObjectType -eq $ObjectType)
  }
  if ($already) { return $false }  # já existe
  if ($ObjectType -eq [guid]::Empty) {
    $ace = New-Object System.DirectoryServices.ActiveDirectoryAccessRule($Sid, $Right, 'Allow', $Inheritance)
  }
  else {
    $ace = New-Object System.DirectoryServices.ActiveDirectoryAccessRule($Sid, $Right, 'Allow', $ObjectType, $Inheritance)
  }
  $acl.AddAccessRule($ace)
  Set-Acl -Path $path -AclObject $acl
  return $true
}

function Grant-GraphEdge {
  <# Aplica uma aresta do grafo. $Right em: GenericWrite|WriteOwner|WriteDacl|GenericAll|ForceChangePassword|DCSync #>
  param(
    [Parameter(Mandatory)][System.Security.Principal.SecurityIdentifier]$Sid,
    [Parameter(Mandatory)][string]$TargetDN,
    [Parameter(Mandatory)][string]$Right
  )
  switch ($Right) {
    'GenericWrite' { return (Add-AdAce -TargetDN $TargetDN -Sid $Sid -Right GenericWrite) }
    'GenericAll' { return (Add-AdAce -TargetDN $TargetDN -Sid $Sid -Right GenericAll) }
    'WriteOwner' { return (Add-AdAce -TargetDN $TargetDN -Sid $Sid -Right WriteOwner) }
    'WriteDacl' { return (Add-AdAce -TargetDN $TargetDN -Sid $Sid -Right WriteDacl) }
    'ForceChangePassword' { return (Add-AdAce -TargetDN $TargetDN -Sid $Sid -Right ExtendedRight -ObjectType $script:Guid.ForceChangePassword) }
    'DCSync' {
      $a = Add-AdAce -TargetDN $TargetDN -Sid $Sid -Right ExtendedRight -ObjectType $script:Guid.ReplGetChanges
      $b = Add-AdAce -TargetDN $TargetDN -Sid $Sid -Right ExtendedRight -ObjectType $script:Guid.ReplGetChangesAll
      $c = Add-AdAce -TargetDN $TargetDN -Sid $Sid -Right ExtendedRight -ObjectType $script:Guid.ReplGetChangesFiltered
      return ($a -or $b -or $c)
    }
    default { throw "Right desconhecido: $Right" }
  }
}

function Test-GraphEdge {
  <# Verificação NÃO-MUTANTE: a aresta existe no DACL do alvo? Retorna bool. #>
  param(
    [Parameter(Mandatory)][System.Security.Principal.SecurityIdentifier]$Sid,
    [Parameter(Mandatory)][string]$TargetDN,
    [Parameter(Mandatory)][string]$Right
  )
  $acl = Get-Acl -Path "AD:\$TargetDN"
  $mine = $acl.Access | Where-Object {
    $_.AccessControlType -eq 'Allow' -and
    ($_.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier]) -eq $Sid)
  }
  switch ($Right) {
    'ForceChangePassword' { return [bool]($mine | Where-Object { $_.ObjectType -eq $script:Guid.ForceChangePassword -or $_.ActiveDirectoryRights.HasFlag([System.DirectoryServices.ActiveDirectoryRights]::GenericAll) }) }
    'DCSync' {
      $g1 = $mine | Where-Object { $_.ObjectType -eq $script:Guid.ReplGetChanges }
      $g2 = $mine | Where-Object { $_.ObjectType -eq $script:Guid.ReplGetChangesAll }
      return [bool]($g1 -and $g2)
    }
    default {
      $flag = [System.DirectoryServices.ActiveDirectoryRights]$Right
      return [bool]($mine | Where-Object { $_.ActiveDirectoryRights.HasFlag($flag) })
    }
  }
}

function Set-DisabledPreauth {
  param([Parameter(Mandatory)][string]$SamAccountName, [bool]$Enabled = $true)
  Set-ADAccountControl -Identity $SamAccountName -DoesNotRequirePreAuth $Enabled
}

function Set-Rc4Only {
  <# msDS-SupportedEncryptionTypes = 4 (RC4), para tornar a quebra acessível no laboratório. #>
  param([Parameter(Mandatory)][string]$SamAccountName)
  Set-ADUser -Identity $SamAccountName -Replace @{ 'msDS-SupportedEncryptionTypes' = 4 }
}

Export-ModuleMember -Function Get-PrincipalSid, Add-AdAce, Grant-GraphEdge, Test-GraphEdge, Set-DisabledPreauth, Set-Rc4Only
