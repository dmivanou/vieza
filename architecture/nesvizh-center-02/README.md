# Несвиж · каталог центра, ревизия 2

[Черновой пакет by.nesvizh](nesvizh.center.review.json) содержит четыре истории и 21 POI. Ревизия добавляет ратушу с торговыми рядами, Дом на рынке и костёл Божьего Тела. Карточка замка, все 21 POI и 22 прежних источника сохранены поле в поле. [Дворцовая ревизия 1](../nesvizh-01/nesvizh.review.json) · [Полный реестр дворцового этапа](../nesvizh-01/places.csv)

## Карточки и связь с макетом

| Карточка | Стабильный ID | WGS84, широта и долгота | Контур и объект Blender |
|---|---|---|---|
| Ратуша с торговыми рядами | `story.nesvizh.town-hall` | 53.2190421, 26.6812148 | [Ратуша](https://www.openstreetmap.org/way/128273247), `POI · Ратуша` · [Ряды](https://www.openstreetmap.org/way/128273254), `POI · Торговые ряды` |
| Дом на рынке | `story.nesvizh.market-house` | 53.2189881, 26.6799828 | [Дом ремесленника](https://www.openstreetmap.org/way/275688503), `POI · Дом на рынке` |
| Костёл Божьего Тела | `story.nesvizh.corpus-christi` | 53.2206157, 26.6837905 | [Фарный костёл](https://www.openstreetmap.org/way/112500236), `POI · Костёл Божьего Тела` |

Координаты — центры площадей основных контуров. Для общей карточки ратуши и рядов точка лежит в контуре корпуса ратуши. Все три точки проверены на принадлежность контуру. Порядок узлов и их WGS84 совпали у выборки OSM и снимка Blender. Четыре ID совпали с постановкой итерации, а опорные узлы Blender найдены в тех же контурах. Это обзорные точки. У новых карточек `route=null` и `facts=[]`. [Срез OSM](landmarks.osm) · [Постановка](../../iterations/06-nesvizh-center-02.md) · [Снимок Blender](../../blender/nesvizh-center-02/source/center.osm.gz) · [Опоры Blender](../../blender/nesvizh-center-02/control-points.json) · [API OSM](https://api.openstreetmap.org/api/0.6/map?bbox=26.6795,53.2178,26.6850,53.2221) · [Атрибуция и ODbL](https://www.openstreetmap.org/copyright)

[Машиночитаемая таблица](landmarks.json) связывает ID историй и OSM-контуры с объектами макета. В файле Blender проверены имена и свойство `osm` всех четырёх объектов. Поля `anchorId` и `entity` задают стабильные имена для будущего мобильного экспорта. В JSON пакета `scene=null` и `sceneAnchor=null`. Черновые `POI · …` стоят на внутренних точках Blender. При подготовке мобильного ресурса положение экспортируемой метки нужно сверить с WGS84 карточки. [Макет Blender](../../blender/nesvizh-center-02/Nesvizh-center-02.blend)

Истории написаны как краткий пересказ: для ратуши и костёла сверены материалы музея-заповедника, для костёла также состав объекта ЮНЕСКО, для Дома на рынке — краеведческий маршрут и OSM с датой постройки. Для геометрии используется срез API OpenStreetMap от 19 ноября 2026 года. [История ратуши](https://niasvizh.by/history/nesvizhskaya_ratusha/) · [История костёла](https://niasvizh.by/history/monasheskie_ordena/) · [ЮНЕСКО, объект 1196](https://whc.unesco.org/en/list/1196/) · [Краеведческий маршрут](https://rctkum.by/data_%21/Marshruty/Kraev/Grodno/Marszrut_Spadczyna_Waczyma_Naszczadkau.pdf)

## Проверка для QA

Из корня проекта, с Python 3.10 или новее и `jsonschema` 4.x. При необходимости используйте интерпретатор из [раздела проверки действующего контракта](../Контракт.md).

```sh
python3 -B architecture/nesvizh-center-02/prepare.py \
  --compare-osm blender/nesvizh-center-02/source/center.osm.gz \
  --blender-controls blender/nesvizh-center-02/control-points.json
python3 -B architecture/verify.py architecture/nesvizh-center-02/nesvizh.center.review.json
```

Первая команда сравнивает закреплённые байты исходников, координаты, OSM-контуры, связи с Blender и байты результата. С `--write` она пересобирает JSON. Вторая принимает результат по существующей схеме 1.0.0. Контрольная сумма пакета SHA-256 `7740a6505cb521454d22dc452ebc5de327ed444836b0c37e82a6f67491b82447`.

```sh
reader_tmp=$(mktemp -d /tmp/vieza-nesvizh-center-reader.XXXXXX)
swiftc -module-cache-path "$reader_tmp/modules" \
  App/Domain/Catalogue.swift App/Domain/MirWalk.swift App/Content/PackageReader.swift \
  architecture/nesvizh-center-02/verify-reader.swift -o "$reader_tmp/verify-reader"
"$reader_tmp/verify-reader" architecture/nesvizh-01/nesvizh.review.json \
  architecture/nesvizh-center-02/nesvizh.center.review.json \
  architecture/nesvizh-center-02/landmarks.json
```

Обе ревизии прочитаны действующим `PackageReader.decode` на Mac. С выключенными слоями в каталоге остались четыре истории, с фильтром парковок к ним добавились девять парковок. Проверены три координаты из таблицы, отсутствие новых маршрутов и сохранение дворцового содержимого. Это проверка каталога и геопривязки макета. Установка приложения и мобильный рендер в эту итерацию не входят.
