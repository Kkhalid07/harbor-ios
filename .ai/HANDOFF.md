## Harbor Final UI Polish & Profile Experience

## Harbor Native P2P

Resume after the native P2P archive failure fix on `feature/performance-settings-overhaul` (base P2P commit `6f5d1e9`). The worktree should be clean; normal push to the experimental branch only was performed, with no manual workflow run and no merge to `main`.

The user's unsigned archive log failed in the `Build verified native P2P library` script phase: `Native/P2P/CMakeLists.txt` checked `TARGET OpenSSL::SSL` in the parent scope, while libtorrent's `find_package(OpenSSL)` imported target is only visible in the `torrent` subdirectory. The CMake file now runs `find_package(OpenSSL REQUIRED)` in the parent before `add_subdirectory`; the build script also asserts `libssl.a`/`libcrypto.a` after OpenSSL `build_libs` and avoids the non-fatal cache `cd` error. Re-run the manual unsigned archive/build; if it fails again, send the new log.

Next action is manual verification on macOS/Xcode 26 and an iPhone or simulator:

1. Regenerate the project if needed (`bash .github/scripts/ios-ci.sh generate-project`), then build and run Harbor. The first native build downloads the pinned sources over HTTPS and compiles them; verify the build log checksums and the produced `build/P2P/iphoneos/libHarborP2P.a` (or `iphonesimulator` path), the embedded `P2PNotices.txt`, and static linkage with no libtorrent/OpenSSL dylibs.
2. Run `TorrentSourceTests` on a simulator and confirm all cases pass (Magnet/InfoHash/hybrid routing, byte ranges, file selection, loopback HTTP contract, opt-in defaults and bounded prefetch, loopback listener, native metadata and cache cleanup).
3. On iPhone, enable P2P per profile through the consent alert, then test a legal magnet, an HTTPS `.torrent` link, and a Files-picked `.torrent`; verify the local network prompt, file/episode selection, VLC playback and seeking, stats/settings/diagnostics, cache clearing, and stopping on backgrounding, profile change, network loss, thermal critical state, and turning P2P off mid-playback. Confirm diagnostics contain no source URLs, signed links, or credentials.
4. The user may manually trigger Build IPA or Harbor Full Build to validate the archive/package checks for static linkage and `P2PNotices.txt`; do not run workflows manually or merge into `main`.

Open risks: native iOS compilation of libtorrent/Boost/OpenSSL and actual VLC streaming are unverified; HTTPS torrent descriptor redirects are intentionally rejected; multi-architecture simulator builds compile each slice separately and need additional disk/time; the first cache populates only after a successful native build.

## الحركة واستقرار التشغيل وتنظيف الإعدادات

نقطة الاستئناف هي الالتزام «fix: overhaul animations, improve playback stability and simplify settings» بعد bb0cfec. راجع git log -1 وgit status. لا تُعد إنشاء معالج الإعداد السريع. الخطوة التالية للمستخدم هي بناء Full يدوي على Xcode 26.3 ثم فحص حركة الصورة واتجاه الرجوع باللغتين، وآخر عنصر بكل تبويب، والمظهر بعد إعادة الفتح، واستقلال لغة المحتوى. اختبر Pause والإغلاق وتبديل المصدر والدوران والمقاطعات وإعادة الفتح مع سماعات الجهاز وBluetooth. قارن زمن الأمر بحالة VLC وبالصوت المسموع. لا يوجد رابط تشغيل لهذه الدفعة.

## إصلاح ترجمة لوحة الترجمة في Release

نقطة الاستئناف هي الالتزام `fix: resolve subtitle panel type-checking compilation failure` على الفرع التجريبي. الخطوة التالية التي ينفذها المستخدم هي أرشفة Release يدويًا على Codemagic عبر Harbor Fast Build أو Harbor Full Build بإصدار Xcode 26.3، مع اختبار اللوحة في Full. تحقق من ترتيب المدمج والخارجي والمستورد، وثبات التحديد بعد الفلترة والبحث، وفتح التوقيت والمظهر، ثم سجّل رابط البناء والنتيجة. لا يوجد تشغيل خارجي لهذه الدفعة.

## Harbor Advanced UI, Player Responsiveness & Subtitle Experience

