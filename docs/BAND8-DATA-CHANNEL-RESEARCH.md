# Mi Band 8: veri kanalları ve gelecekteki özellikler araştırması

Tarih: 2026-11-29  
Dal: beta/development  
Kapsam: Xiaomi Smart Band 8, Freeband iOS, BLE V1 ve ortak Xiaomi protobuf komut ailesi.

## Kanıt etiketleri

- [SOURCE]: Protokol veya kod kaynağında görülen bilgi; Band 8'de çalıştığı tek başına kanıtlanmış değildir.
- [MEASURED]: Fiziksel cihazda tanılama çıktısıyla doğrulanmış davranış.
- [TESTED]: Kullanıcının fiziksel cihazda gözleyip bildirdiği, saklanmış tanılama kaydı olmayan sonuç.
- [UNVERIFIED]: Kaynaktan çıkarım veya Band 8'de henüz denenmemiş davranış.
- [NOT IMPLEMENTED]: Protokol araştırılmış olsa da Freeband uygulamasında henüz özellik olarak sunulmuyor.

Bu belge, mevcut docs/CAPABILITIES.md yetenek haritasını Band 8'e göre ayırır. CAPABILITIES.md'nin ana kapsamı Band 10/10 Pro'dur; oradaki fiziksel ölçümler Band 8 için doğrulama sayılmaz.

## 1. En önemli mimari ayrım: Band 8 BLE V1

[SOURCE] Mi Band 8 kuşağı Xiaomi protobuf cihazlarında BLE V1 kanalı kullanılır. Freeband'in Band 8 kadran akışı için fiziksel test edilen karakteristikler:

| FE95 karakteristiği | Bilinen rol | Durum |
|---|---|---|
| 0051 | Saatten gelen komut/cevap bildirimleri | V1 komut okuma |
| 0052 | Telefonda komut yazma ve komut ACK'leri | V1 komut yazma |
| 0053 | Saatten gelen aktivite dosyası verisi | Aktivite kanalı |
| 0055 | Kadran ve diğer veri dosyalarının yüklenmesi | V1 yükleme |
| 0050, 0054, 0056–0059 | Bazı V1 cihazlarda keşfedilen, rolü netleşmemiş alanlar | Pasif inceleme gerekli |

Kaynak: docs/BLE-V1.md, findings.md §3–4; Gadgetbridge Xiaomi V1 karakteristik/protokol sınıfları.

0055 yükleme kanalıdır; bundan saatten dosya indirme yeteneği sonucu çıkarılamaz. Band 8 kadran yüklemesi Command{4,4} + Command{22,0} hazırlığı ve 0055 üzerinden parça/ACK akışıyla fiziksel olarak denenmiştir. Band 10/10 Pro için belgelenen BLE V2 kanal-2 dosya taşıma düzeni Band 8'e kopyalanmamalıdır.

## 2. Saatten telefona alınabilen veri sınıfları

### 2.1 Cihaz ve bağlantı bilgileri

| Veri | Komut/kanal | Açıklama | Band 8 durumu |
|---|---|---|---|
| Pil seviyesi ve şarj durumu | Command{2,1} | Yüzde, şarj durumu, son şarj bilgisi | Freeband pil seviyesini okuyor |
| Cihaz/firmware bilgisi | Command{2,2} | Model, firmware, seri alanı | Protokol kaynağında mevcut; Band 8'de ayrı doğrulama gerekli |
| Temel cihaz durumu | Command{2,78} | Takılı mı, şarjda mı, uykuda mı, aktivite durumu | Ortak protokol; alan anlamları model/firmware bazında doğrulanmalı |
| Durum değişikliği itmesi | Command{2,79} | Saatin kendiliğinden gönderdiği durum değişiklikleri | Sürekli oturum gerekir; Band 8'de doğrulanmalı |
| Depolama kapasitesi | Command{2,62} | Kullanılan/toplam alan | Yalnız AstroBox şemasında; Band 8 desteği doğrulanmamış |

### 2.2 Günlük sağlık ve aktivite geçmişi

