# Xiaomi Smart Band 8–11: araştırma sentezi ve Freeband yol haritası

Tarih: 2026-11-29  
Hedef dal: beta/development

> Bu belge resmi ürün belgeleri, açık kaynak uygulamalar ve topluluk tersine mühendislik çalışmalarını bir araya getirir. Band 8 için mevcut fiziksel testlerin kapsamını genişletmez. Yeni model, firmware veya komut için gerçek cihaz yanıtı görülmeden Freeband desteği iddia edilmemelidir.

## 1. Kanıt sınıfları

- **[OFFICIAL]** Xiaomi veya Apple resmi belgesi.
- **[CODE]** Açık kaynak uygulama/protokol kaynağı; cihaz üzerinde test edildiği ayrıca belirtilmelidir.
- **[COMMUNITY]** Topluluk tersine mühendislik notu; resmi standart değildir.
- **[MEASURED]** Belirtilen model ve firmware üzerinde tanılama destekli fiziksel ölçüm.
- **[TESTED]** Kullanıcının gözlemi; saklanmış tanılama kaydı yok.
- **[INFERRED]** Kaynaklardan çıkarım, henüz cihazda doğrulanmadı.
- **[UNKNOWN]** Yeterli kanıt yok.

Ortak Xiaomi protobuf şemasında bir komutun bulunması, belirli bir Band/firmware tarafından kabul edildiğini kanıtlamaz.

## 2. Model ve destek durumu

| Model | Kaynaklarda görülen durum | Freeband için karar |
|---|---|---|
| Smart Band 8 | [CODE] Gadgetbridge cihaz tablosunda yüksek destek; M2239B1 için 2.1.8, 2.2.12 ve 2.3.14 firmware kayıtları var. | Yalnız mevcut Band 8 profili. Fiziksel test M2239B1 / 2.3.14. Diğer firmware'ler ayrıca doğrulanmalı. |
| Smart Band 9 | [CODE] Gadgetbridge'de büyük ölçüde destekli; alarm yapılandırması ve bazı GPS/antrenman akışlarında sınırlamalar var. | Ayrı profil ve gerçek cihaz testi gerekir. Band 8 profiline yönlendirilmemeli. |
| Smart Band 10 | [CODE] Gadgetbridge'de büyük ölçüde destekli, bazı özellikler eksik. [COMMUNITY] o66 cihazı için kadran formatı araştırılmış. | Band 8'den ayrı profil; V2/005E/005F davranışı Band 8 V1 yoluna karıştırılmamalı. |
| Smart Band 11 | [CODE] Gadgetbridge'de çoğunlukla destekli fakat deneysel; topluluk kaydında 4.100.139 firmware var. [OFFICIAL] Xiaomi FAQ fabrika sürümünü 4.200.055 olarak veriyor. | Deneysel. Firmware farkı açıklanmadan profil veya komut desteği eklenmemeli. |

Kaynaklar:
- Gadgetbridge Xiaomi cihaz eşlemesi: https://gadgetbridge.org/gadgets/wearables/xiaomi/
- Gadgetbridge Xiaomi protobuf kapsamı: https://gadgetbridge.org/basics/topics/xiaomi-protobuf/
- Xiaomi Band 11 teknik özellikleri: https://www.mi.com/tr/product/xiaomi-smart-band-11/specs/
- Xiaomi Band 11 FAQ: https://www.mi.com/global/support/faq/details/KA-731992/

### Band 11 resmi donanım ve sağlık bilgisi

- [OFFICIAL] 1,72 inç AMOLED, 212×520 çözünürlük, 1500 nit HBM; ivmeölçer, jiroskop, elektronik pusula, optik nabız/SpO₂ ve ortam ışığı sensörü listeleniyor.
- [OFFICIAL] BLE 5.4 ve 233 mAh pil belirtiliyor.
- [OFFICIAL] Xiaomi SSS; REM uyku, solunum hızı ve uyku HRV özelliklerini anlatıyor. HRV temel çizgisi için son 30 günde 7 geçerli gün ve ölçüm oturumları için en az 3 saat gibi koşullar belirtilmiş.
- **Yorum:** Sensörün donanımda bulunması, ham örneklerin üçüncü taraf BLE istemcisine açık olduğunu göstermez. Mi Fitness raporunda görünmesi de Freeband'e aktarılabileceğini kanıtlamaz.

## 3. Xiaomi protobuf ve BLE mimarisi

### Band 8 V1

[MEASURED] Freeband'in Band 8 kadran akışı M2239B1 / firmware 2.3.14 üzerinde FE95 V1 yolunda denenmiştir:
- 0051: komut cevapları/bildirimler
- 0052: telefondan komut yazma ve ACK
- 0053: aktivite dosyası kanalı
- 0055: telefondan saate veri yükleme

0055'in yükleme kanalı olması, saatten dosya indirme/read-back özelliği bulunduğu anlamına gelmez. 0050, 0054 ve 0056–005A karakteristiklerine Band 8 için kanıt olmadan rol atanmamalıdır.

### Band 9/10/11