نقطة الاستئناف هي الالتزام `feat: refine navigation animations, playback responsiveness and subtitle experience` على الفرع التجريبي. أعد بناء Harbor Full Build يدويًا، ثم افحص الفيديو والبدائل على iOS 16 وiOS 26. اختبر التقديم المتكرر، وفتح اللوحة مع مسار مدمج وخارجي، واستيراد ملف من Files، وتطبيق المزامنة على جملة عربية مختلطة، ونهاية الصفحات من دون تداخل الشريط. قارن النتائج في Instruments على الجهاز نفسه واحتفظ بتقرير الأداء بعد إغلاق المشغّل.

## إصلاح ترجمة HarborPlaybackActivity في الأرشفة

نقطة الاستئناف هي الالتزام `fix: resolve playback activity compilation failure` على الفرع التجريبي. عند أول بناء يدوي أكّد تجاوز مرحلة Archive Harbor (unsigned) على Xcode 26.3، ثم راجع التحذيرات التي تبقى بعد الخطأ الأصلي وشغّل اختبار ملكية جلسة المشغّل. يبقى MobileVLCKit محرك الإنتاج خلف PlaybackEngine. لم يُجر بناء خارجي لهذا الإصلاح، ولا يوجد رابط تشغيل جديد.

## Harbor Interface Redesign & Advanced Motion Experience

الالتزام البرمجي `60318b0` على الفرع التجريبي، وتليه وثائق التسليم. بعد Harbor Full Build اليدوي، تحقّق من بناء Xcode واختبارات الإعدادات، ولقطات الواجهة في المعرض. افتح الإعدادات من تبويب ممرّر وأغلقها بسرعة وكرّر الاختبار بعد تبديل اللغة. راجع مسار حركة صورة الملف من الإقلاع وإلى المنتقي والعودة، وسلوك الملفات المنشأة حديثًا، والتخصيص ودورة حياة المشغّل. تحقق من مرور المحتوى خلف الشريط مع إمكانية الوصول لآخر بطاقة، ومن تدرّج الأداء في Instruments لكل من المشغّل والواجهة. لا يوجد رابط بناء لهذه الدفعة.

## Harbor Playback Engine Migration & Player Customization

نقطة الاستئناف هي `2eb3696` على الفرع التجريبي، وتليه وثائق التسليم. شغّل Harbor Full Build يدويًا للتحقق من ترجمة Swift/Xcode، ثم اختبر MP4 وMKV بتوقيع اصطناعي وإعادة توجيه وHLS وDASH، ونفّذ اختبارات الواجهة للمشغّل والإعدادات. قارن شاشة الأداء بين `bb0d721` ونسخة المرحلة على الجهاز نفسه. راجع مصفوفة المحتوى في docs/PLAYBACK_ENGINE_MIGRATION.md. لا توجد عملية بناء خارجية لهذه الدفعة. عند المراجعة التالية، يمكن تجربة AVPlayer لمجموعة محددة من المصادر مع إبقاء VLC للصيغ أو الميزات غير المتكافئة.

## Harbor Stability Fixes & Simplified Profile Experience

نقطة الاستئناف هي الفرع `feature/performance-settings-overhaul` والالتزام البرمجي `63f3333` بعنوان `Fix settings navigation and simplify profile onboarding`، وتليه وثائق التسليم. راجع docs/UI_UX_REFINEMENT.md وdocs/PROFILE_EXPERIENCE_PLAN.md. عند أول Harbor Full Build يدوي، تحقّق من ترجمة Xcode ونتائج XCTest، ثم على iPhone افتح الإعدادات مرارًا من تبويب ممرّر، وجرّب الفروع التسعة وتبديل اللغة والرجوع الأصلي داخل الأقسام، والتنبيه ورابط المزودات من الإنشاء البارد والسريع والإدارة، والتحرير والحذف وإلغاءهما. تحقّق من العودة من الخلفية وإعادة التشغيل، ومن VoiceOver وReduce Motion على iOS 16 وأحدث، ومن الفيديو والصوت والاتجاه. كرّر الحالات على iPad. إذا تكررت شاشة سوداء، سجّل الجهاز والنظام والمسار واللغة ولقطة من سجلات العرض (مع إخفاء أي بيانات حساسة). يشغّل المستخدم البناء. لا يوجد رابط تشغيل لهذه الدفعة.

