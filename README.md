<div align="center">

# Flox Island

**Mac’inin çentiğini müzik, notlar, pano, zamanlayıcı ve sistem bilgileri için kullan.**

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![Lisans GPL-3.0](https://img.shields.io/badge/lisans-GPL--3.0-blue)

<img src="docs/images/hero.png" alt="Çentikten açılan müzik oynatıcı" width="780">

</div>

Fareyi çentiğe götür ya da <kbd>⌥</kbd><kbd>Space</kbd> tuşlarına bas, panel açılır. Kapalıyken yalnızca fiziksel çentik kadar yer kaplar ve menü çubuğu simgelerini örtmez. Sayaç, ses düzeyi ve bildirimler menü çubuğunun altında görünür.

<img src="docs/images/closed.png" alt="Kapalı çentikte zamanlayıcı, ses düzeyi ve kulaklık bildirimi">

## Özellikler

| | |
| --- | --- |
| 🎵 **Müzik** | Spotify, Apple Music ve tarayıcıdaki parçayı gösterir ve yönetir. İstersen LRCLIB’den zamanlı şarkı sözü getirir. |
| 📝 **Notlar** | Yazarken kaydeder. Eski notlar aranabilir, sabitlenebilir ve silinebilir. |
| 📋 **Pano** | Son 100 metin ve 10 görseli saklar. Sabitlenen öğeler sınıra takılmaz. |
| ⏱️ **Zamanlayıcı** | Geri sayım ve 25/5 Pomodoro. Kalan süre kapalı çentikte de görünür. |
| 📥 **Raf** | Dosyaları çentiğe bırak, sonra başka yere sürükle veya AirDrop ile gönder. |
| 🔔 **Bildirimler** | Şarj, düşük pil, Bluetooth kulaklık ve Claude/Codex limiti %80 uyarısı. |
| 🔊 **Ses ve parlaklık** | Düzeyi çentikte gösterir. İstersen macOS göstergesinin yerini alır. |
| 📊 **Sistem ve kullanım** | İşlemci, bellek, sıcaklık, pil ile Claude Code ve Codex limitleri. |
| 🖥️ **Ekran** | Çözünürlük, parlaklık, renk profili, HDR ve harici monitörde DDC. |

<img src="docs/images/notes-clipboard.png" alt="Notlar ve pano görünümleri">
<img src="docs/images/timer-shelf.png" alt="Zamanlayıcı ve dosya rafı">
<img src="docs/images/system-display.png" alt="Sistem ve ekran görünümleri">

<sub>Görsellerdeki parça, not, pano ve dosya içerikleri örnektir.</sub>

## Kurulum

macOS 14 veya üstü ve Swift 6 içeren Apple Command Line Tools gerekir. Uygulama çentikli MacBook Air M2 için tasarlandı. Çentiksiz ekranda üst ortada yüzen bir kapsül olarak görünür.

```sh
./Scripts/build-app.sh
open "dist/Flox Island.app"
```

Uygulama ad hoc imzalanır, Apple tarafından onaylanmış (notarized) değildir.

## Kısayollar

| Kısayol | İşlev |
| --- | --- |
| <kbd>⌥</kbd><kbd>Space</kbd> | Paneli açar veya kapatır |
| <kbd>⌥</kbd><kbd>V</kbd> | Panoyu açar |
| <kbd>Esc</kbd> | Paneli kapatır |
| <kbd>Space</kbd> | Pano görselinin üzerindeyken büyük önizleme açar |

İlk ikisini **Ayarlar**’dan <kbd>⌃</kbd><kbd>⌥</kbd> ile değiştirebilir veya kapatabilirsin. Ayarlar’a menü çubuğundaki kapsül simgesinden ya da Notlar’daki dişliden ulaşılır.

## Gizlilik ve izinler

- Notlar, pano geçmişi ve raf listesi yalnızca `~/Library/Application Support/Flox Island/` klasöründe, şifrelenmeden saklanır. Parola yöneticilerinin gizli olarak işaretlediği içerik kaydedilmez.
- Raf yalnızca dosyanın yerini hatırlar. Raftan kaldırmak dosyayı silmez.
- Şarkı sözü araması kapalı gelir. Açarsan parça adı, sanatçı, albüm ve süre [LRCLIB](https://lrclib.net)’e gönderilir.
- Kullanım limitleri, bilgisayarındaki `claude` ve `codex` araçlarıyla okunur. Limit uyarısı açıkken bu araçlar 15 dakikada bir çalışır.
- **Erişilebilirlik** izni yalnızca macOS ses ve parlaklık göstergesinin yerini almak istersen gerekir. Uygulama yalnızca medya tuşlarını dinler, yazdıklarını okumaz.
- **Ekran Kaydı** izni yalnızca ekran önizlemesi için gerekir.

## Geliştirme

```sh
./Scripts/test.sh
```

Arayüz ölçüleri ve davranışları [DESIGN.md](DESIGN.md) dosyasındadır.

## Lisans

[GPL-3.0](LICENSE). Kullanılan projeler ve atıflar için [NOTICE.md](NOTICE.md) dosyasına bak.
