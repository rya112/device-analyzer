# Diagnóstico para Linux

Requer Python 3.7 ou mais novo, sem pacotes adicionais.

```sh
sudo python3 diagnostico.py
```

Sem `sudo` também funciona, com menos dados. O relatório fica em `relatorios/`, na pasta atual. Com `sudo`, abra o arquivo manualmente. Só o seu usuário pode lê-lo.

Para ler a saúde dos discos, instale o `smartmontools`. Opções: `--nao-abrir` e `--saida PASTA`.