الالتزام البرمجي 0b4a710. المطلوب عند أول Harbor Full Build يدوي مراجعة الرجوع بالسحب، وإخفاء الشريط أثناء كامل مسار الإعدادات، والآيفون القديم وiOS 16، وتحريك الصورة وVoiceOver وReduce Motion، واختبارات الموضع السابق والسعة والتشغيل البارد والفيديو والصوت. راجع docs/UI_UX_REFINEMENT.md.

## Harbor UI & UX Refinement

بعد dcd3a2f والتحقق الساكن، شغّل Harbor Full Build يدويًا. راجع المرفقات للأقسام والملفات الشخصية والتفاصيل والمشغل، وجرّب اتجاه iPhone والعودة إلى Portrait بعد الفشل والإغلاق، وتعدد نوافذ iPad، والصوت المسموع، وVoiceOver. للتأكد من الخط راجع شروط الوصول في وثيقة المرحلة.

## متابعة فشل اختبارات Codemagic UI

راجع الالتزام بعنوان Fix Codemagic UI startup, anime navigation and playback failures. يشغّل المستخدم Harbor Full Build على الفرع الحالي. افحص حالة تسجيل الدخول ووسائط MP4 وMKV وHLS وDASH على المحاكي. إذا استمر تعليق الإقلاع، ابحث عن علامات launch وخذ عينة مكدس لعملية Harbor وهي معلقة. تحقّق من الصوت الفعلي على جهاز منفصل.

## إصلاح ترجمة اختبارات TMDB في Codemagic

نقطة الاستئناف هي الالتزام Fix TMDB validator conformance in Harbor tests. يشغّل المستخدم Harbor Full Build على Codemagic ثم يراجع ترجمة HarborTests ونتائج الاختبارات الفعلية. لا يوجد رابط لتشغيل الإصلاح لأنه لم يبدأ أي بناء خارجي.

## Codemagic manual backup build

Continue on feature/performance-settings-overhaul. Use the Git commit titled Add manual Codemagic backup builds as the handoff point. The user can add Kkhalid07/harbor-ios in a personal Codemagic account, scan this branch, and manually choose Harbor Fast Build or Harbor Full Build. Confirm the first actual IPA and Full test results from Codemagic after the user starts them. No external build URL is available for this change.

## تنويع Build Runner للبناء اليدوي

عند ازدحام macos-15 اختَر macos-15-intel يدويًا من فرع feature/performance-settings-overhaul. شغّل Full عند الحاجة للاختبارات. لا تناوب تلقائي قبل تخصيص الخادم.

## الرفع بعد إكمال المراحل على الفرع التجريبي

بعد إكمال كل مرحلة مستقرة مستقبلًا، راجع نطاق التغييرات ونفّذ الفحوص المحلية المتاحة، وحدّث ملفات .ai وأنشئ الالتزامات. ارفع بعدها الالتزامات تلقائيًا إلى origin على الفرع التجريبي الحالي بدفع عادي، ثم قارِن معرّف HEAD المحلي بمعرّف الفرع البعيد وتحقّق من نظافة مجلد العمل. يسري هذا التفويض ما لم يطلب المستخدم خلافه في المهمة الحالية. افحص محفزات سير العمل قبل الدفع لأن المستخدم يتولى تشغيل Build IPA يدويًا وتجربة التطبيق على iPhone. لا تشغّل Workflow يدويًا ولا تدمج في main ولا تستخدم Force Push.

## واجهات الإعداد السريع وإدارة تجربة الملف

تحقق يدويًا في البناء الكامل من فتح المعالج بعد إغلاق محرر الملف، والتأجيل وإعادة الفتح، ومظهر iOS 16 و26 وRTL وVoiceOver. اختبر مفتاحين فعليين وإلغاء التحقق والحذف المشترك. المرحلة التالية مطابقة المعرفات وفق توجيه المستخدم.

## مسودة إعداد الملف واعتماداته المشتركة

تكتمل الواجهات في الالتزام التالي. تحقق على جهاز من قبول الإعداد واستئنافه، ومشاركة مفتاح وفك ارتباطه وحذفه بعد موافقة واضحة.

## اعتمادات المزودين والتحقق اليدوي من TMDB

