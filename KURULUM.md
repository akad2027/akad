# Talk & Translate · v0.3 kurulum rehberi

Bu sürümde: ana ekran ve **canlı karşılıklı konuşma** (Türkçe ↔ İngilizce, İtalyanca, Almanca, Fransızca, İspanyolca, Rusça, Arapça).
Konuşma tanıma, çeviri ve sesli okuma iPhone'un kendi ücretsiz motorlarıyla yapılır. iOS 18 veya üstü gerekir.

## 1. App Store Connect: uygulama kaydı
1. https://appstoreconnect.apple.com → **Uygulamalar** → **+** → **Yeni Uygulama**
2. Platform: iOS · Ad: **Talk & Translate: Live Voice** · Birincil dil: Türkçe
3. Paket Kimliği (Bundle ID): listede yoksa önce https://developer.apple.com/account/resources/identifiers adresinden
   **com.akadotomasyon.ceviri** kimliğini oluşturun (Explicit, ek yetenek gerekmez).
4. SKU: `akad-ceviri` · Kullanıcı erişimi: Tam erişim → **Oluştur**
5. Uygulamanın **Genel Bilgiler** sayfasındaki **Apple ID** numarasını not edin.

## 2. App Store Connect: API anahtarı
1. **Kullanıcılar ve Erişim** → **Entegrasyonlar** → **App Store Connect API** → **Takım Anahtarları** → **+**
2. Ad: `Codemagic` · Erişim: **App Manager** → Oluştur
3. **Issuer ID** ve **Key ID**'yi not edin, **.p8** dosyasını indirin (yalnızca bir kez indirilebilir).

## 3. Codemagic
1. **Team settings → Integrations → Developer Portal → Connect**: anahtar adı olarak **AKAD** yazın,
   Issuer ID, Key ID ve .p8 dosyasını ekleyin.
2. **Team settings → codemagic.yaml settings → Code signing identities**:
   - iOS certificates → **Generate certificate** (Apple Distribution) → kaydedin
   - iOS provisioning profiles → **Fetch profiles** → com.akadotomasyon.ceviri için App Store profilini seçin
     (yoksa Apple Developer sitesinde App Store profili oluşturup tekrar çekin)
3. **Applications → Add application → GitHub** → bu projenin deposunu seçin.

## 4. Projede doldurulacak tek yer
`codemagic.yaml` içindeki `APP_STORE_APPLE_ID` doldu: 6855066312.

## 5. Derleme ve test
1. Codemagic'te uygulamayı açın → **Start new build** → iş akışı: **Talk & Translate → TestFlight**
2. Yaklaşık 15–25 dakika sonra sürüm App Store Connect'e yüklenir; Apple'ın işlemesi birkaç dakika daha sürer.
3. iPhone'a **TestFlight** uygulamasını indirin, aynı Apple hesabıyla girin → **Talk & Translate** → **Yükle**.

İlk açılışta mikrofon ve konuşma tanıma izni istenir. İlk çeviride iPhone, dil paketini indirmek için onay ister.

## v0.3 · Sesli mesaj
- WhatsApp'ta sesli mesaja basılı tutun → **İlet** → sağ alttaki **paylaş** → **Talk Translate**.
- Listede görünmezse: paylaşımda **Dosyalara Kaydet**, sonra uygulamada **Sesli mesaj → Dosyalardan seç**.
- Mesajın dili elle seçilir (varsayılan: ana ekrandaki "Karşı taraf" dili).
- Cevabınız karşı tarafın diline çevrilir, sesli dosya (.m4a) ya da yazı olarak gönderilir.
- WhatsApp .opus dosyaları açık kaynak SwiftOGG (Apache 2.0) ile çözülür.

## v0.4 · Konuş (düğmesiz), Dinle, Acil durum
- **Konuş → Otomatik:** düğmeye basmadan sırayla konuşulur; hangi dilin konuşulduğunu kendisi seçer.
- **Dinle:** karşı taraf konuşur, çeviri kulaklığa gelir ve canlı altyazı olarak akar. Ekran kapalıyken de çalışır.
- **Acil durum:** 12 hazır ifade, tam ekran ve sesli; bir kez çevrildikten sonra internetsiz.
- Hoparlörden çalarken yankı/gürültü azaltma açılır; telefon konuşurken kendi sesini yeniden çevirmez.
- Codemagic artık dış test incelemesine göndermiyor (kırmızı hata kalktı).