[SOURCE] Xiaomi sağlık servisi dosya listesi ve dosya çekme için Command{8,1}, {8,2}, {8,3} kullanır. Veri, cihaz profiline göre ayrı bir aktivite kanalından parçalar hâlinde gelir. Dosya ACK'i Command{8,5} dosyayı saatten silebildiği için yıkıcı bir işlemdir; varsayılan akışta otomatik kullanılmamalıdır.

Araştırılmış dosya türleri:

| Dosya/veri | İçerik |
|---|---|
| Günlük detay | Dakikalık adım, nabız, aktif kalori, mesafe; uygun sürümlerde SpO₂ ve stres |
| Günlük özet | Adım, nabız min/maks/dinlenik, SpO₂ istatistikleri, stres, vitality/PAI ve bazı yük özetleri |
| Uyku detayları | Uyku başlangıç/bitiş, derin/hafif/REM/uyanık evreleri; bazı sürümlerde uyku içi nabız, SpO₂ ve horlama örnekleri |
| Uyku evre dosyası | Zaman damgalı evre paketleri |
| Manuel ölçüm | Elle başlatılan nabız, SpO₂ ve stres ölçümleri |
| Antrenman özeti | Süre, mesafe, kalori, tempo/hız, adım, kadans, nabız, nabız bölgeleri; desteklenen sürümlerde VO₂max, toparlanma ve antrenman yükü |
| Antrenman detayları | Kayıt türüne göre örnek bazlı ölçümler |
| GPS izi | Antrenman rota noktaları |

Kaynak ayrımı:
- docs/ACTIVITY.md dosya kimliği, aktarım ve parser düzenini ayrıntılı açıklar; ana teknik kapsamı Band 10/10 Pro'dur.
- Gadgetbridge Xiaomi protobuf belgeleri aktivite senkronunun Band 8'de deneysel olarak kullanıldığını ve adım, nabız, kalori, SpO₂, stres, vitality ve uyku evreleri gibi veri sınıflarını listeler.
- Band 8'e özgü her dosya sürümü ve her antrenman türü ayrı gerçek dosya örneğiyle doğrulanmalıdır. Başka modelden alınmış parser testi Band 8 uyumluluk kanıtı değildir.

### 2.3 Canlı ölçümler

| Veri | Komut | Açıklama |
|---|---|---|
| Canlı günlük özet | 8,45 başlat / 8,46 durdur / 8,47 veri | Adım, kalori, nabız ve diğer sayaçlar |
| Canlı antrenman istatistiği | 8,50 | Antrenman sürerken nabız, kalori, adım, mesafe |
| Ham ivme/jiroskop paketi | 8,53 | rawSensorBatch; ivme ve gyro örnekleri |
| Antrenman açma isteği | 8,30 | Saatin telefondan antrenman oturumuna yanıt beklemesi |
| Telefonda antrenman durumu/istatistiği | 8,26, 8,49 | Oturum başlatma/durdurma ve telefonun saate canlı değer göndermesi |

Ham sensör için kritik durum: Gadgetbridge kaynaklarında 8,53 altında ivme/jiroskop örnekleri tanımlıdır; bir kaynakta yaklaşık 100 Hz'lik bir akış, her pakette birden fazla ivme ve gyro örneği anlatılır. Bu, Band 8'in aynı örnek hızında ve aynı alan düzeninde veri verdiğinin kanıtı değildir. Band 8'de gerçek cihaz yakalaması yapılmadan bu komut gönderilmemeli veya destekleniyor denmemelidir.

Ham sensör araştırması için güvenli sıra:
1. Önce Band 8'in V1 bağlantısında bilinmeyen gelen mesajları ve bilinen salt-okunur durum yanıtlarını sınıflandır.
2. 8,53 şemasını ve 8,30/8,26 oturum sırasını kaynaklarla karşılaştır.
3. Ancak bundan sonra, kullanıcı onayıyla kısa ve görünür bir test oturumu başlat; bant ekranındaki durum ve pil etkisini kontrol et.
4. İlk deneme yalnızca geliştirici ekranına zaman damgalı ham örnekleri yazsın; otomatik uyku analizi, tekrar sayımı veya HealthKit aktarımı eklenmesin.

### 2.4 Saatten gelen istekler ve olaylar

