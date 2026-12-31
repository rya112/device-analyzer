#!/usr/bin/env python3
"""Coleta dados do computador Linux (somente leitura) e gera um relatório HTML."""
import argparse
import datetime
import glob
import json
import os
import platform
import re
import shutil
import subprocess
import sys
from pathlib import Path

AQUI = Path(__file__).resolve().parent
# Caminhos fixos: executado com sudo, o script não deve chamar programas de pastas do usuário.
AMBIENTE = dict(os.environ, LC_ALL="C", PATH="/usr/sbin:/usr/bin:/sbin:/bin:/usr/local/bin")


def rodar(*cmd, codigos=(0,), limite=60):
    """Saída do comando, ou None se ele não existir, falhar ou demorar demais."""
    if not shutil.which(cmd[0], path=AMBIENTE["PATH"]):
        return None
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, errors="replace", timeout=limite, env=AMBIENTE)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r.stdout if r.returncode in codigos else None


def ler(caminho):
    try:
        return Path(caminho).read_text(errors="replace").strip() or None
    except OSError:
        return None


def inteiro(texto):
    try:
        return int(texto)
    except (TypeError, ValueError):
        return None


def gb(b):
    return round(b / 1024**3, 1)


def os_release():
    d = {}
    for linha in (ler("/etc/os-release") or "").splitlines():
        k, s, v = linha.partition("=")
        if s:
            d[k] = v.strip("\"'")
    return d


def pendentes():
    if shutil.which("apt"):
        s = rodar("apt", "list", "--upgradable")
        return None if s is None else sum("upgradable from" in x for x in s.splitlines())
    if shutil.which("dnf"):
        s = rodar("dnf", "-q", "check-update", "--cacheonly", codigos=(0, 100))
        return None if s is None else sum(bool(re.match(r"\S+\.\S+\s+\S+\s+\S+", x)) for x in s.split("Obsoleting")[0].splitlines())
    if shutil.which("checkupdates"):
        s = rodar("checkupdates", codigos=(0, 2))
        return None if s is None else len(s.splitlines())
    return None


def nome_volume(ponto):
    """Pontos de montagem removíveis e pastas pessoais revelam o usuário e o nome do disco."""
    if re.match(r"/(run/)?media/|/mnt/", ponto):
        return "Disco externo ou adicional"
    return re.sub(r"^/home/.+", "/home/<usuario>", ponto)


def volumes():
    saida, vistos = [], set()
    for linha in (ler("/proc/mounts") or "").splitlines():
        disp, ponto, tipo, opcoes = linha.split()[:4]
        if not disp.startswith("/dev/") or disp.startswith("/dev/loop") or tipo in ("squashfs", "iso9660") or disp in vistos or "ro" in opcoes.split(","):
            continue
        ponto = ponto.replace("\\040", " ")
        try:
            s = os.statvfs(ponto)
        except OSError:
            continue
        if not os.path.isdir(ponto) or not s.f_blocks:
            continue
        vistos.add(disp)
        usado = s.f_blocks - s.f_bfree
        saida.append({"nome": nome_volume(ponto), "tipo": tipo, "totalGB": gb(s.f_blocks * s.f_frsize), "livreGB": gb(s.f_bavail * s.f_frsize),
                      "livrePct": round(100 * s.f_bavail / ((usado + s.f_bavail) or 1))})
    return saida


def discos():
    saida = []
    try:
        itens = json.loads(rodar("lsblk", "-J", "-b", "-d", "-o", "NAME,MODEL,SIZE,ROTA,TYPE") or "{}").get("blockdevices", [])
    except ValueError:
        itens = []
    for d in itens:
        if d.get("type") != "disk" or re.match(r"zram|loop|ram", d["name"]):
            continue
        r = {"modelo": (d.get("model") or d["name"]).strip(), "tamanhoGB": gb(int(d.get("size") or 0)),
             "tipo": "HD" if str(d.get("rota")) in ("1", "True") else "SSD ou virtual", "saudavel": None, "desgastePct": None, "tempC": None}
        if os.geteuid() == 0:
            # O código de saída do smartctl é um mapa de bits; a resposta JSON vale mesmo quando ele não é zero.
            try:
                s = json.loads(rodar("smartctl", "-j", "-H", "-A", "/dev/" + d["name"], codigos=range(256)) or "{}")
            except ValueError:
                s = {}
            r["saudavel"] = s.get("smart_status", {}).get("passed")
            r["tempC"] = s.get("temperature", {}).get("current")
            r["desgastePct"] = s.get("nvme_smart_health_information_log", {}).get("percentage_used")
        saida.append(r)
    return saida


