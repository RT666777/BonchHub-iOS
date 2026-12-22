<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/cover-dark.svg">
  <img alt="Bonch Hub. Расписание учебного дня: прошедшая пара отмечена, у текущей идёт обратный отсчёт" src="Documentation/Assets/cover-light.svg" width="100%">
</picture>

<p align="center">
  <a href="https://github.com/RT666777/BonchHub-iOS/actions/workflows/build.yml"><img alt="Сборка" src="https://github.com/RT666777/BonchHub-iOS/actions/workflows/build.yml/badge.svg"></a>
  <img alt="iOS 18+" src="https://img.shields.io/badge/iOS-18%2B-0088FF">
  <img alt="watchOS 11+" src="https://img.shields.io/badge/watchOS-11%2B-0088FF">
  <a href="LICENSE"><img alt="Apache 2.0" src="https://img.shields.io/badge/code-Apache%202.0-FF9500"></a>
</p>
<p align="center"><b>Русский</b> · <a href="README.en.md">English</a></p>

# Bonch Hub для iOS

Приложение для студентов СПбГУТ. Показывает расписание, оценки и сообщения из личного кабинета. Кроме этого, в нём есть карта корпусов, чаты между студентами, лента и задачи.

Здесь лежит исходный код приложения для iPhone и виджета для Apple Watch. Кода сервера в репозитории нет, поэтому сборка по умолчанию работает на вымышленных данных.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/schedule-dark.webp"><img alt="Расписание" src="Documentation/Assets/screens/schedule-light.webp" width="32%"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/navigator-dark.webp"><img alt="Навигатор" src="Documentation/Assets/screens/navigator-light.webp" width="32%"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/users-dark.webp"><img alt="Сообщения" src="Documentation/Assets/screens/users-light.webp" width="32%"></picture>
</p>
<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/tasks-dark.webp"><img alt="Задачи" src="Documentation/Assets/screens/tasks-light.webp" width="32%"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/diary-dark.webp"><img alt="Дневник" src="Documentation/Assets/screens/diary-light.webp" width="32%"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/feed-dark.webp"><img alt="Лента" src="Documentation/Assets/screens/feed-light.webp" width="32%"></picture>
</p>

<details>
<summary>Ещё четыре экрана</summary>

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/profile-dark.webp"><img alt="Профиль" src="Documentation/Assets/screens/profile-light.webp" width="32%"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/group-dark.webp"><img alt="Группа" src="Documentation/Assets/screens/group-light.webp" width="32%"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/teachers-dark.webp"><img alt="Преподаватели" src="Documentation/Assets/screens/teachers-light.webp" width="32%"></picture>
</p>
<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="Documentation/Assets/screens/semester-progress-dark.webp"><img alt="Ход семестра" src="Documentation/Assets/screens/semester-progress-light.webp" width="32%"></picture>
</p>

</details>

## Разделы приложения

**Вкладки**

| Раздел | Что в нём |
|---|---|
| Занятия | Расписание группы, изменения в нём, сравнение с другими группами, фото аудиторий, отметка на паре |
| Чаты | Личные и групповые чаты, переписка с преподавателями, файлы группы |
| Профиль | Студенческая карточка, стена, друзья, награды, настройки |
| Меню | Всё остальное, см. ниже |

**Меню**

| Раздел | Что в нём |
|---|---|
| Задачи | Личный список дел, задачу можно привязать к паре |
| Группа | Объявления и домашние задания |
| Дневник | Оценки, пропуски и средний балл |
| Аттестация, Зачётка, Учебный план | Данные из личного кабинета |
| Ход семестра | Сколько занятий по каждому предмету прошло и сколько осталось |
| Навигатор | Планы этажей, поиск аудитории и маршрут до неё |
| Wi-Fi | Доступ к сети университета |
| Автопосещение | Автоматическая отметка в начале занятия |
| Преподаватели | Расписание и отзывы |
| Лента | Записи студентов и сообществ |
| Знакомства | Анкеты студентов |
| Пользователи, Статистика | Список пользователей и цифры по приложению |

**Виджеты:** следующая пара (экран «Домой», экран блокировки, Apple Watch) и ближайшие задачи (экран «Домой»).

## Запуск через ИИ-агента

Подойдёт агент, который умеет выполнять команды на вашем Mac, например Claude Code. Скопируйте промпт и отправьте ему.

**Запустить в симуляторе**

```text
Склонируй https://github.com/RT666777/BonchHub-iOS, прочитай AGENTS.md и запусти приложение в симуляторе. Если на Mac чего-то не хватает, скажи, что установить.
```

**Поставить на свой iPhone**

