# Diagnóstico para Windows

Requer Windows 10 ou 11. Não instala nada.

1. Extraia o `.zip` inteiro em uma pasta.
2. Dê dois cliques em `Executar.bat`. Quando o Windows pedir permissão, clique em **Sim**. Com **Não**, a análise continua com menos dados.
3. O relatório abre no navegador e fica salvo na pasta `relatorios`.

O Windows pode avisar que o arquivo veio da internet, porque ele não tem assinatura digital. Confira antes o SHA-256 publicado na release: `Get-FileHash arquivo.zip`.

Opções: no terminal, `Executar.bat -SemAtualizacoes` pula a consulta ao Windows Update; `-NaoAbrir` não abre o navegador; `-Saida PASTA` muda o destino.
