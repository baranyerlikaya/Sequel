# Sequel eşitleme servisi

Sequel 2.14 ve sonrasında **Settings → Device Sync** ekranı imzasız IPA ve Swift Playgrounds sürümlerinde de çalışır. Bir cihazın yüklediği son şifreli kopyayı diğer cihaz açılınca alır. İnternet bağlantısı gerekir. İki cihazın aynı anda açık olması gerekmez.

## Mevcut WebDAV hesabıyla

HTTPS kullanan bir WebDAV hesabında yazılabilir, mevcut bir klasör seçin. Yeni bir dosya adresi kullanın. Örneğin Nextcloud için `https://cloud.example.org/remote.php/dav/files/USERNAME/Sequel-v1.bin`. Hesabın kullanıcı adını ve uygulama parolasını girin. Paylaşım bağlantıları ve yönlendirme yapan adresler desteklenmez. Sunucunun güçlü ETag döndürmesi, koşullu GET ve PUT isteklerinde If-Match ve If-None-Match koşullarını uygulaması gerekir. Eski Sequel WebDAV yedeklerini ayrı tutun.

## Kendi sunucunuzla

Bu klasör tek bir kişisel çalışma alanı sunar. Docker Compose kurulu bir sunucuya alan adınızı yönlendirin. 80 ve 443 portlarını açın. Bu klasörde bir kez çalıştırın.

```sh
umask 077
printf 'DOMAIN=sync.example.org\nRELAY_PASSWORD=%s\n' "$(openssl rand -hex 32)" > .env
docker compose up -d
```

Örnek alan adını kendi alan adınızla değiştirin. Caddy otomatik TLS sertifikası alır. İç servisin 8080 portunu dışarı açmayın. Uygulamada adres olarak `https://sync.example.org/v1/workspace`, kullanıcı adı olarak `sequel`, parola olarak .env içindeki RELAY_PASSWORD değerini kullanın. .env dosyasını paylaşmayın. Güncellemede .env dosyasını ve Docker birimlerini koruyun. Sunucu son kopyayı SQLite içinde tutar. Yedek için servisi durdurup workspace birimini ayrıca saklayın. Bu servis bir sürüm arşivi değildir.

## Cihazları bağlama

1. İlk cihazda adres, kullanıcı adı ve parolayı girin. **Generate key for first device** düğmesi 256 bit rastgele bir anahtar oluşturur. **Copy pairing key** ile kopyalayıp güvenilir bir parola yöneticisine kaydedin. Pano kopyası cihazda iki dakika kalır. Anahtarı sunucuya yazmayın.
2. **Connect and merge** ile başlatın. İlk cihazda **Last synced** görünene kadar uygulamayı açık tutun.
3. İkinci cihazda aynı bağlantı bilgilerini girin ve sakladığınız eşleştirme anahtarını yapıştırın. **Allow creating a new remote copy** kapalı kalsın. **Connect and merge** seçin. Bu cihaz yeni bir anahtar üretmemeli.
4. İki cihazda birer sohbet oluşturup **Sync now** ile kontrol edin. Uygulama açık ve kilidi kaldırılmışken yaklaşık 20 saniyede bir kontrol eder. Yerel değişiklikler daha erken gönderilebilir. iOS arka plan çalışmasını garanti etmez.

## Veri ve güvenlik

AES-GCM ile şifrelenmiş tek kopya en fazla 64 MiB olabilir. Sohbetler, ekler, ajanlar, proje ve notlar, servis ayarları, API anahtarları ve MCP erişim bilgileri eşitlenir. Geçici sohbetler, taslaklar, oturumlar, izinler ve otomatik çalıştırma onayları yerelde kalır. Sunucu boyut ve bağlantı zamanını görebilir. Güvendiğiniz bir sunucu kullanın. Sunucu kopyayı silebilir veya eski bir kopyayı geri getirebilir.

Silme işlemleri de eşitlenir. Eşitlemeyi kapatmak için **Disconnect this device** seçin. Kayıtlı parolayı ve anahtarı kaldırmak için ardından **Forget saved connection** seçin. Bu işlem sunucudaki dosyayı veya cihazdaki sohbetleri silmez. Anahtar kaybolursa sunucu verileri çözemez. Başka cihazda kayıtlı anahtarı kullanın. Uzaktaki kopya kaybolmuşsa yerel verileri korumak için eşitleme durur. Yeni bir dosya adresi ve yeni anahtarla ilk kurulum yapabilirsiniz.