Saat yalnızca telefonun sorgularına cevap vermez; bazı durumlarda kendiliğinden istek/olay gönderir:
- Telefonu bulma isteği (2,17); telefonun ses çalması iOS izinleri ve arka plan kısıtlarıyla sınırlıdır.
- Hava durumu yenileme isteği (10,3).
- Bildirim ikonu sorgusu (7,16).
- Bildirim kapatma / telefonda açma olayları (7,1, 7,8).
- Müzik tuşu olayları (18,2).
- Antrenman GPS/oturum istekleri (8,30, 8,48 çevresi).
- Hızlı uygulama mesajı (20,6–20,9), yalnızca saat üzerinde uyumlu bir quick app varsa.
- Bilinmeyen sistem/cihaz mesajları; örneğin başka Xiaomi yazılımlarında görülen 2,110. Ham içerik gizli/kişisel veri içerebileceğinden paylaşılmadan önce temizlenmelidir.

Bunların çoğu saatten telefona olay alabilmek için bağlantının açık kalmasını gerektirir.

## 3. Telefondan saate gönderilebilen veri ve komut sınıfları

Aşağıdaki komut aileleri Xiaomi protobuf kaynaklarında tanımlanmıştır. Band 8'de her alt komutun desteklendiği varsayılmamalıdır.

| Alan | Komut ailesi | Telefonda gönderilebilecek içerik |
|---|---|---|
| Saat/yapılandırma | 2,3; 2,6 | Tarih, saat, saat dilimi, 12/24 saat, dil |
| Bildirim | 7,0 vb. | Başlık, metin, uygulama bilgisi; Freeband'in kendi bildirimleri |
| Bulma/titreşim | 2,18, titreşim komutları | Bandı titretme, özel titreşim desenleri |
| Alarmlar/hatırlatıcılar | 17,* | Alarm, tekrar günü, hatırlatıcı ve uyku programı |
| Takvim | 12,1 | Yaklaşan etkinlikler; iOS EventKit izni gerekir |
| Hava | 10,* | Günlük/saatlik tahmin, sıcaklık birimi, konum listesi |
| Kullanıcı bilgisi/hedef | 8,0 | Boy, kilo, doğum tarihi, hedef adım/kalori/hareket |
| Sağlık ayarları | 8,8–8,15 | SpO₂, nabız, stres izleme ve uyarı ayarları |
| Ekran/cihaz ayarları | 2,* | DND, bileği kaldırma, ekran öğeleri, widget, dil ve diğer ayarlar |
| Kadran yönetimi | 4,0–4,5 | Liste, etkinleştir, sil, yükleme hazırlığı ve sonuç |
| Kadran kaynakları | 4,10, 4,11 | Komplikasyon yetenekleri ve kaynak düzenleme/yükleme; okuma/indirme olduğu kanıtlanmış değil |
| Antrenman/GPS | 8,26, 8,49, 8,48 | Antrenman oturum durumu, canlı değerler, telefondan GPS |
| RPK/quick app | 20,* ve veri yükleme | Hızlı uygulama paketleri ve desteklenen uygulama mesajları |
| Bildirim ikonları | 7,15 ve veri yükleme | Uyumlu bitmap ikon |
| Firmware | 2,5 ve veri yükleme | OTA paketi; yüksek riskli, ilk geliştirme hedefi olmamalı |
| Müzik | 18,1 | Çalan parça bilgisi ve medya durumu; iOS'ta üçüncü taraf uygulamaların medya bilgisine erişim sınırlı |

## 4. Freeband'deki mevcut durum: kod ve fiziksel doğrulama ayrı

### Şu anda uygulamada kullanılan başlıca yollar
- Kimlik doğrulama ve şifreli BLE oturumu.
- Pil seviyesini okuma.
- Canlı adım/nabız/kalori akışı.
- Aktivite dosyası listesi, dosya isteme, birleştirme ve parser/ingest hattı.
- Kadran envanteri, etkinleştirme, silme ve Band 8 profiliyle BIN yükleme.
- BIN içinden normal/AOD önizleme ve yapısal inceleme.
- Freeband'in kendi bildirimi ve bandı bul/titret komutları.
- Nabız, SpO₂ ve stres ayarlarını GET/SET edebilen protokol kodu ve izleme ekranı.

