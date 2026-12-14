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

# فحوص ترقية multimedia-profiles
نتائج البناء أدناه تخص 316a1ac فقط. المرحلة الأولى تضيف تحققًا من مورد WAV عند تشغيل XCTest. Windows لا يشغّل Xcode؛ لم يُنفذ XCTest لهذه الترقية.

---

# سجل الاختبارات

## فحص المرحلة الحالية
تحقق git diff --check وقراءة بنية WAV محليًا. قياسات الاكتشاف واختبار الصوت وتشغيل XCTest تتطلب Xcode أو جهازًا.

## آخر نتيجة مؤكدة

[GitHub Actions 49172260587](https://github.com/Kkhalid07/harbor-ios/actions/runs/49172260587) عند 316a1ac. اجتاز البناء Xcode 26 وiPhoneOS SDK 26.2، وخرجت حزمة iOS غير موقعة. خطوة الحزم تحققت من MinimumOSVersion 16.0 ووجود الموارد العربية والإنجليزية. نجح أرشيف التطبيق.

| الفحص | النتيجة |
| --- | --- |
| وحدات HarborTests على المحاكي | 59 ناجحًا، صفر إخفاق |
| واجهة HarborUITests على المحاكي | 9 ناجحة، صفر إخفاق |
| iPad Design Smoke | اختبار واحد ناجح |
| لقطة شريط التنقل البديل على نظام أقدم | اختبار واحد ناجح |
| VLC على المحاكي | نجح اختبار الإطار المرئي في MP4 وMKV الموقّع عبر 302 وHLS وDASH، ويتحقق من اكتشاف المسارات المطلوبة |
| التحقق المكتبي Windows | VLC 3.0.21 أخرج إطارًا وعينة PCM للصيغ الأربع. ظهر مسار ترجمة MKV واستخرجت عينته عبر FFmpeg. وهذه تجربة للمحرك المكتبي والوسائط فقط |
| مراجعة محلية | اجتاز git diff --check. تطابقت 336 ترجمة لكل لغة في فحص المرحلة، ونجح تحليل بنية Swift وXcodeGen وYAML محليًا |

[نتائج الاختبارات](https://github.com/Kkhalid07/harbor-ios/actions/runs/49172260587/artifacts/16700734969) · [اللقطات](https://github.com/Kkhalid07/harbor-ios/actions/runs/49172260587/artifacts/16702110467) · [IPA](https://github.com/Kkhalid07/harbor-ios/actions/runs/49172260587/artifacts/16701639447).

## الأعطال التي تم تتبعها

| التشغيل | السجل والنتيجة |
| --- | --- |
| [49154465747](https://github.com/Kkhalid07/harbor-ios/actions/runs/49154465747) | أُلغي بعد استبداله بالتزام يحافظ على عينة الصورة بعيدًا عن التحكم، قبل أن يُنتج نتائج |
| [49154906650](https://github.com/Kkhalid07/harbor-ios/actions/runs/49154906650) | سعة macOS ARM. الرسالة The job was not acquired by Runner of type hosted even after multiple attempts. تم اختيار Intel |
| [49156626834](https://github.com/Kkhalid07/harbor-ios/actions/runs/49156626834) | أُلغي بعد تجاوز النسخة الأحدث مرحلة XcodeGen التي كانت بطيئة عبر Homebrew |
| [49157484031](https://github.com/Kkhalid07/harbor-ios/actions/runs/49157484031) | xcodebuild exit 74 في Resolve Swift packages. السجل Could not resolve host: github.com. أضيفت إعادة محاولة محدودة لأعطال الشبكة |
| [49158115725](https://github.com/Kkhalid07/harbor-ios/actions/runs/49158115725) | نجح تنزيل الاعتمادات وحفظها. بقيت الخطوة تجمع إعداد FFmpeg وتثبيت حزم Homebrew ولم يصل التشغيل إلى Xcode. أُلغي بعد التحقق من تجهيز الوسائط الجاهزة في النسخة الأحدث |
| [49161817593](https://github.com/Kkhalid07/harbor-ios/actions/runs/49161817593) | نجحت الوحدات. تسجيل عربي فشل بعد عدم اختفاء الأدوات وعدم العثور على harbor.player.options، وفشل اختبار الإطار الأخضر عندما قاس لقطة سوداء برغم إشارة الجاهزية. أُصلحت جاهزية السطح والتحكم والقياس في 6154ad3 |
| [49169661199](https://github.com/Kkhalid07/harbor-ios/actions/runs/49169661199) | عطل YAML في إزاحة خطوة تصدير اللقطات قبل إنشاء مهمة. أصلحه 316a1ac |
| [49172260587](https://github.com/Kkhalid07/harbor-ios/actions/runs/49172260587) | اجتازت الاختبارات وبُني الأرشيف ورفعت المنتجات المذكورة أعلاه |

## المتبقي

- لا يوجد تشغيل مؤكد على iPhone حقيقي أو على حسابَي Stremio فعليين. التحقق من صوت السماعة والوضع الصامت، وشعارات TMDB الفعلية في منطقة المستخدم، وتسريع العتاد، وصوت/ترجمة كل مصدر فعلي بقي للجهاز. نجاح مجموعة المحاكي لا يغطي كل مصادر الإضافات أو إعدادات الشبكة.
- لم يُشغّل Fast Build لهذه النسخة لأن الطلب كان تشغيل Full. لم يُنشر Release. استمرار دعم iOS 16 يثبته إعداد وملف الحزمة، واختبار النظام الأقدم في CI لا يعني تلقائيًا أنه كان iOS 16.
