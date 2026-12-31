# Diagnóstico para Android

O celular é analisado por um computador, via cabo USB. Não exige root e nenhum app é instalado. Um script temporário é copiado para o celular e apagado ao final.

1. No celular, em Configurações > Sobre o telefone, toque sete vezes em **Número da versão**. Depois ative **Depuração USB** em Opções do desenvolvedor.
2. No computador, instale o Android Platform Tools:
   - Windows: `winget install Google.PlatformTools`
   - Ubuntu ou Debian: `sudo apt install adb`
   - macOS: `brew install android-platform-tools`
3. Conecte o cabo, desbloqueie o celular e aceite a autorização.
4. Execute `Executar.bat` no Windows ou `sh diagnostico.sh` no Linux e no macOS.
5. Ao terminar, **desative a Depuração USB**.
