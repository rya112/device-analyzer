# Device Analyzer

Analisa hardware, software e segurança de computadores e celulares e cria um relatório HTML em português, com sugestões de melhoria. O relatório fica só no seu aparelho.

## Como usar

1. Baixe o pacote do seu sistema na página [Releases](https://github.com/rya112/device-analyzer/releases) e extraia tudo.
2. Execute:
   - **Windows:** dois cliques em `Executar.bat`
   - **Linux:** `sudo python3 diagnostico.py`
   - **Android:** conecte o celular ao computador por USB e siga as [instruções](android/LEIA-ME.md)
3. Siga a lista do relatório: o mais urgente vem primeiro. Para levar a um técnico, use **Imprimir ficha**.

| Sistema | Pacote | Instruções |
|---|---|---|
| Windows 10 e 11 | `diagnostico-windows-X.Y.Z.zip` | [windows](windows/LEIA-ME.md) |
| Linux | `diagnostico-linux-X.Y.Z.zip` | [linux](linux/LEIA-ME.md) |
| Android, via USB | `diagnostico-android-X.Y.Z.zip` | [android](android/LEIA-ME.md) |

macOS e iPhone ainda não são analisados.

## Sugestões e IA

O relatório aplica regras fixas e aponta o que melhorar, sem internet. No final há um texto pronto para colar em uma IA, se você quiser uma segunda análise. Revise-o antes: ele pode revelar programas e configurações.

Itens que o sistema não informou aparecem como **Não verificado**, nunca como "em ordem".

## Privacidade e segurança

- **Não são coletados:** número de série, IMEI, endereço IP, nome do computador, nome de usuário, contas, senhas nem arquivos pessoais.
- **O relatório contém:** modelo do aparelho, programas instalados e falhas de segurança. Não o publique nem o anexe a uma issue.
- **Alterações no aparelho:** nenhuma configuração é mudada. São criados apenas o relatório e arquivos temporários, apagados ao final.
- **Internet:** o relatório não acessa a rede. No Windows, a consulta de atualizações usa o próprio Windows Update; use `-SemAtualizacoes` para evitá-la.
- **Administrador:** é opcional. Serve para ler a saúde dos discos e outros itens protegidos.
- **Integridade:** compare o SHA-256 do pacote com o `SHA256SUMS.txt` da release. Os scripts não têm assinatura digital.

Encontrou uma falha de segurança? Abra uma issue sem dados do seu aparelho.

## Estrutura

- `comum/modelo.html`: aparência e regras de análise, iguais para todos os sistemas
- `windows/`, `linux/`, `android/`: coletores
- `ferramentas/empacotar.py`: gera os pacotes em `dist/`
- `testes/`: `node --test testes/analise.test.js` e `python3 -m unittest discover testes`
- `docs/pesquisa.md`: projetos existentes avaliados

## Publicar uma versão

1. Altere `VERSION` seguindo o versionamento semântico, faça o commit e envie para `main`.
2. Em [Actions > Release](https://github.com/rya112/device-analyzer/actions/workflows/release.yml), clique em **Run workflow**. A tag é criada a partir do arquivo `VERSION`.

O GitHub Actions roda os testes no Windows e no Linux e só então publica a release com os pacotes e o `SHA256SUMS.txt`.

## Licença

[MIT](LICENSE)