def bateria():
    for p in sorted(glob.glob("/sys/class/power_supply/*")):
        if ler(p + "/type") != "Battery" or ler(p + "/scope") == "Device":
            continue
        for tipo in ("energy", "charge"):
            cheia, orig = inteiro(ler(f"{p}/{tipo}_full")), inteiro(ler(f"{p}/{tipo}_full_design"))
            if cheia and orig:
                return {"presente": True, "saudePct": min(100, round(100 * cheia / orig)), "ciclos": inteiro(ler(p + "/cycle_count")) or None}
        return {"presente": True, "saudePct": None, "ciclos": None}
    return {"presente": False}


def temperaturas():
    saida = []
    for f in sorted(glob.glob("/sys/class/hwmon/hwmon*/temp*_input")):
        v = inteiro(ler(f))
        if v and 0 < v < 150000:
            saida.append({"Sensor": f"{ler(os.path.dirname(f) + '/name') or '?'} {ler(f.replace('_input', '_label')) or ''}".strip(), "°C": round(v / 1000)})
    return saida


def ativo(servico):
    s = rodar("systemctl", "is-active", servico, codigos=range(256))
    return None if s is None else s.strip() == "active"


def firewall():
    conf = ler("/etc/ufw/ufw.conf")
    if conf and re.search(r"^ENABLED=yes", conf, re.M):
        return True
    if ativo("firewalld") or ativo("nftables"):
        return True
    if os.geteuid() == 0:
        regras = rodar("nft", "list", "ruleset")
        if regras is not None:
            return bool(re.search(r"hook input[^}]*policy drop", regras))
    return False if conf else None


def criptografia():
    raiz = rodar("findmnt", "-n", "-o", "SOURCE", "/")
    if not raiz:
        return None
    # -s percorre a cadeia da partição raiz até o disco físico.
    tipos = rodar("lsblk", "-s", "-n", "-o", "TYPE", raiz.strip().split("[")[0])
    return None if not tipos else "crypt" in re.findall(r"\w+", tipos)


def secure_boot():
    s = rodar("mokutil", "--sb-state") or ""
    return True if "enabled" in s else False if "disabled" in s else None


def pacotes():
    for cmd in (("dpkg-query", "-W", "-f=${Package}\t${Version}\n"), ("rpm", "-qa", "--qf", "%{NAME}\t%{VERSION}\n"), ("pacman", "-Q")):
        s = rodar(*cmd)
        if s:
            return [{"Pacote": p[0], "Versão": p[1]} for p in (x.split() for x in sorted(s.splitlines())) if len(p) > 1]
    return []