بعد موافقة المستخدم، ارفع الفرع المقصود فقط واستخدم Build IPA الكامل للتحقق من HarborTests وواجهة الإعدادات. اختبر ترحيل مفتاح قديم ومشاركة مفتاحين على iPhone. لا تبدأ تكاملات AniZip وMyAnimeList قبل توثيق العقود والشروط.

## سجل المزودات وسياسة كل ملف

اربط TMDB بمخزن الاعتمادات المشترك وخدمة التحقق. أعط حالة متصل بعد تحقق فعلي.

## مراجعة عزل إعدادات المرحلة الأولى

تابع ProviderRegistry وترقية مخطط الإعدادات واعتمادات Keychain. البناء الكامل المحلي غير متاح على Windows. يوجد workflow_dispatch على فرع التشغيل المناسب بعد إذن المستخدم.

## تنفيذ المرحلة الأولى من Harbor Profile Experience System

ابدأ بعد مراجعة المستخدم لمرحلة الإعداد والترحيل. للتحقق اليدوي شغّل البناء الكامل ثم ProfileConfigurationTests واختبار testAnimeCatalogRegionPersistsWhenInterfaceLanguageChanges. اختبر جهازًا بملف أساسي قديم وآخر أنمي، وبدّل الملف بعد تغيير المنطقة. تحقق من استمرار مفاتيح TMDB الموجودة. لا ترحيل للاعتمادات في هذه المرحلة.

## خطة Harbor Profile Experience System

نفّذ المرحلة الأولى بعد هذه الخطة. أبق اعتماد TMDB ومحرك التشغيل والمكتبة والإضافات ومسارات القراءة والبث في مواضعها. لا رفع.

## إصلاح أرشفة Swift بعد aa0a96b

أعد البناء يدويًا من الفرع feature/performance-settings-overhaul. سجل logs_133240629746.zip يخص مسار الأرشفة دون تشغيل الاختبارات. أعد التحقق عبر البناء الكامل لاختبارات الأنمي وواجهة التصنيفات.

## مراجعة متابعة 2026-12-14 بعد 641a2df

ابدأ من آخر HEAD على feature/performance-settings-overhaul. ينتظر بناء Full يدوي من المستخدم. جرّب تبويبات السينما والأنمي بالبيانات المتقاربة ثم افتح التشخيصات واعرض زمن التخطيط والتحميل منفصلين. اختبر مصدر أنمي وحلقة فعلية وشعارات المنطقة ومنتقي الملف وخط ثمانية. تحقق من P2P بصورة مستقلة بعد اعتماد إضافة libtorrent.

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

شغّل لاحقًا قياسات التنقل واختبار معرض الأنمي على الجهاز. لم تُسجّل أرقام تحسن من الفحص الساكن.

معرّف نقطة الأساس لهذه المرحلة: 85f1050. الالتزام الناتج يحمل عنوان هذا القسم.

## Read persisted library snapshots away from the main actor

تحقق من تسليم الملف الشخصي تحت تغيير سريع ومن حفظ المكتبة على iPhone. ترميز الطفرات يبقى متزامنًا لحماية ترتيب الحفظ الحالي.

معرّف نقطة الأساس لهذه المرحلة: 8ea8cff. الالتزام الناتج يحمل عنوان هذا القسم.

## Keep anime episode identifiers through the detail route

تحقق بعد البناء اليدوي من الحلقة عبر إضافة حقيقية، ومن نتائج اختبار الأداء واللقطات. لا يوجد محرك P2P في هذه النسخة.

معرّف نقطة الأساس لهذه المرحلة: f43eae8. الالتزام الناتج يحمل عنوان هذا القسم.

## Use verified weekly anime results and avoid repeated date parsing

يلزم بناء يدوي لتشغيل الاختبارات، ثم اختبار iPhone بمفتاح TMDB وإضافة متوافقة. لا يزال ترميز حفظ المكتبة المحلي متزامنًا؛ لم يُعدّل عقد الطفرات دون اختبار جهاز.

معرّف نقطة الأساس لهذه المرحلة: 816bcda. الالتزام الناتج يحمل عنوان هذا القسم.

## Select and apply user-installed fonts with the iOS picker

اختبر على iPhone بعد تثبيت Thmanyah Sans قانونيًا، واختياره من المظهر، وإعادة فتح التطبيق للتأكد من استمرار صلاحية الوصول وعرض العربية والإنجليزية.

