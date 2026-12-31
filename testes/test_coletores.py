"""python3 -m unittest discover testes  (testa os coletores de ponta a ponta no Linux)"""
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
# adb falso: devolve o exemplo gravado, sem precisar de um celular.
ADB = """#!/bin/sh
[ "$1" = devices ] && { printf 'List of devices attached\\n%s\\n' "$ADB_LISTA"; exit; }
[ "$3 $4" = "shell sh" ] && cat "$ADB_EXEMPLO"
exit 0
"""


def dados(pasta):
    arquivo, = Path(pasta).glob("*.html")
    html = arquivo.read_text(encoding="utf-8")
    assert "__DADOS__" not in html
    return json.loads(re.search(r'id="dados">\n(.*?)\n</script>', html, re.S).group(1))


class Coletores(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.t = Path(t.name)
        (self.t / "bin").mkdir()
        (self.t / "bin/adb").write_text(ADB)
        (self.t / "bin/adb").chmod(0o755)
        self.exemplo = RAIZ / "testes/android-exemplo.txt"
        self.env = dict(os.environ, PATH=f"{self.t}/bin:{os.environ['PATH']}", ADB_EXEMPLO=str(self.exemplo), ADB_LISTA="abc\tdevice")

    def rodar(self, *cmd, **env):
        return subprocess.run(cmd, env={**self.env, **env}, capture_output=True, text=True)

    def test_linux(self):
        r = self.rodar("python3", str(RAIZ / "linux/diagnostico.py"), "--nao-abrir", "-s", str(self.t / "r"))
        self.assertEqual(r.returncode, 0, r.stderr)
        d = dados(self.t / "r")
        self.assertGreater(d["fatos"]["memoria"]["totalGB"], 0)
        self.assertTrue(d["fatos"]["volumes"])
        arquivo, = (self.t / "r").glob("*.html")
        self.assertEqual(arquivo.stat().st_mode & 0o777, 0o600)
        self.assertNotIn(platform.node(), json.dumps(d["fatos"]))

    def test_linux_oculta_usuario(self):
        sys.path.insert(0, str(RAIZ / "linux"))
        import diagnostico
        for ponto in ("/media/maria/FOTOS", "/run/media/maria/X", "/home/maria"):
            self.assertNotIn("maria", diagnostico.nome_volume(ponto))

    def test_coletor_android_descarta_identificadores(self):
        # Executa o coletor real com comandos do Android simulados.
        for nome, corpo in {"getprop": "echo x", "settings": "echo null", "pm": "echo",
                            "dumpsys": "printf '  level: 5\\n  serial: SEGREDO\\n  Battery QR: SEGREDO\\n'"}.items():
            f = self.t / "bin" / nome
            f.write_text(f"#!/bin/sh\n{corpo}\n")
            f.chmod(0o755)
        s = self.rodar("sh", str(RAIZ / "android/coletor.sh")).stdout
        self.assertIn("level: 5", s)
        self.assertNotIn("SEGREDO", s)

    def conferir_android(self, r):
        self.assertEqual(r.returncode, 0, r.stderr + r.stdout)
        self.assertEqual(dados(self.t / "r")["bruto"].strip(), self.exemplo.read_text().strip())

    def test_android_sh(self):
        self.conferir_android(self.rodar("sh", str(RAIZ / "android/diagnostico.sh"), "-n", "-o", str(self.t / "r")))

    @unittest.skipUnless(shutil.which("pwsh"), "pwsh ausente")
    def test_android_ps1(self):
        self.conferir_android(self.rodar("pwsh", "-NoProfile", "-File", str(RAIZ / "android/diagnostico.ps1"), "-NaoAbrir", "-Saida", str(self.t / "r")))

    def test_android_erros(self):
        for lista, trecho in (("", "Nenhum celular"), ("abc\tunauthorized", "Desbloqueie"), ("abc\tdevice\ndef\tdevice", "mais de um")):
            r = self.rodar("sh", str(RAIZ / "android/diagnostico.sh"), "-n", ADB_LISTA=lista)
            self.assertEqual(r.returncode, 1)
            self.assertIn(trecho, r.stderr)

    def test_powershell_com_bom(self):
        for f in RAIZ.glob("*/*.ps1"):
            self.assertTrue(f.read_bytes().startswith(b"\xef\xbb\xbf"), f"{f} precisa de UTF-8 com BOM")


if __name__ == "__main__":
    unittest.main()