def coletar():
    so = os_release()
    mem = {k: int(v) * 1024 for k, v in re.findall(r"^(\w+):\s+(\d+) kB", ler("/proc/meminfo") or "", re.M)}
    total, livre = mem.get("MemTotal", 0), mem.get("MemAvailable", 0)
    cpu = re.search(r"^(?:model name|Model)\s*:\s*(.+)", ler("/proc/cpuinfo") or "", re.M)
    dias = int(float((ler("/proc/uptime") or "0").split()[0]) // 86400)
    fim = so.get("SUPPORT_END")
    try:
        sem_suporte = datetime.date.fromisoformat(fim) < datetime.date.today() if fim else None
    except ValueError:
        sem_suporte = None
    falhas = rodar("systemctl", "--failed", "--no-legend", "--plain")
    falhas = [x.split()[0] for x in falhas.splitlines() if x.split()] if falhas else []
    video = [re.sub(r"^\S+ ", "", x) for x in (rodar("lspci") or "").splitlines() if re.search(r"VGA|3D|Display", x)]
    sshd = rodar("sshd", "-T") if os.geteuid() == 0 and (ativo("ssh") or ativo("sshd")) else None
    portas = sorted({(p[0], p[4].rsplit(":", 1)[1], "somente local" if p[4].startswith(("127.", "[::1]", "[::ffff:127.")) else "rede")
                     for p in (x.split() for x in (rodar("ss", "-H", "-tuln") or "").splitlines()) if len(p) > 4})
    vols, dis, bat, temps, pend = volumes(), discos(), bateria(), temperaturas(), pendentes()
    dmi = "/sys/class/dmi/id/"
    fatos = {
        "sistema": {"nome": so.get("PRETTY_NAME", "Linux"), "semSuporte": sem_suporte, "pendentes": pend, "ligadoDias": dias,
                    "reinicioPendente": os.path.exists("/var/run/reboot-required")},
        "memoria": {"totalGB": gb(total), "usoPct": round(100 * (total - livre) / total) if total and livre else None},
        "volumes": vols, "discos": dis, "bateria": bat, "servicosComFalha": falhas,
        "tempMaxC": max((t["°C"] for t in temps), default=None),
        "seguranca": {"firewall": firewall(), "criptografia": criptografia(), "secureBoot": secure_boot(),
                      "sshRoot": None if sshd is None else bool(re.search(r"^permitrootlogin yes", sshd, re.M) and re.search(r"^passwordauthentication yes", sshd, re.M))},
    }
    secoes = [
        {"titulo": "Equipamento", "dados": {
            "Fabricante": ler(dmi + "sys_vendor"), "Modelo": ler(dmi + "product_name"), "Placa-mãe": ler(dmi + "board_name"),
            "BIOS": " ".join(filter(None, (ler(dmi + "bios_version"), ler(dmi + "bios_date")))) or None,
            "Processador": cpu.group(1) if cpu else None, "Núcleos lógicos": os.cpu_count(),
            "Memória (GB)": gb(total), "Vídeo": "; ".join(video) or None}},
        {"titulo": "Sistema", "dados": {"Distribuição": so.get("PRETTY_NAME"), "Kernel": platform.release(), "Arquitetura": platform.machine(),
                                       "Dias ligado": dias, "Fim do suporte informado": fim}},
        {"titulo": "Discos físicos", "linhas": [{"Modelo": d["modelo"], "Tipo": d["tipo"], "Tamanho (GB)": d["tamanhoGB"],
                                                "Desgaste (%)": d["desgastePct"], "Temperatura (°C)": d["tempC"]} for d in dis]},
        {"titulo": "Volumes", "linhas": [{"Volume": v["nome"], "Formato": v["tipo"], "Total (GB)": v["totalGB"], "Livre (GB)": v["livreGB"]} for v in vols]},
        {"titulo": "Temperaturas", "linhas": temps},
        {"titulo": "Portas abertas", "linhas": [{"Protocolo": a, "Porta": b, "Alcance": c} for a, b, c in portas]},
        {"titulo": "Pacotes instalados", "longa": True, "linhas": pacotes()},
    ]
    if bat["presente"]:
        secoes.insert(2, {"titulo": "Bateria", "dados": {"Capacidade atual (%)": bat["saudePct"], "Ciclos": bat["ciclos"]}})
    return fatos, secoes


def achar(nome, *pastas):
    for p in pastas:
        if (p / nome).is_file():
            return p / nome
    sys.exit(f"Arquivo {nome} não encontrado. Extraia o pacote completo e tente de novo.")


def main():
    a = argparse.ArgumentParser(description=__doc__)
    a.add_argument("-s", "--saida", type=Path, default=Path.cwd() / "relatorios", help="pasta do relatório")
    a.add_argument("--nao-abrir", action="store_true", help="não abrir o relatório no navegador")
    op = a.parse_args()
    modelo = achar("modelo.html", AQUI, AQUI.parent / "comum").read_text(encoding="utf-8")
    versao = achar("VERSION", AQUI, AQUI.parent).read_text().strip()
    root = os.geteuid() == 0
    print("Coletando dados, aguarde...")
    fatos, secoes = coletar()
    agora = datetime.datetime.now()
    dados = {"plataforma": "linux", "versao": versao, "geradoEm": agora.strftime("%d/%m/%Y %H:%M"), "fatos": fatos, "secoes": secoes,
             "aviso": "" if root else "Coleta sem sudo: alguns itens não puderam ser verificados."}
    nova = not op.saida.exists()
    op.saida.mkdir(parents=True, exist_ok=True)
    destino = op.saida / f"diagnostico-linux-{agora:%Y%m%d-%H%M%S}.html"
    texto = json.dumps(dados, ensure_ascii=False).replace("<", "\\u003c")
    # 0600: o relatório lista falhas de segurança. O_EXCL e O_NOFOLLOW impedem gravar sobre um arquivo ou link já existente.
    fd = os.open(destino, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with open(fd, "w", encoding="utf-8") as f:
        f.write(modelo.replace("__DADOS__", texto, 1))
    dono = os.environ.get("SUDO_UID")
    if root and dono:
        for p in [destino] + [op.saida] * nova:
            os.chown(p, int(dono), int(os.environ.get("SUDO_GID", dono)), follow_symlinks=False)
    print(f"Relatório criado: {destino}")
    if not op.nao_abrir and not root and os.environ.get("DISPLAY", os.environ.get("WAYLAND_DISPLAY")) and shutil.which("xdg-open"):
        subprocess.Popen(["xdg-open", str(destino)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


if __name__ == "__main__":
    main()