[CODE] Gadgetbridge birden fazla Xiaomi protobuf cihazını kapsar; fakat cihaz profilleri, V1/V2 taşıma, komut alt türleri ve dosya biçimleri aynı kabul edilemez. Band 10/11 V2 yolundaki 005E/005F davranışı Band 8'in 0051/0052/0053/0055 düzenine kopyalanmamalıdır. Protobuf zarfı ortak alanlar kullansa bile alt komut anlamı ve payload şeması model/firmware bazında değişebilir.

## 4. Aktivite geçmişi, canlı veri ve sağlık

[CODE] Gadgetbridge Xiaomi protobuf belgeleri aktivite senkronunda adım, kalori, nabız, SpO₂, stres, vitality/PAI, uyku zamanları/evreleri, antrenman ayrıntıları ve bazı formatlarda HRV, VO₂ Max, antrenman yükü ve vücut enerjisi gibi veri sınıflarını listeliyor.

Aynı kaynak aktivite senkronunun deneysel/eksik olduğunu; uyku evrelerinin tüm cihazlarda çalışmadığını; Band 8 yürüyüş antrenmanında per-record ölçümlerin bulunmayıp GPS/GPX verisine düşülebildiğini belirtiyor.

**Kritik ayrım:** Geçmiş aktivite dosyasından nabız/SpO₂/uyku örneği almak, canlı sensör akışına erişmek değildir. Gadgetbridge'nin genel teknik notları üçüncü taraf istemciler için gerçek zamanlı nabız erişimini desteklenmeyen bir alan olarak tanımlıyor. Bu, Band 8'de gerçek cihaz yakalaması yapılmadan Freeband canlı nabız kodunun bu modelde doğrulandığı anlamına gelmez.

Kaynak: https://gadgetbridge.org/basics/topics/xiaomi-protobuf/

### Mi Fitness iOS dışa aktarma

[CODE] xiaomi-band-ios-export projesi Mi Fitness iOS sandbox veritabanını JSON/CSV'ye dönüştürebiliyor; adım, uyku, nabız, SpO₂, stres ve günlük özetleri listeleniyor. Ancak iPhone'daki Mi Fitness klasörünü Dosyalar üzerinden elle arşivleyip dışarı aktarmak gerekiyor. Bu otomatik/sürekli HealthKit senkronu değildir. Projenin auth anahtarı çıkarma özelliği hassas kabul edilmeli; anahtarlar veya kullanıcı verileri rapora, issue'ya ya da fixture'a kopyalanmamalı.

Kaynak: https://github.com/artyomxx/xiaomi-band-ios-export

### Bulut protokolü araştırması

[COMMUNITY] Band 10 için Mi Fitness Android istemcisi ve bulut iletişimi üzerinde yapılan araştırmalar şifreli taşıma, uyku nesneleri ve HR/SpO₂/uyku evresi alanlarını inceliyor. Bu çalışma Band 8 yerel BLE protokolü değildir; iOS API garantisi vermez ve bölge, uygulama sürümü, token ve sunucu değişikliklerinden etkilenebilir.

Kaynak: https://habr.com/en/articles/1057044/

## 5. Ham ivmeölçer/jiroskop: henüz komut göndermeyin

[CODE] Ortak Xiaomi kaynaklarında 8/53 raw sensor batch komutu ve ivme/jiroskop alanları bulunuyor. Bazı kaynaklar yaklaşık 100 Hz örnek hızından söz ediyor. Bu, Band 8'in komutu desteklediğini veya aynı örnek hızını/paket düzenini kullandığını kanıtlamaz.

Band 8 için destek, firmware koşulları, eksen birimleri, ölçekleme, paket başına örnek sayısı, zaman damgası, başlatma/durdurma, keepalive, pil etkisi ve arka plan davranışı [UNKNOWN].

Güvenli sıra:
1. Önce pasif gelen mesajları sınıflandır.
2. Kaynak şemasını ve ilişkili oturum komutlarını karşılaştır.
3. Kullanıcı onayıyla kısa, görünür ve ön planda çalışan test yap.
4. İlk geliştirici ekranı yalnız zaman damgalı ham örnekleri göstersin.
5. Açık durdurma kontrolü, timeout ve BLE oturum iptali bulunsun.
6. İlk aşamada otomatik aktivite çıkarımı veya HealthKit kaydı eklenmesin.

Bu nedenle şu aşamada 8/53 gönderen runtime değişikliği yapılmamalıdır.

## 6. Kadran BIN ve önizleme

### Band 8

[MEASURED] Mevcut Freeband Band 8 profili M2239B1 / 2.3.14 üzerinde listeleme, etkinleştirme, silme ve yükleme akışlarıyla denenmiştir. BIN imzası, ID/name alanları ve önizleme kuralları docs/WATCH-FACES.md içinde kayıtlıdır.

[UNKNOWN] Saatten yüklü kadranın tam BIN dosyasını veya önizleme bitmap'ini geri okuyan doğrulanmış Band 8 komutu yoktur. 4/11 kaynak düzenleme/yükleme davranışı read-back kanıtı değildir.

### Band 10

