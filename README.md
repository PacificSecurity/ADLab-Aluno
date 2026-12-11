# Laboratório de Active Directory para alunos

Este repositório permite recriar, na **sua assinatura Azure**, o laboratório de Active Directory usado como atividade final da turma do processo seletivo de 2026. Na atividade original, cada aluno gerenciava seu próprio laboratório por uma interface web e acessava as máquinas pelo Azure Bastion. Esta versão funciona sem a interface web e sem o Bastion.

O laboratório cria duas VMs Windows Server 2022 na mesma rede: `DC01`, que funciona como controlador de domínio e servidor de arquivos, e `WS01`, seu ponto de partida. Só o `WS01` tem IP público. O acesso é por RDP, com a conta local `WS01\aluno`.

O desafio começa nessa conta local. Investigue o ambiente até conseguir ler o arquivo abaixo e anote o valor de `codigo_lote`:

```text
\\DC01\pessoal\cadastro_colaboradores_2026.csv
```

## Por onde começar

| Documento | Conteúdo |
| --- | --- |
| [ATIVIDADE.md](ATIVIDADE.md) | Enunciado, objetivo e limites da prática. Comece por aqui. |
| [AZURE_SETUP.md](AZURE_SETUP.md) | Ferramentas, cotas e permissões necessárias na Azure. |
| [COMO-SUBIR.md](COMO-SUBIR.md) | Como criar, usar, pausar e remover o laboratório. |
| [WRITEUP.md](WRITEUP.md) | Resolução comentada. Consulte depois de tentar. |
| [LOCAL.md](LOCAL.md) | O que seria necessário para adaptar os scripts a VMs locais. |

## Resumo rápido

```bash
# Confira os pré-requisitos em AZURE_SETUP.md
az login
az account set --subscription "ID-DA-SUA-ASSINATURA"
./lab.sh init        # cria a configuração e a seed do cenário
./lab.sh create      # cria e configura as VMs; pode demorar
./lab.sh info        # mostra IP público e senha de WS01\aluno
# Faça a atividade por RDP
./lab.sh stop        # desaloca as VMs durante uma pausa
./lab.sh destroy     # remove os recursos ao terminar
```

## Antes de criar o lab

- **Cada instalação tem seus próprios dados.** O `init` gera uma seed para os nomes, grupos e senhas. Os exemplos do writeup não correspondem ao seu lab. O comando `reset` mantém a mesma seed.
- **Traga suas ferramentas.** Elas e a lista de palavras não são instaladas nas VMs. Veja o que será necessário em [COMO-SUBIR.md](COMO-SUBIR.md).
- **Confira o custo.** VMs, discos, armazenamento e IP público podem gerar cobrança. Pausar as VMs não elimina todos os custos.
- **Proteja `private/`.** A pasta contém senhas, seed e estado do Terraform com credenciais administrativas. Ela está no `.gitignore`, mas também deve ficar fora de arquivos ZIP e de qualquer cópia pública.
