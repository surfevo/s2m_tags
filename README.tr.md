# s2m_tags — Source2Mod Tag Eklentisi (SourcePawn)

[![Source2Mod](https://img.shields.io/badge/Source2Mod-SourcePawn-blue.svg)](https://github.com/Source2Mod/source2mod-sdk)
[![Game](https://img.shields.io/badge/CS2-Dedicated%20Server-orange.svg)](https://www.counter-strike.net/)
[![Config](https://img.shields.io/badge/Config-JSON-lightgrey.svg)](configs/tags.json)

[English](README.md) | **Türkçe**

Counter-Strike 2 (Source2Mod) için JSON tabanlı **Skor Tablosu (Clan Tag)** ve **Chat Tag** eklentisi.

> **Yapay Zeka Destekli Geliştirme Notu:** Bu eklenti yapay zeka desteği ile (SourcePawn kodlaması, `UM_SayText2` / schema entegrasyonu ve dokümantasyon aşamalarında LLM kullanılarak) geliştirilmiş, oyun içinde test edilip iyileştirilmiştir.

---

## Ekran Görüntüleri ve Medya

> Aşağıdaki yer tutucu görselleri kullanmak için ekran görüntülerinizi `docs/images/` klasörüne koyun (veya doğrudan GitHub görsel bağlantılarını yapıştırın).

| Skor Tablosu Clan Tag'leri | Sohbet Tag'leri ve Hibrit Rozetler |
| :---: | :---: |
| ![Skor Tablosu Clan Tag'leri](docs/images/tags-scoreboard.png) | ![Sohbet Tag'leri ve Hibrit Rozetler](docs/images/tags-chat.png) |
| *Dinamik placeholder'lı korumalı skor tablosu clan tag'leri* | *Ana rol tag'i + eklenen `[VIP]` / `[BOOSTER]` rozetleri* |

---

## Özellikler

- **Hibrit Öncelik Sistemi**
  1. `steamids` (SteamID64 eşleşmesi)
  2. `permissions` (`"append": false` olan ana kurallar, JSON'daki sıraya göre ilk eşleşen)
  3. `default` (varsayılan oyuncu kuralı)
  4. `permissions` içindeki `"append": true` ek rozet kuralları (ana `chat_tag`'in yanına sırayla eklenir; örn. `[ADMIN] [VIP]`)
- **Skor Tablosu (Clan Tag) Koruması**: Girişte, spawn'da, takım/round değişiminde ve oyuncu clan tag'ini değiştirmeye çalıştığında yeniden uygulanır. Kuralda `score_tag` boş (`""`) ise oyuncunun kendi Steam clan tag'ine dokunulmaz.
- **Güvenli Chat Motoru (`UM_SayText2`)**: `Comms_s2m` gag/susturma, `AdminChat_s2m` ve CS2 takım/ölü sohbet kurallarını bozmaz. Oyuncu mesajlarından renk/kontrol baytlarını temizler.
- **Dinamik Placeholder'lar**: Hem `score_tag`, hem `chat_tag`, hem de chat şablonlarında çalışır.
- **Canlı Yenileme**: `tags_reload` / `!reloadtags` (`tags.reload` yetkisi).
- **Native API (`s2m_tags.inc`)**: Rank/VIP gibi diğer eklentiler geçici tag, ekstra rozet ve özel placeholder ekleyebilir.

## Kurulum

1. `s2m_tags.smx` dosyasını sunucuda `game/csgo/addons/source2mod/plugins/` klasörüne koyun.
2. `configs/tags.json` dosyasını `game/csgo/addons/source2mod/configs/s2m_tags/tags.json` konumuna kopyalayın (yoksa eklenti ilk açılışta otomatik oluşturur).
3. `tags.reload` yetkisini ilgili admin grubuna (`permissions.json`) ekleyin.

## Placeholder Listesi

| Placeholder | Açıklama |
| --- | --- |
| `{userid}` | Oyuncunun UserID'si (`#12` gibi) |
| `{id}` / `{index}` | 1-tabanlı oyuncu ID'si (`1`–`64`) |
| `{slot}` | 0-tabanlı oyuncu slotu (`0`–`63`) |
| `{steamid}` | Oyuncunun SteamID64 değeri |
| `{team_name}` | Takım kısa adı (`team_names` bölümünden: `T`, `CT`, `SPEC`) |
| `{ping}` | Oyuncunun ping değeri (ms) |
| `{hp}` | Mevcut can (ölüyse `0`) |
| `{money}` | Mevcut para (`$`) |
| `{kills}` | Maç öldürme sayısı |
| `{deaths}` | Maç ölüm sayısı |
| `{assists}` | Maç asist sayısı |
| `{score}` | Skor tablosu puanı |
| `{mvps}` | MVP sayısı |
| `{özel}` | `Tags_SetPlaceholder(slot, "özel", "...")` ile eklenen özel değerler |

Chat şablonlarında (`formats.all_chat`, `formats.team_chat`) ek olarak `{dead}`, `{team_prefix}`, `{tag}`, `{name_color}`, `{name}`, `{chat_color}`, `{message}` kullanılır.

## Renk Token'ları

`{default}`, `{white}`, `{darkred}`, `{team}`, `{green}`, `{lightgreen}`, `{lime}`, `{red}`, `{lightred}`, `{grey}`, `{gray}`, `{yellow}`, `{olive}`, `{grey2}`, `{silver}`, `{lightblue}`, `{blue}`, `{darkblue}`, `{bluegrey}`, `{magenta}`, `{purple}`, `{coral}`, `{lightred2}`, `{gold}`, `{orange}`

## Derleme

```powershell
vendor\source2mod-sdk\bin\windows\spcomp.exe plugins\s2m_tags\scripting\s2m_tags.sp -i vendor\source2mod-sdk\public\scripting -i plugins\s2m_tags\scripting\include -o plugins\s2m_tags\build\s2m_tags.smx
```
