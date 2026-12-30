# Pinkori Shield

**Локальный блокировщик Pinkori для Windows 10/11.**

Программа ограничивает доступ к перечисленным ниже доменам только на том компьютере, где её запустили. Она не отключает сайт для других людей, не обращается к серверам с атаками и не меняет репозиторий исходного сайта.

> Важно: наличие домена в исходном коде само по себе не доказывает, что он опасен. Используй блокировку только если действительно хочешь ограничить доступ к Pinkori на своём устройстве.

## Запуск

1. Скачай репозиторий на свой Windows-компьютер.
2. Запусти файл `Run-PinkoriShield.bat`.
3. Подтверди запрос Windows на права администратора.
4. В окне Pinkori Shield нажми **«Включить блокировку»**.
5. Чтобы вернуть доступ, снова запусти программу и нажми **«Снять блокировку»**.

## Что делает программа

- Добавляет отдельный блок записей в Windows hosts для 14 перечисленных доменов.
- Сохраняет исходную копию hosts в `%ProgramData%\PinkoriShield\hosts.before-pinkori-shield.bak`.
- Удаляет при выключении только собственный блок между специальными маркерами; другие строки hosts сохраняются.
- Обновляет локальный DNS-кэш Windows.
- Показывает текущий статус.

## Домены

```text
pinkoristudio.vercel.app
pinkori-game.vercel.app
pinkori-cdn.vercel.app
pinkori-open-game-detals.vercel.app
pinkori-id.vercel.app
pinkori-friend.vercel.app
pinkori-text-chat.vercel.app
pinkori-friends.vercel.app
pinkori-messanges.vercel.app
pinkori-voice-chat.vercel.app
quick-sign-in.vercel.app
pinkori-profile.vercel.app
pinkori-avatar.vercel.app
pinkori-pibux.vercel.app
```

Общие домены Discord CDN намеренно не добавлены: их блокировка может нарушить работу других приложений и сайтов.

## Файлы

- `PinkoriShield.ps1` — графическое приложение и логика блокировки.
- `Run-PinkoriShield.bat` — запуск приложения.
- `domains.txt` — список доменов для справки.

Приложение использует Windows PowerShell и встроенные компоненты Windows. Файл `.exe` пока не собирается: запускай BAT-файл.
