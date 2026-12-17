#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

echo "==> [1/4] Validando sintaxis Bash..."
for shfile in \
    restore-profile.sh \
    iso-profile-snapshot/sinergia-post-install.sh; do
    if [[ ! -f "$shfile" ]]; then
        echo "ERROR: No se encontró $shfile"
        exit 1
    fi
    bash -n "$shfile"
    echo "    OK: $shfile"
done

echo "==> [2/4] Validando sintaxis Python (Arkea)..."
python3 - <<'PY'
import pathlib, py_compile, sys

root = pathlib.Path(".")
targets = list(root.glob("sinergia_installer/**/*.py")) + \
          list(root.glob("iso-profile-snapshot/airootfs-opt-sinergia-installer/sinergia_installer/**/*.py"))

if not targets:
    print("ERROR: No se encontraron archivos .py en sinergia_installer/")
    sys.exit(1)

for pyfile in sorted(targets):
    py_compile.compile(str(pyfile), doraise=True)

print(f"    OK: {len(targets)} archivos Python compilados sin errores.")
PY

echo "==> [3/4] Validando heredocs y bloques XML en sinergia-post-install.sh..."
python3 - <<'PY'
import pathlib, re, sys

sp = pathlib.Path("iso-profile-snapshot/sinergia-post-install.sh")
txt = sp.read_text(encoding="utf-8")

# 1. Verificar que los heredocs críticos estén abiertos y cerrados en orden
for marker in ("EOF_GNOME_LOCAL_DB", "EOF_XFCE_DESKTOP"):
    open_m = re.search(rf"<<['\"]?{marker}['\"]?\b", txt)
    close_m = re.search(rf"^[ \t]*{marker}[ \t]*$", txt, flags=re.MULTILINE)
    if open_m and not close_m:
        print(f"ERROR: Heredoc {marker} abierto pero sin cierre.")
        sys.exit(1)
    if open_m and close_m and close_m.start() <= open_m.start():
        print(f"ERROR: El cierre de {marker} aparece antes de su apertura.")
        sys.exit(1)

# 2. Verificar que no haya código bash colado dentro del heredoc de dconf ni de xfce4-desktop.xml
gnome_block = re.search(r"<<EOF_GNOME_LOCAL_DB\n(.*?)\nEOF_GNOME_LOCAL_DB", txt, flags=re.DOTALL)
if gnome_block and any(k in gnome_block.group(1) for k in ("for _bg", "for _u", "mkdir -p")):
    print("ERROR: Hay comandos Bash colados dentro de EOF_GNOME_LOCAL_DB.")
    sys.exit(1)

xfce_block = re.search(r"<<EOF_XFCE_DESKTOP\n(.*?)\nEOF_XFCE_DESKTOP", txt, flags=re.DOTALL)
if xfce_block:
    body = xfce_block.group(1)
    if any(k in body for k in ("for _u", "mkdir -p", "chown -R")):
        print("ERROR: Hay comandos Bash colados dentro de EOF_XFCE_DESKTOP.")
        sys.exit(1)
    if "</channel>" not in body:
        print("ERROR: Falta </channel> dentro de EOF_XFCE_DESKTOP.")
        sys.exit(1)

print("    OK: heredocs de GNOME y XFCE limpios y bien cerrados.")
PY

echo "==> [4/4] Validando fondos FHD en iso-profile-snapshot/airootfs-assets/..."
ASSETS_DIR="iso-profile-snapshot/airootfs-assets"
REQUIRED_ASSETS=(
    "sinergia_comunidad_neon_fhd.png"
    "sinergia_cooperacion_fhd.png"
    "sinergia_g_fhd.jpg"
    "sinergia_gemini_fhd.jpg"
    "sinergia_placa_acero_fhd.png"
)

missing=0
for asset in "${REQUIRED_ASSETS[@]}"; do
    if [[ ! -f "${ASSETS_DIR}/${asset}" ]]; then
        echo "ERROR: Falta asset ${ASSETS_DIR}/${asset}"
        missing=1
    fi
done
if [[ "$missing" -ne 0 ]]; then
    exit 1
fi
echo "    OK: todos los fondos FHD verificados."

echo "==> PREFLIGHT OK: listo para ejecutar restore-profile.sh y mkarchiso."
