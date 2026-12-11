# Uso dos scripts em VMs locais

Este pacote automatiza a Azure. Os scripts em `scripts/` são os mesmos blocos de provisionamento usados no lab e podem ser usados como referência para uma montagem local. **Não há comando único para VMware, VirtualBox ou Hyper-V nesta versão.**

Para montar o lab localmente, você precisa de duas VMs Windows Server 2022 numa rede isolada, com DNS apontando para o DC e recursos suficientes de CPU e memória. Também precisa instalar o AD DS no DC, ingressar o WS01 no domínio e entregar com segurança o perfil gerado por `orchestrator/prepare-member-profile.ps1`. Siga a ordem das fases em `lab.sh` (`cmd_configure`), incluindo reinicializações, configuração dos compartilhamentos, criação do cenário, tarefa agendada e validações. Nunca copie `private/secrets.env` ou `private/member-profile.json` para uma imagem distribuída a outras pessoas.

O cenário depende de PowerShell/Windows AD. Ele não pode ser executado apenas em containers Linux. A escolha de hipervisor, rede e imagens locais precisa ser implementada e testada separadamente antes de ser oferecida como opção aos alunos.