معرّف نقطة الأساس لهذه المرحلة: facb743. الالتزام الناتج يحمل عنوان هذا القسم.

## Unify the startup and in-app profile chooser layout

يلزم بناء يدوي لتأكيد صحة التخطيط والصور على iPhone. استكمل اختيار الخط وفق UIFontPickerViewController.

معرّف نقطة الأساس لهذه المرحلة: d13cfdd. الالتزام الناتج يحمل عنوان هذا القسم.

## Rebuild provider cards with bounded glass lighting

تحقق بصريًا من الشعار والظهور في iOS 26 وiOS 16 بعد البناء اليدوي. على iOS 16 يعتمد تتبع الظهور على دورة حياة العناصر الكسولة.

معرّف نقطة الأساس لهذه المرحلة: 8fd394e. الالتزام الناتج يحمل عنوان هذا القسم.

## Validate native torrent inputs and single HTTP byte ranges

استكمل البطاقات والمنتقي والخط. يلزم للسير في الدمج قبول المراجعة لإضافة libtorrent، ثم شرائح جهاز ومحاكي والخادم الحلقي وقياس التشغيل التدريجي والتنظيف وحجم IPA.

معرّف نقطة الأساس لهذه المرحلة: eec7c9c. الالتزام الناتج يحمل عنوان هذا القسم.

## Preserve compatible anime catalog sources across browsing tabs

مرحلة الأنمي جزئية. ترتيب الأسبوع الفعلي، اختبارات تفاصيل الحلقات، والمزايا المرتبطة بنطاق وتوفر TMDB والإضافات تبقى للتحقق.

معرّف نقطة الأساس لهذه المرحلة: 6d58c54. الالتزام الناتج يحمل عنوان هذا القسم.

## Move catalog projection off the tab navigation path

نفّذ مراجعة مصادر الأنمي والملفات والبطاقات والخط. قياس الواجهة على الجهاز ومراجعة LibraryStore تبقى للتحقق.

معرّف نقطة الأساس لهذه المرحلة: 641a2df. الالتزام الناتج يحمل عنوان هذا القسم.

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
أُزيل استخدام onSelection خارج نطاقه في HarborProfileEditor. الخطوة التالية هي بناء الفرع يدويًا والتحقق من فتح محرّر إضافة وتعديل الملف ومن أزرار الإلغاء والحفظ. لا يُشغّل الوكيل البناء.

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

## Handoff: settings accessibility fix on feature/performance-navigation-refinement
الفرع feature/performance-navigation-refinement فوق 3632bc8 مع تعديلات الإصلاح غير الملتزمة بعد: نُقل معرّف رأس الإعدادات إلى HarborPageHeader وحُدّث اختبار التنقل القديم واختبار زر الرجوع. الخطوة التالية: التزام بعنوان Fix settings navigation accessibility and UI test failures ثم الدفع إلى origin والتحقق من تطابق HEAD، بعد تأكيد أن ios.yml يعمل على main وworkflow_dispatch فقط وrelease.yml على الوسوم. لم يُشغّل أي بناء أو XCTest أو محاكٍ هنا؛ التحقق ساكن فقط. البناء يدوي على جهاز المستخدم: xcodegen generate ثم تشغيل المخطط. الفشل الموثق: انتشار معرّف الحاوية إلى زر الرجوع واختفاء الشريط السفلي داخل الإعدادات.

## Handoff: performance stage on feature/performance-navigation-refinement
الفرع الحالي feature/performance-navigation-refinement فوق 2fe05da، والتغييرات غير ملتزمة بعد. أُنجز تقييد جذور التبويبات وتشخيص الأداء وتصفية خدمات الأنمي وتقرير الحجم وإيقاف الحركات أثناء التشغيل. الخطوة التالية: مراجعة الفرق ثم التزامات مرحلية على الفرع نفسه ثم دفع origin؛ ينبغي قبل الدفع التأكد من أن ios.yml لا يعمل إلا على main وworkflow_dispatch وrelease.yml على الوسوم فقط. البناء يدوي على جهاز المستخدم: xcodegen generate ثم فتح Harbor.xcodeproj أو مساحة العمل وتشغيل المخطط. لم يُشغّل أي بناء أو اختبار أو محاكٍ هنا.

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