## v0.5 · Giriş akışı, tema, Toplantı
- İlk açılışta 4 adımlı kurulum: kullanım amacı, diller, tema (Işık/Sistem/Karanlık, Mavi/Yeşil), izinler.
- Ana ekranda dişli simgesi: Ayarlar (tema, renk, toplantı adı, tanıtımı yeniden göster).
- **Toplantı:** iki telefon ya da 8 kişiye kadar, internetsiz (yakın cihaz bağlantısı, şifreli).
  Toplantı açan QR kodu gösterir; diğer iPhone kamerasıyla okutunca uygulama açılır ve katılır.
- İlk toplantıda iPhone "yerel ağ" izni ister: izin verin.
- **Sesli mesaj:** mesajın dili artık otomatik algılanır (sizin diliniz ya da karşı tarafın dili); listede her dil var.
  Mesaj sizin dilinizdeyse karşı tarafın diline çevrilir ve **Çeviriyi sesli hazırla → Sesli gönder** ile ses dosyası olarak gönderilir.
  Telefondaki tanıma olmazsa Apple'ın tanıma hizmetiyle bir kez daha denenir; çok kısa mesajlarda açıklayıcı uyarı verilir.

## v0.6 · Repeat (iki taraflı tekrar)
- Konuş ekranında her iki yarıda, o tarafın dilinde **Tekrar / Repeat / Ripeti…** düğmesi: son çeviriyi yeniden okur.
- Dokun: normal hız. **Basılı tut: yavaş okur.** İstenildiği kadar tekrarlanabilir.
- Dinle altyazılarında ve Toplantı konuşmalarında her çevirinin yanında küçük tekrar düğmesi.

## v0.7 · Konuşma kaydı ve Geçmiş
- Konuş, Dinle, Toplantı ve Sesli mesaj konuşmaları yazılı olarak (orijinal + çeviri, saat, konuşan) otomatik kaydedilir.
- Konuş ekranından çıkınca (✕) pencere açılır: **Yazılı paylaş** (WhatsApp, Mail…), **PDF paylaş / Dosyalara kaydet**, **Sil**.
- Dinle ve Toplantı'da sağ üstteki paylaş simgesiyle aynı pencere.
- Ana ekran → **Geçmiş**: arama, açma, yeniden paylaşma, silme.
- Kayıtlar yalnızca telefonda; telefon kilitliyken okunamaz. Ayarlar'dan kayıt kapatılabilir, Geçmiş Face ID ile kilitlenebilir.

## v0.8 · Uzaktan sesli tercüme (ücretsiz iCloud/CloudKit)
- Ana ekran → **Uzaktan**: Görüşme başlat → kodu WhatsApp'tan gönder; karşı taraf Uzaktan → kodu yazar → Katıl.
- Yalnızca yazı taşınır (ses/görüntü değil); kodla şifrelenir, görüşme bitince iCloud'dan silinir.
- **Tek seferlik Apple ayarı (derlemeden önce):**
  1. developer.apple.com → Identifiers → + → iCloud Containers → `iCloud.com.akadotomasyon.ceviri`
  2. Identifiers → `com.akadotomasyon.ceviri` → iCloud (CloudKit) işaretle → Configure → konteyneri seç → Save
  3. Profiles → Talk Translate AppStore → Edit → Save (yenile); Codemagic'te profili yeniden çek
  4. CloudKit Console → konteyner → Schema: Record Type `RemoteMsg` (room String, sender String, payload String, sentAt Date/Time);
     Indexes: room QUERYABLE, sentAt QUERYABLE + SORTABLE, recordName QUERYABLE; Security Roles: Authenticated → Create+Read, World → Read;
     **Deploy Schema Changes** → Production

## v0.9 · Otomatik mod düzeltmesi
- Sürekli dinleme yeniden yazıldı: aynı anda iki tanıma motoru yerine tek motor; cümle bitince gerekirse
  aynı kayıt diğer dilde de tanınıp en güvenilir sonuç seçilir. Yankı önleme kapatıldı (telefon konuşurken
  dinleme zaten susturuluyor). Konuş/Dinle/Toplantı/Uzaktan hepsi bu motoru kullanır.
