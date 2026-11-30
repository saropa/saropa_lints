"""Hand-written translations for the FVM-pinned SDK strings (version
compatibility card, refused `dart run` / `pub get`, skipped automatic scans).

Why a separate module: same contract as manual_translations.py. These are
curated entries, not machine translation; dictionaries.py merges them with
setdefault, so an older curated entry for the same source string still wins,
and generate_locales.py reads them as dictionary entries (never re-translated).

Kept verbatim in every locale: {placeholders}, Flutter, Dart, FVM, SDK, PATH,
pubspec.lock, .dart_tool and the commands (pub get, fvm install, fvm flutter
pub get). "Re-check" is written as each locale's existing compat.card.refresh
button label, so the instruction names the button the user actually sees.

UNVERIFIED: written without native-speaker review.
"""

from __future__ import annotations

from typing import Dict, List

# English sources (en.json values), index-aligned with every row in _ROWS.
SOURCES: List[str] = [
    # compat.recommend.pinNotInstalled
    "This project is pinned to Flutter {pinned} with FVM, but that SDK is not installed on this machine, so its Dart version is unknown. No version advice until it is installed.",
    # compat.recommend.pinMismatch
    "Warning: packages were resolved with a different Flutter than the FVM pin ({pinned}, Dart {dart}). pubspec.lock and .dart_tool describe that other SDK, so no upgrade advice is given.",
    # compat.recommend.blockerResolvedDart
    "The last pub get ran with Dart {resolvedDart}, not the pinned Dart {dart}.",
    # compat.recommend.blockerResolvedFlutter
    "The last pub get ran with Flutter {resolvedFlutter}, not the pinned Flutter {pinned}.",
    # compat.recommend.blockerResolvedRoot
    "The last pub get used the Flutter SDK at {resolvedRoot}, not the pinned SDK.",
    # compat.recommend.fixResolveWithPin
    "Run fvm flutter pub get so packages are resolved with the pinned Flutter {pinned}, then click Re-check.",
    # compat.recommend.fixInstallPin
    "Run fvm install {pinned}, then click Re-check.",
    # compat.card.sources.fvmPin
    "Read from the SDK pinned by FVM: {location}",
    # compat.sdk.pinNotInstalledRefused
    "Not run: this project is pinned to Flutter {pinned} with FVM, and that SDK is not installed. The {tool} on PATH would re-resolve packages with a different SDK. Run fvm install {pinned} first.",
    # compat.sdk.autoRunSkipped
    "Automatic scan skipped so it does not rewrite pubspec.lock: {reason} Run fvm flutter pub get, then try again.",
]