Kod referansları: ios/Freeband/Band/BandLink.swift, MiProtocol.swift, MiProtocolV1.swift, WatchFaces.swift, MiWatchFaceUpload.swift, ActivityFiles.swift, WatchFaceBINInspector.swift, WatchFaceCompatibility.swift.

### Henüz ürün özelliği olarak tamamlanmamış / doğrulama isteyenler
- Tam cihaz bilgi ekranı ve model/firmware tabanlı yetenek profili.
- Sağlık verilerinin tüm alt türleri ve tüm Band 8 dosya sürümleri.
- Antrenman özet/detay/GPS dosyalarının Band 8'de tür bazında kapsamlı doğrulaması.
- Ham ivme/jiroskop akışı.
- Uzun süreli canlı oturum, arka plan bağlantısı ve gelen olayların sürekli işlenmesi.
- Alarm, hatırlatıcı, takvim, hava, DND, ekran/widget ayarları, müzik, kamera gibi yönetim ekranları.
- Saatten BIN/önizleme/screenshot geri okuma.
- AstroBox'ta tanımlı ama Gadgetbridge'de kullanılmayan komutlar; bunlar Band 8'de ayrı ayrı doğrulanmalıdır.

## 5. Kadran BIN kütüphanesi: önerilen hafif eşleştirme

Kullanıcının kararı:
- BIN önce Freeband'in kalıcı kütüphanesine alınır; kütüphaneye kaydedilmeden saate yükleme yapılmaz.
- Kütüphane içinde aynı saat ID'sine sahip iki farklı kadran bırakılmaz.
- Dışarıdan gelen orijinal BIN'in ID'si ve baytları değiştirilmeden korunur.
- ID çakışmasında kullanıcıya orijinal ID'yi koruma/işlemi iptal etme veya yeni rastgele kurulum ID'si üretme seçeneği sunulur.
- Derin görsel/semantik karşılaştırma yapılmaz.

### Her kütüphane kaydında saklanacak alanlar

| Alan | Amaç |
|---|---|
| Freeband UUID | Kütüphane kaydının değişmez kimliği |
| Orijinal BIN dosyası | Dışarıdan gelen dosyanın byte-for-byte kopyası |
| Orijinal ID | BIN başlığından okunan saat ID'si |
| Dosya boyutu | Hızlı karşılaştırma |
| SHA-256 | Birebir aynı dosya olup olmadığını kesin belirleme |
| BIN temel metadata | İsim, face/style sayısı, preview offset/ölçüsü, model profili |
| Kurulum BIN'i | Gerekirse yeni ID yazılmış ayrı kopya |
| Kurulum ID'si | Saatte kullanılacak ID; yalnız kullanıcı yeni ID seçerse farklı olur |
| Eklenme tarihi | Kütüphane yönetimi |

### Minimal karar algoritması
1. Aynı model profili ve aynı orijinal ID ile kayıt yoksa dosyayı analiz et ve kütüphaneye kaydet.
2. Aynı ID + aynı SHA-256 varsa dosya birebir aynıdır; ikinci kopya oluşturma, var olan kaydı kullan.
3. Aynı ID + farklı SHA-256 + farklı boyut veya temel metadata varsa çakışma kabul et.
4. Aynı ID + aynı boyut/metadata ama farklı SHA-256 ise dosya aynı değildir; derin analiz yapmadan çakışma olarak ele al.
5. Çakışmada kullanıcıya seçenek sun: iptal; orijinal ID ile kütüphanede tutup saat envanterinde boşsa yüklemek; veya yeni rastgele ID üretip yalnızca kurulum kopyasına yazmak.
6. Yeni ID üretiminde hem kütüphane kurulum ID'leri hem saat envanterindeki ID'ler kontrol edilir. Çakışma varsa tekrar üretilir.

SHA-256, aynı dosyanın farklı adla yeniden içe aktarılmasını önler. Dosya boyutu ve temel metadata ise aynı ID'li farklı dosyaları kullanıcıya hızlıca ayırmaya yarar. Aynı boyut ve aynı metadata tek başına dosyaların aynı olduğunu kanıtlamaz; bu nedenle hash karşılaştırması hafif ama yararlı bir son kontroldür.