[COMMUNITY] band10-toolkit araştırması o66 cihazının BIN/face kaynak yapısını, AOD varlıklarını ve bitmap/palette/RLE bloklarını inceliyor. Normal ekran 212×520 olarak tanımlanıyor. Bu bulgular topluluk tersine mühendislik notlarıdır; Xiaomi resmi format standardı değildir.

Kaynak: https://github.com/utsabfdahal/band10-toolkit/blob/main/docs/research.md

Band 10 dosyasının Band 8'e yüklenebilmesi; widget koordinatlarının, veri kaynaklarının, AOD'nin veya görünümün doğru çalıştığını kanıtlamaz. Kullanıcının fiziksel denemelerinde bazı Band 10 kaynaklı dosyalar yüklenebilmiş ancak beklenen widget/veriler görünmemiştir; bu genel uyumluluk iddiasına dönüştürülmemelidir.

## 7. iOS arka plan ve BLE oturumları

[OFFICIAL] CoreBluetooth arka plan modları ve state restoration bazı Bluetooth olaylarının uygulama arka plandayken alınmasına yardımcı olur; iOS sınırsız ve sürekli arka plan çalışması garanti etmez. Uygulama askıya alınabilir veya sonlandırılabilir.

- Kısa komutları kısa oturum olarak tut.
- Canlı ölçüm ve ham sensör için açık, görünür, zaman sınırlı oturum tasarla.
- BLE bağlantı sahipliğini tek katmanda yönet; Mi Fitness ve Freeband'in aynı anda bağlanacağını varsayma.
- Navigasyon gibi zaman hassas işlerde komut kuyruğu, senkron ve diğer BLE görevleri arasında öncelik/iptal mekanizması kullan.
- Live Activity, CoreBluetooth arka plan sınırlarını ortadan kaldıran genel bir sürekli çalışma izni değildir.

Kaynak: https://developer.apple.com/documentation/corebluetooth/

## 8. Freeband için kararlar

### Şimdi yapılacaklar
1. Band 8/9/10/11 ayrımını koru; her model için ayrı profil ve firmware kanıtı iste.
2. Geçmiş aktivite dosyaları ile canlı sensör erişimini ayrı özellikler olarak ele al.
3. Ham sensör 8/53 için komut göndermeden önce pasif kayıt ve şema incelemesi yap.
4. Mi Fitness iOS export yöntemini manuel veri inceleme aracı olarak belgele; otomatik senkron çözümü diye sunma.
5. Band 10/11 kadran formatını ayrı profil araştırması olarak tut.
6. Sağlık dosyası ACK/clear işlemlerini yalnız tam alınmış, saklanmış ve başarıyla parse edilmiş dosyalarda ve kullanıcının mevcut ayarı açıkça etkinse uygula.
7. Her yeni komut için model, firmware, taşıma, request/response subtype, timeout, ACK semantiği, yan etki ve kanıt etiketi kaydet.

### Fiziksel cihaz ve açık kullanıcı onayı olmadan yapılmayacaklar
- Band 8'e 8/53 veya bilinmeyen komut göndermek.
- Firmware/OTA, fabrika sıfırlama, eşleştirme anahtarı veya hesap kimlik bilgisi işlemleri.
- Dosya ACK/clear davranışını değiştirmek.
- Sağlık/konum verisini buluta göndermek.
- Band 9/10/11 için Band 8 profilini etkinleştirmek.
- Kullanıcı onayı olmadan public issue/PR açmak veya tanılama paylaşmak.

## 9. Kaynakça

1. Gadgetbridge Xiaomi device support: https://gadgetbridge.org/gadgets/wearables/xiaomi/
2. Gadgetbridge Xiaomi protobuf protocol: https://gadgetbridge.org/basics/topics/xiaomi-protobuf/
3. Xiaomi Smart Band 11 specs: https://www.mi.com/tr/product/xiaomi-smart-band-11/specs/
4. Xiaomi Smart Band 11 FAQ: https://www.mi.com/global/support/faq/details/KA-731992/
5. Band 10 toolkit research: https://github.com/utsabfdahal/band10-toolkit/blob/main/docs/research.md
6. Mi Fitness iOS sandbox export: https://github.com/artyomxx/xiaomi-band-ios-export
7. Band 10 cloud data research: https://habr.com/en/articles/1057044/
8. Apple CoreBluetooth: https://developer.apple.com/documentation/corebluetooth/
9. Apple HealthKit data types: https://developer.apple.com/documentation/healthkit/data-types

## Sonuç

Şu anki en sağlam temel, Band 8'in mevcut V1 kadran akışını korumak ve araştırma notlarını model/firmware bazında ayırmaktır. En büyük fırsat sağlık/aktivite dosyalarının Band 8 üzerinde gerçek dosyalarla doğrulanmasıdır. En büyük teknik risk, ortak Xiaomi komut haritasını canlı sensör desteği sanıp 8/53 gibi doğrulanmamış komutları cihaza göndermektir. Bu rapor yeni runtime özelliği eklemez; güvenli uygulama değişiklikleri ile fiziksel test beklemesi gerekenleri ayırır.