_ROWS: Dict[str, List[str]] = {
    "ar": [
        "هذا المشروع مقيّد بإصدار Flutter {pinned} عبر FVM، لكن حزمة SDK هذه غير مثبّتة على هذا الجهاز، لذا فإن إصدار Dart الخاص بها غير معروف. لن تُقدَّم توصيات بشأن الإصدار حتى يتم تثبيتها.",
        "تحذير: تم حل الحزم باستخدام إصدار Flutter مختلف عن الإصدار المقيّد في FVM ({pinned}، Dart {dart}). يصف pubspec.lock و .dart_tool حزمة SDK الأخرى تلك، لذا لا تُقدَّم توصيات بالترقية.",
        "تم تشغيل آخر pub get باستخدام Dart {resolvedDart}، وليس Dart المقيّد {dart}.",
        "تم تشغيل آخر pub get باستخدام Flutter {resolvedFlutter}، وليس Flutter المقيّد {pinned}.",
        "استخدم آخر pub get حزمة Flutter SDK الموجودة في {resolvedRoot}، وليس حزمة SDK المقيّدة.",
        "شغّل fvm flutter pub get لحل الحزم باستخدام Flutter المقيّد {pinned}، ثم انقر على إعادة التحقق.",
        "شغّل fvm install {pinned}، ثم انقر على إعادة التحقق.",
        "تمت القراءة من حزمة SDK المقيّدة بواسطة FVM: {location}",
        "لم يتم التشغيل: هذا المشروع مقيّد بإصدار Flutter {pinned} عبر FVM، وحزمة SDK هذه غير مثبّتة. سيعيد {tool} الموجود في PATH حل الحزم باستخدام حزمة SDK مختلفة. شغّل fvm install {pinned} أولاً.",
        "تم تخطي الفحص التلقائي حتى لا تتم إعادة كتابة pubspec.lock: {reason} شغّل fvm flutter pub get، ثم حاول مرة أخرى.",
    ],
    "bn": [
        "এই প্রকল্পটি FVM দিয়ে Flutter {pinned}-এ পিন করা, কিন্তু সেই SDK এই মেশিনে ইনস্টল করা নেই, তাই এর Dart সংস্করণ অজানা। ইনস্টল না হওয়া পর্যন্ত কোনো সংস্করণ পরামর্শ দেওয়া হবে না।",
        "সতর্কতা: প্যাকেজগুলো FVM পিন ({pinned}, Dart {dart}) থেকে ভিন্ন একটি Flutter দিয়ে সমাধান করা হয়েছে। pubspec.lock এবং .dart_tool সেই অন্য SDK-কে বর্ণনা করে, তাই কোনো আপগ্রেড পরামর্শ দেওয়া হয় না।",
        "শেষ pub get পিন করা Dart {dart}-এর বদলে Dart {resolvedDart} দিয়ে চলেছে।",
        "শেষ pub get পিন করা Flutter {pinned}-এর বদলে Flutter {resolvedFlutter} দিয়ে চলেছে।",
        "শেষ pub get পিন করা SDK-এর বদলে {resolvedRoot}-এ থাকা Flutter SDK ব্যবহার করেছে।",
        "fvm flutter pub get চালান যাতে প্যাকেজগুলো পিন করা Flutter {pinned} দিয়ে সমাধান হয়, তারপর পুনরায় পরীক্ষা করুন-এ ক্লিক করুন।",
        "fvm install {pinned} চালান, তারপর পুনরায় পরীক্ষা করুন-এ ক্লিক করুন।",
        "FVM দ্বারা পিন করা SDK থেকে পড়া হয়েছে: {location}",
        "চালানো হয়নি: এই প্রকল্পটি FVM দিয়ে Flutter {pinned}-এ পিন করা, এবং সেই SDK ইনস্টল করা নেই। PATH-এর {tool} প্যাকেজগুলো অন্য একটি SDK দিয়ে আবার সমাধান করবে। আগে fvm install {pinned} চালান।",
        "স্বয়ংক্রিয় স্ক্যান বাদ দেওয়া হয়েছে যাতে pubspec.lock আবার লেখা না হয়: {reason} fvm flutter pub get চালান, তারপর আবার চেষ্টা করুন।",
    ],
    "de": [
        "Dieses Projekt ist mit FVM auf Flutter {pinned} festgelegt, aber dieses SDK ist auf diesem Rechner nicht installiert, daher ist seine Dart-Version unbekannt. Keine Versionsempfehlung, bis es installiert ist.",
        "Warnung: Die Pakete wurden mit einem anderen Flutter als dem FVM-Pin aufgelöst ({pinned}, Dart {dart}). pubspec.lock und .dart_tool beschreiben dieses andere SDK, daher gibt es keine Upgrade-Empfehlung.",
        "Das letzte pub get lief mit Dart {resolvedDart}, nicht mit dem festgelegten Dart {dart}.",
        "Das letzte pub get lief mit Flutter {resolvedFlutter}, nicht mit dem festgelegten Flutter {pinned}.",
        "Das letzte pub get verwendete das Flutter-SDK unter {resolvedRoot}, nicht das festgelegte SDK.",
        "Führen Sie fvm flutter pub get aus, damit die Pakete mit dem festgelegten Flutter {pinned} aufgelöst werden, und klicken Sie dann auf Wieder prüfen.",
        "Führen Sie fvm install {pinned} aus und klicken Sie dann auf Wieder prüfen.",
        "Aus dem von FVM festgelegten SDK gelesen: {location}",
        "Nicht ausgeführt: Dieses Projekt ist mit FVM auf Flutter {pinned} festgelegt, und dieses SDK ist nicht installiert. {tool} aus dem PATH würde die Pakete mit einem anderen SDK neu auflösen. Führen Sie zuerst fvm install {pinned} aus.",
        "Automatischer Scan übersprungen, damit pubspec.lock nicht überschrieben wird: {reason} Führen Sie fvm flutter pub get aus und versuchen Sie es dann erneut.",
    ],
    "es": [
        "Este proyecto está fijado a Flutter {pinned} con FVM, pero ese SDK no está instalado en este equipo, por lo que se desconoce su versión de Dart. No habrá recomendaciones de versión hasta que se instale.",
        "Advertencia: los paquetes se resolvieron con un Flutter distinto al fijado por FVM ({pinned}, Dart {dart}). pubspec.lock y .dart_tool describen ese otro SDK, por lo que no se dan recomendaciones de actualización.",
        "El último pub get se ejecutó con Dart {resolvedDart}, no con el Dart fijado {dart}.",
        "El último pub get se ejecutó con Flutter {resolvedFlutter}, no con el Flutter fijado {pinned}.",
        "El último pub get usó el SDK de Flutter en {resolvedRoot}, no el SDK fijado.",
        "Ejecute fvm flutter pub get para que los paquetes se resuelvan con el Flutter fijado {pinned} y luego haga clic en Revisar nuevamente.",
        "Ejecute fvm install {pinned} y luego haga clic en Revisar nuevamente.",
        "Leído del SDK fijado por FVM: {location}",
        "No se ejecutó: este proyecto está fijado a Flutter {pinned} con FVM y ese SDK no está instalado. El {tool} del PATH volvería a resolver los paquetes con otro SDK. Ejecute primero fvm install {pinned}.",
        "Análisis automático omitido para no reescribir pubspec.lock: {reason} Ejecute fvm flutter pub get y vuelva a intentarlo.",
    ],
    "fa": [
        "این پروژه با FVM روی Flutter {pinned} ثابت شده است، اما آن SDK روی این دستگاه نصب نیست، بنابراین نسخهٔ Dart آن نامشخص است. تا زمانی که نصب نشود، توصیه‌ای دربارهٔ نسخه ارائه نمی‌شود.",
        "هشدار: بسته‌ها با Flutter دیگری غیر از نسخهٔ ثابت‌شده در FVM ({pinned}، Dart {dart}) حل شده‌اند. pubspec.lock و .dart_tool آن SDK دیگر را توصیف می‌کنند، بنابراین توصیه‌ای برای ارتقا ارائه نمی‌شود.",
        "آخرین pub get با Dart {resolvedDart} اجرا شد، نه با Dart ثابت‌شدهٔ {dart}.",
        "آخرین pub get با Flutter {resolvedFlutter} اجرا شد، نه با Flutter ثابت‌شدهٔ {pinned}.",
        "آخرین pub get از Flutter SDK در {resolvedRoot} استفاده کرد، نه از SDK ثابت‌شده.",
        "fvm flutter pub get را اجرا کنید تا بسته‌ها با Flutter ثابت‌شدهٔ {pinned} حل شوند، سپس روی «بازچک کنید» کلیک کنید.",
        "fvm install {pinned} را اجرا کنید، سپس روی «بازچک کنید» کلیک کنید.",
        "خوانده‌شده از SDK ثابت‌شده توسط FVM: {location}",
        "اجرا نشد: این پروژه با FVM روی Flutter {pinned} ثابت شده است و آن SDK نصب نیست. {tool} موجود در PATH بسته‌ها را با SDK دیگری دوباره حل می‌کند. ابتدا fvm install {pinned} را اجرا کنید.",
        "اسکن خودکار رد شد تا pubspec.lock بازنویسی نشود: {reason} fvm flutter pub get را اجرا کنید، سپس دوباره تلاش کنید.",
    ],
    "fil": [
        "Naka-pin ang proyektong ito sa Flutter {pinned} gamit ang FVM, pero hindi naka-install ang SDK na iyon sa makinang ito, kaya hindi alam ang bersyon ng Dart nito. Walang payo sa bersyon hangga't hindi ito naka-install.",
        "Babala: na-resolve ang mga package gamit ang ibang Flutter kaysa sa FVM pin ({pinned}, Dart {dart}). Inilalarawan ng pubspec.lock at .dart_tool ang ibang SDK na iyon, kaya walang ibinibigay na payo sa pag-upgrade.",
        "Tumakbo ang huling pub get gamit ang Dart {resolvedDart}, hindi ang naka-pin na Dart {dart}.",
        "Tumakbo ang huling pub get gamit ang Flutter {resolvedFlutter}, hindi ang naka-pin na Flutter {pinned}.",
        "Ginamit ng huling pub get ang Flutter SDK sa {resolvedRoot}, hindi ang naka-pin na SDK.",
        "Patakbuhin ang fvm flutter pub get para ma-resolve ang mga package gamit ang naka-pin na Flutter {pinned}, pagkatapos ay i-click ang Suriin muli.",
        "Patakbuhin ang fvm install {pinned}, pagkatapos ay i-click ang Suriin muli.",
        "Binasa mula sa SDK na naka-pin ng FVM: {location}",
        "Hindi pinatakbo: naka-pin ang proyektong ito sa Flutter {pinned} gamit ang FVM, at hindi naka-install ang SDK na iyon. Ire-resolve muli ng {tool} sa PATH ang mga package gamit ang ibang SDK. Patakbuhin muna ang fvm install {pinned}.",
        "Nilaktawan ang awtomatikong scan para hindi ma-rewrite ang pubspec.lock: {reason} Patakbuhin ang fvm flutter pub get, pagkatapos ay subukang muli.",
    ],
    "fr": [
        "Ce projet est épinglé sur Flutter {pinned} avec FVM, mais ce SDK n’est pas installé sur cette machine, sa version de Dart est donc inconnue. Aucun conseil de version tant qu’il n’est pas installé.",
        "Avertissement : les paquets ont été résolus avec un autre Flutter que celui épinglé par FVM ({pinned}, Dart {dart}). pubspec.lock et .dart_tool décrivent cet autre SDK, aucun conseil de mise à niveau n’est donc donné.",
        "Le dernier pub get a utilisé Dart {resolvedDart}, et non le Dart épinglé {dart}.",
        "Le dernier pub get a utilisé Flutter {resolvedFlutter}, et non le Flutter épinglé {pinned}.",
        "Le dernier pub get a utilisé le SDK Flutter situé dans {resolvedRoot}, et non le SDK épinglé.",
        "Exécutez fvm flutter pub get pour résoudre les paquets avec le Flutter épinglé {pinned}, puis cliquez sur Re-vérifier.",
        "Exécutez fvm install {pinned}, puis cliquez sur Re-vérifier.",
        "Lu depuis le SDK épinglé par FVM : {location}",
        "Non exécuté : ce projet est épinglé sur Flutter {pinned} avec FVM, et ce SDK n’est pas installé. Le {tool} du PATH résoudrait à nouveau les paquets avec un autre SDK. Exécutez d’abord fvm install {pinned}.",
        "Analyse automatique ignorée pour ne pas réécrire pubspec.lock : {reason} Exécutez fvm flutter pub get, puis réessayez.",
    ],
    "he": [
        "הפרויקט הזה מוצמד ל-Flutter {pinned} באמצעות FVM, אבל ה-SDK הזה אינו מותקן במחשב הזה, ולכן גרסת ה-Dart שלו אינה ידועה. לא תינתן המלצת גרסה עד שיותקן.",
        "אזהרה: החבילות נפתרו עם Flutter שונה מזה שהוצמד ב-FVM ({pinned}, Dart {dart}). pubspec.lock ו-.dart_tool מתארים את ה-SDK האחר הזה, ולכן לא ניתנת המלצת שדרוג.",
        "ה-pub get האחרון רץ עם Dart {resolvedDart}, ולא עם ה-Dart המוצמד {dart}.",
        "ה-pub get האחרון רץ עם Flutter {resolvedFlutter}, ולא עם ה-Flutter המוצמד {pinned}.",
        "ה-pub get האחרון השתמש ב-Flutter SDK שב-{resolvedRoot}, ולא ב-SDK המוצמד.",
        "הריצו fvm flutter pub get כדי שהחבילות ייפתרו עם ה-Flutter המוצמד {pinned}, ואז לחצו על בדיקה מחדש.",
        "הריצו fvm install {pinned}, ואז לחצו על בדיקה מחדש.",
        "נקרא מה-SDK שהוצמד על ידי FVM: {location}",
        "לא הורץ: הפרויקט הזה מוצמד ל-Flutter {pinned} באמצעות FVM, וה-SDK הזה אינו מותקן. ה-{tool} שב-PATH היה פותר מחדש את החבילות עם SDK אחר. הריצו קודם fvm install {pinned}.",
        "הסריקה האוטומטית דולגה כדי לא לשכתב את pubspec.lock: {reason} הריצו fvm flutter pub get ונסו שוב.",
    ],
    "hi": [
        "यह प्रोजेक्ट FVM के ज़रिए Flutter {pinned} पर पिन है, लेकिन वह SDK इस मशीन पर इंस्टॉल नहीं है, इसलिए उसका Dart संस्करण अज्ञात है। इंस्टॉल होने तक संस्करण संबंधी कोई सलाह नहीं दी जाएगी।",
        "चेतावनी: पैकेज FVM पिन ({pinned}, Dart {dart}) से अलग Flutter के साथ हल किए गए थे। pubspec.lock और .dart_tool उसी दूसरे SDK का वर्णन करते हैं, इसलिए अपग्रेड की कोई सलाह नहीं दी जाती।",
        "पिछला pub get पिन किए गए Dart {dart} के बजाय Dart {resolvedDart} के साथ चला।",
        "पिछला pub get पिन किए गए Flutter {pinned} के बजाय Flutter {resolvedFlutter} के साथ चला।",
        "पिछले pub get ने पिन किए गए SDK के बजाय {resolvedRoot} पर स्थित Flutter SDK का उपयोग किया।",
        "fvm flutter pub get चलाएँ ताकि पैकेज पिन किए गए Flutter {pinned} के साथ हल हों, फिर पुनः जांच करें पर क्लिक करें।",
        "fvm install {pinned} चलाएँ, फिर पुनः जांच करें पर क्लिक करें।",
        "FVM द्वारा पिन किए गए SDK से पढ़ा गया: {location}",
        "नहीं चलाया गया: यह प्रोजेक्ट FVM के ज़रिए Flutter {pinned} पर पिन है, और वह SDK इंस्टॉल नहीं है। PATH पर मौजूद {tool} पैकेज को किसी दूसरे SDK के साथ फिर से हल कर देगा। पहले fvm install {pinned} चलाएँ।",
        "स्वचालित स्कैन छोड़ दिया गया ताकि pubspec.lock फिर से न लिखा जाए: {reason} fvm flutter pub get चलाएँ, फिर दोबारा कोशिश करें।",
    ],
    "id": [
        "Proyek ini disematkan ke Flutter {pinned} dengan FVM, tetapi SDK tersebut tidak terinstal di mesin ini, sehingga versi Dart-nya tidak diketahui. Tidak ada saran versi sampai SDK tersebut diinstal.",
        "Peringatan: paket diselesaikan dengan Flutter yang berbeda dari sematan FVM ({pinned}, Dart {dart}). pubspec.lock dan .dart_tool menggambarkan SDK lain tersebut, sehingga tidak ada saran peningkatan.",
        "pub get terakhir dijalankan dengan Dart {resolvedDart}, bukan Dart {dart} yang disematkan.",
        "pub get terakhir dijalankan dengan Flutter {resolvedFlutter}, bukan Flutter {pinned} yang disematkan.",
        "pub get terakhir menggunakan Flutter SDK di {resolvedRoot}, bukan SDK yang disematkan.",
        "Jalankan fvm flutter pub get agar paket diselesaikan dengan Flutter {pinned} yang disematkan, lalu klik Periksa ulang.",
        "Jalankan fvm install {pinned}, lalu klik Periksa ulang.",
        "Dibaca dari SDK yang disematkan oleh FVM: {location}",
        "Tidak dijalankan: proyek ini disematkan ke Flutter {pinned} dengan FVM, dan SDK tersebut tidak terinstal. {tool} di PATH akan menyelesaikan ulang paket dengan SDK yang berbeda. Jalankan fvm install {pinned} terlebih dahulu.",
        "Pemindaian otomatis dilewati agar tidak menulis ulang pubspec.lock: {reason} Jalankan fvm flutter pub get, lalu coba lagi.",
    ],
    "it": [
        "Questo progetto è fissato a Flutter {pinned} con FVM, ma quell’SDK non è installato su questo computer, quindi la sua versione di Dart è sconosciuta. Nessun consiglio sulla versione finché non viene installato.",
        "Attenzione: i pacchetti sono stati risolti con un Flutter diverso da quello fissato da FVM ({pinned}, Dart {dart}). pubspec.lock e .dart_tool descrivono quell’altro SDK, quindi non viene dato alcun consiglio di aggiornamento.",
        "L’ultimo pub get è stato eseguito con Dart {resolvedDart}, non con il Dart fissato {dart}.",
        "L’ultimo pub get è stato eseguito con Flutter {resolvedFlutter}, non con il Flutter fissato {pinned}.",
        "L’ultimo pub get ha usato l’SDK Flutter in {resolvedRoot}, non l’SDK fissato.",
        "Esegui fvm flutter pub get per risolvere i pacchetti con il Flutter fissato {pinned}, poi fai clic su Ricontrolla.",
        "Esegui fvm install {pinned}, poi fai clic su Ricontrolla.",
        "Letto dall’SDK fissato da FVM: {location}",
        "Non eseguito: questo progetto è fissato a Flutter {pinned} con FVM e quell’SDK non è installato. Il {tool} nel PATH risolverebbe di nuovo i pacchetti con un SDK diverso. Esegui prima fvm install {pinned}.",
        "Scansione automatica saltata per non riscrivere pubspec.lock: {reason} Esegui fvm flutter pub get, poi riprova.",
    ],
    "ja": [
        "このプロジェクトは FVM で Flutter {pinned} に固定されていますが、その SDK はこのマシンにインストールされていないため、Dart のバージョンが不明です。インストールされるまでバージョンの推奨は行いません。",
        "警告: パッケージは FVM の固定 ({pinned}、Dart {dart}) とは異なる Flutter で解決されました。pubspec.lock と .dart_tool はその別の SDK を示しているため、アップグレードの推奨は行いません。",
        "最後の pub get は、固定された Dart {dart} ではなく Dart {resolvedDart} で実行されました。",
        "最後の pub get は、固定された Flutter {pinned} ではなく Flutter {resolvedFlutter} で実行されました。",
        "最後の pub get は、固定された SDK ではなく {resolvedRoot} にある Flutter SDK を使用しました。",
        "fvm flutter pub get を実行して固定された Flutter {pinned} でパッケージを解決し、[再確認] をクリックしてください。",
        "fvm install {pinned} を実行し、[再確認] をクリックしてください。",
        "FVM で固定された SDK から読み取り: {location}",
        "実行されませんでした: このプロジェクトは FVM で Flutter {pinned} に固定されていますが、その SDK はインストールされていません。PATH 上の {tool} は別の SDK でパッケージを再解決してしまいます。先に fvm install {pinned} を実行してください。",
        "pubspec.lock を書き換えないよう、自動スキャンをスキップしました: {reason} fvm flutter pub get を実行してから、もう一度お試しください。",
    ],
    "ko": [
        "이 프로젝트는 FVM으로 Flutter {pinned}에 고정되어 있지만 해당 SDK가 이 컴퓨터에 설치되어 있지 않아 Dart 버전을 알 수 없습니다. 설치될 때까지 버전 권장 사항을 제공하지 않습니다.",
        "경고: 패키지가 FVM 고정 버전({pinned}, Dart {dart})과 다른 Flutter로 해결되었습니다. pubspec.lock 및 .dart_tool은 그 다른 SDK를 기준으로 하므로 업그레이드 권장 사항을 제공하지 않습니다.",
        "마지막 pub get은 고정된 Dart {dart}가 아닌 Dart {resolvedDart}(으)로 실행되었습니다.",
        "마지막 pub get은 고정된 Flutter {pinned}가 아닌 Flutter {resolvedFlutter}(으)로 실행되었습니다.",
        "마지막 pub get은 고정된 SDK가 아닌 {resolvedRoot}의 Flutter SDK를 사용했습니다.",
        "fvm flutter pub get을 실행하여 고정된 Flutter {pinned}(으)로 패키지를 해결한 다음 재확인을 클릭하세요.",
        "fvm install {pinned}을(를) 실행한 다음 재확인을 클릭하세요.",
        "FVM으로 고정된 SDK에서 읽음: {location}",
        "실행하지 않음: 이 프로젝트는 FVM으로 Flutter {pinned}에 고정되어 있으며 해당 SDK가 설치되어 있지 않습니다. PATH의 {tool}은(는) 다른 SDK로 패키지를 다시 해결합니다. 먼저 fvm install {pinned}을(를) 실행하세요.",
        "pubspec.lock을 다시 쓰지 않도록 자동 검사를 건너뛰었습니다: {reason} fvm flutter pub get을 실행한 다음 다시 시도하세요.",
    ],
    "nl": [
        "Dit project is met FVM vastgezet op Flutter {pinned}, maar die SDK is niet op deze computer geïnstalleerd, dus de Dart-versie ervan is onbekend. Geen versieadvies totdat die is geïnstalleerd.",
        "Waarschuwing: de pakketten zijn opgelost met een andere Flutter dan de FVM-pin ({pinned}, Dart {dart}). pubspec.lock en .dart_tool beschrijven die andere SDK, dus er wordt geen upgradeadvies gegeven.",
        "De laatste pub get draaide met Dart {resolvedDart}, niet met de vastgezette Dart {dart}.",
        "De laatste pub get draaide met Flutter {resolvedFlutter}, niet met de vastgezette Flutter {pinned}.",
        "De laatste pub get gebruikte de Flutter-SDK in {resolvedRoot}, niet de vastgezette SDK.",
        "Voer fvm flutter pub get uit zodat de pakketten worden opgelost met de vastgezette Flutter {pinned}, en klik daarna op Herchecken.",
        "Voer fvm install {pinned} uit en klik daarna op Herchecken.",
        "Gelezen uit de door FVM vastgezette SDK: {location}",
        "Niet uitgevoerd: dit project is met FVM vastgezet op Flutter {pinned}, en die SDK is niet geïnstalleerd. De {tool} op het PATH zou de pakketten opnieuw oplossen met een andere SDK. Voer eerst fvm install {pinned} uit.",
        "Automatische scan overgeslagen zodat pubspec.lock niet wordt herschreven: {reason} Voer fvm flutter pub get uit en probeer het opnieuw.",
    ],
    "pl": [
        "Ten projekt jest przypięty do Flutter {pinned} za pomocą FVM, ale ten SDK nie jest zainstalowany na tym komputerze, więc jego wersja Dart jest nieznana. Brak zaleceń dotyczących wersji, dopóki nie zostanie zainstalowany.",
        "Ostrzeżenie: pakiety zostały rozwiązane innym Flutter niż przypięty przez FVM ({pinned}, Dart {dart}). pubspec.lock i .dart_tool opisują tamten SDK, więc nie są podawane zalecenia aktualizacji.",
        "Ostatnie pub get uruchomiono z Dart {resolvedDart}, a nie z przypiętym Dart {dart}.",
        "Ostatnie pub get uruchomiono z Flutter {resolvedFlutter}, a nie z przypiętym Flutter {pinned}.",
        "Ostatnie pub get użyło SDK Flutter z {resolvedRoot}, a nie przypiętego SDK.",
        "Uruchom fvm flutter pub get, aby pakiety zostały rozwiązane przypiętym Flutter {pinned}, a następnie kliknij Sprawdź ponownie.",
        "Uruchom fvm install {pinned}, a następnie kliknij Sprawdź ponownie.",
        "Odczytano z SDK przypiętego przez FVM: {location}",
        "Nie uruchomiono: ten projekt jest przypięty do Flutter {pinned} za pomocą FVM, a ten SDK nie jest zainstalowany. {tool} z PATH rozwiązałby pakiety ponownie innym SDK. Najpierw uruchom fvm install {pinned}.",
        "Pominięto automatyczne skanowanie, aby nie nadpisać pubspec.lock: {reason} Uruchom fvm flutter pub get, a następnie spróbuj ponownie.",
    ],
    "pt": [
        "Este projeto está fixado no Flutter {pinned} com o FVM, mas esse SDK não está instalado nesta máquina, então a versão do Dart dele é desconhecida. Nenhuma recomendação de versão até que ele seja instalado.",
        "Aviso: os pacotes foram resolvidos com um Flutter diferente do fixado pelo FVM ({pinned}, Dart {dart}). pubspec.lock e .dart_tool descrevem esse outro SDK, então nenhuma recomendação de atualização é dada.",
        "O último pub get foi executado com o Dart {resolvedDart}, não com o Dart fixado {dart}.",
        "O último pub get foi executado com o Flutter {resolvedFlutter}, não com o Flutter fixado {pinned}.",
        "O último pub get usou o SDK do Flutter em {resolvedRoot}, não o SDK fixado.",
        "Execute fvm flutter pub get para que os pacotes sejam resolvidos com o Flutter fixado {pinned} e depois clique em Rever.",
        "Execute fvm install {pinned} e depois clique em Rever.",
        "Lido do SDK fixado pelo FVM: {location}",
        "Não executado: este projeto está fixado no Flutter {pinned} com o FVM, e esse SDK não está instalado. O {tool} do PATH resolveria os pacotes novamente com outro SDK. Execute fvm install {pinned} primeiro.",
        "Análise automática ignorada para não reescrever o pubspec.lock: {reason} Execute fvm flutter pub get e tente novamente.",
    ],
    "ru": [
        "Этот проект закреплён на Flutter {pinned} через FVM, но этот SDK не установлен на этом компьютере, поэтому его версия Dart неизвестна. Рекомендаций по версии не будет, пока он не установлен.",
        "Предупреждение: пакеты были разрешены другим Flutter, а не закреплённым в FVM ({pinned}, Dart {dart}). pubspec.lock и .dart_tool описывают тот другой SDK, поэтому рекомендации по обновлению не даются.",
        "Последний pub get выполнялся с Dart {resolvedDart}, а не с закреплённым Dart {dart}.",
        "Последний pub get выполнялся с Flutter {resolvedFlutter}, а не с закреплённым Flutter {pinned}.",
        "Последний pub get использовал Flutter SDK в {resolvedRoot}, а не закреплённый SDK.",
        "Выполните fvm flutter pub get, чтобы пакеты были разрешены закреплённым Flutter {pinned}, затем нажмите «Повторно проверить».",
        "Выполните fvm install {pinned}, затем нажмите «Повторно проверить».",
        "Прочитано из SDK, закреплённого в FVM: {location}",
        "Не запущено: этот проект закреплён на Flutter {pinned} через FVM, а этот SDK не установлен. {tool} из PATH заново разрешил бы пакеты другим SDK. Сначала выполните fvm install {pinned}.",
        "Автоматическое сканирование пропущено, чтобы не перезаписать pubspec.lock: {reason} Выполните fvm flutter pub get и повторите попытку.",
    ],
    "sw": [
        "Mradi huu umebanwa kwenye Flutter {pinned} kwa FVM, lakini SDK hiyo haijasakinishwa kwenye mashine hii, kwa hivyo toleo lake la Dart halijulikani. Hakuna ushauri wa toleo hadi isakinishwe.",
        "Onyo: vifurushi vilitatuliwa kwa Flutter tofauti na ile iliyobanwa na FVM ({pinned}, Dart {dart}). pubspec.lock na .dart_tool zinaeleza SDK hiyo nyingine, kwa hivyo hakuna ushauri wa kusasisha unaotolewa.",
        "pub get ya mwisho iliendeshwa kwa Dart {resolvedDart}, si Dart iliyobanwa {dart}.",
        "pub get ya mwisho iliendeshwa kwa Flutter {resolvedFlutter}, si Flutter iliyobanwa {pinned}.",
        "pub get ya mwisho ilitumia Flutter SDK iliyoko {resolvedRoot}, si SDK iliyobanwa.",
        "Endesha fvm flutter pub get ili vifurushi vitatuliwe kwa Flutter iliyobanwa {pinned}, kisha bofya Tafuta tena.",
        "Endesha fvm install {pinned}, kisha bofya Tafuta tena.",
        "Imesomwa kutoka kwa SDK iliyobanwa na FVM: {location}",
        "Haikuendeshwa: mradi huu umebanwa kwenye Flutter {pinned} kwa FVM, na SDK hiyo haijasakinishwa. {tool} iliyo kwenye PATH ingetatua vifurushi upya kwa SDK tofauti. Endesha fvm install {pinned} kwanza.",
        "Uchanganuzi wa kiotomatiki umerukwa ili usiandike upya pubspec.lock: {reason} Endesha fvm flutter pub get, kisha ujaribu tena.",
    ],
    "th": [
        "โปรเจกต์นี้ถูกปักหมุดไว้ที่ Flutter {pinned} ด้วย FVM แต่ SDK นั้นไม่ได้ติดตั้งบนเครื่องนี้ จึงไม่ทราบเวอร์ชัน Dart ของมัน จะไม่มีคำแนะนำเรื่องเวอร์ชันจนกว่าจะติดตั้ง",
        "คำเตือน: แพ็กเกจถูกระบุเวอร์ชันด้วย Flutter ที่ต่างจากที่ FVM ปักหมุดไว้ ({pinned}, Dart {dart}) pubspec.lock และ .dart_tool อ้างอิง SDK อื่นนั้น จึงไม่มีคำแนะนำในการอัปเกรด",
        "pub get ครั้งล่าสุดทำงานด้วย Dart {resolvedDart} ไม่ใช่ Dart {dart} ที่ปักหมุดไว้",
        "pub get ครั้งล่าสุดทำงานด้วย Flutter {resolvedFlutter} ไม่ใช่ Flutter {pinned} ที่ปักหมุดไว้",
        "pub get ครั้งล่าสุดใช้ Flutter SDK ที่ {resolvedRoot} ไม่ใช่ SDK ที่ปักหมุดไว้",
        "เรียกใช้ fvm flutter pub get เพื่อระบุเวอร์ชันแพ็กเกจด้วย Flutter {pinned} ที่ปักหมุดไว้ แล้วคลิก ตรวจสอบอีกครั้ง",
        "เรียกใช้ fvm install {pinned} แล้วคลิก ตรวจสอบอีกครั้ง",
        "อ่านจาก SDK ที่ FVM ปักหมุดไว้: {location}",
        "ไม่ได้เรียกใช้: โปรเจกต์นี้ถูกปักหมุดไว้ที่ Flutter {pinned} ด้วย FVM และ SDK นั้นไม่ได้ติดตั้ง {tool} บน PATH จะระบุเวอร์ชันแพ็กเกจใหม่ด้วย SDK อื่น ให้เรียกใช้ fvm install {pinned} ก่อน",
        "ข้ามการสแกนอัตโนมัติเพื่อไม่ให้เขียน pubspec.lock ใหม่: {reason} เรียกใช้ fvm flutter pub get แล้วลองอีกครั้ง",
    ],
    "tr": [
        "Bu proje FVM ile Flutter {pinned} sürümüne sabitlenmiş, ancak bu SDK bu makinede kurulu değil, bu nedenle Dart sürümü bilinmiyor. Kurulana kadar sürüm önerisi verilmez.",
        "Uyarı: paketler FVM sabitlemesinden ({pinned}, Dart {dart}) farklı bir Flutter ile çözümlendi. pubspec.lock ve .dart_tool o diğer SDK'yı tanımlıyor, bu nedenle yükseltme önerisi verilmiyor.",
        "Son pub get, sabitlenmiş Dart {dart} yerine Dart {resolvedDart} ile çalıştı.",
        "Son pub get, sabitlenmiş Flutter {pinned} yerine Flutter {resolvedFlutter} ile çalıştı.",
        "Son pub get, sabitlenmiş SDK yerine {resolvedRoot} konumundaki Flutter SDK'sını kullandı.",
        "Paketlerin sabitlenmiş Flutter {pinned} ile çözümlenmesi için fvm flutter pub get komutunu çalıştırın, ardından Yeniden kontrol et düğmesine tıklayın.",
        "fvm install {pinned} komutunu çalıştırın, ardından Yeniden kontrol et düğmesine tıklayın.",
        "FVM tarafından sabitlenen SDK'dan okundu: {location}",
        "Çalıştırılmadı: bu proje FVM ile Flutter {pinned} sürümüne sabitlenmiş ve bu SDK kurulu değil. PATH üzerindeki {tool}, paketleri farklı bir SDK ile yeniden çözümlerdi. Önce fvm install {pinned} komutunu çalıştırın.",
        "pubspec.lock dosyasının yeniden yazılmaması için otomatik tarama atlandı: {reason} fvm flutter pub get komutunu çalıştırın, ardından tekrar deneyin.",
    ],
    "uk": [
        "Цей проєкт закріплено на Flutter {pinned} через FVM, але цей SDK не встановлено на цьому комп’ютері, тому його версія Dart невідома. Порад щодо версії не буде, доки його не встановлено.",
        "Попередження: пакети було розв’язано іншим Flutter, а не закріпленим у FVM ({pinned}, Dart {dart}). pubspec.lock і .dart_tool описують той інший SDK, тому поради щодо оновлення не надаються.",
        "Останній pub get виконувався з Dart {resolvedDart}, а не із закріпленим Dart {dart}.",
        "Останній pub get виконувався з Flutter {resolvedFlutter}, а не із закріпленим Flutter {pinned}.",
        "Останній pub get використав Flutter SDK у {resolvedRoot}, а не закріплений SDK.",
        "Виконайте fvm flutter pub get, щоб пакети було розв’язано закріпленим Flutter {pinned}, потім натисніть «Перевірити знову».",
        "Виконайте fvm install {pinned}, потім натисніть «Перевірити знову».",
        "Прочитано з SDK, закріпленого у FVM: {location}",
        "Не запущено: цей проєкт закріплено на Flutter {pinned} через FVM, а цей SDK не встановлено. {tool} із PATH заново розв’язав би пакети іншим SDK. Спершу виконайте fvm install {pinned}.",
        "Автоматичне сканування пропущено, щоб не перезаписати pubspec.lock: {reason} Виконайте fvm flutter pub get і спробуйте ще раз.",
    ],
    "ur": [
        "یہ پروجیکٹ FVM کے ذریعے Flutter {pinned} پر مقرر ہے، لیکن وہ SDK اس مشین پر انسٹال نہیں ہے، اس لیے اس کا Dart ورژن نامعلوم ہے۔ انسٹال ہونے تک ورژن کی کوئی تجویز نہیں دی جائے گی۔",
        "انتباہ: پیکجز FVM میں مقرر کردہ ({pinned}، Dart {dart}) سے مختلف Flutter کے ساتھ حل کیے گئے۔ pubspec.lock اور .dart_tool اسی دوسرے SDK کو بیان کرتے ہیں، اس لیے اپ گریڈ کی کوئی تجویز نہیں دی جاتی۔",
        "آخری pub get مقرر کردہ Dart {dart} کے بجائے Dart {resolvedDart} کے ساتھ چلا۔",
        "آخری pub get مقرر کردہ Flutter {pinned} کے بجائے Flutter {resolvedFlutter} کے ساتھ چلا۔",
        "آخری pub get نے مقرر کردہ SDK کے بجائے {resolvedRoot} پر موجود Flutter SDK استعمال کیا۔",
        "fvm flutter pub get چلائیں تاکہ پیکجز مقرر کردہ Flutter {pinned} کے ساتھ حل ہوں، پھر دوبارہ جانچیں پر کلک کریں۔",
        "fvm install {pinned} چلائیں، پھر دوبارہ جانچیں پر کلک کریں۔",
        "FVM کے مقرر کردہ SDK سے پڑھا گیا: {location}",
        "نہیں چلایا گیا: یہ پروجیکٹ FVM کے ذریعے Flutter {pinned} پر مقرر ہے، اور وہ SDK انسٹال نہیں ہے۔ PATH پر موجود {tool} پیکجز کو کسی دوسرے SDK کے ساتھ دوبارہ حل کر دے گا۔ پہلے fvm install {pinned} چلائیں۔",
        "خودکار اسکین چھوڑ دیا گیا تاکہ pubspec.lock دوبارہ نہ لکھی جائے: {reason} fvm flutter pub get چلائیں، پھر دوبارہ کوشش کریں۔",
    ],
    "vi": [
        "Dự án này được ghim vào Flutter {pinned} bằng FVM, nhưng SDK đó chưa được cài đặt trên máy này, nên không xác định được phiên bản Dart của nó. Sẽ không có đề xuất phiên bản cho đến khi SDK được cài đặt.",
        "Cảnh báo: các gói đã được phân giải bằng một Flutter khác với bản ghim của FVM ({pinned}, Dart {dart}). pubspec.lock và .dart_tool mô tả SDK khác đó, nên không đưa ra đề xuất nâng cấp.",
        "Lần pub get gần nhất chạy bằng Dart {resolvedDart}, không phải Dart {dart} đã ghim.",
        "Lần pub get gần nhất chạy bằng Flutter {resolvedFlutter}, không phải Flutter {pinned} đã ghim.",
        "Lần pub get gần nhất dùng Flutter SDK tại {resolvedRoot}, không phải SDK đã ghim.",
        "Chạy fvm flutter pub get để phân giải các gói bằng Flutter {pinned} đã ghim, sau đó nhấp Kiểm tra lại.",
        "Chạy fvm install {pinned}, sau đó nhấp Kiểm tra lại.",
        "Đọc từ SDK được FVM ghim: {location}",
        "Không chạy: dự án này được ghim vào Flutter {pinned} bằng FVM, và SDK đó chưa được cài đặt. {tool} trên PATH sẽ phân giải lại các gói bằng một SDK khác. Hãy chạy fvm install {pinned} trước.",
        "Đã bỏ qua lần quét tự động để không ghi đè pubspec.lock: {reason} Chạy fvm flutter pub get, rồi thử lại.",
    ],
    "zh": [
        "此项目通过 FVM 固定为 Flutter {pinned}，但本机未安装该 SDK，因此其 Dart 版本未知。安装之前不提供版本建议。",
        "警告：软件包是用与 FVM 固定版本（{pinned}，Dart {dart}）不同的 Flutter 解析的。pubspec.lock 和 .dart_tool 描述的是那个 SDK，因此不提供升级建议。",
        "上次 pub get 使用的是 Dart {resolvedDart}，而不是固定的 Dart {dart}。",
        "上次 pub get 使用的是 Flutter {resolvedFlutter}，而不是固定的 Flutter {pinned}。",
        "上次 pub get 使用的是位于 {resolvedRoot} 的 Flutter SDK，而不是固定的 SDK。",
        "运行 fvm flutter pub get，使用固定的 Flutter {pinned} 解析软件包，然后点击“重新检查”。",
        "运行 fvm install {pinned}，然后点击“重新检查”。",
        "读取自 FVM 固定的 SDK：{location}",
        "未运行：此项目通过 FVM 固定为 Flutter {pinned}，但未安装该 SDK。PATH 上的 {tool} 会用其他 SDK 重新解析软件包。请先运行 fvm install {pinned}。",
        "已跳过自动扫描，以免重写 pubspec.lock：{reason} 请运行 fvm flutter pub get，然后重试。",
    ],
}


def build() -> Dict[str, Dict[str, str]]:
    """Return {locale: {english_source: translation}} for the FVM-pin strings."""
    out: Dict[str, Dict[str, str]] = {}
    for loc, row in _ROWS.items():
        # Guard against a misaligned row silently shifting every later string.
        if len(row) != len(SOURCES):
            raise ValueError(f"manual_translations_fvm_pin[{loc!r}]: {len(row)} != {len(SOURCES)}")
        out[loc] = dict(zip(SOURCES, row))
    return out
