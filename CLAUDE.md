# Rule
- 閱讀 [RULE.md](./RULE.md)

# Python 環境
- 需要 Python 工具時，使用專案根目錄的 virtualenv：`.venv/`（以 `virtualenv .venv` 建立，Python 3.10）。
- 執行時直接用 `.venv/bin/<工具>`（例如 `.venv/bin/slither .`），或先 `source .venv/bin/activate`。
- 新的 Python 套件請裝進這個環境：`.venv/bin/pip install <套件>`，不要裝到系統或 `~/.local`。
- 已安裝：`slither-analyzer`（含 `crytic-compile`），會透過 `forge` 編譯本專案。
