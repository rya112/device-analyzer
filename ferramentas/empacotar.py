#!/usr/bin/env python3
"""Gera em dist/ um .zip por sistema e o arquivo SHA256SUMS.txt."""
import hashlib
import shutil
import zipfile
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
versao = (RAIZ / "VERSION").read_text().strip()
dist = RAIZ / "dist"
shutil.rmtree(dist, ignore_errors=True)
dist.mkdir()
somas = []
for sistema in ("windows", "linux", "android"):
    nome = f"diagnostico-{sistema}-{versao}"
    arquivos = sorted(p for p in (RAIZ / sistema).iterdir() if p.is_file()) + [RAIZ / "comum/modelo.html", RAIZ / "VERSION", RAIZ / "LICENSE"]
    with zipfile.ZipFile(dist / f"{nome}.zip", "w", zipfile.ZIP_DEFLATED) as z:
        for a in arquivos:
            # Data fixa e permissões explícitas: o mesmo código gera sempre o mesmo pacote.
            i = zipfile.ZipInfo(f"{nome}/{a.name}")
            i.compress_type = zipfile.ZIP_DEFLATED
            i.create_system = 3
            i.external_attr = (0o100755 if a.suffix in (".sh", ".py") else 0o100644) << 16
            z.writestr(i, a.read_bytes())
    somas.append(f"{hashlib.sha256((dist / f'{nome}.zip').read_bytes()).hexdigest()}  {nome}.zip")
(dist / "SHA256SUMS.txt").write_text("\n".join(somas) + "\n")
print("\n".join(somas))
