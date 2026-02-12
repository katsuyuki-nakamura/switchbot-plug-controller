## 概要

<!-- 変更の概要を簡潔に記載 -->

## 変更内容

<!-- 変更の詳細を箇条書きで記載 -->

## テスト

<!-- テスト方法・結果を記載 -->
```bash
pytest
pytest --cov=switchbot_plug --cov-report=term-missing
ruff check src/ tests/
mypy src/
```

## 関連 Issue

<!-- Closes #N -->
