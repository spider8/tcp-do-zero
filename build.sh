#!/bin/bash
# Compila o TCP do zero e monta "build/TCP do zero.app".
#   ./build.sh          compila (release)
#   ./build.sh debug    compila em modo debug
#   ./build.sh run      compila, fecha a instância anterior e abre a nova
#   ./build.sh run -route network   abre direto numa tela (welcome, network, sender,
#                                   challenges, checkpoint:<id>, reading:<id>)
#   ./build.sh run -route sender -scenario janela -step 60
#                                   o laboratório num cenário (handshake, perda, janela,
#                                   roteamento, desafio-rajada, …) e num passo
#   ./build.sh run -appearance light   uma aparência (light, dark, light-hc, dark-hc)
#   ./build.sh run -window 1100x680     a janela num tamanho (nunca abaixo do mínimo)
#   ./build.sh run -route checkpoint:sender -test solution
#                                   roda os testes com a solução (ou starter, ou um arquivo .ts)
#                                   sem gravar no progresso; em challenges, roda os desafios
set -euo pipefail
cd "$(dirname "$0")"

CONFIG=release
[ "${1:-}" = "debug" ] && CONFIG=debug

echo "Compilando ($CONFIG)..."
swift build -c "$CONFIG" --product TCPDoZero
BIN=$(swift build -c "$CONFIG" --show-bin-path)/TCPDoZero

APP="build/TCP do zero.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp "$BIN" "$APP/Contents/MacOS/TCPDoZero"
cp -R Resources/. "$APP/Contents/Resources/"
# O ícone em camadas do Icon Composer vira Assets.car (com o vidro do macOS 26) e um .icns de reserva.
Icon/compile.sh
cp Icon/out/Assets.car Icon/out/AppIcon.icns "$APP/Contents/Resources/"

codesign --force --sign - "$APP" >/dev/null
# Sem isso o Finder e o Dock podem continuar com o ícone guardado da build anterior.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"
echo "Pronto: $APP"

if [ "${1:-}" = "run" ]; then
  pkill -x TCPDoZero 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -x TCPDoZero >/dev/null || break
    sleep 0.2
  done
  # O LaunchServices leva cerca de 1 s para soltar o app fechado; antes disso o open dá -600.
  for attempt in 1 2 3 4; do
    open "$APP" --args "${@:2}" 2>/dev/null && break
    if [ "$attempt" = 4 ]; then
      echo "Não consegui abrir $APP. Tente: open $APP" >&2
      exit 1
    fi
    sleep 1
  done
fi
