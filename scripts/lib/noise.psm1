<#
.SYNOPSIS
  Gera o RUÍDO do ambiente (decoys) de forma determinística pela seed.
.DESCRIPTION
  Produz usuários, grupos, computadores, ACLs e pastas/arquivos "de enfeite" para o AD
  parecer real e forçar triagem. SEGURO POR CONSTRUÇÃO:
   - toda ACL de ruído vai de decoy -> decoy (beco sem saída);
   - nenhum decoy entra em grupo privilegiado, tem DCSync ou direito sobre objeto real;
   - contas de distração roastáveis/AS-REP recebem senha forte (New-SeededPassword);
   - nomes/sams de decoy nunca colidem com os objetos reais (exclusão explícita).
  Os decoys não são segredo, mas o manifesto registra o que é ruído para a correção.
#>
# Imports aninhados SEM -Force (ver nota em scenario.psm1): não clobberar módulos
# já carregados pelo script chamador.
Import-Module "$PSScriptRoot\common.psm1"
Import-Module "$PSScriptRoot\scenario.psm1"

$script:RedHerrings = @(
  'conta de backup do administrador local', 'senha padrao - trocar no primeiro acesso',
  'acesso temporario ao console', 'conta compartilhada do time (nao usar)',
  'credencial de integracao legada', 'usuario de teste do time de seguranca',
  'acesso de emergencia', 'migrado do dominio antigo (revisar permissoes)',
  'conta privilegiada - pendente de revisao', 'service account - ver wiki de TI')
$script:ServerRoles = @('SQL', 'WEB', 'FILE', 'APP', 'PRINT', 'BACKUP', 'MONITOR', 'DHCP', 'VPN', 'ERP')
$script:WsOs = @('Windows 10 Pro', 'Windows 11 Pro')
$script:SrvOs = @('Windows Server 2016', 'Windows Server 2019', 'Windows Server 2022')
$script:FolderTopics = @('Compartilhado', 'Projetos', 'FinanceiroDocs', 'RHDocs', 'Juridico', 'Marketing',
  'TIDocs', 'Backups', 'Documentos', 'Contratos', 'Notas', 'Publico', 'Relatorios', 'Diretoria',
  'Comercial', 'Logistica', 'Treinamento', 'Auditoria', 'Qualidade', 'Compras')
$script:FileNames = @('relatorio.docx', 'planilha.xlsx', 'notas.txt', 'config.ini', 'leiame.txt',
  'ata-reuniao.docx', 'orcamento.xlsx', 'procedimento.pdf', 'contato.txt', 'backup.log')
$script:GroupRoles = @('Leitura', 'Escrita', 'Admins', 'Operadores', 'Gestores', 'Servicos', 'Auditores', 'Suporte')

function New-SeededGroupName {
  param([string]$Seed, [string]$Label, [string]$Dept, [string]$Role)
  $suffix = '{0:D2}' -f (Get-SeededInt -Seed $Seed -Label "gnum::$Label" -Max 90)
  return "GG_${Dept}_${Role}_$suffix"
}

