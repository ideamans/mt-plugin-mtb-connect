#!/bin/bash
# パターン1: この Mac。試験用の mtb と、試験用の設定ディレクトリ（いつもの ~/.config/mtb には触れない）でシェルを開く。
# 抜けるときは exit。
#
# PATH の先頭に足すだけでは足りない: シェルの起動ファイル（~/.zshrc など）が ~/.local/bin を先頭に足し直すので、
# インストール済みの mtb が勝ってしまう。起動ファイルを読んだあとで、もう一度先頭に置く。
HERE=$(cd "$(dirname "$0")" && pwd)
[ -x "$HERE/bin/mtb" ] || { echo "先に ./build.sh を実行してください"; exit 1; }
mkdir -p "$HERE/local-config" "$HERE/.shell"
export MTB_CONFIG_DIR="$HERE/local-config" MTB_LANG=ja MTB_TRY_BIN="$HERE/bin"
cat > "$HERE/.shell/.zshrc" <<'RC'
[ -f "$HOME/.zshrc" ] && ZDOTDIR="$HOME" source "$HOME/.zshrc"
export PATH="$MTB_TRY_BIN:$PATH"
PROMPT="[mtb-try] $PROMPT"
RC
cat > "$HERE/.shell/bashrc" <<'RC'
[ -f "$HOME/.bashrc" ] && source "$HOME/.bashrc"
export PATH="$MTB_TRY_BIN:$PATH"
PS1="[mtb-try] $PS1"
RC
echo "試験用のシェルです（mtb = $HERE/bin/mtb、設定 = $HERE/local-config）。終わったら exit。"
echo "  mtb profile add local   →   管理画面の URL に http://localhost:8093/mt/admin"
case "${SHELL:-}" in
  */zsh) ZDOTDIR="$HERE/.shell" exec zsh -i ;;
  *) exec bash --rcfile "$HERE/.shell/bashrc" -i ;;
esac
