<p align="right"><a href="DESIGN.md">English</a> · <b>Türkçe</b></p>

# Flox Island tasarımı

## DynamicNotch referansı

Bu bölüm DynamicNotch’un `731df6920d86b2e802256fdef2b2ae31a5529b46` revizyonundaki görsellerden ve SwiftUI kodundan çıkarıldı. [Kapalı çentik](https://github.com/jackson-storm/DynamicNotch/blob/731df6920d86b2e802256fdef2b2ae31a5529b46/assets/DynamicNotch/NotchCompactNowPlaying.png) · [Açık çentik](https://github.com/jackson-storm/DynamicNotch/blob/731df6920d86b2e802256fdef2b2ae31a5529b46/assets/DynamicNotch/NotchNowPlaying.png) · [Oynatıcı yerleşimi](https://github.com/jackson-storm/DynamicNotch/tree/731df6920d86b2e802256fdef2b2ae31a5529b46/DynamicNotch/Features/NowPlaying)

| Parça | DynamicNotch ölçüsü ve düzeni |
| --- | --- |
| Yüzey | Üst kenara bağlı saf siyah `NotchShape`. Dışa kıvrılan üst omuzlar, yuvarlak alt köşeler. Fiziksel çentiksiz ekranda yüzen siyah kapsül. |
| Kompakt oynatıcı | Çentiğin iki yanına 38’er pt ve 6’şar pt omuz. Kare kapak solda, küçük ses çubukları sağda. Kamera bölgesinin üstüne içerik çizilmez. |
| Açık oynatıcı | Taban genişliği + 180 pt, taban yüksekliği + 160 pt. Üst omuz yarıçapı 34 pt, alt köşe yarıçapı 44 pt. Çentiksiz genişlik ve yükseklik ekleri 250 ve 150 pt. |
| Kapak ve parça | 55 × 55 pt kapak, 10 pt yarıçap, başlığa 15 pt boşluk. Başlık 16 pt medium ve beyaz. Sanatçı 14 pt light ve %50 beyaz. |
| Zaman ve oynatma | İnce gri ilerleme çubuğunun iki ucunda süre. Ortada önceki, oynat/duraklat ve sonraki. Simgeler 22/32/22 pt, hedefler 42 pt ve aralıklar 25 pt. |
| Renk | Tek siyah kabuk, beyaz birincil içerik ve beyazın düşük opaklıklı tonları. |

## Flox Island uygulaması

- Panel, fiziksel çentikli ekranda üst kenara bağlı kalır. Panel, menü çubuğunun bir üst katmanındadır ve ulaştığı simgeleri örter. Bu yüzden gösterecek bir şey yokken ada yalnızca fiziksel çentik kadar geniştir. Müzik, sayaç ve bildirimler çentiğin iki yanına eşit açılır. Uyarı ve kulaklık adı ile şarkı sözü aynı yüzeyin alt satırında yer alır. Müzik duraklayınca ada 4 saniye sonra daralır.
- Pencere boyutu sabittir. Yalnızca adanın şekli ve içeriği yaylı animasyonla değişir. Açılış yayı 0,42 sn / 0,76, kapanış 0,36 sn / 0,90, canlı içerik 0,46 sn / 0,72. Kapak, kapalı adadan oynatıcıya kayarak büyür. Hareketi Azalt açıkken ada anında değişir. Pencerenin ada dışındaki alanı tıklamaları arkadaki uygulamaya bırakır. Açık panelin sekme düğmeleri menü çubuğunun hemen altına yerleşir.
- Oynatıcı varsayılan açık içeriktir. Kısa simge dizisi fiziksel çentiğin iki yanında Müzik, Sistem, Kullanım, Zamanlayıcı, Notlar, Pano, Raf ve Ekran görünümlerini açar. Çentiğin yanındaki kapak ve ses çubukları varsayılan olarak açıktır ve ayarlardan kapatılabilir. Oynatıcı, sözler ve yardımcı ekranlar aynı siyah yüzeyde yer alır.
- Fiziksel çentiğin merkezindeki üst ekran kenarına ulaşınca beklemeden açılır. Sistem imlecinin konumu doğrudan okunur, bu nedenle fare düğmesi basılıyken üst kenara sürüklemek de açar. Fare panel alanından çıkınca kısa bir beklemeden sonra kapanır. Sekme seçimi veya elle açma, düzenleme sırasında paneli sabitler. Escape, yeniden tıklama veya dışarı tıklama paneli kapatır.
- Not gövdesi, macOS sistem yazı tipini 16 pt normal ağırlıkta kullanır. Koyu düz kâğıt yüzeyi, sol üstten başlayan tek gövde alanı ve ayrı Başlık alanı olmadan Apple Notes’un metin yazma hissini taşır. Geçmiş ve yeni not işlemleri gövdenin üstündeki küçük araç çubuğundadır.
- İki satır zamanlı söz, kompakt çentiğin altında veya oynatıcıda gösterilir. Söylenen kelime beyaz, diğer kelimeler daha düşük opaklıktadır. Renk kodu kullanılmaz.


## Panel hareketi ve kontroller

- Üst kenar ve yatay merkez hareket sırasında sabit kalır. Sekme değişiklikleri 0,38 sn / 0,86 yayını kullanır. macOS Hareketi Azalt ayarında boyut doğrudan uygulanır.
- Müzik dışındaki görünümlerde içerik, çentik omzunun iç kenarından 26 pt ve alt kenardan 32 pt içeridedir. Not editörünün iç yarıçapı dış eğriyle eşmerkezlidir. Fiziksel çentikte dış yarıçap 44 pt, iç yarıçap 20 pt ve alt boşluk 24 pt. Ayarlardan punto, yazı tipi ve satır aralığı değiştirilebilir.
- Pano albümü satır başına iki görsel gösterir. İmleç yaklaşık 620 ms bir önizlemede kalınca piksel boyutu, dosya boyutu ve kopyalama zamanı görünür.
- Düğmeler, seçim menülerinin kapalı yüzleri ve arama alanları çerçevesiz ortak kapsül yüzeyini kullanır. Üzerine gelince açılır, basınca yaylanarak küçülür. Gruplar 14 pt köşeli, %8 beyaz kartlardır.
- Denetimlerde renk yalnızca anlam taşır: yeşil açık veya şarj, turuncu sayaç veya uyarı, kırmızı kritik düzey, mavi paylaşım. Ses çubukları rengini kapaktan alır, kapak yoksa beyazdır.
- Sayfalar bulanıklaşarak yer değiştirir. Seçili sekmenin dairesi yeni sekmeye kayar. Sayılar basamak basamak döner. Müzik çubukları Core Animation katmanlarında, uygulamayı her karede çalıştırmadan hareket eder.


## Genişletilmiş simge alanı

- Fiziksel çentikte müzik paneli taban genişliğine 330 pt ekler. Simge grupları dış omuzlardan 48 pt içeride başlar ve simgeler arası 4 pt boşluk bırakır.
- İmlecin yatay konumu en yakın simgeyi en fazla %32 büyütür. Komşular uzaklıklarına göre daha az büyür ve hareket sönümlü bir animasyonla izlenir. Hareketi Azalt açıkken büyütme uygulanmaz.
- Şarkı sözü alanı, zamanlı ya da düz söz bulunduğunda eklenir. Arama, enstrümantal parça ve bulunamadı durumları şarkı sözü menüsünde yer alır.
