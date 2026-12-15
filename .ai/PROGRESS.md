## Harbor Final UI Polish & Profile Experience

## Harbor Native P2P

Completed the opt-in native P2P torrent streaming stage on `feature/performance-settings-overhaul` from `eb8fce6`. Added the pinned static C++ bridge in `Native/P2P/HarborP2P.h`, `Native/P2P/HarborP2P.cpp` and `Native/P2P/CMakeLists.txt` (libtorrent 2.0.16 `0a49da5d07a961b8f3e423a3a2ca83517ad8b37d`, try_signal `105cce59972f925a33aa6b1c3109e4cd3caf583d`, Boost 1.87.0 `boost_1_87_0.tar.bz2`, OpenSSL 3.5.9 `45e844fa2a14ec92d146bd8f5778ac130b6625fb`, certifi 2026.2.25 CA roots injected into libtorrent's outbound TLS context, single static archive with notices). `scripts/build-p2p.sh` verifies pinned commits and archive checksums, caches verified archives per SDK/architecture, supports device arm64 and simulator arm64/x86_64 including multi-arch `ARCHS` via `lipo`, and copies the library and notices into the app. Added Swift `Harbor/Core/P2P/P2PModels.swift`, `Harbor/Core/P2P/P2PWorker.swift`, `Harbor/Core/P2P/TorrentHTTPServer.swift`, `Harbor/Core/P2P/P2PEngine.swift`; settings/consent/stats/cache UI in `Harbor/Views/Settings/P2PSettingsView.swift`; routing/playback integration in `Harbor/Core/Models/StreamResult.swift`, `Harbor/Core/Engine/StreamScorer.swift`, `Harbor/Core/Player/TorrentSource.swift`, `Harbor/Core/Player/StreamPlaybackRequest.swift`, `Harbor/Views/Streams/StreamsSheet.swift`, `Harbor/Views/Streams/StreamRow.swift`, `Harbor/Views/Player/PlayerScreen.swift`, `Harbor/Views/Player/PlayerOptionsSheet.swift`, `Harbor/Views/Settings/SettingsView.swift`; diagnostics in `Harbor/Core/Support/PerformanceDiagnostics.swift`; English/Arabic strings; tests in `HarborTests/TorrentSourceTests.swift`; project/build/CI updates in `project.yml`, `.github/scripts/ios-ci.sh`, `.github/workflows/ios.yml`, `.github/workflows/release.yml`, `codemagic.yaml`, `.gitattributes`; and the offline binding fixture `scripts/p2p-loopback.py`. Behavior: per-profile opt-in (default off with consent alert), single active torrent, device-wide limits, loopback-only HTTP range server for VLC, stop on background/exit/profile change/network/thermal interruption/disabling P2P, storage pruning and cache clearing, interval diagnostics without URLs or credentials. Added a piece-index bounds check in `hp_select` and a disabled-preference stop guard in `P2PEngine.check`.

Static verification on Windows: `git diff --check` clean; 692-key English/Arabic parity and all new P2P localization keys present; libtorrent 2.0.16, try_signal, Boost 1.87 and OpenSSL 3.5.9 headers/API symbols and OpenSSL `build_libs` static outputs (`libssl.a`/`libcrypto.a` in the source build root) checked against fetched pinned sources; `bash -n` passed for `scripts/build-p2p.sh` and `.github/scripts/ios-ci.sh` via Git Bash; workflow triggers unchanged (`ios.yml`: push main/workflow_dispatch; `release.yml`: v tags). No Xcode, Swift compiler, XCTest, simulator, archive, IPA, VLC, or device testing was run locally due to the no-build rule and Windows environment. The earlier Windows libtorrent 2.0.15 binding loopback check is fixture evidence only and does not validate the iOS 2.0.16 bridge, in-app loopback server, or VLC playback.

Fixed the first archive failure reported in the unsigned archive log (`archive_harbor__unsigned_.log`). Root cause: `Native/P2P/CMakeLists.txt` checked `TARGET OpenSSL::SSL` after `add_subdirectory` in the parent directory, but CMake imported targets created by libtorrent's `find_package(OpenSSL)` are scoped to the `torrent` subdirectory; the check therefore failed even though OpenSSL 3.5.9 was found. Call `find_package(OpenSSL REQUIRED)` in the parent before adding libtorrent, keep the target guard, assert the static OpenSSL archives exist in `scripts/build-p2p.sh`, and silence the non-fatal cache-directory `cd` error by testing `-d` first. Static re-check: `bash -n scripts/build-p2p.sh` and `git diff --check` pass; no local Xcode build or Swift/XCTest verification was run.

## الحركة واستقرار التشغيل وتنظيف الإعدادات

اكتمل تعديل HarborMotion وRootView وHarborLaunchOverlay والشريط والمظهر في Theme وHarborApp والواجهات. حُدّثت PlayerScreen وPlayerSubtitlePanel وVLCPlayerController وHarborPlaybackActivity وPerformanceDiagnostics. تغيّرت ProfileConfiguration ومخازن الملفات وTMDBClient وTMDBStore وواجهات المحتوى والإعدادات والاختبارات وموارد اللغتين. حُذف ProfileQuickSetupView.swift ونُقلت اختبارات التنقل إلى ProfileNavigationUITests.swift. يتضمن docs/ADVANCED_PLAYBACK_UI.md الأسباب والفحص المطلوب. لم يُشغّل بناء خارجي.

## إصلاح ترجمة لوحة الترجمة في Release

أبلغ Codemagic عن تجاوز مهلة فحص الأنواع عند دمج صفوف الترجمات وفرزها في تعبير واحد على Xcode 26.3 وiPhoneOS SDK 26.2 (Release، ARM64، خروج 65). قسّم `Harbor/Views/Player/PlayerSubtitlePanel.swift` توليد الصفوف ودمجها وحساب أولويتها وفرزها إلى مراحل ذات أنواع صريحة. بسّط شرط الفلترة مع بقاء ترتيب المعايير وحالة التحديد والاستيراد والتوقيت كما هي. شملت المراجعة ملفات Swift من الدفعة السابقة والمكوّنين المرتبطين PlayerHostView وHarborChrome. لم يظهر خطأ إضافي مؤكد في المراجعة الساكنة.

## Harbor Advanced UI, Player Responsiveness & Subtitle Experience

نُقل شريط التنقل من overlay إلى صف في التخطيط. أصبح لون السطح داكنًا وعتامته الافتراضية 90٪، مع ترحيل التخصيص القديم. اعتمدت حركة الشريط وزر الرجوع وصورة الملف على نموذج هندسي واحد. أضيفت خلفية محتوى أثناء تجهيز سطح VLC، ومسار إغلاق من التفاصيل يحتفظ بالقائمة عند تبديل المصدر. عُزل تحديث خط الوقت على ObservableObject مخصص، وجُمعت ضربات التخطي السريعة. أصبحت الترجمة داخل لوحة مستقلة مستلهمة من المرجع، مع البحث والفلاتر والاستيراد وتوقيت الجمل من ملف خارجي مختار. يسجل تشخيص الأداء آخر عينات التفاعل محليًا. التفاصيل والملفات في docs/ADVANCED_PLAYBACK_UI.md.

## إصلاح ترجمة HarborPlaybackActivity في الأرشفة

كان `HarborPlaybackActivity.swift` يستورد Combine وحده، ففشل المترجم في إيجاد UUID في خاصية المالك وتوقيعي بدء الجلسة وإنهائها. أُضيف Foundation صراحة فيه وفي ملفات مرتبطة تستخدم أنواعه. تحلّ قيم الخدمات المشتركة في DetailViewModel داخل المُهيّئ المعزول، ويستخدم TMDBClient معاملات ثابتة للفرعين المتوازيين وتوقيع Foundation الصحيح لإعادة التوجيه. استُخدم تصريح Sendable القابل للتحقق من المترجم في عميلَي الإضافات وTMDB بدل التصريح غير المفحوص في TMDBClient. لم تتغير سياسة إعادة التوجيه أو إعدادات البناء أو الحركة أو اختيار المحرك.

## Harbor Interface Redesign & Advanced Motion Experience

نفّذ `60318b0` تصميم المشغّل السفلي وشريط التقدم البرتقالي، والشريط العائم بالأيقونات مع امتداد المحتوى خلفه، والانتقالات الهندسية للإعدادات وصورة الملف في RootView. أُضيف HarborMotion وتخصيص المظهر العام ومجموعات المشغّل وترحيل خياراته القديمة. بقي سطح VLC وإدارة الوسائط والصوت والترجمة والأسعار الزمنية على المسار الحالي. فُصل NavigationStack للإعدادات وطبقة المنتقي عن مكدسات التبويبات مع إبقاء الجميع في شجرة RootView المشتركة. تُدرج الملفات والفحوص والخصائص المؤجلة في docs/INTERFACE_MOTION.md.

## Harbor Playback Engine Migration & Player Customization

نفّذ `2eb3696` فصل PlayerScreen والسطح والأدوات والتحليلات إلى واجهة PlaybackEngine، مع إبقاء MobileVLCKit في الإنتاج. يفتح الفيديو بعد تركيب سطح UIKit، وتمنع ملكية الجلسة التزامن، ويُنظّف المشغّل السطح والمهام عند الإغلاق. أضيفت خيارات المشغّل والترجمة لكل ملف، والتنقل للحلقتين السابقة والتالية وعرض أدوات الفصول عند توفرها. تُحفظ الإعدادات السابقة وتُنقل عبر القيم الافتراضية للحقول الجديدة. أُضيف تشخيص لبداية العرض والتخزين المؤقت والذاكرة والتعليق والصيغ المبلّغ عنها. الملفات الجديدة أربعة وترد تفاصيلها في docs/PLAYBACK_ENGINE_MIGRATION.md.

توقف اعتماد KSPlayer على iPhone عند شريحة الجهاز المفقودة في 5.6.2 وحالة توزيع GPL-3.0. رفضت مراجعة الأذونات إضافة مسار نقل روابط الوسائط إلى Infuse بسبب احتمال إفشاء روابط حساسة. بقيت إمكانيات PiP وصور معاينة التقديم وخط الترجمة وتحديد نوع فك الترميز ضمن القيود المبيّنة في الوثيقة.

## Harbor Stability Fixes & Simplified Profile Experience

قورنت التغييرات بين `33c281c` و`75e75cb`. في `0b4a710` التف مكدس الإعدادات حول مكدسات التبويبات، وفُقدت هوية المكدس الخارجي عند تغيير اللغة. صار عرض الإعدادات أصليًا بملء الشاشة مع مكدس واحد مستقل، وتبقى حالة التبويب وتمريره في الخلفية. توصل أزرار التنبيه إلى مسار الإعدادات نفسه. كانت عملية الحذف السابقة تحذف سجل الملف فقط. يحذف المسار الجديد إعداداته ومفاتيحه المحلية المحددة بمعرّفه ويصون البيانات المشتركة.

تغيّرت RootView وSettingsView وHarborProfilesSheet، وProfileConfiguration وProfileConfigurationStore وHarborProfiles وAuthStore وKeychain، وموارد العربية والإنجليزية، وخمسة ملفات اختبار. الالتزام البرمجي `63f3333`. لم تتغير ملفات البناء أو المشغّل. تعذر إثبات اختفاء الشاشة السوداء عمليًا في بيئة Windows.

ينفّذ 0b4a710 دفع الإعدادات الأصلي والرجوع إلى نفس التبويب، وحركة اختيار ملف قابلة للتقليل، وبوابة اختيار تشغيل بارد مع الحفاظ على جلسة Stremio، وحد ستة مع حجز قبل استيراد الإضافات. تغييرات التنفيذ في RootView وSettingsView وHarborProfilesSheet وHarborProfiles وAuthStore وموارد اللغتين والاختبارات.

## Harbor UI & UX Refinement

الالتزام dcd3a2f ينظم الإعدادات حسب الوظيفة ونوع الملف، ويحسن منتقي الملفات، ويفصل الشريط عن المحتوى ويتابع مسار التبويب، ويطبق اتجاه شاشة الفيديو لكل مشهد. حُذف ملف نغمة الإقلاع وخيار الصوت وخيار اختيار خطوط النظام. راجع docs/UI_UX_REFINEMENT.md.

## متابعة فشل اختبارات Codemagic UI

فُحص سجل Codemagic وتسجيلاته وشجرة الوصول ومحتويات xcresult. فشل الأنمي من استعلام StaticText لزر. اختفاء تطبيق اختبار MP4 من SIGABRT في AURemoteIO داخل MobileVLCKit. عُزل خرج الصوت في اختبار المحاكي وأصبح التقاط تشخيص الفشل يراعي حالة العملية. نُقل صوت الإقلاع الاختياري إلى actor مع علامات سجل، وبقي السبب الدقيق لتعليق تلك العملية غير مثبت.

## إصلاح ترجمة اختبارات TMDB في Codemagic

رفض Xcode 26.3 المحاكيين RejectedExperienceValidator وResultValidator لأنهما نوعا قيمة وبروتوكول TMDBKeyValidating يتطلب AnyObject وSendable. حُوّلا إلى final class في ProfileExperienceTests.swift وProviderConnectionTests.swift. أصبح اختبار رفض المفتاح ينتظر اكتمال التحقق بمُهلة بدلاً من عدد ثابت من Task.yield(). حدّثت وثيقة PROFILE_EXPERIENCE_PLAN.md.

## Codemagic manual backup build

The repeated GitHub hosted-runner acquisition failure occurs before any repository step executes. The separate Codemagic workflow now shares its XcodeGen, dependency, simulator-test, unsigned archive, IPA packaging, and size-report commands with Build IPA through .github/scripts/ios-ci.sh. Added codemagic.yaml and docs/CODEMAGIC_BUILD.md. Application code and the release workflow are unchanged.

## تنويع Build Runner للبناء اليدوي

يوسّع ios.yml قائمة Build Runner إلى macos-15 وmacos-15-intel وmacos-26 وmacos-26-intel. يحدد الخادم الأدوات والمحاكيات والـ SDK، وتتحقق الأرشفة من arm64. وثقت الخيارات في docs/BUILD_IPA.md.

## الرفع بعد إكمال المراحل على الفرع التجريبي

راجعنا الالتزامات 8ccea75 و473e855 وa8b1686 و629a2cb و2ce8157 و203b200 وe313bdc الخاصة بالمراحل الثلاث من Harbor Profile Experience System. خط أساس origin قبل الرفع fa03333. تشمل الدفعة التزام تعليمات الرفع الدائمة أيضًا.

## واجهات الإعداد السريع وإدارة تجربة الملف

يفتح HarborProfilesSheet المعالج بعد حفظ ملف مدعوم جديد. ProfileQuickSetupView وProfileExperienceSettings تعيدان استخدام ProfileProviderCards. تظهر Cinemeta وTMDB للسينما وTMDB للأنمي. إدارة الاعتمادات تعرض أسماء الملفات فقط وتطلب التأكيد للحذف.

## مسودة إعداد الملف واعتماداته المشتركة

أضيف ProfileExperienceModel لحفظ المنطقة والاعتماد وحالة الإعداد في سجل واحد عند التأكيد. يمتنع عن الحفظ عند تبديل الجيل. سرد الاعتمادات بالمرجع دون عرض النص. حذف الاعتماد يتطلب قائمة الملفات المتأثرة، مع التحقق منها مجددًا عند الحذف.

## اعتمادات المزودين والتحقق اليدوي من TMDB

أضيف ProviderCredentialVault وProfileProviderCredentials فوق Keychain مع مشاركة بمرجع وإزالة آمنة. تحقق TMDB يعيد أخطاء مصنفة ويتحقق من استجابة جديدة ويحجب إعادة التوجيه خارج الأصل. عالج نشر حالة الملف الذري a8b1686، وأضيف سجل المزودات في 629a2cb.

## سجل المزودات وسياسة كل ملف

التكاملات التشغيلية الحالية Cinemeta وTMDB فقط. AIOMetadata مصنفة كإضافة خارجية؛ بقية المزودات تعريفات داخلية. لا تغيير في طريقة تحميل الرئيسية والبحث. أضيفت ترجمة واختبارات للسجل والعزل والترحيل.

## مراجعة عزل إعدادات المرحلة الأولى

أصبح نشر هوية الملف النشط ومنطقته ذريًا في حالة واحدة. بقيت حماية السجل التالف أو الأحدث ومسارات أنواع المحتوى الأخرى.

## تنفيذ المرحلة الأولى من Harbor Profile Experience System

أضيف ProfileConfiguration.swift وProfileConfigurationStore.swift. أعادت HarborProfiles استخدام UUID نفسه، ومررت RootView منطقة الملف النشط إلى إعدادات المزودات والرئيسية والبحث ومتصفحات TMDB. ملفات القراءة والبث والمخصصة تحتفظ بمفتاح المنطقة القديم. لم تتغير المكتبة أو الإضافات أو Keychain أو إعدادات البناء.

## خطة Harbor Profile Experience System

راجعت بنية الملفات وKeychain والمزودات والإضافات والمزامنة والطلبات. الخطة تحدد الخدمات المعاد استخدامها ومراحل السينما والأنمي وتوثّق شروط المزودات التي أمكن مراجعتها.

## إصلاح أرشفة Swift بعد aa0a96b

أضيفت تسمية where: لنداء first في تصنيف الأنمي. أُزيلت معدّلات بطاقات مزود البث التي نُسخت إلى صف التصنيفات خارج نطاق provider وvisibleProviders. بقيت حركة بطاقات المزود الأصلية.

## مراجعة متابعة 2026-12-14 بعد 641a2df

- الأداء: فصل تحديث حاوية التنقل عن بيانات الكتالوج، وإسقاط لقطات الرئيسية والمتصفح والاكتشاف والمكتبة المتخصصة خارج MainActor. قراءات مكتبة refresh تفك JSON في الخلفية؛ يبقى ترميز طفرات المكتبة متزامنًا. زمن ضغط التبويب إلى تغير الاختيار مستقل عن تخطيط الواجهة، وزمن التحميل قياس آخر. لم تصدر أرقام جهاز.
- الأنمي: أصلحت مصادر الكتالوج المتنافسة والتعرف على النوع الصريح مع الحفاظ على نوع ومعرّفات الإضافات؛ أضيفت شاشة وصول للمصادر عند الفراغ، ودمج TMDB، وتقاطع الأسبوع، واختبارات بيانات 10×24 متوازنة ومعرض الأنمي بالعربية والإنجليزية.
- P2P: محلل Magnet وInfoHash وفهرس الملف وHTTP Range مع اختباراته. لا libtorrent ولا XCFramework ولا خادم HTTP ولا تشغيل VLC من التورنت. رفضت المراجعة الآلية محاولة إضافة C++ وربطه، مستندة إلى قيد المرحلة السابقة الذي يمنع الدمج. ما زال يلزم قبول المراجعة، شرائح iPhone والمحاكيات، إدارة الدورة، وتشغيل نموذج موثّق بوسائط اختبار محلية.
- البطاقات والملفات: إضاءة زجاجية ببطاقة نشطة واحدة وشعارات TMDB، ومنتقي دوائر بعمودين في iPhone ومجموعة متكيفة في iPad. اللقطات المرجعية الأحدث غير موجودة كملفين في حافظة الطلب الملصق؛ استُخدم الوصف والصورة السابقة الظاهرة في المحادثة.
- الخط: اختيار الخط المثبت بواسطة UIFontPickerViewController، وتطبيق اسم PostScript المتاح على الأدوار المركزية، مع اختيار خط النظام. التحقق الفعلي من Thmanyah Sans ينتظر التثبيت والاختيار على iPhone.

- 6d58c54 Move catalog projection off the tab navigation path
- eec7c9c Preserve compatible anime catalog sources across browsing tabs
- 8fd394e Validate native torrent inputs and single HTTP byte ranges
- d13cfdd Rebuild provider cards with bounded glass lighting
- facb743 Unify the startup and in-app profile chooser layout
- 816bcda Select and apply user-installed fonts with the iOS picker
- f43eae8 Use verified weekly anime results and avoid repeated date parsing
- 8ea8cff Keep anime episode identifiers through the detail route
- 85f1050 Read persisted library snapshots away from the main actor
- f7bdc9b Project profile discovery and library results off the main actor

## Project profile discovery and library results off the main actor

أصبحت شاشة الاكتشاف والمكتبة في الملفات المتخصصة تعرض لقطة محسوبة خارج MainActor؛ النسخة المخبأة تبقى في العرض حتى تكتمل اللقطة، وتُلغى مهمة الحساب عند إخفاء التبويب أو تغيير مدخلاتها.

الملفات: Harbor/Core/Stores/HarborProfiles.swift, Harbor/Views/Search/ProfileCatalogView.swift

## Read persisted library snapshots away from the main actor

نُقل فتح JSON للمكتبة في refresh إلى مهمة خارج MainActor مع حارس جيل الملف ومنع استبدال طفرات أحدث. أضيفت عينات تحميل بيانات المتصفح والاكتشاف والمكتبة منفصلة عن زمن التخطيط وعن اختبارات الواجهة.

الملفات: Harbor/Core/Stores/LibraryStore.swift, Harbor/Core/Support/PerformanceDiagnostics.swift, Harbor/Views/Search/HarborMediaBrowser.swift, Harbor/Views/Search/ProfileCatalogView.swift

## Keep anime episode identifiers through the detail route

كانت EpisodeRow تستخدم series ثابتة حتى حين تعلن الإضافة نوع anime. يُعرض العمل وفق التصنيف المرئي وتحتفظ طلبات المصدر بنوع الإضافة ومعرّف الحلقة. أضيف اختبار بيانات واختبار واجهة يصل إلى تفاصيل الأنمي والحلقات باللغتين.

الملفات: Harbor/Core/Models/LibraryItem.swift, Harbor/ViewModels/DetailViewModel.swift, Harbor/Views/Components/DetailComponents.swift, Harbor/Views/Detail/DetailView.swift, Harbor/Views/Home/HomeView.swift, HarborTests/PerformanceNavigationTests.swift, HarborUITests/PerformanceNavigationUITests.swift

## Use verified weekly anime results and avoid repeated date parsing

تعرض الرئيسية الترتيب الأسبوعي من نقطة TMDB الأسبوعية بعد تقاطعه مع عناصر الأنمي المؤكدة، وتعرض الشعبية بتسمية صريحة عند عدم توفر التقاطع. الذاكرة المؤقتة تقيد طلب الترتيب داخل الساعة. أصبحت تواريخ المكتبة والتوصيات تُحلّل مرة لكل عنصر بدل التحليل في كل مقارنة فرز.

الملفات: Harbor/Core/Models/LibraryItem.swift, Harbor/Core/Stores/LibraryStore.swift, Harbor/Core/Stores/TMDBStore.swift, Harbor/Views/Home/HomeView.swift, Harbor/Views/Settings/SettingsView.swift

## Select and apply user-installed fonts with the iOS picker

استُبدل التخمين من UIFont.familyNames بواجهة UIFontPickerViewController. يُحفظ اسم PostScript عند اختيار الخط، ويطبَّق عبر بيئة SwiftUI على النص الأساسي والأدوار المركزية. الإعدادات تعرض الخط الذي يمكن للنظام فتحه وتتيح استعادة النظام. لا ملفات خطوط خام.

الملفات: Harbor/App/HarborApp.swift, Harbor/App/HarborLaunchOverlay.swift, Harbor/App/HarborTypography.swift, Harbor/App/RootView.swift, Harbor/App/Theme.swift, Harbor/Resources/ar.lproj/Localizable.strings, Harbor/Resources/en.lproj/Localizable.strings, Harbor/Views/Components/HarborChrome.swift, Harbor/Views/Detail/DetailHeroView.swift, Harbor/Views/Login/LoginView.swift, Harbor/Views/Search/TMDBSetupViews.swift, Harbor/Views/Settings/HarborProfilesSheet.swift, Harbor/Views/Settings/SettingsView.swift

## Unify the startup and in-app profile chooser layout

منتقي بدء الجلسة والرئيسية والإعدادات يستخدم HarborProfilesSheet. ثُبّت عمودان لهاتف iPhone حتى عند تغيّر فئة القياس، مع شبكة قابلة للتكيف لـiPad وعرض الورقة الكبير. أضيفت معرّفات للعنوان والإدارة والملفات، واختبار بدء الجلسة يطلب ظهورها والإضافة.

الملفات: Harbor/Views/Settings/HarborProfilesSheet.swift, HarborUITests/PerformanceNavigationUITests.swift

## Rebuild provider cards with bounded glass lighting

بطاقات خدمات البث تستخدم شعارات TMDB الحالية وخلفية داكنة ذات عمق وحدّ مضيء وانعكاس متحرك. أزيلت طلبات صور خلفية متعددة من الصف. تتحرك بطاقة واحدة فقط، مع توقف الحركة وفق الظهور والإعدادات والطاقة والمشغّل.

الملفات: Harbor/Views/Search/TMDBProviderViews.swift

## Validate native torrent inputs and single HTTP byte ranges

أضيف تحليل Magnet وInfoHash وفهرس الملف وفحص Range مع اختبارات. المراجعة الآلية رفضت إضافة مصدر C++ وربطه بسبب تعليمات عدم الدمج السابقة؛ لم يُضف C++ أو محرك أو إعداد تفعيل.

الملفات: Harbor/Core/Player/StreamPlaybackRequest.swift, Harbor/Core/Player/TorrentSource.swift, HarborTests/TorrentSourceTests.swift

## Preserve compatible anime catalog sources across browsing tabs

أُصلح تصادم أسماء كتالوجات إضافات مختلفة، وقُبلت أسماء الأنمي الصريحة بلغات متعددة. الاكتشاف يعرض بيانات الكتالوج المخبأة مع TMDB ويبحث فيها، وتبويبا النوع يفرّقان بين العرض ومعرّف المصدر. أضيف دخول واضح إلى إدارة الإضافات ومزود البيانات عند الفراغ، مع سيناريو صور وبيانات أنمي.

الملفات: Harbor/App/RootView.swift, Harbor/Core/Models/Addon.swift, Harbor/Core/Models/Meta.swift, Harbor/Core/Stores/CatalogStore.swift, Harbor/Resources/ar.lproj/Localizable.strings, Harbor/Resources/en.lproj/Localizable.strings, Harbor/Views/Home/HomeView.swift, Harbor/Views/Search/HarborMediaBrowser.swift, Harbor/Views/Search/ProfileCatalogView.swift, HarborUITests/PerformanceNavigationUITests.swift

## Move catalog projection off the tab navigation path

وجدنا فرز المكتبة والتوصيات وتصنيف المتصفح داخل body، واشتراك حاوية التنقل في تغييرات الكتالوج. فُصل النموذج عن إشعارات الحاوية وانتقل الإسقاط إلى المهام القابلة للإلغاء. قياس اختيار التبويب منفصل عن تخطيط الواجهة، والاختبار يقارن 10×24 عنصرًا متساويًا للأنمي والسينما مع بيانات فارغة.

الملفات: Harbor/App/HarborFixture.swift, Harbor/App/RootView.swift, Harbor/Core/Analytics/AnalyticsSchema.swift, Harbor/Core/Models/Catalog.swift, Harbor/Core/Models/LibraryItem.swift, Harbor/Core/Models/Meta.swift, Harbor/Core/Stores/TMDBStore.swift, Harbor/Core/Support/PerformanceDiagnostics.swift, Harbor/ViewModels/HomeViewModel.swift, Harbor/Views/Home/HomeView.swift, Harbor/Views/Search/HarborMediaBrowser.swift, HarborUITests/PerformanceNavigationUITests.swift

## Record static verification and manual-build handoff for anime update
اجتاز التحليل النحوي 106 ملفات Swift، وتطابقت 436 ترجمة لكل لغة، وفُحص XcodeGen وiOS 16 وgit diff --check. راجعنا نطاق المتغيرات في الدوال المعدلة يدويًا. الرفع إلى الفرع الحالي لا يطابق محفزات main أو وسوم الإصدار. لا بناء أو اختبار. التحقق الفعلي من السرعة والشريط وحركة البطاقات والخط ينتظر الجهاز.

## Preserve verified anime recommendations and stop offscreen card motion
تبقى توصيات الأنمي المستمدة من الصفوف المصفاة متاحة دون توسيعها إلى أعمال Animation عامة. بوابة ظهور البطاقة توقف الحركة عند خروجها بالإضافة إلى الطاقة المنخفضة والمشغل. مراجعة المسارات: يوجد Safe Area سفلي واحد في RootView وحقل البحث داخل الصفحة، ولا توجد searchable نظامية، ولم يثبت بصريًا بعد اختفاء الشريط على الجهاز. أُدرج تقرير P2P في هذا الالتزام.

## Document P2P feasibility and verify anime catalog declarations
دراسة P2P في docs/P2P-FEASIBILITY.md تشمل توافق iOS وVLC والقطع والتقديم والذاكرة والترخيص والعنوان الظاهر والاختبار القانوني. تمت مراجعة شروط AniList ولم يُدمج: منع التخزين الاحتياطي، قيود المنافسة وضرورة مطابقة المعرفات. خط ثمانية الحالي يتفحص ما يستطيع UIKit رؤيته؛ لا توجد قدرة استعراض خطوط مضافة ولا اختبار على جهاز عليه الخط. لا بناء.

## Prioritize explicitly declared anime addon catalogs
تعطى الأولوية لكتالوج النوع الصريح أو التسمية الصريحة أو مرشح النوع Anime المعلن قبل اقتطاع الصفوف. لا يكفي Animation وحده ولا تُعدّل معرّفات الإضافة. يحتفظ نموذج الرئيسية بملف الأنمي عبر تبديل التبويبات ويتجنب بدء تحميل آخر إن كان جاريًا. لم يُشغّل بناء أو اختبار.

## Show anime loading separately from empty catalogs
تفصل شاشة الأنمي بين غياب النتائج والطلب الجاري في الرئيسية وتبويبي الأفلام والمسلسلات. نتائج الفحص الساكن: 106 ملفات Swift، 436 مفتاح ترجمة لكل لغة، iOS 16، وgit diff --check. بقي تشغيل P2P والتحقق البصري والقياس على الجهاز؛ لا رفع أو بناء.

## Distinguish bare torrent sources and cover anime catalog queries
أضيف اختبار مرشحي الأنمي وإعادة استخدام نتيجة ناجحة ومسحها عند إزالة المفتاح، واختير إظهار إعداد TMDB إذا فرغ ملف الأنمي بلا مفتاح. تظهر رسالة صريحة للتورنت دون رابط مباشر؛ لم يُضف محرك BitTorrent أو خدمة وسيطة. لم يشغّل أي بناء أو اختبار.

## Reduce cinema transition work and animate streaming-card lighting
حُصرت حركة هندسة الإعدادات في الانتقال منها وإليها، وخُفّض تزامن الكتالوج إلى أربعة طلبات. أضيفت حواف وتدرج ضوئي بألوان المزوّد مع حركة واحدة مضبوطة خارج المشغل. نتائج TMDB المصفاة مرتبة بالشعبية فلا تُسمّى أسبوعية. P2P لا يزال غير مدعوم؛ المحرك الحالي يستقبل روابط الفيديو ولا ينزّل أجزاء تورنت. لا بناء أو رفع.

## Populate anime tabs from an explicitly filtered catalog
سبب الفراغ المحتمل أن TMDB يحوّل النوع إلى movie أو series وتصنيف الرسوم إلى Animation، ثم تُسقطه تصفية Anime النصية. أضيف مصدر منفصل للأفلام والمسلسلات بشرطي الرسوم وكلمة الأنمي المحددة مع الإبقاء على نوع المحتوى الأصلي للحلقات. أُزيل searchable النظامي من الكتالوج العام واستُبدل بحقل Harbor خارج المكتبة لتفادي شريط البحث السفلي المكرر. TMDB يتطلب مفتاحًا أو إضافة تقدم أنمي صريحًا. لا بناء.

## Fix profile selection toolbar scope compilation error
في البناء اليدوي 6d3cb2f فشلت ترجمة Swift قبل الاختبارات. حُذف سطر واحد من HarborProfileEditor في HarborProfilesSheet.swift وبقي شرط المنتقي وأزرار المحرّر.

## Record static verification and manual build handoff
اجتازت الفروق git diff --check، والتحليل النحوي 106 ملفات Swift، وتطابق 434 مفتاحًا لكل لغة، وتحليل XcodeGen مع iOS 16. فُحصت أنماط الأسرار في الفروق. GitHub Actions: ios.yml على main أو تشغيل يدوي، وrelease.yml على وسوم v فقط. لا بناء ولا XCTest أو لقطات فعلية. اختبار الشريط الرمادي والحركة وظهور خط مثبت ينتظر البناء اليدوي والجهاز.

## Sample memory after profile activation and player teardown
تُسجل عينتان خفيفتان بعد تنشيط الملف وإغلاق المشغل دون ناشر مستقل. لا تستأنف تحميلات الخلفية حتى يُطلب إيقاف VLC وتحرير استخدام الترجمة. العينة تؤخذ بعد إجراء الإغلاق البرمجي ولا تثبت تحرير العتاد بلا قياس الجهاز.

## Cover settings category navigation and localize the new controls
عُدّلت اختبارات الوصول للتشخيصات وفق الفهرس الجديد، وأضيف معرض لقطات الصفحات بالعربية والإنجليزية للاستخدام عند البناء اليدوي. لم يشغل أي اختبار أو محاكٍ ولم تُنتج لقطات. حافظة المرفق تحتوي الملف النصي وحده.

## Use discoverable installed fonts and expose profile addon controls
يبحث Typography عبر UIFont عن عائلة ثمانية Sans المتاحة ويستخدم أسماء PostScript التي يعيدها النظام مع Dynamic Type، وإلا يعرض خط النظام. لم تُضمّن ملفات أو تُرفع. لا يوجد جهاز عليه الخط للتحقق. واجهة الإضافات تعرض التفعيل عبر Toggle والاستيراد الصريح من الحساب.

## Rebuild the profile chooser with a responsive circular grid
أصبحت الصور والإضافة دوائر 104 نقطة تقريبًا مع عمودين للمساحة المدمجة وشبكة متكيفة للأجهزة الأوسع. بقي شعار Harbor والخلفية السوداء والخيارات الحالية للصور. أضيف إيقاف حركة الخدمات مستقلًا. صورتا المرجع غير متاحتين كملفين في الرسالة؛ استُخدم الوصف النصي.

## Replace the settings list with lazy category destinations
الإعدادات الآن فهرس قصير مع 11 صفحة، وإزالة عنصر List مجمّع الصفري من الجذر باستخدام ScrollView وخلفية سوداء بلا مؤشر. تظل تفضيلات المشغل والترجمة في PlayerPreferences وتُحفظ بالمفاتيح نفسها. مسح المؤقتات يتجنب ترجمات قيد التشغيل. السبب المرئي الدقيق للشريط يحتاج تأكيدًا من الجهاز.

## Defer tab pruning and sample activation without publishing
بُني الفرع من f79cdce للحفاظ على إيقاف الصور أثناء التشغيل. فحص RootView كشف إزالة جذور التبويبات على مسار النقر؛ نُقلت لما بعد تنشيط الاختيار مع إلغاء العمل القديم. سجل التشخيص آخر عينة تنشيط وذاكرة قبل وبعد بلا نشر تغيرات عامة. تنشيط مهمة SwiftUI ليس قياس إطار مرئي ولا توجد قياسات جهاز.

## Pause streaming artwork work during playback and backgrounding
كان بدء الفيديو يوقف حركة الخلفية فقط بينما قد تستمر طلبات الشعارات والصور. أصبح صف الخدمات يوقف تحميل الصور والشعارات والخلفيات أثناء المشاهدة وفي الخلفية. تحفظ نتيجة عدم توفر خلفية لمنع إعادة طلبها من جديد عند عودة العرض، وتظل الأخطاء قابلة لإعادة المحاولة. الالتزام 4219e5c موجود بالفعل في origin. لا بناء أو XCTest أو رفع لهذه المرحلة.

## Fix settings navigation accessibility and UI test failures
السبب الجذري: كان accessibilityIdentifier("harbor.settings.header") مطبقًا على HStack يضم رأس الإعدادات وزر الرجوع، فانتشر إلى العناصر الفرعية واستبدل معرّف الزر، وظهر في سجل المحاكي زر بمعرّف الرأس ونص Home. نُقل المعرّف إلى HarborPageHeader وحده، فأصبح للرأس معرّف مستقل وللزر معرّف harbor.settings.return.home المستقل والقابل للضغط. حُدّث LaunchSmokeTests ليتحقق من اختفاء الشريط السفلي داخل الإعدادات ومن وجود زر الرجوع وقابلية ضغطه وعودته إلى الرئيسية وتحديدها، مع إبقاء تحقق الشريط الجانبي على iPad، وحُدّث اختبار الأداء ليجد التبويب عبر مساعد يختار الشريط السفلي أو الجانبي ويتحقق من isHittable وعودة التبويب. لم تتغير حركة matchedGeometryEffect ولا ترتيب الأقسام ولا تحسينات الأداء أو الملفات الشخصية أو الأنمي. الملفات: SettingsView وLaunchSmokeTests وPerformanceNavigationUITests.

## Performance diagnostics, bounded tab retention, anime service wiring, and app size report
خُفض الاحتفاظ بجذور التبويبات الحية إلى ثلاثة (المحدد والرئيسية والأحدث) مع إبقاء المخازن المشتركة، وأصبحت إعادة النقر على التبويب النشط ترفع المسار إلى الجذر وتمرر إلى الأعلى وتخفي لوحة المفاتيح دون إعادة تحميل. أضيف قسم «تشخيص الأداء» للإصدار والبناء والالتزام وبدء التطبيق وزمن فتح الملف وتحميل الرئيسية والذاكرة الحالية والقصوى والمتاحة وتحذيرات الذاكرة وتوقفات الخيط الرئيسي والشبكة وذاكرة الصور ووضع الطاقة المنخفضة مع نسخ التقرير، والقياس عند الطلب فقط. زمن فتح الملف يقاس من النقر على الملف حتى بدء مهمة تحميل الرئيسية، وليس زمن بقاء المنتقي. تُفلتر خدمات الأنمي في TMDB بنوع الرسوم 16 وكلمة أنمي 210024، وتستخدم الرئيسية ترتيبًا موحدًا للأقسام. تتوقف توصيات الرئيسية وحركة بطاقة المزود الأولى أثناء التشغيل وتُلغى بقية الحركات المستمرة. أضيف سكربت تقرير حجم التطبيق وختم الالتزام في سير العمل وقاعدة دائمة بعدم تشغيل أي بناء. الملفات: RootView وHarborTabRetention وPerformanceDiagnostics وHarborNetworkActivity وHarborMemory وHarborBuildInfo وHarborPlaybackActivity وPerformanceDiagnosticsView وHomeView وHarborProfilesSheet وSettingsView وHarborProfiles وPlayerScreen وLibraryStore وHarborArtwork وTMDBClient/TMDBProviding/TMDBCatalog/TMDBServiceViewModel/TMDBProviderViews/TMDBCatalogViews وscripts/app-size-report.sh وios.yml والترجمات واختبارات جديدة. لا توجد قياسات جهاز.

## Guard metadata results across same-account profile switches
حاجز جيل يمنع نتائج إثراء قديمة من تعديل الملف الجديد حتى لو اشترك الملفان في مفتاح الحساب نفسه. يعاد اختيار الرئيسية عند تبديل الملف، وأضيف اختبار يميّز الأنمي من الرسوم المتحركة العامة. الفحوص السابقة: 97 ملف Swift و378 ترجمة لكل لغة وiOS 16 وفروق Git. لم يعمل Xcode.

## Complete the add-profile card and wire catalog retaps to navigation values
نُقل زر الإضافة إلى بطاقة داخل الشبكة، وأضيفت حركة دخول قصيرة، وربطت تفاصيل كتالوج الأنواع بقيم NavigationStack. سجل OSLog يوضح مدة بقاء المنتقي قبل الاختيار وهي تشمل زمن قرار المستخدم، وليست قياس تحميل الرئيسية.

## Verify avatar URL policy and surface optional metadata credentials
أضيف اختبار رابط HTTPS وعزل بيانات الصورة، ومُنعت إعادة التوجيه غير المشفرة، وظهر قسم المزودين مع إظهار وإخفاء مفتاح TMDB. لم يُضف مزود آخر؛ تغطية الأنمي ومطابقة المعرفات الحالية لم تُثبت على بيانات حية. لا XCTest محلي.

## Reuse cinema components for verified anime titles
تستخدم الرئيسية للأنمي نفس الواجهة والبطاقة الكبيرة والمتابعة والتبويبات مع تصفية النوع الصريح Anime. لا تُعرض بيانات مزوّدي بث عامة كخدمات أنمي. ما زال توثيق تصنيف المصادر ومطابقة الحلقات يحتاج تحققًا حيًا.

## Reselect tabs and morph the glass bar into a settings return control
أضيف حدث إعادة اختيار مستقل ومسارات قابلة للتصفير وتمرير للجذر؛ التنقل القائم على وجهة مباشرة قد يحتاج تحويلًا إلى قيم لالتقاط كل حالات الرجوع. الإعدادات تعرض زر رجوع مرتبط بحركة الشريط على iPhone، مع احترام إعداد الحركة والطاقة. لم تُختبر الحركة على جهاز.

## Refresh the profile picker and support bounded HTTPS avatars
أضيف شعار وعنوان وشبكة مربعة ومعاينة وإزالة صورة لكل ملف. يقبل مسار الصور HTTPS دون بيانات اعتماد ويحدّ الاستجابة إلى 4 MiB ويطلب صورة مصغرة 256px عبر ذاكرة الصور. فحص diff فقط.

## Limit metadata fan-out and avoid repeated profile reads during rendering
المقارنة مع 316a1ac أظهرت دفعة إثراء قد تصل إلى 60 طلبًا، وفك مجموعات Keychain لكل صف داخل الواجهة، وإمكان تكرار تحديث التوصيات عند تغيّر السجل. حُدّد التوازي بأربعة وأُخرجت القراءات من body وأضيف حد للتحديث. لم تُقَس الاستجابة على iPhone.

## Record verified multimedia IPA build and remaining coverage
نجح البناء الكامل للالتزام 5158708 في https://github.com/Kkhalid07/harbor-ios/actions/runs/49182634008 باستخدام SDK 26.2. نجح 61 اختبار وحدات و10 اختبارات واجهة وفحص iPad وفحص التنقل القديم. IPA: https://github.com/Kkhalid07/harbor-ios/actions/runs/49182634008/artifacts/16706898909 ؛ اللقطات: https://github.com/Kkhalid07/harbor-ios/actions/runs/49182634008/artifacts/16707500206 ؛ النتائج: https://github.com/Kkhalid07/harbor-ios/actions/runs/49182634008/artifacts/16706304765 . بقيت تغطية لقطات الشاشات الجديدة، موضع الصفحة وصيغ الأرشيف وEPG وقياسات الجهاز التفصيلية والتحقق الحي من الترحيل.

## Add image zoom and reading layout controls
أضيف تكبير الصور، خيار اتجاه العرض والمحور، وتغيير حجم النص. بقي حفظ موضع الصفحة وCBZ وEPUB وEPG. لا يوجد تحقق فعلي لهذه الواجهة بعد.

## Share and import selected addons between existing profiles
أضيفت واجهة مشاركة أو استيراد مجموعة مختارة بعد إنشاء الملفات مع عرض أسماء الملفات التي تحتوي الإضافة. البناء الأول 49182464393 يخص d9b181f.

## Expose privacy-safe playback diagnostics
أضيف تقرير قابل للنسخ للأزمنة المقاسة وفئة الخطأ وعدد المحاولات. لم تُقَس مدة الاتصال والتخزين المؤقت كلٌ على حدة. لا يتضمن التقرير مصادر أو بيانات اعتماد.

## Record static verification and guard profile import prerequisites
اجتاز التحليل النحوي المقارن لـ96 ملف Swift، وتطابقت 357 ترجمة لكل لغة، ونجح تحليل XcodeGen والتحقق من iOS 16 وgit diff --check. يمنع الاستيراد الصامت دون جلسة ويمنع تكرار قياس بداية الفيديو بعد الانتقال. البناء السريع والكامل محفوظان دون تشغيل؛ جاهزية Xcode والجهاز لم تُثبت.

## Add cold-start profile coverage and verify recommendation enumeration
أضيف اختبار واجهة لظهور اختيار الملفات عند بدء جلسة مسجّلة، وأزيلت إعادة تقييم مرشح التوصيات الكسول. فحص diff فقط إلى حين تنفيذ التحليل النهائي. لا بناء سحابي ولا XCTest في Windows.

## Preserve reading chapters and cover legacy profile semantics
يحفظ القارئ الفصل المختار لكل حساب وملف، ويمكن حفظ الكتاب في المكتبة، ويُلغي تحميل المستند عند مغادرة الواجهة. أضيف اختبار توافق ملفات النظام القديم واختبار النوع المخصص والقنوات. المتبقي: موضع الصفحة والتكبير وصيغ أخرى وEPG واختبار الجهاز. لا يوجد Xcode محلي.

## Centralize dynamic typography with the system fallback
تمت مراجعة https://font.thmanyah.com/licenses-en. يسمح النص بالتضمين ضمن منتج محزّم ويمنع إتاحة ملف الخط للاستخراج أو التوزيع منفصلًا. ملفات الموارد العادية داخل IPA قابلة للاستخراج؛ لذلك لم ننزّل الخط أو ننشره واخترنا الخط الديناميكي للنظام في نظام Typography مركزي للعناوين وأنماط الجسم. يبقى تجاوز الأنماط الصريحة في بعض الشاشات قائمًا.

## Animate authorized streaming backdrops with accessibility limits
استخدمت بطاقة الخدمة خلفية TMDB المربوطة بالمزوّد وKen Burns محدودًا دون فيديو، مع احترام Reduce Motion والطاقة المنخفضة وحالة العرض. لم أضف حركات عامة لكل شاشة؛ لم تُختبر الحركة على جهاز. فحص diff.

## Curate cinema home and cache profile recommendations
أزيلت صفوف الكتالوج الإضافية من الرئيسية مع بقائها في التصفح، وأضيفت التوصيات حسب أحدث إشارات المكتبة وطلبات TMDB للأعمال المشابهة مع بديل رائج. تخزين حسب الحساب والملف والتحميل في الخلفية. لا توجد نمذجة للممثلين أو اختبار ببيانات TMDB حية؛ فحص diff فقط.

## Measure first-frame startup and avoid live resume writes
أضيف قياس محلي من اختيار المصدر ونداء VLC إلى جاهزية أول إطار؛ الترجمة الخارجية مستقلة مسبقًا ولم تُجعل شرطًا للبدء. القنوات تتجاوز الاستئناف وكتابة تقدم الفيديو. لا توجد عينات قياس على iPhone، لذلك لم نغيّر التخزين المؤقت أو الجودة. فحص diff؛ XCTest غير مشغل.

## Connect specialized profiles to real addon catalogs
أضيفت واجهات كتالوج وبحث ومكتبة لفئات الإضافات المعلنة، وتبويبات خاصة بالملف، وفتح القنوات عبر المشغل وقارئ أولي للنص UTF-8 وصور PNG وJPEG من روابط مباشرة. لا يوجد دعم EPUB أو CBZ أو EPG أو حفظ موضع القراءة بعد. لم تُختبر مصادر حية أو XCTest.

## Choose profile content and addon imports
أضيف اختيار أنواع المحتوى وحفظها دون تغيير معرّفات الملفات القديمة، واستيراد الحساب أو نسخ إضافات مختارة عند الإنشاء. واجهات المحتوى المتخصصة ما زالت منفصلة عن هذا الإنجاز. فحص diff؛ XCTest غير مشغل.

## Isolate active addons and edits by profile
حفظ مجموعة الإضافات وحالتها وترتيبها في Keychain لكل ملف وحساب، وترحيل أحادي ومنع إعادة الإضافات المحذوفة ضمن التحديث الاعتيادي. تستخدم الفهارس المجموعة المفعلة. واجهة الاختيار عند الإنشاء تحتاج المرحلة التالية. فحص diff؛ لم يعمل XCTest.

## Use one Stremio session and preserve local profile libraries
أضيف حساب رئيسي واختيار عند بدء الجلسة ومكتبة محلية مع استيراد أحادي من جلسات قديمة محفوظة. فحص diff فقط؛ الاختبارات الجهازية وأنواع الملفات وإدارة الإضافات ما زالت تتطلب التنفيذ أو التحقق.

# ترقية multimedia-profiles
بدأ الفرع من d76bc5e وحافظ على 316a1ac و1f9a60d. المرحلة الأولى: تعديل HarborLaunchOverlay.swift وSettingsView.swift وملفي الترجمة وProfilesAndPlaybackTests.swift وإضافة HarborLaunchCue.wav. جرى تجهيز المورد وزر المعاينة والتهيئة الصريحة للصوت؛ التحقق السمعي على الجهاز معلق.

---

# التقدم

تم التحديث بعد التحقق من بناء 316a1ac في 14 ديسمبر 2026 بتوقيت الرياض. الحالة **تعديلات التطبيق والبناء منشورة على فرع التجربة، والبناء الكامل ناجح**. بقي اختبار جهاز iPhone الحقيقي ومستوى التحقق الحي الموضح في HANDOFF.md.

| الالتزام | المرحلة المكتملة |
| --- | --- |
| 46ca5e1 | أساس الفرع الناجح قبل هذه المهمة |
| 4fd7784 | عزل الملفات الشخصية والتحسينات المرئية والمشغّل والمقدمة |
| dfc724f | Fast Build IPA وفحوص تشغيل المحاكي |
| ee00d14 | أخذ عينة إطار بعيدًا عن عناصر التحكم |
| eda5999 | إضافة مشغّل Intel احتياطيًا عند ضيق سعة ARM |
| afa2a4b | تثبيت XcodeGen 2.49.0 الرسمي والتحقق من البصمة وتخزينه |
| 2e2e5aa | محاولات محدودة عند أخطاء الشبكة وحفظ كل ذاكرة اعتماد بعد نجاح مرحلتها |
| efb78e1 | عينات التشغيل الأصلية الجاهزة خارج التطبيق لتفادي تثبيت FFmpeg أثناء البناء |
| 6154ad3 | تصحيح عناصر المشغّل بالعربية والجاهزية المرئية، وتوسيع التشخيص واختبارات المحاكي |
| 316a1ac | تصحيح إزاحة YAML في تصدير اللقطات. هذا هو الالتزام الذي أنتج IPA ناجحة |
| التزام التسليم | إضافة .ai وإرشادات الوكلاء في التزام توثيق مستقل. اقرأ رأس الفرع لمعرّفه |

## مرحلة قياس المصادر
صوت الافتتاح: ba6b270. أضيف في StreamEngine حد أربعة طلبات متزامنة مع استمرار النشر التدريجي، وقياسات محلية لقائمة الإضافات وأول مصدر قابل للتشغيل واكتمال الجلب. لا توجد قياسات مقارنة من iPhone.

## النتيجة الحالية

- صور متابعة المشاهدة تتحدث عند تغيّر البيانات من دون تغيّر تاريخ المزامنة، وتجرّب صورة الغلاف إذا كانت الخلفية غير صالحة أو فشل تحميلها.
- عزل الملف الشخصي يشمل الحساب والمكتبة والمشاهدة والإضافات وتفضيلات التشغيل، مع الحفاظ على مفاتيح الملف الافتراضي القديمة وإلغاء مهام الجيل السابق. اللغة وصوت الافتتاح عامّان.
- شعار TMDB والخلفية الآمنة وإخفاء لوحة المفاتيح والمقدمة وموارد العربية والإنجليزية ضمن النسخة المبنية. فحص عرض الشعار مع حساب TMDB حي والتبديل بين حسابين حقيقيين متبقٍّ.
- حُفظت ذاكرة CocoaPods وMobileVLCKit وFirebase/SwiftPM وXcodeGen على GitHub. مسار Fast مضاف ومُراجع، والبناء الذي شُغّل لهذه النسخة هو Full.
- [البناء الكامل للإصدار 316a1ac](https://github.com/Kkhalid07/harbor-ios/actions/runs/49172260587). راجع TESTS.md للمخرجات والقيود.

## حصر ملفات مرحلة التطبيق والبناء

القائمة التالية من git diff --name-status بين 46ca5e1 و316a1ac. A ملف مضاف وM ملف معدل. أضيفت ملفات .ai وAGENTS.md في مرحلة التوثيق اللاحقة.

<pre>
A	.github/fixtures/harbor-playback.zip
A	.github/scripts/playback-fixtures.sh
A	.github/scripts/playback-server.py
M	.github/workflows/ios.yml
M	.github/workflows/release.yml
M	Harbor/App/HarborApp.swift
M	Harbor/App/HarborFixture.swift
A	Harbor/App/HarborLaunchOverlay.swift
M	Harbor/App/RootView.swift
A	Harbor/Assets.xcassets/LaunchBlack.colorset/Contents.json
M	Harbor/Core/API/AddonClient.swift
M	Harbor/Core/API/TMDBClient.swift
M	Harbor/Core/Engine/StreamEngine.swift
M	Harbor/Core/Engine/StreamScorer.swift
M	Harbor/Core/Models/DebridProvider.swift
M	Harbor/Core/Models/LibraryItem.swift
M	Harbor/Core/Models/StreamResult.swift
M	Harbor/Core/Models/TMDBCatalog.swift
M	Harbor/Core/Player/PlayerPreferences.swift
A	Harbor/Core/Player/StreamPlaybackRequest.swift
M	Harbor/Core/Player/VLCPlayerController.swift
M	Harbor/Core/Stores/AddonManager.swift
M	Harbor/Core/Stores/AuthStore.swift
A	Harbor/Core/Stores/HarborProfiles.swift
M	Harbor/Core/Stores/Keychain.swift
M	Harbor/Core/Stores/LibraryStore.swift
M	Harbor/Core/Stores/TMDBSettingsStore.swift
M	Harbor/Resources/ar.lproj/Localizable.strings
M	Harbor/Resources/en.lproj/Localizable.strings
M	Harbor/Views/Components/ContinueWatchingCard.swift
M	Harbor/Views/Components/HarborArtwork.swift
A	Harbor/Views/Components/HarborKeyboardDismissal.swift
M	Harbor/Views/Home/HomeView.swift
M	Harbor/Views/Library/LibraryView.swift
M	Harbor/Views/Login/LoginView.swift
M	Harbor/Views/Player/PlayerHostView.swift
M	Harbor/Views/Player/PlayerOptionsSheet.swift
M	Harbor/Views/Player/PlayerScreen.swift
M	Harbor/Views/Search/HarborMediaBrowser.swift
M	Harbor/Views/Search/SearchView.swift
M	Harbor/Views/Search/TMDBCatalogViews.swift
M	Harbor/Views/Search/TMDBProviderViews.swift
M	Harbor/Views/Search/TMDBSetupViews.swift
M	Harbor/Views/Settings/AddonsView.swift
M	Harbor/Views/Settings/DebridSetupView.swift
A	Harbor/Views/Settings/HarborProfilesSheet.swift
M	Harbor/Views/Settings/SettingsView.swift
M	Harbor/Views/Streams/StreamRow.swift
M	Harbor/Views/Streams/StreamsSheet.swift
A	HarborTests/ProfilesAndPlaybackTests.swift
M	HarborUITests/ExperienceGalleryTests.swift
A	HarborUITests/PlaybackFixtureTests.swift
M	project.yml
</pre>