### ID yeniden yazma güvenliği
Freeband'in mevcut parser'ı ID'yi BIN başlığındaki 0x28..<0x68 aralığında NUL ile sonlanan ondalık metin olarak okur. Bu, ID'nin yalnızca tek bir alanda bulunduğunu ve başka referans olmadığını henüz kanıtlamaz.

Bu nedenle:
- Orijinal dosya asla düzenlenmez.
- Kurulum kopyası üretilirken yalnızca tanımlı ID alanının değiştirilebildiği yapısal testlerle doğrulanır.
- Eski ID ve yeni ID, aynı dosya boyutu, aynı preview offset, aynı face count ve aynı diğer header alanlarıyla karşılaştırılır.
- Yeniden yazılmış kopya tekrar parser/inspector'dan geçirilir.
- İlk gerçek Band 8 testi, kullanıcının açık onayıyla ve silme/aktivasyon gibi ayrı mutasyonlardan kaçınarak yapılır.
- Bu doğrulama tamamlanana kadar yeni ID'li BIN üretimi yalnızca tasarım/deney aşamasında kalır.

### Saat envanteriyle eşleştirme
Saatten BIN okunamadığı için, saat envanterinde görülen ID yalnızca bir kütüphane adayına bağlanabilir. Freeband üzerinden yükleme yapıldığında kaynak kütüphane UUID'si ve kurulum ID'si işlem geçmişine yazılır; böylece aynı ID'nin hangi yerel kayıttan yüklendiği bilinir.

Başka uygulamayla önceden yüklenmiş bir kadran için yalnız ID/isim eşleşmesi kesin BIN eşleşmesi değildir. Bu durumda önizleme "aday eşleşme" olarak gösterilir. Önizleme kaynağı local_bin_cache, catalogue_match, on_device_readback veya unavailable olarak ayrılmalıdır.

## 6. iOS sınırları ve oturum tasarımı

- Kısa komutlar (pil, cihaz bilgisi, ayar GET/SET, kadran envanteri) kısa oturumla çalışabilir.
- Saatten telefona kendiliğinden gelen olaylar, canlı ölçüm ve ham sensör akışı için oturumun açık kalması gerekir.
- iOS CoreBluetooth arka plan modu ve state restoration bazı Bluetooth olaylarını sürdürmeye yardımcı olur; uygulamaya sınırsız arka plan çalışma garantisi vermez.
- Uzun süreli GPS/antrenman/sensör oturumları pil, bağlantı kesilmesi ve uygulama yaşam döngüsü bakımından yüksek maliyetlidir.
- Mi Fitness ile aynı BLE kanalı üzerinde eşzamanlı oturum çakışması beklenir; Freeband bağlantı işlemlerini sıraya koymalı ve Mi Fitness'la aynı anda çalışmayı varsaymamalıdır.

Apple CoreBluetooth: https://developer.apple.com/documentation/corebluetooth  
Arka plan çalışma ve state restoration: https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html

## 7. Önerilen araştırma ve geliştirme sırası

1. Pasif envanter ve protokol kaydı: Band 8 V1 karakteristiklerinin tümünü kaydet; bilinmeyen gelen komutları kimlik/secret içermeyen alan ağacıyla sınıflandır.
2. Kadran kütüphanesi: Kalıcı dosya deposu + SwiftData metadata kaydı; import öncesi temel BIN parse, ID/boyut/hash karşılaştırması; dosya kütüphaneye kaydedilmeden install düğmesini açma.
3. Kadran çakışması: Orijinal BIN'i koru; yeni ID'li kurulum kopyası için ID alanını bağımsız test et; ardından tek Band 8 üzerinde kontrollü test.
4. Cihaz bilgisi ve salt-okunur durum: Model/firmware/pil/durum alanlarını doğrula; firmware bazlı yetenek profili oluştur.
5. Sağlık dosyaları: Günlük detay, özet, uyku, manuel ölçüm ve antrenman türlerini Band 8 gerçek dosyalarıyla doğrula; bilinmeyen dosyaları ham sakla.
6. Ham sensör: Önce kaynak/komut şemasını doğrula, ardından kullanıcı onaylı kısa test ve geliştirici ekranı.
7. Diğer komut aileleri: Alarm, hava, takvim, DND, ekran, titreşim, workout/GPS gibi özellikleri tek tek salt-okunur GET ve kontrollü SET ile doğrula.
8. Uzun oturum: Gelen olaylar, arka plan BLE ve canlı ölçüm için ayrı bir oturum mimarisi tasarla; bunu kısa komut akışından bağımsız değerlendir.

