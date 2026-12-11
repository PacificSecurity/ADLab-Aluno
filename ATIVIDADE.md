# A atividade

Este exercício usa um laboratório individual de Active Directory. Você monta o ambiente na sua assinatura Azure e investiga somente as máquinas criadas por ele. Para começar, siga o [guia de instalação](COMO-SUBIR.md). A [resolução comentada](WRITEUP.md) está disponível para consulta depois da sua tentativa.

## Objetivo

Você começa com acesso limitado a uma máquina da rede. Seu objetivo é descobrir se consegue ler este arquivo:

```text
\\DC01\pessoal\cadastro_colaboradores_2026.csv
```

Você recebe a senha da conta local `WS01\aluno`, sem privilégios de domínio. A partir dela, investigue o ambiente, encontre uma identidade de domínio e procure um caminho até o arquivo. Os dados do CSV são fictícios e foram criados para a atividade.

Ao encontrar o arquivo, anote o valor de `codigo_lote` e as evidências do seu percurso. Cada instalação usa uma seed própria para gerar o código.

## Ambiente

O laboratório cria duas VMs Windows Server 2022 na mesma rede:

- **DC01:** controlador do domínio `ad.lab.test` e servidor de arquivos. Hospeda os compartilhamentos e o arquivo final. Não tem IP público.
- **WS01:** máquina ingressada no domínio e seu ponto de partida. Você entra nela com a conta local `WS01\aluno`. Ela tem IP público para o acesso por RDP.

O comando `./lab.sh init` cria uma seed. Ela determina os nomes, grupos e senhas do cenário. Por isso, os exemplos do writeup não coincidem com os do seu laboratório. O comando `reset` recria o mesmo cenário, pois mantém a seed.

Há duas maneiras de obter uma primeira identidade de domínio e dois caminhos para chegar a uma conta Domain Admin, que pode ler o arquivo. As pistas estão no ambiente. Tente encontrá-las antes de consultar o writeup.

## Limites da prática

Faça os testes apenas nas duas VMs que você criou e no domínio `ad.lab.test` do seu laboratório. Sua conta Azure, a infraestrutura da provedora, outras assinaturas e serviços externos não fazem parte do exercício. Use as ferramentas com cuidado para não interromper o ambiente sem necessidade.

## Orientações

- Não é preciso adivinhar nomes ou senhas às cegas. As pistas estão nas ACLs, nos grupos, nos compartilhamentos e nas contas do laboratório.
- A quebra de hashes offline faz parte da atividade. Você deve trazer suas próprias ferramentas e uma lista de palavras, como `rockyou`. Elas não vêm instaladas nas VMs.
- Evite varreduras que sobrecarreguem as VMs. Derrubar o AD ou o servidor de arquivos não ajuda a resolver o exercício.
- Alguns caminhos alteram senhas, permissões e arquivos. Faça isso somente no seu laboratório. Se quiser começar de novo, use `./lab.sh reset`; ele apaga todo o progresso.

## O que registrar

- O valor de `codigo_lote` no arquivo final.
- Como você conseguiu a primeira identidade de domínio, chegou à conta Domain Admin e leu o arquivo.
- Quais configurações permitiram esse percurso e como você as corrigiria.

Esta versão é para estudo no seu próprio ambiente. Não há entrega nem submissão.
