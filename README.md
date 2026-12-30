# Pinkori Shield

Локальный блокировщик выбранных доменов через файл Windows hosts (Windows 10/11).

## Быстрый запуск

1. Скачай ZIP репозитория и распакуй его.
2. Открой папку `app`.
3. Запусти `Run-PinkoriShield.bat`.
4. Подтверди запрос UAC от Windows.
5. Нажми «Включить / обновить».

Чтобы снять блокировку, снова запусти приложение и нажми «Снять блокировку».

## Структура

- `app/PinkoriShield.ps1` — графический интерфейс.
- `app/PinkoriShield.Core.psm1` — проверка конфигурации и безопасная работа с hosts.
- `app/Run-PinkoriShield.bat` — запуск в STA-режиме.
- `config/domains.txt` — единый список точных доменных имён.
- `tests/PinkoriShield.Tests.ps1` — автоматические регрессионные тесты.
- `.github/workflows/pinkori-shield-checks.yml` — проверки PowerShell на Windows при push и pull request.

## Важно

Pinkori Shield изменяет только локальный файл hosts на компьютере, где запущено приложение. Он не выключает удалённые серверы, не воздействует на чужие устройства и не устанавливает, опасен ли сайт. VPN, прокси, DNS-over-HTTPS и другие сетевые настройки могут обходить hosts. Не добавляй общие IP-адреса хостингов и CDN.

Подробности и ограничения: [docs/README.md](docs/README.md).
