#!/usr/bin/env bash
# FGA City — запуск. Находит Godot 4 и стартует проект.
#
#   ./run.sh                 играть
#   ./run.sh -e              открыть в редакторе Godot
#   ./run.sh -- --seed=123   другой сид генерации города
#   ./run.sh -- --fps        замер FPS (2 фазы: фикс. масштаб, потом адаптивный)
#   ./run.sh -- --shot=1     скриншот (1–8) в .shots/  (8 — главное меню)
#   ./run.sh -- --selftest   автопроверка коллизий/физики
#
# Godot ищется так: $GODOT_BIN → godot4 в PATH → godot в PATH → ~/.local/bin/godot4.
# Если его нет: sudo pacman -S godot   (или скачайте бинарник с godotengine.org).
set -euo pipefail
cd "$(dirname "$0")"

GODOT="${GODOT_BIN:-}"
if [[ -z "$GODOT" ]]; then
	for candidate in godot4 godot; do
		if command -v "$candidate" >/dev/null 2>&1; then
			GODOT="$candidate"
			break
		fi
	done
fi
if [[ -z "$GODOT" ]]; then
	for candidate in "$HOME/.local/bin/godot4" "$HOME"/.local/share/godot/Godot_v*_linux.x86_64; do
		if [[ -x "$candidate" ]]; then
			GODOT="$candidate"
			break
		fi
	done
fi
if [[ -z "$GODOT" ]]; then
	echo "Godot 4 не найден."
	echo "Установите:  sudo pacman -S godot"
	echo "или укажите:  GODOT_BIN=/путь/к/godot ./run.sh"
	exit 1
fi

exec "$GODOT" --path . "$@"