## 8. Güvenlik ve gizlilik

- Ham aktivite/uyku/GPS verileri, BLE kimlik doğrulama istek/yanıtları, anahtarlar, MAC adresleri, seri numaraları ve CoreBluetooth UUID'leri repoya eklenmez.
- Kamuya açık tanılama paylaşımında kimlikler ve ham auth payload'ları temizlenir.
- Sağlık ve GPS dosyaları kişisel veridir; yalnız sentetik test fixture'ları repoya konur.
- Firmware yükleme, fabrika komutları, ağ vekili ve belirsiz yazma komutları ilk geliştirme hedefi değildir.

## 9. Kaynaklar

- Freeband docs/CAPABILITIES.md: Xiaomi komut aileleri ve iOS kısıtları; özellikle §§1–2, 9, 12–16.
- Freeband docs/BLE-V1.md: V1 taşıma ve karakteristikler.
- Freeband docs/ACTIVITY.md: aktivite dosyası taşıma ve dosya formatları; ana kapsam Band 10/10 Pro, Band 8 uyumluluğu ayrıca doğrulanmalı.
- Freeband docs/WATCH-FACES.md: Band 8 kadran komutları, BIN yapısı, profil sınırı ve fiziksel testler.
- Gadgetbridge Xiaomi protobuf capability map: https://gadgetbridge.org/basics/topics/xiaomi-protobuf/
- Xiaomi Smart Band 8 resmi işlev listesi: https://www.mi.com/global/support/faq/details/KA-231284/
- Xiaomi Smart Band 8 veri saklama bilgisi: https://www.mi.com/sg/support/article/KA-42651/
- Apple CoreBluetooth: https://developer.apple.com/documentation/corebluetooth

Sonuç: Freeband için uzun vadeli en değerli temel, önce kalıcı ve çakışma denetimli BIN kütüphanesi; ardından cihaz/firmware farklarını ayıran veri envanteri; sonrasında sağlık dosyaları ve ham sensör erişimidir. Protokol ailesinde çok sayıda komut bulunması, bunların tümünün Band 8'de çalıştığını kanıtlamaz. Her yeni veri türü gerçek Band 8 yanıtı veya dosyasıyla doğrulanmalıdır.


## 10. 2026-11-29 araştırma güncellemesi: geçmiş veri ile canlı sensör ayrımı

Gadgetbridge'nin güncel genel Xiaomi protobuf notları; geçmiş aktivite senkronunda nabız, SpO₂, stres, vitality/PAI, uyku evreleri ve bazı antrenman metriklerinin bulunduğunu bildiriyor. Ancak bu senkron deneysel ve cihaz/firmware'e göre eksik. Özellikle uyku evreleri tüm cihazlarda çalışmıyor; Band 8 yürüyüş antrenmanında per-record ölçümler yerine yalnız GPS/GPX verisi bulunabiliyor.

**Geçmiş dosya verisi canlı sensör akışı değildir.** Aynı kaynak üçüncü taraf istemciler için gerçek zamanlı nabız erişimini desteklenmeyen bir alan olarak tanımlıyor. Bu, Band 8'de mevcut Freeband kodunun canlı nabız davranışını kanıtlamaz; Band 8 M2239B1 / 2.3.14 üzerinde gerçek cihaz yakalaması gereklidir.

Mi Fitness iOS sandbox export aracı JSON/CSV üretse de Dosyalar uygulamasından elle arşiv dışa aktarma gerektirir; otomatik ve düzenli HealthKit senkronu değildir: https://github.com/artyomxx/xiaomi-band-ios-export

Band 10 bulut tersine mühendislik notları yerel Band 8 BLE protokolü değildir ve iOS'ta kullanılabilir, kararlı bir API kanıtı sayılmaz: https://habr.com/en/articles/1057044/

Detaylı çapraz model karşılaştırması ve kaynak listesi: [XIAOMI-BAND8-11-RESEARCH-2026-11-29.md](XIAOMI-BAND8-11-RESEARCH-2026-11-29.md).
