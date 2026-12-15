# SecureChat ölçüm sonuçları

- Tarih: 2026-12-15 19:36
- İşlemci: 13th Gen Intel(R) Core(TM) i7-13650HX, 20 mantıksal çekirdek
- İşletim sistemi: Ubuntu 24.04.3 LTS, .NET 10.0.15
- Sunucu: localhost:19300 (istemciler ve sunucu aynı makinede, loopback)
- Mesaj boyutu: 200 karakter

## 1. Kayıt

| Ölçüm | n | Ort. (ms) | Medyan (ms) | p95 (ms) | p99 (ms) | En çok (ms) |
|---|---|---|---|---|---|---|
| REGISTER isteği (CSR imzalama + PBKDF2, sırayla) | 20 | 164.5 | 148.3 | 200.6 | 383.2 | 383.2 |

- Kalan 236 kullanıcı 16 paralel istemciyle 6.7 s içinde kaydedildi (35.1 kayıt/s).
- 257. kullanıcının kaydı: SERVER_FULL ile reddedildi (beklenen).

## 2. Kriptografik işlemlerin maliyeti (tek çekirdek)

| Ölçüm | n | Ort. (ms) | Medyan (ms) | p95 (ms) | p99 (ms) | En çok (ms) |
|---|---|---|---|---|---|---|
| RSA-2048 anahtar çifti üretimi | 10 | 152.4 | 107.0 | 384.0 | 384.0 | 384.0 |
| Parola özeti: PBKDF2-HMAC-SHA256, 600.000 tur | 10 | 133.5 | 133.4 | 133.9 | 133.9 | 133.9 |
| RSA-PSS-SHA256 imzalama | 500 | 0.51 | 0.50 | 0.51 | 0.74 | 0.75 |
| RSA-PSS-SHA256 imza doğrulama | 500 | 0.02 | 0.02 | 0.02 | 0.02 | 0.19 |
| SHA-256 içerik hash'i | 500 | 0.00 | 0.00 | 0.00 | 0.00 | 0.06 |
| Alıcı: hash + imza denetimi + RSA-OAEP açma + AES-GCM çözme | 500 | 0.54 | 0.53 | 0.55 | 0.78 | 0.79 |

### Alıcı sayısına göre şifreleme süresi ve çerçeve boyutu

| Alıcı sayısı (gönderen dahil) | Şifreleme + imza, medyan (ms) | SEND çerçevesi (bayt) | Çerçeve sınırına oranı (1 MiB) |
|---|---|---|---|
| 2 | 0.77 | 1,887 | 0.2 % |
| 10 | 1.77 | 5,506 | 0.5 % |
| 50 | 6.69 | 24,201 | 2.3 % |
| 100 | 12.9 | 47,556 | 4.5 % |
| 200 | 25.3 | 94,761 | 9.0 % |
| 256 | 32.1 | 120,423 | 11.5 % |

## 3. Oturum açma (TCP + karşılıklı TLS el sıkışması + LOGIN)

| Ölçüm | n | Ort. (ms) | Medyan (ms) | p95 (ms) | p99 (ms) | En çok (ms) |
|---|---|---|---|---|---|---|
| Tek kullanıcı, sırayla | 20 | 149.4 | 148.1 | 153.5 | 178.2 | 178.2 |
| 100 kullanıcı aynı anda (kullanıcı başına) | 100 | 817.9 | 906.6 | 1139.1 | 1156.0 | 1158.5 |

- 100 eşzamanlı oturum açma toplam 1.16 s sürdü (86.2 oturum/s).

## 4. Tek kullanıcıya mesaj gecikmesi

| Ölçüm | n | Ort. (ms) | Medyan (ms) | p95 (ms) | p99 (ms) | En çok (ms) |
|---|---|---|---|---|---|---|
| SEND_DIRECT → SENT (sunucu doğrulama + veritabanı kaydı) | 1000 | 6.17 | 6.09 | 9.93 | 12.0 | 14.2 |
| Uçtan uca: şifreleme → alıcıda çözülmüş metin | 1000 | 9.10 | 9.13 | 14.6 | 18.3 | 21.2 |

## 5. Eşzamanlı gönderenlerle iş hacmi

Her gönderen kendi alıcısına 200 mesajı arka arkaya gönderir (her mesaj için SENT beklenir). Mesajlar önceden şifrelenir; ölçülen, sunucunun doğrulama, kayıt ve iletim hızıdır.

| Gönderen–alıcı çifti | Toplam mesaj | Süre (s) | Mesaj/s | SENT medyan (ms) | SENT p95 (ms) |
|---|---|---|---|---|---|
| 1 | 200 | 1.39 | 144 | 7.05 | 10.2 |
| 10 | 2000 | 1.57 | 1271 | 7.44 | 11.4 |
| 50 | 10000 | 7.57 | 1321 | 37.2 | 50.4 |

## 6. Gruba mesaj (20 üye, hepsi çevrimiçi)

| Ölçüm | n | Ort. (ms) | Medyan (ms) | p95 (ms) | p99 (ms) | En çok (ms) |
|---|---|---|---|---|---|---|
| Uçtan uca: şifreleme → 19 üyenin sonuncusunda çözülmüş metin | 100 | 20.3 | 20.0 | 25.6 | 28.8 | 34.8 |

## 7. Yayın mesajı (256 kayıtlı kullanıcının hepsi için şifrelenir)

| Çevrimiçi alıcı | Şifreleme + imza, medyan (ms) | Çerçeve (bayt) | Gönderimden son alıcıya, medyan (ms) | En çok (ms) |
|---|---|---|---|---|
| 10 | 36.0 | 120,653 | 9.28 | 12.5 |
| 50 | 41.2 | 120,398 | 16.7 | 19.9 |
| 100 | 49.9 | 120,723 | 29.7 | 40.2 |
| 255 | 69.7 | 120,683 | 205.1 | 305.0 |

## 8. Çevrimdışı kullanıcıya bekleyen mesajların iletilmesi

| Bekleyen mesaj | PENDING sayısı | Oturum açma başından son mesajın çözülmesine (s) | Mesaj/s | Kayıp |
|---|---|---|---|---|
| 100 | 100 | 0.22 | 460 | 0 |
| 500 | 500 | 0.45 | 1111 | 0 |
| 1000 | 1000 | 0.72 | 1391 | 0 |