# استئناف ترقية multimedia-profiles
الافتتاحية تحتاج اختبارًا على جهاز. عند العمل على الحساب الرئيسي، جرد AuthStore وHarborProfiles وLibraryStore وAddonManager وحدد ترحيلًا محافظًا على جلسات الملفات القديمة وبياناتها، وأوقف الكتابة للسحابة من الملفات المحلية الإضافية حتى تُثبت سياسة عدم الاختلاط. العمل محلي.

---

# نقطة التسليم

## خطوة القياس التالية
اجمع زمن قائمة الإضافات وأول مصدر والإكمال في OSLog بفئة stream-timing، وقارنه بزمن جاهزية الفيديو. لا تغيّر network caching قبل جمع قياسات قابلة للمقارنة.

## نقطة التوقف

- المستودع على Windows في المجلد harbor-ios-kkhalid07 المجاور لـ harbor-ios-main. الفرع feature/experience-upgrade. تحقق من الوضع باستخدام git status --short --branch وgit log -5 --oneline وgit remote -v قبل أي تعديل.
- البناء الكامل الناجح هو [49172260587 عند 316a1ac](https://github.com/Kkhalid07/harbor-ios/actions/runs/49172260587). رأس العمل اللاحق يضيف سجل تسليم فقط. لا تعِد البناء لمجرد تعديل Markdown ما لم يطلب المستخدم ذلك. لا تعِد إصلاح المراحل التي اجتازت الاختبار.
- [IPA غير موقعة](https://github.com/Kkhalid07/harbor-ios/actions/runs/49172260587/artifacts/16701639447)، [اللقطات](https://github.com/Kkhalid07/harbor-ios/actions/runs/49172260587/artifacts/16702110467)، [نتائج XCTest](https://github.com/Kkhalid07/harbor-ios/actions/runs/49172260587/artifacts/16700734969). لا يوجد نشر إصدار رسمي أو دمج مع main.

## الخطوة التالية بالتفصيل

1. إذا توفّر جهاز حقيقي ونسخة IPA موقعة بطريقة مخوّلة، جرّب بدء تشغيل باردًا على iPhone، ومنه جهاز iOS 16 إن توفر. تحقق من الوضع الصامت والصوت الجاري وReduce Motion، ومن RTL وLTR والشريط العلوي والمنطقة الآمنة.
2. باستخدام حسابين تجريبيين مستقلين على Stremio، بدّل من الأول للثاني ثم للأول أثناء طلب مكتبة أو إضافات. تحقق من بقاء المكتبة والتقدم والإضافات والتفضيلات في الحساب الصحيح. افحص ترحيل بيانات حساب قديم، وظهور شعارات TMDB لحساب ومنطقة مخوّلين وصور المتابعة. امتنع عن وضع بيانات الحسابات في السجل.
3. جرّب وسائط مصرحًا بها على الجهاز، بما فيها MP4 وMKV وHLS وDASH ومصدر موقّع يعيد التوجيه. راقب الصورة والصوت والترجمة والاستئناف والمهلة وتحديث المصدر. افصل نتيجة كل صيغة عن نتيجة أنواع أخرى من الإضافات. قبل تعديل معالجة الأخطاء اجمع فئة الخطأ فقط مع الجهاز وإصدار iOS ومسار السيناريو.
4. إذا ظهر إخفاق في المحاكيات، ابدأ من سجلات Run tests وHarbor-test-results وHarbor-build-diagnostics عند وجودها. قارن الخطأ بسجل TESTS.md، وأصلح فقط السبب المثبت، ثم شغّل Full مع الاختبارات الحالية وأضف الروابط لهذا السجل.

## تشغيل البناء لاحقًا

اختَر Build IPA ثم الفرع feature/experience-upgrade، واضبط build_mode=fast للتجربة اليومية أو full للتحقق الشامل. استخدم macos-15 افتراضيًا وmacos-15-intel عند ضيق سعة ARM. عند غياب النموذج في الواجهة اختر الفرع عبر GitHub CLI، مثل gh workflow run ios.yml --repo Kkhalid07/harbor-ios --ref feature/experience-upgrade -f build_mode=fast. سير العمل موجود على الفرع الافتراضي، ولذلك يمكن توجيه التشغيل إلى نسخة الفرع التجريبي وفق الخيارات المتاحة. لا تشغّل Release IPA ما لم يوافق المستخدم صراحة على نشر إصدار رسمي.