function Get-NoiseModel {
  param(
    [Parameter(Mandatory)][string]$Seed,
    [int]$UserCount = 60, [int]$GroupCount = 10, [int]$WorkstationCount = 40, [int]$ServerCount = 30, [int]$FolderCount = 18
  )
  $depts = Get-Departments
  $titles = Get-TitlePool

  # Conjunto de nomes reais a EXCLUIR dos decoys.
  $realModel = Get-ScenarioModel -Seed $Seed
  $realSams = [System.Collections.Generic.HashSet[string]]::new([string[]]@($realModel.Users.Values | ForEach-Object { $_.Sam }))
  $realGroupNames = [System.Collections.Generic.HashSet[string]]::new([string[]]@($realModel.Groups.Values | ForEach-Object { $_.Name }))

  # --- Grupos decoy (nomes realistas, sem colidir com os reais) ---
  $groups = @()
  $gi = 0; $attempt = 0
  while ($groups.Count -lt $GroupCount -and $attempt -lt ($GroupCount * 5 + 20)) {
    $attempt++
    $dept = $depts[(Get-SeededInt -Seed $Seed -Label "ng-dept::$attempt" -Max $depts.Count)]
    $role = $script:GroupRoles[(Get-SeededInt -Seed $Seed -Label "ng-role::$attempt" -Max $script:GroupRoles.Count)]
    $name = New-SeededGroupName -Seed $Seed -Label "ng::$attempt" -Dept $dept -Role $role
    if ($realGroupNames.Contains($name) -or ($groups.Name -contains $name)) { continue }
    $groups += [pscustomobject]@{ Name = $name; Dept = $dept; Desc = "Grupo de $($role.ToLower()) - $dept" }
    $gi++
  }

  # --- Usuários decoy ---
  $pool = Resolve-SeededNames -Seed $Seed -Count ($UserCount + $realSams.Count + 40) -Label 'noise-users'
  $pool = @($pool | Where-Object { -not $realSams.Contains($_) }) | Select-Object -First $UserCount
  $users = @()
  $idx = 0
  foreach ($sam in $pool) {
    $idx++
    $dept = $depts[(Get-SeededInt -Seed $Seed -Label "nu-dept::$sam" -Max $depts.Count)]
    $title = $titles[(Get-SeededInt -Seed $Seed -Label "nu-title::$sam" -Max $titles.Count)]
    $roll = Get-SeededInt -Seed $Seed -Label "nu-roll::$sam" -Max 100
    $flashy = (Get-SeededInt -Seed $Seed -Label "nu-flashy::$sam" -Max 100) -lt 15
    $desc = if ($flashy) { $script:RedHerrings[(Get-SeededInt -Seed $Seed -Label "nu-rh::$sam" -Max $script:RedHerrings.Count)] } else { "$title - $dept" }
    # Decoys roastáveis/AS-REP: senha FORTE (não quebram); são falsos positivos.
    $roastable = ($roll -lt 15)
    $asrep = ($roll -ge 15 -and $roll -lt 23)
    $disabled = ((Get-SeededInt -Seed $Seed -Label "nu-dis::$sam" -Max 100) -lt 10)
    # Alguns poucos têm a senha "vazada" em arquivo (funcionam, mas são inócuos).
    $leakable = (-not $roastable -and -not $asrep -and (Get-SeededInt -Seed $Seed -Label "nu-leak::$sam" -Max 100) -lt 8)
    $memberCount = Get-SeededInt -Seed $Seed -Label "nu-ngroups::$sam" -Max 3   # 0..2 grupos
    $myGroups = @()
    for ($g = 0; $g -lt $memberCount -and $groups.Count -gt 0; $g++) {
      $myGroups += $groups[(Get-SeededInt -Seed $Seed -Label "nu-g$g::$sam" -Max $groups.Count)].Name
    }
    $users += [pscustomobject]@{
      Sam = $sam; Dept = $dept; Title = $title; Desc = $desc; Enabled = (-not $disabled)
      Roastable = $roastable; Asrep = $asrep; Leakable = $leakable
      Password = (New-SeededPassword -Seed $Seed -Label "noise-$sam")
      Spn = if ($roastable) { "HTTP/app-$sam.local" } else { $null }
      Groups = @($myGroups | Select-Object -Unique)
      PwdAgeDays = 30 + (Get-SeededInt -Seed $Seed -Label "nu-pwdage::$sam" -Max 800)
    }
  }

  # --- ACLs decoy -> decoy (becos). Fonte e alvo SEMPRE no conjunto decoy. ---
  $aces = @()
  if ($users.Count -ge 2 -and $groups.Count -ge 1) {
    $edgeCount = [math]::Min(12, [int]($users.Count / 5))
    $rights = @('GenericAll', 'GenericWrite', 'WriteOwner', 'ForceChangePassword')
    for ($e = 0; $e -lt $edgeCount; $e++) {
      $src = $users[(Get-SeededInt -Seed $Seed -Label "na-src::$e" -Max $users.Count)].Sam
      $toGroup = ((Get-SeededInt -Seed $Seed -Label "na-kind::$e" -Max 2) -eq 0)
      if ($toGroup) {
        $tgt = $groups[(Get-SeededInt -Seed $Seed -Label "na-tg::$e" -Max $groups.Count)].Name
        $right = @('GenericAll', 'GenericWrite', 'WriteOwner')[(Get-SeededInt -Seed $Seed -Label "na-r::$e" -Max 3)]
        $aces += [pscustomobject]@{ SourceSam = $src; TargetGroup = $tgt; Right = $right }
      }
      else {
        $tgt = $users[(Get-SeededInt -Seed $Seed -Label "na-tu::$e" -Max $users.Count)].Sam
        if ($tgt -eq $src) { continue }
        $aces += [pscustomobject]@{ SourceSam = $src; TargetSam = $tgt; Right = 'ForceChangePassword' }
      }
    }
  }

  # --- Computadores decoy (sem VM real; só objetos no AD) ---
  $computers = @()
  for ($i = 1; $i -le $WorkstationCount; $i++) {
    $dept = $depts[(Get-SeededInt -Seed $Seed -Label "cw-dept::$i" -Max $depts.Count)]
    $computers += [pscustomobject]@{
      Name = ('WS-{0}-{1:D3}' -f $dept.Substring(0, [math]::Min(3, $dept.Length)).ToUpper(), $i)
      Type = 'workstation'; OS = $script:WsOs[(Get-SeededInt -Seed $Seed -Label "cw-os::$i" -Max $script:WsOs.Count)]
      Desc = "Estacao $dept"; StaleDays = (Get-SeededInt -Seed $Seed -Label "cw-stale::$i" -Max 400)
    }
  }
  for ($i = 1; $i -le $ServerCount; $i++) {
    $role = $script:ServerRoles[(Get-SeededInt -Seed $Seed -Label "cs-role::$i" -Max $script:ServerRoles.Count)]
    $computers += [pscustomobject]@{
      Name = ('SRV-{0}-{1:D2}' -f $role, $i)
      Type = 'server'; OS = $script:SrvOs[(Get-SeededInt -Seed $Seed -Label "cs-os::$i" -Max $script:SrvOs.Count)]
      Desc = "Servidor $role"; StaleDays = (Get-SeededInt -Seed $Seed -Label "cs-stale::$i" -Max 400)
    }
  }

  # --- Pastas/arquivos decoy no DC, com ACL por grupo decoy ---
  $folders = @()
  $topicCount = [math]::Min($FolderCount, $script:FolderTopics.Count)
  for ($i = 0; $i -lt $topicCount; $i++) {
    $topic = $script:FolderTopics[$i]
    $grp = if ($groups.Count -gt 0) { $groups[(Get-SeededInt -Seed $Seed -Label "fo-grp::$topic" -Max $groups.Count)].Name } else { $null }
    $right = @('Read', 'Modify')[(Get-SeededInt -Seed $Seed -Label "fo-right::$topic" -Max 2)]
    $nfiles = 2 + (Get-SeededInt -Seed $Seed -Label "fo-nf::$topic" -Max 5)   # 2..6
    $files = @()
    for ($f = 0; $f -lt $nfiles; $f++) {
      $fn = $script:FileNames[(Get-SeededInt -Seed $Seed -Label "fo-fn::$topic::$f" -Max $script:FileNames.Count)]
      $files += [pscustomobject]@{ Name = ('{0}_{1}' -f $f, $fn); Kind = 'plain' }
    }
    # ~1 em 4 pastas tem um arquivo de "credenciais" apontando para uma conta inócua.
    if ($users.Count -gt 0 -and (Get-SeededInt -Seed $Seed -Label "fo-cred::$topic" -Max 4) -eq 0) {
      $leak = @($users | Where-Object Leakable)
      if ($leak.Count -gt 0) {
        $pick = $leak[(Get-SeededInt -Seed $Seed -Label "fo-pick::$topic" -Max $leak.Count)]
        $files += [pscustomobject]@{ Name = 'credenciais.txt'; Kind = 'cred'; Sam = $pick.Sam; Password = $pick.Password }
      }
    }
    $folders += [pscustomobject]@{ Name = $topic; Path = "C:\Shares\$topic"; Group = $grp; Right = $right; Files = $files }
  }

  return [pscustomobject]@{
    Seed = $Seed; Counts = @{ Users = $users.Count; Groups = $groups.Count; Computers = $computers.Count; Folders = $folders.Count }
    Groups = $groups; Users = $users; Aces = $aces; Computers = $computers; Folders = $folders
  }
}

Export-ModuleMember -Function Get-NoiseModel, New-SeededGroupName