```text
Склонируй https://github.com/RT666777/BonchHub-iOS, прочитай AGENTS.md и установи приложение с демо-данными на мой iPhone. Он подключён кабелем. Говори, что мне нажимать.
```

**Что-то изменить**

```text
Склонируй https://github.com/RT666777/BonchHub-iOS, прочитай AGENTS.md и сделай вот что: <опишите изменение>. Проверь в симуляторе и покажи снимки до и после.
```

**Предложить изменение в проект**

```text
Проверь мои изменения по AGENTS.md и CONTRIBUTING.md, сделай форк https://github.com/RT666777/BonchHub-iOS и открой пул-реквест. Перед отправкой покажи мне, что в него войдёт.
```

## Запуск вручную

Нужен Mac с Xcode 26.6 или новее и установленными платформами iOS и watchOS. После клонирования одна команда проверит всё это, соберёт приложение и откроет его в симуляторе:

```bash
bash Scripts/setup.sh
```

То же самое в Xcode:

1. Открыть [BonchHub.xcodeproj](BonchHub.xcodeproj).
2. Выбрать схему **BonchHub** и симулятор iPhone.
3. Нажать **⌘R**.

Входить в аккаунт не нужно: приложение откроется от имени вымышленного студента.

Скрипт собирает приложение, открывает в симуляторе указанный экран и сохраняет снимок:

```bash
bash Scripts/demo.sh menu/navigator
```

Адреса остальных экранов есть в [карте экранов](Documentation/Features.md).

## Код

Приложение написано на SwiftUI и UIKit. Минимальные версии: iOS 18 и watchOS 11.

| Папка | Что в ней |
|---|---|
| [Screens](BonchHub/Screens), [Views](BonchHub/Views) | Большинство экранов: расписание, профиль, дневник, преподаватели, меню |
| [Messaging](BonchHub/Messaging) | Чаты ([описание](Documentation/Modules/Messaging.md)) |
| [Navigator](BonchHub/Navigator) | Карта корпусов и маршруты ([описание](Documentation/Modules/Navigator.md)) |
| [Tasks](BonchHub/Tasks), [GroupBoard](BonchHub/GroupBoard) | Задачи и раздел «Группа» |
| [Feed](BonchHub/Feed), [Wall](BonchHub/Wall), [Dating](BonchHub/Dating) | Лента, стена, знакомства |
| [CommentThreads](BonchHub/CommentThreads), [ReviewComments](BonchHub/ReviewComments) | Комментарии |
| [Network](BonchHub/Network) | Запросы к серверу и личному кабинету ([описание](Documentation/Modules/Network.md)) |
| [Services](BonchHub/Services), [Models](BonchHub/Models) | Общие хранилища, кэш, демо-данные, модели |
| [Components](BonchHub/Components) | Общие элементы интерфейса |
| [Search](BonchHub/Search), [Spotlight](BonchHub/Spotlight), [DeepLinking](BonchHub/DeepLinking) | Поиск по приложению и ссылки на экраны |
| [Onboarding](BonchHub/Onboarding), [WhatsNew](BonchHub/WhatsNew), [Roadmap](BonchHub/Roadmap) | Первый запуск, список новинок, дорожная карта |
| [Snow](BonchHub/Snow) | Зимний фон с декабря по февраль |
| [widgetspbgut](widgetspbgut), [WatchOSWidgetExtension](WatchOSWidgetExtension) | Виджеты iPhone и Apple Watch |

Как части связаны между собой, описано в [архитектуре](Documentation/Architecture.md).

## Форк с настоящими аккаунтами

Нужен ключ доступа к серверу, его выдаёт автор проекта. Дальше по [инструкции](Documentation/Configuration.md).

> [!WARNING]
> Автор форка технически может прочитать пароль от личного кабинета, который вводят в его сборке. Устанавливайте сборки только от тех, кому доверяете.

## Ошибки и предложения

Их можно оставить в [Issues](https://github.com/RT666777/BonchHub-iOS/issues) на русском или английском. Перед пул-реквестом прочитайте [правила](CONTRIBUTING.md) и [руководство по разработке](Documentation/Development.md). Об уязвимостях пишите [закрыто](SECURITY.md).

## Использование ИИ

Основная часть приложения создана с использованием ИИ. Если работаете над кодом с ИИ-агентом, желательно брать Claude Opus или модель выше уровнем. Готовые промпты есть [выше](#запуск-через-ии-агента), инструкция для агентов лежит в [AGENTS.md](AGENTS.md).

## Лицензия

Код под [Apache 2.0](LICENSE). На символику университета, планы зданий и справочники она не распространяется, подробнее в [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). В справочниках корпусов указаны рабочие контакты сотрудников, они могли устареть.