- Otomatik modda ekranda "Konuşmak için dokunun" yerine "Dinliyorum…" yazar.

## v0.10 · Otomatik mod: tanıma yedeği ve ses göstergesi
- Telefon içi tanıma sonuç vermezse (ses geldiği hâlde 3 sn yazı yoksa ya da hata olursa) Apple'ın tanıma hizmetine kendiliğinden geçer.
- Tekrarlayan hatalar ekranda yazılır.
- Otomatik modda ve Dinle'de ses göstergesi: konuşunca çubuklar oynar.

## v0.11 · Otomatik modda dil değişimi
- Ses gelip durduğunda, o dilde hiçbir kelime çıkmasa bile cümle bitmiş sayılır ve kayıt diğer dilde tanınır
  (Türkçe dinlerken İngilizce konuşulursa artık yakalanır).

## v0.12 · Sesli okumadan sonra mikrofon açılmıyordu
- Çeviri okunduktan sonra mikrofon artık her zaman yeniden açılır (bitiş sinyali yalnızca o anki cümle için sayılır).
- Güvence: mikrofon en fazla 15 sn susturulmuş kalır.

## v0.13 · Sırayla konuşma, Profesyonel, Kamera ve belge
- Otomatik modda diğer taraf konuşurken ya da çeviri okunurken o tarafa kendi dilinde "✋ Lütfen bekleyin / Please wait" yazar.
- **Profesyonel:** Makine otomasyonu, Tekstil ve kesim, Dış ticaret sözlükleri (TR↔EN) + kendi terimleriniz (her dil).
  Terimler çeviriden önce istenen karşılıkla değiştirilir (pastal → marker).
- **Kritik bilgi kontrolü:** sayılar, tutarlar, para birimleri ve olumsuzluklar çeviride kaybolursa sarı uyarı.
- **Kamera ve belge:** yazı yazma/yapıştırma, fotoğraf çekme/galeriden seçme (menü, tabela, ekran), PDF/TXT; dil otomatik algılanır.

## v0.14 · Kamera ve belge düzeltmesi
- Çeviri olmazsa kaynak dili iPhone'un çeviri motoru algılayarak yeniden denenir; yine olmazsa gerçek hata mesajı gösterilir.
- Kamera kapandıktan sonra işlenir; sonuçlar fotoğrafın üstünde görünür; başarısız kartlarda yanlış uyarı çıkmaz.

## v0.15 · Kamera ve belge: çeviri yönü
- Hedef dil varsayılan olarak sizin diliniz (Türkçe); üstten değiştirilebilir.
- Her paragrafın dili ayrı algılanır; zaten Türkçe olan paragraflar olduğu gibi kalır (ekran görüntüsündeki Türkçe düğme yazıları artık metni yanlış yöne çevirtmez).

## v0.16 · Altyazı balonları
- Dinle, Toplantı ve Uzaktan'da konuşmalar balon hâlinde: konuşanın simgesi (baş harf + bayrak) ve adı,
  büyük yeşil çeviri, altında küçük orijinal; sizin cümleleriniz sağda, mavi balonda.

## v0.17 · Yeni simge
- "Karşılıklı": koyu zemin üzerinde turuncu ve turkuaz iki konuşma balonu.

## v0.18 · TV / video modu
- Dinle ekranında üstteki **TV** düğmesi: sessizlik beklemeden ~1–6 sn'de bir çeviri (spiker, video, durmadan konuşan kişi);
  parçalar arasında ses kaybı yok; büyük yazı açık, kulaklık yoksa sesli okuma kapalı (TV sesiyle karışmasın).

## v0.19 · TV modunda atlama düzeltmesi
- Tanıma artık parça parça yeniden başlatılmıyor; tek akış hâlinde sürer. Kesinleşmiş kelimeler ~7 kelimelik gruplar
  (ya da kısa duraksamada kalanı) hâlinde çevrilir; akış en geç 55 sn'de, tercihen sessiz bir anda yenilenir.
