// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Turkish (`tr`).
class AppLocalizationsTr extends AppLocalizations {
  AppLocalizationsTr([String locale = 'tr']) : super(locale);

  @override
  String get appName => 'SecureChat';

  @override
  String get signIn => 'Giriş yap';

  @override
  String get createAccount => 'Hesap oluştur';

  @override
  String get switchToSignIn => 'Zaten hesabım var';

  @override
  String get switchToRegister => 'Yeni hesap oluştur';

  @override
  String get username => 'Kullanıcı adı';

  @override
  String get password => 'Parola';

  @override
  String get usernameRule => '3-32 karakter: a-z, 0-9, _ . -';

  @override
  String get passwordRule => 'En az 8 karakter';

  @override
  String get generatingKeys =>
      'Şifreleme anahtarların oluşturuluyor. Birkaç saniye sürebilir.';

  @override
  String get serverSettings => 'Sunucu';

  @override
  String get serverAddress => 'Sunucu adresi';

  @override
  String get port => 'Port';

  @override
  String get caCertificate => 'CA sertifikası';

  @override
  String get caCertificateHelp =>
      'Sunucunun ca.crt içeriğini yapıştır ya da yukarıdan bir dosya içe aktar.';

  @override
  String get importFromFile => 'Dosyadan içe aktar';

  @override
  String get importFromFileHelp =>
      'Her şeyi tek seferde doldurmak için sunucunun securechat-server.json dosyasını seç. ca.crt seçersen yalnızca sertifika doldurulur.';

  @override
  String get configImported =>
      'Sunucu bilgileri dosyadan dolduruldu. Saklamak için Kaydet\'e dokun.';

  @override
  String get errConfigFile =>
      'Bu sunucu dosyası kullanılamadı. Sunucudan yeni bir securechat-server.json al.';

  @override
  String get errCaFile =>
      'Sertifika bulunamadı. Sunucunun securechat-server.json ya da ca.crt dosyasını seç.';

  @override
  String get rememberMe => 'Beni 30 gün hatırla';

  @override
  String get jumpToLatest => 'En son mesajlar';

  @override
  String get save => 'Kaydet';

  @override
  String get chats => 'Sohbetler';

  @override
  String get newChat => 'Yeni sohbet';

  @override
  String get newGroup => 'Yeni grup';

  @override
  String get broadcastTitle => 'Herkes';

  @override
  String get broadcastSubtitle => 'Çevrimiçi tüm kullanıcılara mesaj';

  @override
  String get typeMessage => 'Mesaj';

  @override
  String get settings => 'Ayarlar';

  @override
  String get theme => 'Tema';

  @override
  String get themeSystem => 'Sistem';

  @override
  String get themeLight => 'Açık';

  @override
  String get themeDark => 'Koyu';

  @override
  String get language => 'Dil';

  @override
  String get languageSystem => 'Sistem';

  @override
  String get logout => 'Çıkış yap';

  @override
  String get connecting => 'Bağlanıyor…';

  @override
  String get reconnecting => 'Yeniden bağlanıyor…';

  @override
  String get online => 'çevrimiçi';

  @override
  String membersCount(int count) {
    return '$count üye';
  }

  @override
  String get you => 'Sen';

  @override
  String get noChats => 'Henüz sohbet yok. Başlatmak için düğmeye dokun.';

  @override
  String get startChat => 'Sohbet başlat';

  @override
  String get enterUsername => 'Ara ya da kullanıcı adı gir';

  @override
  String get e2eNotice =>
      'Mesajlar uçtan uca şifrelidir. Sunucu bile okuyamaz.';

  @override
  String get messageUnreadable => 'Bu mesaj doğrulanamadı veya çözülemedi.';

  @override
  String get sendFailedTap => 'Gönderilemedi. Tekrar denemek için dokun.';

  @override
  String get today => 'Bugün';

  @override
  String get yesterday => 'Dün';

  @override
  String get groupName => 'Grup adı';

  @override
  String get addMemberHint => 'Ara ya da kullanıcı adıyla üye ekle';

  @override
  String get groupNeedsMembers => 'En az bir üye ve bir grup adı ekle.';

  @override
  String get members => 'Üyeler';

  @override
  String get loggedInElsewhere =>
      'Başka bir cihazdan giriş yaptın, bu oturum kapatıldı.';

  @override
  String get ok => 'Tamam';

  @override
  String get servers => 'Sunucular';

  @override
  String get addServer => 'Sunucu ekle';

  @override
  String get editServer => 'Sunucuyu düzenle';

  @override
  String get serverName => 'Ad (isteğe bağlı)';

  @override
  String get noServers =>
      'Sohbet edeceğin sunucuyu ekle. Daha sonra başka sunucular ekleyip sol üstteki menü düğmesiyle aralarında geçiş yapabilirsin.';

  @override
  String get removeServer => 'Sunucuyu kaldır';

  @override
  String removeServerConfirm(String name) {
    return '$name kaldırılsın mı? Bu sunucudaki oturumun kapatılır.';
  }

  @override
  String get remove => 'Kaldır';

  @override
  String get cancel => 'İptal';

  @override
  String get newDeviceTitle => 'Bu cihazda giriş yapılsın mı?';

  @override
  String newDeviceBody(String username) {
    return 'Bu işlem $username için bu cihazda yeni anahtarlar oluşturur ve diğer cihazındaki oturumu kapatır. Sohbet geçmişi taşınmaz, diğer cihazda kalır.';
  }

  @override
  String get useThisDevice => 'Burada giriş yap';

  @override
  String get users => 'Kullanıcılar';

  @override
  String get errDeviceReplaced =>
      'Bu hesap artık başka bir cihazda kullanılıyor.';

  @override
  String get errAuthFailed => 'Kullanıcı adı veya parola hatalı.';

  @override
  String get errUsernameTaken => 'Bu kullanıcı adı alınmış.';

  @override
  String get errUserNotFound => 'Böyle bir kullanıcı yok.';

  @override
  String get errBadRequest =>
      'Sunucu isteği reddetti. Kullanıcı adı ve parola kurallarını kontrol et.';

  @override
  String get errInvalidCsr => 'Sunucu sertifika isteğini reddetti.';

  @override
  String get errNotMember => 'Bu grubun üyesi değilsin.';

  @override
  String get errWrongPassword =>
      'Bu cihazda saklanan anahtar için parola hatalı.';

  @override
  String get errNoIdentity => 'Bu cihazda bu kullanıcının anahtarı yok.';

  @override
  String get errCertificate => 'Bir sertifika doğrulanamadı.';

  @override
  String get errTls =>
      'Sunucu sertifikası doğrulanamadı. Sunucu ayarlarındaki CA sertifikasını kontrol et.';

  @override
  String get errCaMissing =>
      'CA sertifikası yok. Sunucu ayarlarına ca.crt içeriğini yapıştır.';

  @override
  String get errNetwork => 'Sunucuya ulaşılamadı.';

  @override
  String get errGeneric => 'Bir şeyler ters gitti.';
}
