# Kaynaklar ve lisanslar

Flox Island, GPL-3.0 lisansı altında sunulur. Tam lisans metni LICENSE dosyasındadır.

- `NotchShape.swift` ve `DynamicIslandShape.swift`, Jackson Storm ve DynamicNotch katkıcılarının GPL-3.0 lisanslı DynamicNotch projesinden alınmıştır. Kaynak revizyonu [731df69](https://github.com/jackson-storm/DynamicNotch/commit/731df69).
- [Atoll](https://github.com/Ebullioscopic/Atoll) ve [The Boring Notch](https://github.com/TheBoredTeam/boring.notch), müzik ve şarkı sözü akışları için incelendi.
- [Yams](https://github.com/jpsim/Yams), LRCLIB’in kelime zamanlamalı Lyricsfile YAML biçimini okur. Yams’ın MIT lisansı uygulama paketine eklenir.
- [BetterDisplay](https://betterdisplay.pro/) ekran menüsü özellikleri için referans alındı.
- `Vendor/MediaRemoteAdapter` içindeki yardımcı framework ve Perl sarmalayıcısı, DynamicNotch’un aynı revizyonundan alınan Jonas van den Berg ve katkıcılarına ait BSD-3-Clause lisanslı MediaRemoteAdapter bileşenidir. Lisans uygulama paketine eklenir.
- Apple Silicon DDC/CI desteği için pakette waydabber’ın MIT lisanslı [m1ddc](https://github.com/waydabber/m1ddc) kaynağından derlenen bir yardımcı yer alır. Kaynak revizyonu: `9d75fb6c407ac60dc77a9e32c43d60fd0e6d1612`. Flox Island, eksik IOKit ekran özelliklerinde listelemeyi korumak için kayıtları sıfır başlatır.
- Geçici EDID desteğinde kullanılan IOAVService çağrıları ve ekran bağlantısı eşlemesi için Austin Arlint’in MIT lisanslı [vedid](https://github.com/aarlint/vedid) projesi referans alındı.
- HDR CoreDisplay arayüzü için [EZDisplay](https://github.com/davidnoyes/EZDisplay), EDR penceresi için [overnits](https://github.com/kanapitsas/overnits) kaynaklarına bakıldı.
